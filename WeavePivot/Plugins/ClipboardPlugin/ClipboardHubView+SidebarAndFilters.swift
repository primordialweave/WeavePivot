import AppKit
import SwiftUI
import WeaveKernelCore
import WeaveServices
import WeaveDesignSystem
import WeaveMediaUI

extension ClipboardHubView {
    // MARK: - Leading Column (`15.6%`)

    var libraryColumn: some View {
        VStack(alignment: .leading, spacing: 10) {
            JadeSegmentedControl(
                titles: [
                    localize("clipboard.filter.all"),
                    localize("clipboard.filter.pinned")
                ],
                selection: Binding(
                    get: { store.pinnedOnly ? 1 : 0 },
                    set: { tab in
                        store.selectedKind = nil
                        store.pinnedOnly = (tab == 1)
                    }
                ),
                style: .gem,
                height: 36,
                fontSize: 13
            )

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    VStack(spacing: 3) {
                        ForEach(kindRows, id: \.kind) { row in
                            let isSelected = !store.pinnedOnly && store.selectedKind == row.kind
                            JadeSelectableRow(
                                row.title,
                                selected: isSelected,
                                height: 38,
                                radius: 12,
                                fontSize: 14.5,
                                horizontalPadding: 8,
                                spacing: 8,
                                selectionNamespace: kindNamespace,
                                selectionMatchID: "clipboard-kind-selection"
                            ) {
                                withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion)) {
                                    store.pinnedOnly = false
                                    store.selectedKind = isSelected ? nil : row.kind
                                }
                            } leading: {
                                JadeIcon(
                                    name: row.icon,
                                    size: 21,
                                    style: isSelected ? .relief : .duoJade,
                                    useSemanticMaterial: true
                                )
                                .frame(width: 23)
                            } trailing: {
                                JadeBadge(
                                    count: store.allCountsByKind[row.kind] ?? 0,
                                    style: isSelected ? .selected : .subtle,
                                    compact: true
                                )
                            }
                        }
                    }
                    .padding(5)
                    .jadeSurface(.inset, radius: 16)

