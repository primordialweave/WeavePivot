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

            if hasActiveFilterChips {
                activeFilterChipsRow
                    .transition(JadeMotion.revealTransition(reduceMotion: reduceMotion, offsetY: -6))
            }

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

            if !store.mistEnabled,
               store.missingExternalCount > 0,
               dismissedMissingCount != store.missingExternalCount {
                missingReferencesBanner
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
            .animation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion), value: store.isSortReversed)

            if selectedAssetIDs.count > 1 {
                multiSelectBatchBar
                    .transition(JadeMotion.revealTransition(reduceMotion: reduceMotion, offsetY: 10))
            }
        }
        .padding(11)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            Color.clear
                .jadeSurface(.shell, radius: 20)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .animation(JadeMotion.resolve(JadeMotion.enter, reduceMotion: reduceMotion), value: hasActiveFilterChips)
        .animation(JadeMotion.resolve(JadeMotion.enter, reduceMotion: reduceMotion), value: store.captureState)
        .animation(JadeMotion.resolve(JadeMotion.enter, reduceMotion: reduceMotion), value: store.pasteQueue.isActive || !store.pasteQueue.isEmpty)
        .animation(JadeMotion.resolve(JadeMotion.enter, reduceMotion: reduceMotion), value: store.missingExternalCount)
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
                pendingRemovalIDs = selectedAssetIDs
            }

            JadePill(localize("component.action.cancel"), height: 28, horizontalPadding: 9) {
                selectedAssetIDs.removeAll()
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .jadeSurface(.card, radius: 14)
    }

    private struct ClipboardHydrationResetKey: Equatable {
        let isSortReversed: Bool
        let searchQuery: String
        let selectedKind: AssetKind?
        let pinnedOnly: Bool
        let selectedBoardID: UUID?
        let selectedSmartGroup: ClipboardSmartGroup?
        let selectedTags: [String]
        let selectedSourceBundleID: String?
    }

    private var clipboardHydrationResetKey: ClipboardHydrationResetKey {
        ClipboardHydrationResetKey(
            isSortReversed: store.isSortReversed,
            searchQuery: store.searchQuery,
            selectedKind: store.selectedKind,
            pinnedOnly: store.pinnedOnly,
            selectedBoardID: store.selectedBoardID,
            selectedSmartGroup: store.selectedSmartGroup,
            selectedTags: store.selectedTags,
            selectedSourceBundleID: store.effectiveSourceBundleID
        )
    }

    private func ensureClipboardHydrated(for assetID: UUID) {
        let headTarget = min(displayedItems.count, JadeGridListMorphWave.defaultMorphWindowLimit)
        guard hydratedItemLimit < headTarget,
              let index = store.displayedIndexByID[assetID],
              index >= hydratedItemLimit else {
            return
        }
        hydratedItemLimit = headTarget
    }

    var historyList: some View {
        let currentSelectedID = selectedAsset?.id
        let indexByID = store.displayedIndexByID
        let queueOrdinals = store.pasteQueue.ordinalByAssetID
        let portalWindowIDs = openAssetWindowIDs?() ?? []
        let totalCount = displayedItems.count
        let morphHeadCap = min(totalCount, JadeGridListMorphWave.defaultMorphWindowLimit)
        let activePlan = store.viewMode == .grid ? Self.gridHydrationPlan : Self.listHydrationPlan
        let effectiveHeadLimit = activePlan.clampedLimit(
            currentLimit: hydratedItemLimit,
            totalCount: morphHeadCap
        )
        let isHeadHydrated = effectiveHeadLimit >= morphHeadCap
        let buckets = store.displayedTimelineBuckets
        let split = JadeGridListMorphWave.splitSections(
            buckets.map { (header: $0.section, items: $0.items) },
            headLimit: effectiveHeadLimit
        )
        let gridHeight = clipboardGridItemHeight
        let listHeight = clipboardListItemHeight

        return ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: store.viewMode == .grid ? 10 : 6) {
                    // Leading viewport window (`<= 24` items = 12 full 2-col grid rows) runs inside
                    // an isolated subview so 55 ms stagger ticks never re-diff the sidebar,
                    // inspector, or virtualized tail — keeping 500+ item switches locked at 120 fps.
                    ClipboardMorphHeadView(
                        coordinator: morphCoordinator,
                        buckets: split.headSections,
                        localize: localize,
                        gridItemHeight: gridHeight,
                        listItemHeight: listHeight
                    ) { asset, itemIsList in
                        historyEntry(
                            asset,
                            index: indexByID[asset.id] ?? 0,
                            isList: itemIsList,
                            queueOrdinal: queueOrdinals[asset.id],
                            currentSelectedID: currentSelectedID,
                            portalWindowIDs: portalWindowIDs
                        )
                    }

                    if isHeadHydrated && !split.tailItems.isEmpty {
                        if store.viewMode == .grid {
                            LazyVGrid(
                                columns: [
                                    GridItem(.flexible(), spacing: 10),
                                    GridItem(.flexible(), spacing: 10)
                                ],
                                spacing: 10
                            ) {
                                ForEach(split.tailItems) { asset in
                                    historyEntry(
                                        asset,
                                        index: indexByID[asset.id] ?? 0,
                                        isList: false,
                                        queueOrdinal: queueOrdinals[asset.id],
                                        currentSelectedID: currentSelectedID,
                                        portalWindowIDs: portalWindowIDs
                                    )
                                    .frame(height: gridHeight)
                                }
                            }
                        } else {
                            LazyVStack(alignment: .leading, spacing: 6) {
                                ForEach(split.tailSections) { bucket in
                                    if bucket.showsHeader {
                                        JadeSectionHeader(localize(bucket.header.localizationKey), showsRule: true)
                                            .padding(.top, 6)
                                            .padding(.horizontal, 4)
                                    }

                                    ForEach(bucket.items) { asset in
                                        historyEntry(
                                            asset,
                                            index: indexByID[asset.id] ?? 0,
                                            isList: true,
                                            queueOrdinal: queueOrdinals[asset.id],
                                            currentSelectedID: currentSelectedID,
                                            portalWindowIDs: portalWindowIDs
                                        )
                                        .frame(height: listHeight)
                                    }
                                }
                            }
                        }
                    }

                    if store.hasMoreHistory && isHeadHydrated {
                        JadePill(localize("component.action.more"), icon: .chevronDown, height: 34) {
                            store.loadMoreHistory()
                        }
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(2)
            }
            .scrollIndicators(.hidden)
            .onChange(of: selectedAssetID) { _, id in
                if let id {
                    ensureClipboardHydrated(for: id)
                    proxy.scrollTo(id)
                }
            }
        }
        .jadeProgressiveHydration(
            visibleLimit: $hydratedItemLimit,
            totalCount: morphHeadCap,
            resetKey: clipboardHydrationResetKey,
            plan: activePlan
        )
        .onAppear {
            if !morphCoordinator.isMorphing && morphCoordinator.targetIsList != (store.viewMode == .list) {
                morphCoordinator.snap(to: store.viewMode == .list)
            }
        }
        .onChange(of: store.viewMode) { _, newMode in
            let visibleHeadCount = activePlan.clampedLimit(
                currentLimit: hydratedItemLimit,
                totalCount: min(displayedItems.count, JadeGridListMorphWave.defaultMorphWindowLimit)
            )
            let orderedIDs = displayedItems.prefix(visibleHeadCount).map(\.id)
            morphCoordinator.transition(
                to: newMode == .list,
                orderedItemIDs: orderedIDs,
                reduceMotion: reduceMotion
            )
        }
        .focusable()
        .focused($isHistoryFocused)
        .focusEffectDisabled()
        .onKeyPress(.leftArrow) { store.viewMode == .grid ? moveSelection(by: -1) : .ignored }
        .onKeyPress(.rightArrow) { store.viewMode == .grid ? moveSelection(by: 1) : .ignored }
        .onKeyPress(.upArrow) { moveSelection(by: store.viewMode == .grid ? -2 : -1) }
        .onKeyPress(.downArrow) { moveSelection(by: store.viewMode == .grid ? 2 : 1) }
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
            guard isHistoryFocused, press.modifiers == .command, !store.mistEnabled else { return .ignored }
            guard store.canUndoLastDelete || store.canUndoLastTextEdit else { return .ignored }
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
        .onKeyPress(.escape) {
            guard isHistoryFocused, selectedAssetIDs.count > 1 else { return .ignored }
            selectedAssetIDs = selectedAsset.map { [$0.id] } ?? []
            return .handled
        }
        .onKeyPress(keys: [.delete, .deleteForward]) { _ in
            guard isHistoryFocused, !store.mistEnabled else { return .ignored }
            if selectedAssetIDs.count > 1 {
                pendingRemovalIDs = selectedAssetIDs
                return .handled
            }
            guard let selectedAsset else { return .ignored }
            pendingRemovalIDs = [selectedAsset.id]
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
                if selectedAssetID == asset.id {
                    selectedAssetID = displayedItems.first(where: { selectedAssetIDs.contains($0.id) })?.id
                }
            } else {
                selectedAssetIDs.insert(asset.id)
                selectedAssetID = asset.id
            }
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
        isList: Bool,
        queueOrdinal: Int?,
        currentSelectedID: UUID?,
        portalWindowIDs: Set<UUID>
    ) -> some View {
        let isInspected = asset.id == currentSelectedID
        return entryRow(
            for: asset,
            index: index,
            isList: isList,
            queueOrdinal: queueOrdinal,
            isSelected: selectedAssetIDs.isEmpty ? isInspected : selectedAssetIDs.contains(asset.id)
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

    var clipboardGridItemHeight: CGFloat {
        let extra = max(0, jadeTypography.uiScale - 1.0) * 18
        return (186 + extra).rounded(.up)
    }

    var clipboardListItemHeight: CGFloat {
        let extra = max(0, jadeTypography.uiScale - 1.0) * 10
        return (76 + extra).rounded(.up)
    }

    static func gridTextPreviewSnippet(for asset: WeaveAsset, isMasked: Bool) -> String? {
        guard !isMasked, asset.kind == .text || asset.kind == .link else { return nil }
        guard let raw = asset.readableText?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else { return nil }
        return String(raw.prefix(360))
    }

    static func listTextBodySnippet(for asset: WeaveAsset, title: String) -> String? {
        guard asset.kind == .text, let raw = asset.readableText else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let remainder: Substring
        if trimmed.hasPrefix(title) {
            remainder = trimmed.dropFirst(title.count)
        } else {
            remainder = trimmed[...]
        }
        let cleaned = remainder
            .prefix(240)
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return cleaned.isEmpty ? nil : String(cleaned.prefix(120))
    }

    private func entryRow(
        for asset: WeaveAsset,
        index: Int,
        isList: Bool,
        queueOrdinal: Int?,
        isSelected: Bool
    ) -> some View {
        let isRowMasked = store.mistEnabled && hoveredRowID != asset.id
        let titleRaw = isRowMasked ? MistShieldMask.fixedPlaceholder : asset.preferredDisplayTitle
        let hasActiveSearch = !isRowMasked && !store.searchQuery.isEmpty
        let titleAttributed: AttributedString? = hasActiveSearch
            ? ClipboardSearchHighlighter.attributedText(
                titleRaw,
                query: store.searchQuery,
                mode: store.searchMode,
                mistEnabled: store.mistEnabled,
                highlightBackground: JadePalette.jade.opacity(0.26),
                highlightForeground: JadePalette.deep
            )
            : nil
        let relativeTime = ClipboardStore.relativeTimeLabel(for: asset.updatedAt, localize: localize)
        // TC-SIG-06: Never expose per-item byte counts or source app icons while Mist Shield masks the row.
        let detailText: String = {
            if isRowMasked {
                return "\(filterTitle(for: asset.kind)) · \(relativeTime)"
            }
            let size = ClipboardStore.formattedByteCount(asset.byteCount)
            if isList, let bodySnippet = Self.listTextBodySnippet(for: asset, title: titleRaw) {
                return "\(size) · \(relativeTime) · \(bodySnippet)"
            }
            return "\(filterTitle(for: asset.kind)) · \(size) · \(relativeTime)"
        }()
        let sourceIcon = isRowMasked ? nil : asset.sourceBundleID.flatMap { ClipboardStore.sourceAppIcon(forBundleID: $0) }
        let morphProgress: CGFloat = isList ? 1 : 0
        let dir = JadeGridListMorphWave.swingDirection(for: index, columns: 2)
        let isCopied = copiedAssetID == asset.id
        let uiScale = min(max(jadeTypography.uiScale, 0.85), 1.2)

        return ZStack {
            // Full-card interactive selection & double-tap Copy layer
            Button {
                handleRowSelection(asset)
            } label: {
                Color.clear
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(JadeLayoutMorphPressStyle(scale: 0.985))
            .accessibilityLabel(titleRaw)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .simultaneousGesture(TapGesture(count: 2).onEnded { copy(asset) })

            ClipboardMorphCardContentLayout(isList: isList) {
                // [0] Thumbnail / Cover surface
                ClipboardHistoryThumbnail(store: store, asset: asset, isMasked: isRowMasked, isList: isList)
                    .jadeMorphArcFlight(
                        progress: morphProgress,
                        side: dir * 15,
                        lift: -7,
                        tilt: Double(dir) * 3.2,
                        swell: 0.05
                    )
                    .allowsHitTesting(false)

                // [1] Title + Badges + Detail typography morph stack
                VStack(alignment: .leading, spacing: isList ? 4 : 3) {
                    HStack(spacing: 5) {
                        if let queueOrdinal {
                            Text(ClipboardPasteQueue.circledBadge(for: queueOrdinal))
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(JadeMaterial.amberHoney.resolvedSoftSelectionSpec(for: colorScheme).foreground)
                                .fixedSize(horizontal: true, vertical: false)
                                .layoutPriority(1)
                        }
                        // Title stays at default priority so long titles truncate cleanly with `…`
                        // before compact trailing badges instead of pushing badges outside the card.
                        (titleAttributed.map(Text.init) ?? Text(titleRaw))
                            .jadeMorphTypography(
                                progress: morphProgress,
                                fromSize: 14.5 * uiScale,
                                toSize: 16.0 * uiScale,
                                weight: .medium,
                                trackFrom: 0,
                                trackTo: -0.15
                            )
                            .foregroundStyle(JadePalette.ink)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .frame(minWidth: 0, alignment: .leading)
                        if !isRowMasked && asset.sourceAvailability == .missingExternalFile {
                            let spec = JadeMaterial.amberHoney.resolvedSoftSelectionSpec(for: colorScheme)
                            Text(localize("component.asset.missingSource"))
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(spec.foreground)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .padding(.horizontal, 5.5)
                                .padding(.vertical, 1.5)
                                .background(spec.body, in: Capsule())
                                .layoutPriority(1)
                        }
                        if !isRowMasked, let formatLabel = asset.richTextFormatLabel {
                            Text(formatLabel)
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(JadePalette.deep)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .padding(.horizontal, 5.5)
                                .padding(.vertical, 1.5)
                                .background(JadePalette.jade.opacity(0.16), in: Capsule())
                                .layoutPriority(1)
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
                                .layoutPriority(1)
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
                                .layoutPriority(1)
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
                                .layoutPriority(1)
                        }
                        if index < 9 {
                            JadeKeycapBadge("⌘\(index + 1)")
                                .fixedSize(horizontal: true, vertical: false)
                                .layoutPriority(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .jadeMorphArcFlight(progress: morphProgress, side: dir * 15, lift: -7)

                    HStack(spacing: 5) {
                        if let sourceIcon {
                            Image(nsImage: sourceIcon)
                                .resizable()
                                .scaledToFit()
                                .frame(width: 13, height: 13)
                                .accessibilityHidden(true)
                                .layoutPriority(1)
                        }
                        Text(detailText)
                            .jadeMorphTypography(
                                progress: morphProgress,
                                fromSize: 12.0 * uiScale,
                                toSize: 13.5 * uiScale,
                                weight: .regular,
                                trackFrom: 0.05,
                                trackTo: 0
                            )
                            .foregroundStyle(JadePalette.muted)
                            .monospacedDigit()
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                        if isList && !isRowMasked && !asset.tags.isEmpty {
                            HStack(spacing: 4) {
                                ForEach(asset.tags.prefix(3), id: \.self) { tag in
                                    JadeTagPill(title: "#\(tag)", emphasis: .soft, compact: true, maxWidth: 92)
                                }
                                if asset.tags.count > 3 {
                                    JadeTagPill(title: "+\(asset.tags.count - 3)", emphasis: .neutral, compact: true)
                                }
                            }
                            .fixedSize(horizontal: true, vertical: false)
                            .layoutPriority(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .jadeMorphArcFlight(progress: morphProgress, side: dir * 19, lift: -5)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .allowsHitTesting(false)

                // [2] Trailing Copy + Pin actions (always accessible in both List and Grid views)
                HStack(spacing: isList ? 4 : 2) {
                    Button {
                        copy(asset, allowDirectPaste: false)
                    } label: {
                        JadeIcon(
                            name: isCopied ? .check : .copy,
                            size: isList ? 18 : 16,
                            style: isCopied ? .relief : .duoJade,
                            material: isCopied ? .imperialEmerald : nil
                        )
                        .frame(width: isList ? 30 : 27, height: isList ? 32 : 28)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(JadePressableStyle(scale: 0.90))
                    .jadeTooltip(
                        localize(isCopied ? "clipboard.copied" : "capture.action.copy"),
                        icon: isCopied ? .check : .copy
                    )
                    .accessibilityLabel(localize(isCopied ? "clipboard.copied" : "capture.action.copy"))

                    Button {
                        Task { await store.togglePin(asset) }
                    } label: {
                        JadeIcon(
                            name: asset.isPinnedInClipboard ? .pinFilled : .pin,
                            size: isList ? 20 : 17,
                            style: asset.isPinnedInClipboard ? .relief : .duoJade,
                            material: asset.isPinnedInClipboard ? .cinnabarRed : nil
                        )
                        .frame(width: isList ? 30 : 27, height: isList ? 32 : 28)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(JadePressableStyle(scale: 0.90))
                    .jadeTooltip(
                        localize(asset.isPinnedInClipboard ? "component.asset.unpin" : "component.asset.pin"),
                        icon: asset.isPinnedInClipboard ? .pinFilled : .pin
                    )
                    .accessibilityLabel(localize(asset.isPinnedInClipboard ? "component.asset.unpin" : "component.asset.pin"))
                }
                .jadeMorphArcFlight(progress: morphProgress, side: dir * 23, lift: -4)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .jadeSurface(.card, radius: 16, selected: isSelected)
        .jadeHoverTrigger()
        .modifier(ClipboardMistRowHoverModifier(enabled: store.mistEnabled) { hovering in
            if hovering {
                if hoveredRowID != asset.id { hoveredRowID = asset.id }
            } else if hoveredRowID == asset.id {
                hoveredRowID = nil
            }
        })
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
            let inDesk = store.isInDesk(asset)
            JadeMenuEntry.item(
                localize(inDesk ? "island.result.collected" : "capture.action.collect"),
                icon: inDesk ? .check : .saveToDesk
            ) {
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
                localize(asset.isPinnedInClipboard ? "component.asset.unpin" : "component.asset.pin"),
                icon: asset.isPinnedInClipboard ? .pinFilled : .pin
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
                pendingRemovalIDs = [asset.id]
            }
        }
    }

}

/// Isolated morph-head subview observing `JadeGridListMorphCoordinator` on its own so staggered
/// 55 ms ticks only re-evaluate the `<= 24` leading viewport cards without invalidating the
/// parent `ClipboardHubView`, sidebar, inspector, or virtualized lazy tail.
private struct ClipboardMorphHeadView<ItemContent: View>: View {
    let coordinator: JadeGridListMorphCoordinator
    let buckets: [JadeGridListMorphWave.HeadSection<ClipboardTimelineSection, WeaveAsset>]
    let localize: (String) -> String
    let gridItemHeight: CGFloat
    let listItemHeight: CGFloat
    @ViewBuilder let itemContent: (_ asset: WeaveAsset, _ isList: Bool) -> ItemContent

    var body: some View {
        let firstHeader = buckets.first?.header
        let showsSectionHeaders = coordinator.targetIsList

        JadeGridListMorphLayout(
            isList: showsSectionHeaders,
            gridColumns: .fixed(2),
            gridColumnSpacing: 10,
            gridRowSpacing: 10,
            listRowSpacing: 6,
            gridItemHeight: gridItemHeight,
            listItemHeight: listItemHeight
        ) {
            ForEach(buckets) { bucket in
                JadeSectionHeader(localize(bucket.header.localizationKey), showsRule: true)
                    .padding(.top, bucket.header == firstHeader ? 0 : 6)
                    .padding(.horizontal, 4)
                    .opacity(showsSectionHeaders ? 1 : 0)
                    .offset(y: showsSectionHeaders ? 0 : -4)
                    .allowsHitTesting(showsSectionHeaders)
                    .layoutValue(key: JadeMorphItemRoleKey.self, value: .listSectionHeader)

                ForEach(bucket.items) { asset in
                    let itemIsList = coordinator.isItemInListMode(asset.id)
                    let inFlight = coordinator.isItemInFlight(asset.id)
                    itemContent(asset, itemIsList)
                        .layoutValue(key: JadeMorphItemRoleKey.self, value: .item)
                        .layoutValue(key: JadeMorphItemIsListKey.self, value: itemIsList)
                        .zIndex(inFlight ? 2 : 1)
                }
            }
        }
    }
}

private struct ClipboardMistRowHoverModifier: ViewModifier {
    let enabled: Bool
    let onChange: (Bool) -> Void

    func body(content: Content) -> some View {
        if enabled {
            content.onHover { hovering in
                if hovering && JadeScrollActivity.shared.isScrolling { return }
                onChange(hovering)
            }
        } else {
            content
        }
    }
}

/// Internal card `Layout` positioning Clipboard's 3 persistent morph subviews:
/// `[0] thumbnail`, `[1] textStack`, `[2] actionCluster (Copy + Pin)`.
private struct ClipboardMorphCardContentLayout: Layout {
    var isList: Bool

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: proposal.width ?? 260, height: proposal.height ?? (isList ? 76 : 186))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count >= 3 else { return }
        let w = bounds.width
        let h = bounds.height

        if isList {
            let thumbW: CGFloat = 76
            let thumbH: CGFloat = 54
            subviews[0].place(
                at: CGPoint(x: bounds.minX + 12, y: bounds.midY - thumbH / 2),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: thumbW, height: thumbH)
            )

            let actionsW: CGFloat = 64
            let actionsH: CGFloat = 32
            subviews[2].place(
                at: CGPoint(x: bounds.maxX - 12 - actionsW, y: bounds.midY - actionsH / 2),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: actionsW, height: actionsH)
            )

            let textX = bounds.minX + 12 + thumbW + 10
            let textW = max(1, bounds.maxX - 12 - actionsW - 8 - textX)
            let maxTextH = max(1, h - 14)
            let textSize = subviews[1].sizeThatFits(ProposedViewSize(width: textW, height: maxTextH))
            let clampedH = min(textSize.height, maxTextH)
            subviews[1].place(
                at: CGPoint(x: textX, y: bounds.midY - clampedH / 2),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: textW, height: clampedH)
            )
        } else {
            let pad: CGFloat = 10
            let coverW = max(1, w - pad * 2)
            let coverH: CGFloat = 114
            subviews[0].place(
                at: CGPoint(x: bounds.minX + pad, y: bounds.minY + pad),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: coverW, height: coverH)
            )

            let footerY = bounds.minY + pad + coverH + 8
            let footerH = max(1, bounds.maxY - footerY - 8)
            let actionsW: CGFloat = 56
            let actionsH: CGFloat = 28
            subviews[2].place(
                at: CGPoint(x: bounds.maxX - 10 - actionsW, y: footerY + (footerH - actionsH) / 2),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: actionsW, height: actionsH)
            )

            let textX = bounds.minX + 12
            let textW = max(1, bounds.maxX - 10 - actionsW - 6 - textX)
            let textSize = subviews[1].sizeThatFits(ProposedViewSize(width: textW, height: footerH))
            let clampedH = min(textSize.height, footerH)
            subviews[1].place(
                at: CGPoint(x: textX, y: footerY + (footerH - clampedH) / 2),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: textW, height: clampedH)
            )
        }
    }
}

private struct ClipboardHistoryThumbnail: View {
    let store: ClipboardStore
    let asset: WeaveAsset
    let isMasked: Bool
    var isList: Bool = true

    var body: some View {
        let cornerRadius: CGFloat = isList ? 10 : 12
        if asset.isMultiFileBundle {
            WeftMultiFileFolderThumbnail(
                filePaths: asset.allExternalFilePaths,
                bundleThumbnails: store.filePathThumbnails,
                fallbackThumbnail: store.thumbnails[asset.id],
                isMasked: isMasked,
                isList: isList,
                cornerRadius: cornerRadius
            )
        } else if let thumb = store.thumbnails[asset.id] {
            if isMasked {
                ZStack {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).fill(JadePalette.recessedWell)
                    JadeIcon(name: .mistVeil, size: isList ? 24 : 32, style: .relief)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                let icon = JadeIconName.forAsset(asset)
                let isVideo = icon == .video
                let isDocumentCrop = asset.kind == .file && !isVideo && icon != .image
                Color.clear
                    .overlay(alignment: isDocumentCrop ? .top : .center) {
                        Image(nsImage: thumb)
                            .resizable()
                            .scaledToFill()
                    }
                    .clipped()
                    .clipShape(.rect(cornerRadius: cornerRadius))
                    .overlay {
                        if isVideo {
                            JadeVideoPlayBadge(diameter: isList ? 22 : 28)
                        }
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .strokeBorder(.white.opacity(0.68), lineWidth: 0.85)
                    }
                    .accessibilityHidden(true)
            }
        } else if !isList && (asset.kind == .text || asset.kind == .link) {
            ZStack(alignment: isMasked ? .center : .topLeading) {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(JadePalette.recessedWell)
                if isMasked {
                    JadeIcon(name: .mistVeil, size: 32, style: .relief)
                } else if let snippet = ClipboardHubView.gridTextPreviewSnippet(for: asset, isMasked: false) {
                    Text(snippet)
                        .font(JadeTypography.caption)
                        .foregroundStyle(JadePalette.secondaryInk)
                        .lineLimit(5)
                        .multilineTextAlignment(.leading)
                        .padding(10)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                } else {
                    JadeGlyph(JadeIconName.forAsset(asset), size: 46)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            .clipShape(.rect(cornerRadius: cornerRadius))
        } else {
            ZStack {
                if !isList || isMasked {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(JadePalette.recessedWell)
                }
                if isMasked {
                    JadeIcon(name: .mistVeil, size: isList ? 24 : 32, style: .relief)
                } else {
                    JadeGlyph(JadeIconName.forAsset(asset), size: isList ? 48 : 46)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            .clipShape(.rect(cornerRadius: cornerRadius))
        }
    }
}