                    // Custom Pinboards (`CLP-P1-01`) — hidden under Mist Shield to avoid leaking user board names.
                    if !store.mistEnabled {
                        HStack(spacing: 4) {
                            JadeSectionHeader(localize("clipboard.boards.section"), showsRule: true)
                            JadeIconButton(icon: .plus, title: localize("clipboard.boards.new"), size: 24, standAlone: false) {
                                boardNameDraft = ""
                                boardIconDraft = "bookmark"
                                boardMaterialDraft = "celadonJade"
                                boardEditorMode = .create
                            }
                        }
                        if !store.pinboards.isEmpty {
                            VStack(spacing: 2) {
                                ForEach(store.pinboards) { board in
                                    let isSelected = store.selectedBoardID == board.id
                                    let icon = JadeIconName.resolve(board.iconName, fallback: .bookmark)
                                    let material = JadeMaterial(rawValue: board.materialRaw)
                                    JadeSelectableRow(
                                        board.name,
                                        selected: isSelected,
                                        height: 33,
                                        radius: 10,
                                        fontSize: 13.5,
                                        horizontalPadding: 7,
                                        spacing: 7,
                                        selectionNamespace: boardNamespace,
                                        selectionMatchID: "clipboard-board-selection"
                                    ) {
                                        withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion)) {
                                            store.selectedBoardID = isSelected ? nil : board.id
                                        }
                                    } leading: {
                                        JadeIcon(
                                            name: icon,
                                            size: 16,
                                            style: isSelected ? .relief : .duoJade,
                                            material: material
                                        )
                                        .frame(width: 18)
                                    } trailing: {
                                        JadeBadge(
                                            count: store.boardCounts[board.id] ?? 0,
                                            style: isSelected ? .selected : .subtle,
                                            compact: true
                                        )
                                    }
                                    .jadeContextMenu {
                                        JadeMenuEntry.item(localize("clipboard.boards.rename"), icon: .pencil) {
                                            boardNameDraft = board.name
                                            boardIconDraft = board.iconName
                                            boardMaterialDraft = board.materialRaw
                                            boardEditorMode = .edit(board)
                                        }
                                        JadeMenuEntry.divider(id: "board.ctx.\(board.id.uuidString)")
                                        JadeMenuEntry.item(localize("clipboard.boards.delete"), icon: .trash, role: .destructive) {
                                            Task { await store.deletePinboard(id: board.id) }
                                        }
                                    }
                                }
                            }
                            .padding(4)
                            .jadeSurface(.inset, radius: 14)
                        }
                    }

                    // Smart groups match content, so their controls are hidden under Mist Shield.
                    if !store.mistEnabled {
                        JadeSectionHeader(localize("clipboard.smart.section"), showsRule: true)
                        VStack(spacing: 2) {
                            ForEach(ClipboardSmartGroup.allCases) { group in
                                let isSelected = store.selectedSmartGroup == group
                                JadeSelectableRow(
                                    localize(group.localizationKey),
                                    selected: isSelected,
                                    height: 33,
                                    radius: 10,
                                    fontSize: 13.5,
                                    horizontalPadding: 7,
                                    spacing: 7,
                                    selectionNamespace: smartGroupNamespace,
                                    selectionMatchID: "clipboard-smart-selection"
                                ) {
                                    withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion)) {
                                        store.selectedSmartGroup = isSelected ? nil : group
                                    }
                                } leading: {
                                    JadeIcon(
                                        name: group.jadeIcon,
                                        size: 16,
                                        style: isSelected ? .relief : .duoJade,
                                        useSemanticMaterial: true
                                    )
                                    .frame(width: 18)
                                } trailing: {
                                    JadeBadge(
                                        count: store.smartGroupCounts[group] ?? 0,
                                        style: isSelected ? .selected : .subtle,
                                        compact: true
                                    )
                                }
                            }
                        }
                        .padding(4)
                        .jadeSurface(.inset, radius: 14)
                    }

                    // Custom tags (`CLP-20`) — hidden under Mist Shield to avoid leaking user labels (`MT-21`)
                    if !store.mistEnabled && !store.availableTags.isEmpty {
                        JadeSectionHeader(localize("clipboard.tags.section"), showsRule: true)
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(store.availableTags.prefix(showsAllTags ? store.availableTags.count : 8), id: \.self) { tag in
                                let isSelected = store.selectedTag?.caseInsensitiveCompare(tag) == .orderedSame
                                JadePill(
                                    "#\(tag)",
                                    selected: isSelected,
                                    emphasis: isSelected ? .prominent : .soft,
                                    height: 26,
                                    horizontalPadding: 10,
                                    fontSize: 12
                                ) {
                                    store.selectedTag = isSelected ? nil : tag
                                }
                            }
                            if !showsAllTags && store.availableTags.count > 8 {
                                JadePill(localize("clipboard.filter.showAllTags"), height: 28) { showsAllTags = true }
                            }
                        }
                        .padding(6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .jadeSurface(.inset, radius: 14)
                    }

                    // Source applications (`CLP-05`) — hidden under Mist Shield to avoid leaking source apps & counts (`MT-21`)
                    if !store.mistEnabled && !store.availableSourceApps.isEmpty {
                        JadeSectionHeader(localize("clipboard.filter.sources"), showsRule: true)
                        VStack(spacing: 3) {
                            ForEach(store.availableSourceApps.prefix(showsAllSources ? store.availableSourceApps.count : 5)) { source in
                                let info = SourceAppMetadataResolver.shared.resolve(
                                    bundleID: source.bundleID,
                                    fallbackName: localize("app.name")
                                )
                                let isSelected = store.selectedSourceBundleID == source.bundleID
                                JadeSelectableRow(
                                    info.displayName,
                                    selected: isSelected,
                                    height: 33,
                                    radius: 10,
                                    fontSize: 13.5,
                                    horizontalPadding: 7,
                                    spacing: 7,
                                    selectionNamespace: sourceAppNamespace,
                                    selectionMatchID: "clipboard-source-selection"
                                ) {
                                    withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion)) {
                                        store.selectedSourceBundleID = isSelected ? nil : source.bundleID
                                    }
                                } leading: {
                                    if let appIcon = info.icon {
                                        Image(nsImage: appIcon)
                                            .resizable()
                                            .scaledToFit()
                                            .frame(width: 16, height: 16)
                                            .accessibilityHidden(true)
                                    } else {
                                        JadeIcon(name: .sourceApp, size: 16, style: .duoJade)
                                    }
                                } trailing: {
                                    JadeBadge(
                                        count: source.count,
                                        style: isSelected ? .selected : .subtle,
                                        compact: true
                                    )
                                }
                            }
                            if !showsAllSources && store.availableSourceApps.count > 5 {
                                JadeIconButton(
                                    icon: .more,
                                    title: localize("clipboard.filter.showAllSources"),
                                    size: .small
                                ) {
                                    withAnimation(JadeMotion.resolve(JadeMotion.interactive, reduceMotion: reduceMotion)) {
                                        showsAllSources = true
                                    }
                                }
                                .controlSize(.small)
                                .padding(.vertical, 2)
                                .frame(maxWidth: .infinity, alignment: .center)
                            }
                        }
                        .padding(4)
                        .jadeSurface(.inset, radius: 14)
                    }
                }
            }
            .scrollIndicators(.hidden)

            VStack(spacing: 8) {
                if hasActiveFilter || store.searchMode != .standard {
                    JadePill(localize("clipboard.filter.clearAll"), icon: .xmark, height: 36, fullWidth: true) {
                        store.clearFilters()
                    }
                }
                if store.isPaused {
                    JadePill(
                        localize("clipboard.resume"),
                        icon: .play,
                        emphasis: .prominent,
                        height: 36,
                        fullWidth: true
                    ) {
                        store.resume()
                    }
                } else if store.captureState == .recording || store.captureState == .skippingNextCopy {
                    JadeCommandMenu(
                        title: localize("clipboard.pause"),
                        icon: .pause,
                        height: 36,
                        fullWidth: true
                    ) {
                        JadeMenuEntry.item(localize("clipboard.pause.15m"), icon: .clock) {
                            store.pause(duration: 15 * 60)
                        }
                        JadeMenuEntry.item(localize("clipboard.pause.1h"), icon: .hourglass) {
                            store.pause(duration: 60 * 60)
                        }
                        JadeMenuEntry.divider(id: "clipboard.pause.divider")
                        JadeMenuEntry.item(localize("clipboard.pause.untilResume"), icon: .pause) {
                            store.pause(duration: nil)
                        }
                        if !store.isSkipNextCopyArmed {
                            JadeMenuEntry.divider(id: "clipboard.skipNext.divider")
                            JadeMenuEntry.item(localize("clipboard.action.skipNextCopy"), icon: .skipNext) {
                                store.skipNextCopy()
                            }
                        }
                    }
                }

                JadeCommandMenu(
                    title: localize("clipboard.clear"),
                    icon: .trash,
                    height: 36,
                    fullWidth: true
                ) {
                    JadeMenuEntry.item(localize("clipboard.clear.lastFive"), icon: .clock) {
                        prepareClear(.since(Date().addingTimeInterval(-5 * 60)), titleKey: "clipboard.clear.lastFive")
                    }
                    JadeMenuEntry.item(localize("clipboard.clear.lastFifteen"), icon: .clearRecent) {
                        prepareClear(.since(Date().addingTimeInterval(-15 * 60)), titleKey: "clipboard.clear.lastFifteen")
                    }
                    JadeMenuEntry.item(localize("clipboard.clear.onlyUnpinned"), icon: .clearUnpinned) {
                        prepareClear(.unpinned, titleKey: "clipboard.clear.onlyUnpinned")
                    }
                    JadeMenuEntry.divider(id: "clipboard.clear.divider")
                    JadeMenuEntry.item(localize("clipboard.clear.confirmTitle"), icon: .trash) {
                        prepareClear(.all, titleKey: "clipboard.clear.confirmTitle")
                    }
                }
                .disabled(store.totalClipboardCount == 0)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            Color.clear.jadeSurface(.shell, radius: 20)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    func prepareClear(_ filter: ClipboardHistoryRemoval, titleKey: String) {
        Task {
            guard let count = await store.clipboardHistoryCount(matching: filter) else {
                errorNotice = ClipboardErrorNotice(
                    title: localize("clipboard.clear"),
                    message: localize("clipboard.clear.incomplete")
                )
                return
            }
            guard count > 0 else {
                JadeToastPresenter.shared.show(localize("clipboard.clear.noMatches"), tone: .info)
                return
            }
            pendingClear = PendingClear(filter: filter, scopeTitle: localize(titleKey), count: count)
        }
    }

    var historyToolbar: some View {
        HStack(spacing: 8) {
            JadeDropdown(
                label: localize("clipboard.filter.all"),
                value: Binding(
                    get: { dropdownFilterTitle },
                    set: { choice in
                        if choice == localize("clipboard.filter.all") {
                            store.pinnedOnly = false
                            store.selectedKind = nil
                            store.selectedSourceBundleID = nil
                        } else if choice == localize("clipboard.filter.pinned") {
                            store.selectedKind = nil
                            store.pinnedOnly = true
                        } else if let match = kindRows.first(where: { $0.title == choice }) {
                            store.pinnedOnly = false
                            store.selectedKind = match.kind
                        }
                    }
                ),
                options: [localize("clipboard.filter.all")] + kindRows.map(\.title) + [localize("clipboard.filter.pinned")],
                height: 38,
                radius: 19,
                fontSize: 15,
                fixedWidth: 132
            )

            if !store.mistEnabled, let activeBundle = store.effectiveSourceBundleID {
                let info = SourceAppMetadataResolver.shared.resolve(bundleID: activeBundle, fallbackName: activeBundle)
                JadeTagPill(
                    title: info.displayName,
                    icon: store.followFrontmostApp ? .sourceApp : nil,
                    emphasis: .soft
                ) {
                    if store.followFrontmostApp {
                        store.followFrontmostApp = false
                    } else {
                        store.selectedSourceBundleID = nil
                    }
                }
            }

            if !store.mistEnabled, let group = store.selectedSmartGroup {
                JadeTagPill(title: localize(group.localizationKey), icon: group.jadeIcon, emphasis: .soft) {
                    store.selectedSmartGroup = nil
                }
            }

            if !store.mistEnabled, let boardID = store.selectedBoardID,
               let board = store.pinboards.first(where: { $0.id == boardID }) {
                JadeTagPill(
                    title: board.name,
                    icon: JadeIconName.resolve(board.iconName, fallback: .bookmark),
                    material: JadeMaterial(rawValue: board.materialRaw) ?? .celadonJade,
                    emphasis: .soft
                ) {
                    store.selectedBoardID = nil
                }
            }

            if !store.mistEnabled, let tag = store.selectedTag {
                JadeTagPill(title: "#\(tag)", emphasis: .soft) {
                    store.selectedTag = nil
                }
            }

            Spacer(minLength: 0)

            JadeIconGroup(radius: 19) {
                JadeIconButton(
                    icon: .broom,
                    title: localize("component.cleanup.missing.action"),
                    selected: !store.mistEnabled && store.missingExternalCount > 0,
                    size: 33,
                    standAlone: false
                ) {
                    cleanMissingReferences()
                }
                .disabled(store.mistEnabled || store.isCheckingMissingReferences || store.isCleaningMissingReferences)
                .accessibilityIdentifier("clipboard.cleanup.missing")

                if !store.mistEnabled && (store.canUndoLastDelete || store.canUndoLastTextEdit) {
                    let isDeleteUndo = store.canUndoLastDelete
                    JadeIconButton(
                        icon: .undo,
                        title: localize(isDeleteUndo ? "clipboard.action.undoDelete" : "clipboard.action.undoEdit"),
                        size: 33,
                        standAlone: false
                    ) {
                        performUndo()
                    }
                }

                JadeIconButton(
                    icon: .sourceApp,
                    title: localize("clipboard.filter.followFrontmost"),
                    selected: store.followFrontmostApp && !store.mistEnabled,
                    size: 33,
                    standAlone: false
                ) {
                    store.followFrontmostApp.toggle()
                }
                .disabled(store.mistEnabled)

                JadeIconButton(
                    icon: .lightbulbHint,
                    title: localize("clipboard.search.naturalLanguage"),
                    selected: store.searchMode == .naturalLanguage && !store.mistEnabled,
                    size: 33,
                    standAlone: false
                ) {
                    store.searchMode = (store.searchMode == .naturalLanguage) ? .standard : .naturalLanguage
                }
                .disabled(store.mistEnabled)

                JadeIconButton(
                    icon: .regexSparkles,
                    title: localize("clipboard.search.regex"),
                    selected: store.searchMode == .regex && !store.mistEnabled,
                    size: 33,
                    standAlone: false
                ) {
                    store.searchMode = (store.searchMode == .regex) ? .standard : .regex
                }
                .disabled(store.mistEnabled)

                JadeIconButton(
                    icon: .queue,
                    title: localize("clipboard.queue.toggle"),
                    selected: store.pasteQueue.isActive,
                    size: 33,
                    standAlone: false
                ) {
                    store.togglePasteQueue()
                }

                JadeIconButton(icon: .plus, title: localize("clipboard.snippet.new"), size: 33, standAlone: false) {
                    editorDraftText = ""
                    editorPinSnippet = true
                    editorMode = .createSnippet
                }
                .disabled(store.mistEnabled)
            }

            JadeLayoutModeSwitch(
                isList: store.viewMode == .list,
                listTitle: localize("desk.view.list"),
                gridTitle: localize("desk.view.grid")
            ) { wantsList in
                guard (store.viewMode == .list) != wantsList else { return }
                store.viewMode = wantsList ? .list : .grid
            }

            JadeIconButton(icon: .sortOrder, title: localize("desk.action.sortReverse"), selected: store.isSortReversed, size: 38) {
                withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion)) {
                    store.isSortReversed.toggle()
                }
            }
        }
    }

    func naturalLanguagePlanStrip(_ plan: ClipboardNLSearchPlan) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 5) {
                JadeIcon(name: .lightbulbHint, size: 14, style: .duoJade, active: true)
                if let window = plan.timeWindow {
                    JadeTagPill(title: localize(window.localizationKey), icon: .clock, emphasis: .soft)
                }
                if let bundle = plan.resolvedSourceBundleID {
                    let appInfo = SourceAppMetadataResolver.shared.resolve(
                        bundleID: bundle,
                        fallbackName: plan.sourceAppHint ?? bundle
                    )
                    JadeTagPill(title: appInfo.displayName, icon: .sourceApp, emphasis: .soft)
                }
                if let kind = plan.kind {
                    JadeTagPill(title: filterTitle(for: kind), emphasis: .soft)
                }
                if let group = plan.smartGroup {
                    JadeTagPill(title: localize(group.localizationKey), emphasis: .soft)
                }
                ForEach(plan.keywords, id: \.self) { kw in
                    JadeTagPill(title: kw, emphasis: .soft)
                }
            }
        }
        .scrollIndicators(.hidden)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .jadeSurface(.inset, radius: 11)
    }

    var captureStateBanner: some View {
        HStack(spacing: 10) {
            JadeIcon(
                name: store.isPaused ? .pause : (store.captureState.isAccessRestricted ? .permissionKey : .skipNext),
                size: 20,
                style: .relief,
                material: .amberHoney
            )
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(store.captureState.localizedTitle(using: localize))
                    .font(JadeTypography.label)
                    .foregroundStyle(JadePalette.ink)
                if store.captureState.isAccessRestricted {
                    let hint = store.captureState == .systemAccessRestricted(.notDetermined)
                        ? "clipboard.access.startHint" : "clipboard.access.systemLocation"
                    Text(localize(hint))
                        .font(JadeTypography.caption)
                        .foregroundStyle(JadePalette.secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if store.isSkipNextCopyArmed && store.captureState != .skippingNextCopy {
                    Text(localize("clipboard.status.skippingNext"))
                        .font(JadeTypography.caption)
                        .foregroundStyle(JadePalette.secondaryInk)
                }
            }
            Spacer()
            if store.isPaused {
                JadePill(localize("clipboard.resume"), icon: .play, emphasis: .soft, height: 30, horizontalPadding: 11) {
                    store.resume()
                }
            } else if store.captureState == .systemAccessRestricted(.notDetermined) {
                JadePill(localize("clipboard.access.start"), icon: .play, emphasis: .soft, height: 30, horizontalPadding: 11) {
                    if store.requestInitialSystemAccess() == .systemAccessRestricted(.notDetermined) {
                        JadeToastPresenter.shared.show(localize("clipboard.access.copyFirstHint"), tone: .info, duration: 3.2)
                    }
                }
            } else if store.captureState.isAccessRestricted {
                JadePill(localize("clipboard.access.openSettings"), emphasis: .soft, height: 30, horizontalPadding: 11) {
                    store.openSystemSettingsForClipboardAccess()
                }
            }
            if store.isSkipNextCopyArmed {
                JadePill(localize("clipboard.action.cancelSkipNextCopy"), emphasis: .soft, height: 30, horizontalPadding: 11) {
                    store.cancelSkippingNextCopy()
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .jadeSurface(.card, radius: 13)
        .accessibilityIdentifier("clipboard-capture-state")
    }

    var missingReferencesBanner: some View {
        HStack(spacing: 8) {
            StatusBadge(
                kind: .missingSource,
                text: String(format: localize("component.cleanup.missing.bannerTitle"), store.missingExternalCount)
            )
            Spacer(minLength: 0)
            JadePill(
                localize("component.cleanup.missing.cleanNow"),
                icon: .broom,
                emphasis: .prominent,
                height: 28,
                horizontalPadding: 11
            ) {
                cleanMissingReferences()
            }
            .disabled(store.isCleaningMissingReferences)
            JadeIconButton(icon: .xmark, title: localize("component.action.dismiss"), size: 26) {
                dismissedMissingCount = store.missingExternalCount
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .jadeSurface(.card, radius: 13)
        .accessibilityIdentifier("clipboard-missing-references-banner")
    }

    func cleanMissingReferences() {
        guard !store.mistEnabled, !store.isCleaningMissingReferences else { return }
        Task { @MainActor in
            let removed = await store.cleanMissingExternalReferences()
            dismissedMissingCount = nil
            if removed > 0 {
                JadeToastPresenter.shared.show(
                    String(format: localize("component.cleanup.missing.cleaned"), removed),
                    tone: .success
                )
            } else {
                JadeToastPresenter.shared.show(
                    localize("component.cleanup.missing.none"),
                    tone: .info
                )
            }
        }
    }

    var pasteQueueBanner: some View {
        let queuedAssets = store.orderedQueuedAssets
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                JadeIcon(name: .queue, size: 19, style: .relief, material: .amberHoney)
                Text(localize("clipboard.queue.title"))
                    .font(JadeTypography.label)
                    .foregroundStyle(JadePalette.ink)
                JadeBadge(count: store.pasteQueue.count, style: .accent, compact: true)
                JadePill(
                    localize(store.pasteQueue.mode.localizationKey),
                    emphasis: .soft,
                    height: 28,
                    horizontalPadding: 9
                ) {
                    store.setPasteQueueMode(store.pasteQueue.mode == .fifo ? .lifo : .fifo)
                }
                JadePill(
                    localize(store.pasteQueue.afterPasteKey.localizationKey),
                    selected: store.pasteQueue.afterPasteKey != .none,
                    emphasis: .soft,
                    height: 28,
                    horizontalPadding: 9
                ) {
                    store.setPasteQueueAfterKey(store.pasteQueue.afterPasteKey.nextCycle)
                }
                Spacer(minLength: 0)
                JadePill(
                    localize("clipboard.queue.popNext"),
                    icon: .play,
                    emphasis: .prominent,
                    height: 28,
                    horizontalPadding: 10
                ) {
                    Task {
                        if let outcome = await store.popAndPasteNextFromQueue(yieldFocus: false) {
                            showCopyFeedback(outcome)
                        }
                    }
                }
                .disabled(store.pasteQueue.isEmpty)
                JadePill(localize("clipboard.queue.skip"), emphasis: .regular, height: 28, horizontalPadding: 9) {
                    store.skipNextInPasteQueue()
                }
                .disabled(store.pasteQueue.count < 2)
                JadeIconButton(icon: .broom, title: localize("clipboard.queue.clear"), size: 28) {
                    store.clearPasteQueue()
                }
                .disabled(store.pasteQueue.isEmpty)
            }

            if !store.mistEnabled && !queuedAssets.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 6) {
                        ForEach(Array(queuedAssets.enumerated()), id: \.element.id) { index, asset in
                            HStack(spacing: 4) {
                                Text(ClipboardPasteQueue.circledBadge(for: index + 1))
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(JadeMaterial.amberHoney.resolvedSoftSelectionSpec(for: colorScheme).foreground)
                                    .fixedSize(horizontal: true, vertical: false)
                                Text(asset.preferredDisplayTitle)
                                    .font(JadeTypography.caption)
                                    .foregroundStyle(JadePalette.ink)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                    .frame(maxWidth: 112, alignment: .leading)
                                if queuedAssets.count > 1 {
                                    JadeIconButton(
                                        icon: .arrowLeft,
                                        title: localize("clipboard.queue.moveEarlier"),
                                        size: 22,
                                        standAlone: false
                                    ) {
                                        withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion)) {
                                            store.moveInPasteQueue(assetID: asset.id, offset: -1)
                                        }
                                    }
                                    .disabled(index == 0)
                                    JadeIconButton(
                                        icon: .arrowRight,
                                        title: localize("clipboard.queue.moveLater"),
                                        size: 22,
                                        standAlone: false
                                    ) {
                                        withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion)) {
                                            store.moveInPasteQueue(assetID: asset.id, offset: 1)
                                        }
                                    }
                                    .disabled(index == queuedAssets.count - 1)
                                }
                                JadeIconButton(
                                    icon: .xmark,
                                    title: localize("clipboard.queue.removeItem"),
                                    size: 22,
                                    standAlone: false
                                ) {
                                    withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion)) {
                                        store.removeFromPasteQueue(asset.id)
                                    }
                                }
                            }
                            .padding(.leading, 7)
                            .padding(.trailing, 4)
                            .padding(.vertical, 3)
                            .jadeSurface(.inset, radius: 9)
                        }
                    }
                }
                .scrollIndicators(.hidden)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .jadeSurface(.card, radius: 13)
    }
}
