import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveFlowEngine
import WeaveDesignSystem
import WeaveMediaUI

public struct DeskHubView: View {
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @Environment(\.colorScheme) var colorScheme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.jadeAccentMaterial) var accentMaterial
    @Environment(\.jadeTypography) var jadeTypography
    @Environment(\.jadeWarmTabActivity) var warmTabActivity

    @Bindable var store: DeskStore
    let localize: (String) -> String
    let onSendToFlow: (@MainActor ([UUID]) -> Void)?
    let matchingFlowsForAssets: (@MainActor ([WeaveAsset]) -> [FlowQuickRunDescriptor])?
    let onRunFlowForAssets: (@MainActor (UUID, [UUID]) -> Void)?
    let onRunRuleSuggestion: (@MainActor (FlowRuleSuggestion) -> Void)?
    let onDisableRuleSuggestions: (@MainActor () -> Void)?
    let onStartCapture: (@MainActor () -> Void)?
    let onOpenAssetWindow: (@MainActor (WeaveAsset) -> Void)?
    let openAssetWindowIDs: (@MainActor () -> Set<UUID>)?
    let pluginContextActions: (@MainActor (WeaveAsset) -> [(pluginID: String, descriptor: DeskContextActionDescriptor)])?
    let onExecutePluginContextAction: (@MainActor (String, String, [WeaveAsset]) -> Void)?
    let pluginSuggestions: [PluginContextSuggestion]
    let onExecutePluginSuggestion: (@MainActor (PluginContextSuggestion) -> Void)?

    @State var isDropTargeted = false
    @State var pendingRemovalIDs: Set<UUID>?
    @State var quickPreviewAsset: WeaveAsset?
    @State var translationSourceText: String?
    @State var quickLookRequestGeneration: UInt64 = 0
    @State var copiedAssetID: UUID?
    @State var isStagePeeking = false
    @State var focusedBundleFilePath: String?
    @State var aliasDraft = ""
    @State var newTagDraft = ""
    @State var showingBatchMenu = false
    @State var showingBatchFlowMenu = false
    @State var showingWorksets = false
    @State var dismissedMissingCount: Int? = nil
    @State var dismissedStaleUnpinnedCount: Int? = nil
    @State var searchDebouncer = JadeSearchDebouncer()
    @State var hydratedItemLimit: Int = Self.listHydrationPlan.initialCount
    @State var morphCoordinator: JadeGridListMorphCoordinator
    @State var cardChoreography = JadeCardChoreographyCoordinator<UUID>()
    @State var tabCascadeWave = JadeSimpleCascadeWave()
    @State private var passiveMaintenanceTask: Task<Void, Never>?
    @State private var lastMaintenanceUptime: TimeInterval = 0
    @FocusState var isListFocused: Bool
    @FocusState var isAliasFieldFocused: Bool
    @FocusState var isTagFieldFocused: Bool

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

    private struct DeskHydrationResetKey: Equatable {
        let kind: AssetKind?
        let selectedTags: [String]
        let isSortReversed: Bool
        let searchText: String
        let showsMissingReferences: Bool
        let hasRevealedSubset: Bool
    }

    private var hydrationResetKey: DeskHydrationResetKey {
        DeskHydrationResetKey(
            kind: store.selectedKind,
            selectedTags: store.selectedTags,
            isSortReversed: store.isSortReversed,
            searchText: store.searchText,
            showsMissingReferences: store.showsMissingReferences,
            hasRevealedSubset: store.revealedAssetIDs != nil
        )
    }

    private func ensureHydrated(for anchorID: UUID) {
        let headTarget = min(displayedItems.count, JadeGridListMorphWave.defaultMorphWindowLimit)
        guard hydratedItemLimit < headTarget,
              let index = displayedItems.firstIndex(where: { $0.id == anchorID }),
              index >= hydratedItemLimit else {
            return
        }
        hydratedItemLimit = headTarget
    }

    public init(
        store: DeskStore,
        localize: @escaping (String) -> String,
        onSendToFlow: (@MainActor (Set<UUID>) -> Void)? = nil,
        matchingFlowsForAssets: (@MainActor ([WeaveAsset]) -> [FlowQuickRunDescriptor])? = nil,
        onRunFlowForAssets: (@MainActor (UUID, Set<UUID>) -> Void)? = nil,
        onSendOrderedAssetsToFlow: (@MainActor ([UUID]) -> Void)? = nil,
        onRunFlowForOrderedAssets: (@MainActor (UUID, [UUID]) -> Void)? = nil,
        onRunRuleSuggestion: (@MainActor (FlowRuleSuggestion) -> Void)? = nil,
        onDisableRuleSuggestions: (@MainActor () -> Void)? = nil,
        onStartCapture: (@MainActor () -> Void)? = nil,
        onOpenAssetWindow: (@MainActor (WeaveAsset) -> Void)? = nil,
        openAssetWindowIDs: (@MainActor () -> Set<UUID>)? = nil,
        pluginContextActions: (@MainActor (WeaveAsset) -> [(pluginID: String, descriptor: DeskContextActionDescriptor)])? = nil,
        onExecutePluginContextAction: (@MainActor (String, String, [WeaveAsset]) -> Void)? = nil,
        pluginSuggestions: [PluginContextSuggestion] = [],
        onExecutePluginSuggestion: (@MainActor (PluginContextSuggestion) -> Void)? = nil
    ) {
        self.store = store
        self._morphCoordinator = State(
            initialValue: JadeGridListMorphCoordinator(initialIsList: store.viewMode == .list)
        )
        self.localize = localize
        if let onSendOrderedAssetsToFlow {
            self.onSendToFlow = onSendOrderedAssetsToFlow
        } else if let onSendToFlow {
            self.onSendToFlow = { ids in onSendToFlow(Set(ids)) }
        } else {
            self.onSendToFlow = nil
        }
        self.matchingFlowsForAssets = matchingFlowsForAssets
        if let onRunFlowForOrderedAssets {
            self.onRunFlowForAssets = onRunFlowForOrderedAssets
        } else if let onRunFlowForAssets {
            self.onRunFlowForAssets = { workflow, ids in onRunFlowForAssets(workflow, Set(ids)) }
        } else {
            self.onRunFlowForAssets = nil
        }
        self.onRunRuleSuggestion = onRunRuleSuggestion
        self.onDisableRuleSuggestions = onDisableRuleSuggestions
        self.onStartCapture = onStartCapture
        self.onOpenAssetWindow = onOpenAssetWindow
        self.openAssetWindowIDs = openAssetWindowIDs
        self.pluginContextActions = pluginContextActions
        self.onExecutePluginContextAction = onExecutePluginContextAction
        self.pluginSuggestions = pluginSuggestions
        self.onExecutePluginSuggestion = onExecutePluginSuggestion
    }

    var displayedItems: [WeaveAsset] {
        store.items
    }

    var inspectedAsset: WeaveAsset? {
        if let anchor = store.selection.anchorID,
           let anchored = displayedItems.first(where: { $0.id == anchor }) {
            return anchored
        }
        if let selectedFirst = displayedItems.first(where: { store.selection.selectedIDs.contains($0.id) }) {
            return selectedFirst
        }
        return displayedItems.first
    }

    var selectedVisibleCount: Int {
        displayedItems.filter { store.selection.selectedIDs.contains($0.id) }.count
    }

    var filterOptions: [(kind: AssetKind?, title: String)] {
        [
            (nil, localize("clipboard.filter.all")),
            (.image, localize("clipboard.filter.image")),
            (.text, localize("clipboard.filter.text")),
            (.file, localize("clipboard.filter.file")),
            (.link, localize("clipboard.filter.link"))
        ]
    }

    var activeFilterTitle: String {
        if store.showsMissingReferences { return localize("desk.discovery.missing") }
        if store.revealedAssetIDs != nil { return localize("desk.discovery.revealed") }
        return filterOptions.first(where: { $0.kind == store.selectedKind })?.title
            ?? localize("clipboard.filter.all")
    }

    public var body: some View {
        GeometryReader { geometry in
            VStack(spacing: 10) {
                VStack(spacing: 0) {
                    ruleSuggestionBanner
                        .transition(JadeMotion.revealTransition(reduceMotion: reduceMotion, offsetY: -6))
                }
                .animation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion), value: store.activeRuleSuggestion?.id)
                VStack(spacing: 0) {
                    taskListSection
                }
                .animation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion), value: store.visibleTaskRecords.map(\.id))

                HStack(alignment: .top, spacing: JadeLayout.columnSpacing) {
                    showcaseCard
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    detailCard
                        .frame(width: geometry.size.width * JadeLayout.trailingColumnRatio)
                        .frame(maxHeight: .infinity)
                        .jadeStageReveal(wave: tabCascadeWave, layer: .inspector)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                VStack(spacing: 0) {
                    batchBar
                        .scaleEffect(
                            store.selection.selectedIDs.isEmpty && !reduceMotion ? 0.992 : 1.0,
                            anchor: .bottom
                        )
                }
                .animation(JadeMotion.resolve(JadeMotion.spatial, reduceMotion: reduceMotion), value: store.selection.selectedIDs.count)
            }
        }
        .foregroundStyle(JadePalette.ink)
        .onChange(of: store.searchText) { _, query in
            if query.isEmpty {
                searchDebouncer.flushImmediately(query) { updateSearch($0) }
            } else {
                searchDebouncer.submit(query) { updateSearch($0) }
            }
        }
        .onJadeWarmTabActivation(initial: true) { active, kind in
            if active {
                if kind != .initialMount {
                    if !store.mistEnabled && !morphCoordinator.isMorphing && isEnabled {
                        tabCascadeWave.trigger(isTabEntry: true, reduceMotion: reduceMotion)
                    }
                }
                let now = ProcessInfo.processInfo.systemUptime
                guard lastMaintenanceUptime <= 0 || (now - lastMaintenanceUptime) >= 3.0 else { return }
                passiveMaintenanceTask?.cancel()
                passiveMaintenanceTask = Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 220_000_000)
                    guard !Task.isCancelled, warmTabActivity.isActive else { return }
                    let currentNow = ProcessInfo.processInfo.systemUptime
                    guard lastMaintenanceUptime <= 0 || (currentNow - lastMaintenanceUptime) >= 3.0 else { return }
                    lastMaintenanceUptime = currentNow
                    if store.hasLoadedOnce {
                        await store.refreshAvailableTags()
                    }
                    await store.scanMissingExternalReferences()
                    await store.scanStaleUnpinnedAssets()
                }
            } else {
                tabCascadeWave.snapSettled()
                cardChoreography.resetImmediately()
                passiveMaintenanceTask?.cancel()
                passiveMaintenanceTask = nil
                searchDebouncer.cancel()
                quickLookRequestGeneration &+= 1
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            lastMaintenanceUptime = 0
            guard warmTabActivity.isActive else { return }
            passiveMaintenanceTask?.cancel()
            passiveMaintenanceTask = Task { @MainActor in
                await JadeTransitionActivity.shared.waitUntilTransitionsSettle()
                guard !Task.isCancelled, warmTabActivity.isActive else { return }
                await store.scanMissingExternalReferences()
                guard !Task.isCancelled, warmTabActivity.isActive else { return }
                await store.scanStaleUnpinnedAssets()
            }
        }
        .onChange(of: store.missingExternalCount) { _, count in
            if count == 0 {
                dismissedMissingCount = nil
            }
        }
        .onChange(of: store.staleUnpinnedCount) { _, count in
            if count == 0 {
                dismissedStaleUnpinnedCount = nil
            }
        }
        .onChange(of: store.unpinnedCleanupReminderDays) { _, _ in
            dismissedStaleUnpinnedCount = nil
        }
        .onDisappear {
            searchDebouncer.cancel()
            quickLookRequestGeneration &+= 1
        }
        .onDrop(of: DeskTransferInput.acceptedTypes, isTargeted: $isDropTargeted) { providers in
            handleDroppedProviders(providers)
        }
        .overlay {
            DeskTransferFileDropTarget(enabled: !store.mistEnabled, isTargeted: $isDropTargeted) { pasteboard in
                handleFileDrop(pasteboard)
            }
        }
        .overlay {
            dropTargetOverlay
        }
        .jadeModal(isPresented: removalSheetPresented) {
            removalConfirmationSheet
        }
        .onChange(of: store.mistEnabled) { _, enabled in
            if enabled {
                isAliasFieldFocused = false
                isTagFieldFocused = false
                newTagDraft = ""
                showingWorksets = false
                quickPreviewAsset = nil
                translationSourceText = nil
                showingBatchMenu = false
                showingBatchFlowMenu = false
                isDropTargeted = false
                quickLookRequestGeneration &+= 1
                cardChoreography.resetImmediately()
            }
        }
        .jadeModal(item: $quickPreviewAsset) { asset in
            quickPreviewSheet(for: asset)
                .onKeyPress(.space) {
                    quickPreviewAsset = nil
                    return .handled
                }
        }
        .onKeyPress(.escape) {
            if isMetadataFieldFocused {
                isAliasFieldFocused = false
                isTagFieldFocused = false
                return .handled
            }
            if quickPreviewAsset != nil {
                quickPreviewAsset = nil
                return .handled
            }
            quickLookRequestGeneration &+= 1
            guard !store.selection.selectedIDs.isEmpty else { return .ignored }
            store.selection.clear()
            return .handled
        }
        .onKeyPress(.space) {
            guard !isMetadataFieldFocused else { return .ignored }
            if quickPreviewAsset != nil {
                quickPreviewAsset = nil
                return .handled
            }
            guard let target = inspectedAsset else { return .ignored }
            openQuickLook(for: target)
            return .handled
        }
        .jadeSpacebarQuickLook(isEnabled: canTriggerSpacebarQuickLook) {
            guard let target = inspectedAsset else { return }
            openQuickLook(for: target)
        }
        .onChange(of: inspectedAsset?.id, initial: true) { _, _ in
            aliasDraft = inspectedAsset?.customAlias ?? ""
            newTagDraft = ""
            isAliasFieldFocused = false
            isTagFieldFocused = false
            if let asset = inspectedAsset {
                store.ensureThumbnail(for: asset)
            }
        }
        .onChange(of: inspectedAsset?.customAlias) { _, updatedAlias in
            if !isAliasFieldFocused {
                aliasDraft = updatedAlias ?? ""
            }
        }
        .onKeyPress(.delete) {
            guard !isMetadataFieldFocused, !store.selection.selectedIDs.isEmpty else { return .ignored }
            pendingRemovalIDs = store.selection.selectedIDs
            return .handled
        }
        .onKeyPress(characters: CharacterSet(charactersIn: "aA")) { press in
            guard !isMetadataFieldFocused, press.modifiers.contains(.command), !displayedItems.isEmpty else { return .ignored }
            Task { await store.selectAllMatching() }
            return .handled
        }
        .task {
            if !store.hasLoadedOnce {
                await store.reload()
            }
            await JadeTransitionActivity.shared.waitUntilTransitionsSettle()
            guard !Task.isCancelled else { return }
            await store.scanMissingExternalReferences()
        }
        .jadeModal(isPresented: $showingWorksets) {
            DeskWorksetsDialog(
                store: store,
                selection: displayedItems.filter { store.selection.selectedIDs.contains($0.id) }.map(\.id),
                localize: localize,
                close: { showingWorksets = false }
            )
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
                        Task { @MainActor in
                            if await store.copyTextToPasteboard(translated) {
                                JadeToastPresenter.shared.show(localize("clipboard.copied"), tone: .success)
                            }
                        }
                    },
                    onSaveToDesk: { translated in
                        await store.saveTextToDesk(translated, title: localize("capture.vision.translate")) != nil
                    },
                    onClose: { translationSourceText = nil }
                )
            }
        }
        .deskRunResults(store: store, localize: localize)
    }

    // MARK: - Left Card: Showcase (Unified Desk Canvas)

    var showcaseCard: some View {
        VStack(alignment: .leading, spacing: 9) {
            showcaseToolbar
                .jadeStageReveal(wave: tabCascadeWave, layer: .chrome)

            VStack(alignment: .leading, spacing: 9) {
                if !store.mistEnabled && !store.selectedTags.isEmpty {
                    activeFilterChipsRow
                        .transition(JadeMotion.revealTransition(reduceMotion: reduceMotion, offsetY: -6))
                }

                if !store.mistEnabled,
                   store.missingExternalCount > 0,
                   dismissedMissingCount != store.missingExternalCount {
                    missingReferencesBanner
                        .transition(JadeMotion.revealTransition(reduceMotion: reduceMotion, offsetY: -8))
                } else if !store.mistEnabled,
                          let reminderDays = store.unpinnedCleanupReminderDays,
                          store.staleUnpinnedCount > 0,
                          dismissedStaleUnpinnedCount != store.staleUnpinnedCount {
                    staleUnpinnedBanner(days: reminderDays)
                        .transition(JadeMotion.revealTransition(reduceMotion: reduceMotion, offsetY: -8))
                }
            }
            .animation(JadeMotion.resolve(JadeMotion.enter, reduceMotion: reduceMotion), value: store.selectedTags)
            .animation(JadeMotion.resolve(JadeMotion.enter, reduceMotion: reduceMotion), value: store.missingExternalCount)
            .animation(JadeMotion.resolve(JadeMotion.enter, reduceMotion: reduceMotion), value: store.staleUnpinnedCount)

            ZStack {
                if displayedItems.isEmpty {
                    emptyWorkspace
                        .transition(reduceMotion ? .identity : .opacity)
                } else {
                    unifiedAssetWorkspace
                        .transition(reduceMotion ? .identity : .opacity)
                }
            }
            .animation(JadeMotion.resolve(JadeMotion.micro, reduceMotion: reduceMotion), value: displayedItems.isEmpty)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(11)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            Color.clear
                .jadeSurface(.shell, radius: 20)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    var activeFilterChipsRow: some View {
        JadeWrapLayout(horizontalSpacing: 6, verticalSpacing: 6) {
            ForEach(store.selectedTags, id: \.self) { tag in
                JadeTagPill(title: "#\(tag)", emphasis: .soft) {
                    Task { await store.removeSelectedTag(tag) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 2)
    }

    var showcaseToolbar: some View {
        HStack(spacing: 8) {
            JadeDropdown(
                label: localize("clipboard.filter.all"),
                value: Binding(
                    get: { activeFilterTitle },
                    set: { selectDiscoveryFilter($0) }
                ),
                options: discoveryFilterTitles,
                height: 38,
                radius: 19,
                fontSize: 15,
                fixedWidth: 168
            )

            JadeIconGroup(radius: 19) {
                JadeIconButton(icon: .plus, title: localize("desk.action.import"), size: 33, standAlone: false) {
                    presentImportPanel()
                }
                .disabled(store.mistEnabled)
                JadeIconButton(icon: .clipboard, title: localize("desk.action.pasteToDesk"), size: 33, standAlone: false) {
                    pasteIntoDesk()
                }
                .disabled(store.mistEnabled)
                JadeIconButton(icon: .workBag, title: localize("desk.worksets.title"), size: 33, standAlone: false) {
                    showingWorksets = true
                }
                .disabled(store.mistEnabled)
                .accessibilityIdentifier("desk.worksets.open")
                if let onStartCapture {
                    JadeIconButton(icon: .capture, title: localize("shortcut.action.captureRegion"), size: 33, standAlone: false) {
                        onStartCapture()
                    }
                }
                JadeIconButton(
                    icon: .broom,
                    title: localize("component.cleanup.missing.action"),
                    selected: !store.mistEnabled && store.missingExternalCount > 0,
                    size: 33,
                    standAlone: false
                ) {
                    cleanMissingReferences()
                }
                .disabled(store.mistEnabled || store.isCheckingReferences || store.isCleaningMissingReferences)
                .accessibilityIdentifier("desk.cleanup.missing")
            }

            Spacer(minLength: 0)

            if store.showsMissingReferences {
                JadeIconButton(icon: .refresh, title: localize("desk.discovery.recheck"), size: 38) {
                    Task { await store.showMissingReferences() }
                }
                .disabled(store.isCheckingReferences)
            }

            DeskViewModeSwitch(store: store, localize: localize)

            JadeIconButton(
                icon: .sortOrder,
                title: localize("desk.action.sortReverse"),
                selected: store.isSortReversed,
                size: 38
            ) {
                withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion)) {
                    store.isSortReversed.toggle()
                }
            }
            .disabled(store.revealedAssetIDs != nil)
        }
    }

    var missingReferencesBanner: some View {
        HStack(spacing: 8) {
            StatusBadge(
                kind: .missingSource,
                text: String(format: localize("component.cleanup.missing.bannerTitle"), store.missingExternalCount)
            )
            Spacer(minLength: 0)
            if !store.showsMissingReferences {
                JadePill(localize("component.cleanup.missing.inspect"), emphasis: .soft, height: 28, horizontalPadding: 10) {
                    Task { await store.showMissingReferences() }
                }
                .disabled(store.isCheckingReferences || store.isCleaningMissingReferences)
            }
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
        .accessibilityIdentifier("desk-missing-references-banner")
    }

    func staleUnpinnedBanner(days: Int) -> some View {
        let isInspectingStale = store.revealedAssetIDs.map(Set.init) == store.staleUnpinnedAssetIDs
        return HStack(spacing: 8) {
            StatusBadge(
                kind: .info,
                text: String(
                    format: localize("component.cleanup.stale.bannerTitle"),
                    store.staleUnpinnedCount,
                    days
                )
            )
            Spacer(minLength: 0)
            if !isInspectingStale {
                JadePill(localize("component.cleanup.stale.inspect"), emphasis: .soft, height: 28, horizontalPadding: 10) {
                    Task { await store.showStaleUnpinnedAssets() }
                }
                .disabled(store.isCleaningStaleUnpinned)
            }
            JadePill(
                localize("component.cleanup.stale.cleanNow"),
                icon: .broom,
                emphasis: .prominent,
                height: 28,
                horizontalPadding: 11
            ) {
                cleanStaleUnpinnedAssets()
            }
            .disabled(store.isCleaningStaleUnpinned)
            JadeIconButton(icon: .xmark, title: localize("component.action.dismiss"), size: 26) {
                dismissedStaleUnpinnedCount = store.staleUnpinnedCount
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .jadeSurface(.card, radius: 13)
        .accessibilityIdentifier("desk-stale-unpinned-banner")
    }

    func cleanStaleUnpinnedAssets() {
        guard !store.mistEnabled, !store.isCleaningStaleUnpinned else { return }
        Task { @MainActor in
            let removed = await store.cleanStaleUnpinnedAssets()
            dismissedStaleUnpinnedCount = nil
            if removed > 0 {
                JadeToastPresenter.shared.show(
                    String(format: localize("component.cleanup.stale.cleaned"), removed),
                    tone: .success
                )
            } else {
                JadeToastPresenter.shared.show(
                    localize("component.cleanup.stale.none"),
                    tone: .info
                )
            }
        }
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

    var unifiedAssetWorkspace: some View {
        let inspectedID = inspectedAsset?.id
        let portalWindowIDs = openAssetWindowIDs?() ?? []
        let totalCount = displayedItems.count
        let morphHeadCap = min(totalCount, JadeGridListMorphWave.defaultMorphWindowLimit)
        let activePlan = Self.gridHydrationPlan
        let effectiveHeadLimit = activePlan.clampedLimit(
            currentLimit: hydratedItemLimit,
            totalCount: morphHeadCap
        )
        let isHeadHydrated = effectiveHeadLimit >= morphHeadCap
        let headItems = Array(displayedItems.prefix(effectiveHeadLimit))
        let tailItems = (isHeadHydrated && totalCount > morphHeadCap)
            ? Array(displayedItems.dropFirst(morphHeadCap))
            : []
        let gridHeight = deskGridItemHeight
        let listHeight = deskListItemHeight

        return ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    DeskMorphHeadView(
                        store: store,
                        coordinator: morphCoordinator,
                        choreography: cardChoreography,
                        tabCascadeWave: tabCascadeWave,
                        items: headItems,
                        gridItemHeight: gridHeight,
                        listItemHeight: listHeight,
                        inspectedID: inspectedID,
                        copiedAssetID: copiedAssetID,
                        portalWindowIDs: portalWindowIDs,
                        colorScheme: colorScheme,
                        uiScale: jadeTypography.uiScale,
                        isTabActive: warmTabActivity.isActive,
                        reduceMotion: reduceMotion
                    ) { asset, index, itemIsList in
                        deskMorphCard(
                            asset,
                            index: index,
                            isList: itemIsList,
                            isFocused: asset.id == inspectedID
                        )
                        .background { assetPortalAnchor(asset, inspectedID: inspectedID, portalWindowIDs: portalWindowIDs) }
                        .id(asset.id)
                        .onAppear { displayDiscoveryItem(asset, allowsPagination: isHeadHydrated && tailItems.isEmpty) }
                        .modifier(DeskTransferDragSource(asset: asset, store: store))
                    }

                    if !tailItems.isEmpty {
                        DeskMorphTailView(
                            coordinator: morphCoordinator,
                            tailItems: tailItems,
                            morphHeadCap: morphHeadCap,
                            gridHeight: gridHeight,
                            listHeight: listHeight
                        ) { asset, index, isList in
                            deskMorphCard(
                                asset,
                                index: index,
                                isList: isList,
                                isFocused: asset.id == inspectedID
                            )
                            .background { assetPortalAnchor(asset, inspectedID: inspectedID, portalWindowIDs: portalWindowIDs) }
                            .id(asset.id)
                            .onAppear { displayDiscoveryItem(asset) }
                            .modifier(DeskTransferDragSource(asset: asset, store: store))
                        }
                    }

                    if isHeadHydrated {
                        discoveryPageFooter
                    }
                }
                .padding(2)
            }
            .scrollIndicators(.hidden)
            .accessibilityLabel(localize("island.action.desk"))
            .onChange(of: store.selection.anchorID, initial: true) { _, id in
                if let id {
                    ensureHydrated(for: id)
                    proxy.scrollTo(id)
                }
            }
        }
        .jadeProgressiveHydration(
            visibleLimit: $hydratedItemLimit,
            totalCount: morphHeadCap,
            resetKey: hydrationResetKey,
            plan: activePlan
        )
        .focusable()
        .focused($isListFocused)
        .focusEffectDisabled()
        .onKeyPress(.leftArrow) { store.viewMode == .grid ? moveListSelection(by: -1) : .ignored }
        .onKeyPress(.rightArrow) { store.viewMode == .grid ? moveListSelection(by: 1) : .ignored }
        .onKeyPress(.upArrow) { moveListSelection(by: store.viewMode == .grid ? -3 : -1) }
        .onKeyPress(.downArrow) { moveListSelection(by: store.viewMode == .grid ? 3 : 1) }
    }

    var deskGridItemHeight: CGFloat {
        let extra = max(0, jadeTypography.uiScale - 1.0) * 18
        return (186 + extra).rounded(.up)
    }

    var deskListItemHeight: CGFloat {
        let extra = max(0, jadeTypography.uiScale - 1.0) * 10
        return (76 + extra).rounded(.up)
    }

    func deskMorphCard(
        _ asset: WeaveAsset,
        index: Int,
        isList: Bool,
        isFocused: Bool
    ) -> some View {
        let model = makeTileModel(for: asset)
        let isChecked = store.selection.selectedIDs.contains(asset.id)
        let isCopied = copiedAssetID == asset.id
        let morphProgress: CGFloat = isList ? 1 : 0
        let dir = JadeGridListMorphWave.swingDirection(for: index, columns: 3)
        let uiScale = min(max(jadeTypography.uiScale, 0.85), 1.2)

        return ZStack {
            // Full-card interactive selection & double-tap Quick Look layer
            Button {
                if isList {
                    handleStreamRowClick(asset)
                    isListFocused = true
                } else {
                    handleGridSelect(asset)
                }
            } label: {
                Color.clear
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(JadeLayoutMorphPressStyle(scale: 0.985))
            .accessibilityLabel(model.visibleTitle(isPeeking: false))
            .accessibilityAddTraits(isFocused ? .isSelected : [])
            .simultaneousGesture(TapGesture(count: 2).onEnded { handleDoubleClick(for: asset) })

            DeskMorphCardContentLayout(isList: isList) {
                // [0] Thumbnail / Cover surface
                DeskMorphThumbnailSurface(
                    store: store,
                    asset: asset,
                    model: model,
                    isList: isList,
                    icon: jadeIcon(for: asset, masked: store.mistEnabled),
                    extensionBadge: resolvedExtensionBadge(for: asset),
                    missingSourceLabel: localize("component.asset.missingSource"),
                    fileIconProvider: { resolvedFileIcon(for: asset) }
                )
                .jadeMorphArcFlight(
                    progress: morphProgress,
                    side: dir * 15,
                    lift: -7,
                    tilt: Double(dir) * 3.2,
                    swell: 0.05
                )
                .allowsHitTesting(false)

                // [1] Selection checkbox badge
                Button {
                    store.selection.toggle(asset.id)
                    isListFocused = true
                } label: {
                    JadeCheckBadge(
                        selected: isChecked,
                        size: isList ? 24 : 22,
                        unselectedShape: .roundedSquare
                    )
                    .frame(width: 30, height: 34)
                    .contentShape(Rectangle())
                }
                .buttonStyle(JadePressableStyle(scale: 0.90))
                .jadeMorphArcFlight(progress: morphProgress, side: dir * 11, lift: -5)
                .accessibilityLabel(model.visibleTitle(isPeeking: false))
                .accessibilityAddTraits(isChecked ? .isSelected : [])

                // [2] Title + Metadata typography morph stack
                VStack(alignment: .leading, spacing: isList ? 4 : 3) {
                    Text(model.visibleTitle(isPeeking: false))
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
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .jadeMorphArcFlight(progress: morphProgress, side: dir * 15, lift: -7)

                    HStack(spacing: 5) {
                        Text(isList ? rowDetail(asset, model: model) : model.visibleMetadata(isPeeking: false))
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
                        if isList && !store.mistEnabled && !asset.tags.isEmpty {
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

                // [3] Trailing Copy + Pin actions (always accessible in both List and Grid views)
                HStack(spacing: isList ? 4 : 2) {
                    Button {
                        copyAsset(asset)
                    } label: {
                        JadeIcon(
                            name: isCopied ? .check : .copy,
                            size: 17,
                            style: isCopied ? .relief : .duoJade,
                            material: isCopied ? .imperialEmerald : nil
                        )
                        .frame(width: isList ? 30 : 27, height: isList ? 32 : 28)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(JadePressableStyle(scale: 0.90))
                    .disabled(store.mistEnabled)
                    .jadeTooltip(
                        localize(isCopied ? "clipboard.copied" : "capture.action.copy"),
                        icon: isCopied ? .check : .copy
                    )
                    .accessibilityLabel(localize(isCopied ? "clipboard.copied" : "capture.action.copy"))

                    Button {
                        Task { await store.togglePin(asset) }
                    } label: {
                        JadeIcon(
                            name: asset.isPinnedInDesk ? .pinFilled : .pin,
                            size: 18,
                            style: asset.isPinnedInDesk ? .relief : .duoJade,
                            material: asset.isPinnedInDesk ? .cinnabarRed : nil
                        )
                        .frame(width: isList ? 30 : 27, height: isList ? 32 : 28)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(JadePressableStyle(scale: 0.90))
                    .jadeTooltip(
                        localize(asset.isPinnedInDesk ? "component.asset.unpin" : "component.asset.pin"),
                        icon: asset.isPinnedInDesk ? .pinFilled : .pin
                    )
                    .accessibilityLabel(localize(asset.isPinnedInDesk ? "component.asset.unpin" : "component.asset.pin"))
                }
                .jadeMorphArcFlight(progress: morphProgress, side: dir * 23, lift: -4)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .jadeSurface(.card, radius: 16, selected: isFocused)
        .jadeHoverTrigger(cardLift: true)
        .jadeContextMenu { assetMenuEntries(asset) }
    }

    @ViewBuilder
    private func assetPortalAnchor(_ asset: WeaveAsset, inspectedID: UUID?, portalWindowIDs: Set<UUID>) -> some View {
        if onOpenAssetWindow != nil && (asset.id == inspectedID || portalWindowIDs.contains(asset.id)) {
            Color.clear
                .jadeWindowPortalAnchor(id: "desk.asset.\(asset.id.uuidString)", cornerRadius: 16)
                .allowsHitTesting(false)
        }
    }
}

/// Isolated toolbar toggle leaf observing `store.viewMode` so toggling Grid ↔ List never
/// invalidates the parent `DeskHubView`, toolbar, or inspector column.
private struct DeskViewModeSwitch: View {
    let store: DeskStore
    let localize: (String) -> String

    var body: some View {
        JadeLayoutModeSwitch(
            isList: store.viewMode == .list,
            listTitle: localize("desk.view.list"),
            gridTitle: localize("desk.view.grid")
        ) { wantsList in
            let nextMode: DeskViewMode = wantsList ? .list : .grid
            guard store.viewMode != nextMode else { return }
            store.viewMode = nextMode
        }
    }
}

/// Isolated lazy-tail subview observing `coordinator.settledIsList` only when Desk collections
/// exceed the `<= 24` morph-head window so Frame 0 of a toggle never rebuilds off-screen lazy rows.
private struct DeskMorphTailView<ItemContent: View>: View {
    let coordinator: JadeGridListMorphCoordinator
    let tailItems: [WeaveAsset]
    let morphHeadCap: Int
    let gridHeight: CGFloat
    let listHeight: CGFloat
    @ViewBuilder let itemContent: (_ asset: WeaveAsset, _ index: Int, _ isList: Bool) -> ItemContent

    var body: some View {
        if !coordinator.settledIsList {
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3),
                spacing: 10
            ) {
                ForEach(Array(tailItems.enumerated()), id: \.element.id) { offset, asset in
                    itemContent(asset, morphHeadCap + offset, false)
                        .frame(height: gridHeight)
                }
            }
        } else {
            LazyVStack(spacing: 6) {
                ForEach(Array(tailItems.enumerated()), id: \.element.id) { offset, asset in
                    itemContent(asset, morphHeadCap + offset, true)
                        .frame(height: listHeight)
                }
            }
        }
    }
}

/// Isolated morph-head subview observing `store.viewMode` and `JadeGridListMorphCoordinator`
/// independently so Grid ↔ List toggles and 55 ms stagger ticks only update the `<= 24` leading
/// Desk cards without invalidating the sidebar, inspector, or virtualized lazy tail.
private struct DeskMorphHeadView<ItemContent: View>: View {
    private struct ReconcileToken: Equatable {
        let orderedIDs: [UUID]
        let widthBucket: Int
        let isList: Bool
        let groupSignature: String
    }

    let store: DeskStore
    let coordinator: JadeGridListMorphCoordinator
    let choreography: JadeCardChoreographyCoordinator<UUID>
    let tabCascadeWave: JadeSimpleCascadeWave
    let items: [WeaveAsset]
    let gridItemHeight: CGFloat
    let listItemHeight: CGFloat
    let inspectedID: UUID?
    let copiedAssetID: UUID?
    let portalWindowIDs: Set<UUID>
    let colorScheme: ColorScheme
    let uiScale: CGFloat
    let isTabActive: Bool
    let reduceMotion: Bool
    @ViewBuilder let itemContent: (_ asset: WeaveAsset, _ index: Int, _ isList: Bool) -> ItemContent

    @State private var containerWidth: CGFloat = 0
    @State private var hasFilterBaseline = false

    var body: some View {
        let isList = coordinator.targetIsList
        let rectPairs = JadeGridListMorphLayout.computeItemRectPairs(
            availableWidth: containerWidth,
            sectionItemCounts: [items.count],
            columns: .fixed(3),
            gridColumnSpacing: 10,
            gridRowSpacing: 10,
            listRowSpacing: 6,
            gridItemHeight: gridItemHeight,
            listItemHeight: listItemHeight
        )
        let orderedIDs = items.map(\.id)
        let groupSignature = "\(store.showsMissingReferences)|\(store.revealedAssetIDs?.count ?? -1)"
        let reconcileToken = ReconcileToken(
            orderedIDs: orderedIDs,
            widthBucket: Int(containerWidth.rounded()),
            isList: coordinator.settledIsList,
            groupSignature: groupSignature
        )
        let filterFlightAnim: Animation? = (hasFilterBaseline && isTabActive && !store.mistEnabled && !coordinator.isMorphing)
            ? JadeMotion.resolve(JadeCardChoreography.filterFlightAnimation, reduceMotion: reduceMotion)
            : nil

        JadeGridListMorphLayout(
            isList: isList,
            gridColumns: .fixed(3),
            gridColumnSpacing: 10,
            gridRowSpacing: 10,
            listRowSpacing: 6,
            gridItemHeight: gridItemHeight,
            listItemHeight: listItemHeight
        ) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, asset in
                let slot = coordinator.itemState(for: asset.id)
                let choreoSlot = choreography.slot(for: asset.id)
                let renderKey = DeskMorphItemCell<ItemContent>.BaseRenderKey(
                    slotID: ObjectIdentifier(slot),
                    choreographySlotID: ObjectIdentifier(choreoSlot),
                    tabCascadeWaveID: ObjectIdentifier(tabCascadeWave),
                    asset: asset,
                    index: index,
                    isFocused: asset.id == inspectedID,
                    isChecked: store.selection.selectedIDs.contains(asset.id),
                    isCopied: copiedAssetID == asset.id,
                    hasPortalWindow: portalWindowIDs.contains(asset.id),
                    mistEnabled: store.mistEnabled,
                    hasThumbnail: store.thumbnails[asset.id] != nil,
                    bundleThumbCount: asset.isMultiFileBundle ? store.filePathThumbnails.count : 0,
                    colorScheme: colorScheme,
                    uiScale: uiScale
                )
                DeskMorphItemSlot(
                    baseRenderKey: renderKey,
                    slot: slot,
                    choreographySlot: choreoSlot,
                    tabCascadeWave: tabCascadeWave,
                    asset: asset,
                    index: index,
                    reduceMotion: reduceMotion,
                    itemContent: itemContent
                )
            }
        }
        .animation(filterFlightAnim, value: orderedIDs)
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { newWidth in
            if abs(newWidth - containerWidth) > 0.5 {
                containerWidth = newWidth
            }
        }
        .onChange(of: reconcileToken, initial: true) { _, token in
            guard !store.mistEnabled else { return }
            var rectsByID: [UUID: CGRect] = [:]
            rectsByID.reserveCapacity(items.count)
            for (idx, asset) in items.enumerated() where idx < rectPairs.count {
                let pair = rectPairs[idx]
                rectsByID[asset.id] = token.isList ? pair.listRect : pair.gridRect
            }
            if !hasFilterBaseline && !token.orderedIDs.isEmpty && containerWidth > 1 {
                hasFilterBaseline = true
            }
            choreography.reconcileLayout(
                orderedIDs: token.orderedIDs,
                rectsByID: rectsByID,
                isList: token.isList,
                groupSignature: token.groupSignature,
                isTabActive: isTabActive,
                isMorphingGridList: coordinator.isMorphing,
                usesLayoutPositionAnimation: true,
                reduceMotion: reduceMotion
            )
        }
        .onAppear {
            if !coordinator.isMorphing && coordinator.targetIsList != (store.viewMode == .list) {
                coordinator.snap(to: store.viewMode == .list)
            }
        }
        .onChange(of: store.viewMode) { _, newMode in
            choreography.resetImmediately()
            coordinator.transition(
                to: newMode == .list,
                orderedItemIDs: orderedIDs,
                reduceMotion: reduceMotion
            )
        }
    }
}

/// Thin direct-child wrapper of `JadeGridListMorphLayout` that isolates per-card `@Observable`
/// `slot.isList` tracking and emits `.layoutValue(...)` + `.transition(...)` + `.zIndex(...)`
/// *outside* `.equatable()` (SwiftUI's `EquatableView` blocks `LayoutValueKey` propagation to an
/// enclosing `Layout`), so Grid ↔ List flights morph continuously in lockstep with inner arc
/// choreography and Search/Filter FLIP flights arc cleanly with zero 2× offset drift.
private struct DeskMorphItemSlot<ItemContent: View>: View {
    let baseRenderKey: DeskMorphItemCell<ItemContent>.BaseRenderKey
    let slot: JadeGridListMorphCoordinator.ItemState
    let choreographySlot: JadeCardChoreographyCoordinator<UUID>.ItemSlot
    let tabCascadeWave: JadeSimpleCascadeWave
    let asset: WeaveAsset
    let index: Int
    let reduceMotion: Bool
    @ViewBuilder let itemContent: (_ asset: WeaveAsset, _ index: Int, _ isList: Bool) -> ItemContent

    var body: some View {
        let itemIsList = slot.isList
        DeskMorphItemCell(
            renderKey: DeskMorphItemCell<ItemContent>.RenderKey(
                base: baseRenderKey,
                itemIsList: itemIsList
            ),
            choreographySlot: choreographySlot,
            tabCascadeWave: tabCascadeWave,
            asset: asset,
            index: index,
            itemIsList: itemIsList,
            itemContent: itemContent
        )
        .equatable()
        .transition(JadeCardChoreography.filterTransition(reduceMotion: reduceMotion))
        .layoutValue(key: JadeMorphItemRoleKey.self, value: .item)
        .layoutValue(key: JadeMorphItemIsListKey.self, value: itemIsList)
        .zIndex(
            slot.inFlight
                ? Double(slot.flightToken % 256) + 2.0
                : (choreographySlot.isInFlight ? 2.5 : 1.0)
        )
    }
}

private struct DeskMorphItemCell<ItemContent: View>: View, Equatable {
    struct BaseRenderKey: Equatable {
        let slotID: ObjectIdentifier
        let choreographySlotID: ObjectIdentifier
        let tabCascadeWaveID: ObjectIdentifier
        let asset: WeaveAsset
        let index: Int
        let isFocused: Bool
        let isChecked: Bool
        let isCopied: Bool
        let hasPortalWindow: Bool
        let mistEnabled: Bool
        let hasThumbnail: Bool
        let bundleThumbCount: Int
        let colorScheme: ColorScheme
        let uiScale: CGFloat
    }

    struct RenderKey: Equatable {
        let base: BaseRenderKey
        let itemIsList: Bool
    }

    let renderKey: RenderKey
    let choreographySlot: JadeCardChoreographyCoordinator<UUID>.ItemSlot
    let tabCascadeWave: JadeSimpleCascadeWave
    let asset: WeaveAsset
    let index: Int
    let itemIsList: Bool
    @ViewBuilder let itemContent: (_ asset: WeaveAsset, _ index: Int, _ isList: Bool) -> ItemContent

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.renderKey == rhs.renderKey
    }

    var body: some View {
        itemContent(asset, index, itemIsList)
            .jadeCardChoreography(slot: choreographySlot)
            .jadeCardCascade(
                wave: tabCascadeWave,
                index: index,
                columns: itemIsList ? 1 : 3,
                maxItems: 9
            )
    }
}

/// Internal card `Layout` positioning Desk's 4 persistent morph subviews:
/// `[0] thumbnail`, `[1] checkButton`, `[2] textStack`, `[3] actionCluster (Copy + Pin)`.
private struct DeskMorphCardContentLayout: Layout {
    var isList: Bool

    struct Cache {
        var cachedIsList: Bool?
        var cachedTextHeight: CGFloat = 0
    }

    func makeCache(subviews: Subviews) -> Cache {
        Cache()
    }

    func updateCache(_ cache: inout Cache, subviews: Subviews) {
        cache.cachedIsList = nil
        cache.cachedTextHeight = 0
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        CGSize(width: proposal.width ?? 220, height: proposal.height ?? (isList ? 76 : 186))
    }

    func explicitAlignment(of guide: HorizontalAlignment, in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGFloat? {
        nil
    }

    func explicitAlignment(of guide: VerticalAlignment, in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGFloat? {
        nil
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        guard subviews.count >= 4 else { return }
        let w = bounds.width
        let h = bounds.height

        if isList {
            // [1] Leading checkbox
            let checkW: CGFloat = 30
            let checkH: CGFloat = 34
            subviews[1].place(
                at: CGPoint(x: bounds.minX + 12, y: bounds.midY - checkH / 2),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: checkW, height: checkH)
            )

            // [0] Thumbnail (76 × 54, unified with Clipboard)
            let thumbW: CGFloat = 76
            let thumbH: CGFloat = 54
            subviews[0].place(
                at: CGPoint(x: bounds.minX + 50, y: bounds.midY - thumbH / 2),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: thumbW, height: thumbH)
            )

            // [3] Trailing Copy + Pin actions
            let actionsW: CGFloat = 64
            let actionsH: CGFloat = 32
            subviews[3].place(
                at: CGPoint(x: bounds.maxX - 12 - actionsW, y: bounds.midY - actionsH / 2),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: actionsW, height: actionsH)
            )

            // [2] Text stack (height cached per mode to avoid 120 Hz CoreText re-measurement during morph)
            let textX = bounds.minX + 138
            let textW = max(1, bounds.maxX - 12 - actionsW - 8 - textX)
            let maxTextH = max(1, h - 14)
            let measuredH: CGFloat
            if cache.cachedIsList == true, cache.cachedTextHeight > 0 {
                measuredH = cache.cachedTextHeight
            } else {
                measuredH = subviews[2].sizeThatFits(ProposedViewSize(width: textW, height: maxTextH)).height
                cache.cachedIsList = true
                cache.cachedTextHeight = measuredH
            }
            let clampedH = min(measuredH, maxTextH)
            subviews[2].place(
                at: CGPoint(x: textX, y: bounds.midY - clampedH / 2),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: textW, height: clampedH)
            )
        } else {
            // [0] Top cover thumbnail (114 pt, unified with Clipboard)
            let pad: CGFloat = 10
            let coverW = max(1, w - pad * 2)
            let coverH: CGFloat = 114
            subviews[0].place(
                at: CGPoint(x: bounds.minX + pad, y: bounds.minY + pad),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: coverW, height: coverH)
            )

            // [1] Top-trailing checkbox inside cover corner
            let checkW: CGFloat = 30
            let checkH: CGFloat = 34
            subviews[1].place(
                at: CGPoint(x: bounds.minX + pad + coverW - checkW - 3, y: bounds.minY + pad + 2),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: checkW, height: checkH)
            )

            // [3] Bottom-trailing Copy + Pin actions aligned with the text footer
            let footerY = bounds.minY + pad + coverH + 8
            let footerH = max(1, bounds.maxY - footerY - 8)
            let actionsW: CGFloat = 56
            let actionsH: CGFloat = 28
            subviews[3].place(
                at: CGPoint(x: bounds.maxX - 10 - actionsW, y: footerY + (footerH - actionsH) / 2),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: actionsW, height: actionsH)
            )

            // [2] Bottom-leading text stack (height cached per mode to avoid 120 Hz CoreText re-measurement)
            let textX = bounds.minX + 12
            let textW = max(1, bounds.maxX - 10 - actionsW - 6 - textX)
            let measuredH: CGFloat
            if cache.cachedIsList == false, cache.cachedTextHeight > 0 {
                measuredH = cache.cachedTextHeight
            } else {
                measuredH = subviews[2].sizeThatFits(ProposedViewSize(width: textW, height: footerH)).height
                cache.cachedIsList = false
                cache.cachedTextHeight = measuredH
            }
            let clampedH = min(measuredH, footerH)
            subviews[2].place(
                at: CGPoint(x: textX, y: footerY + (footerH - clampedH) / 2),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: textW, height: clampedH)
            )
        }
    }
}

/// Unified adaptive Desk asset thumbnail surface that morphs smoothly between the `118 pt`
/// Grid cover and the `78 × 54` List thumbnail without recreating its view identity.
private struct DeskMorphThumbnailSurface: View {
    let store: DeskStore
    let asset: WeaveAsset
    let model: AssetTileModel
    let isList: Bool
    let icon: JadeIconName
    let extensionBadge: String?
    let missingSourceLabel: String
    let fileIconProvider: @MainActor () -> NSImage?

    var body: some View {
        let cornerRadius: CGFloat = isList ? 10 : 12
        if store.mistEnabled {
            ZStack {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(JadePalette.recessedWell)
                JadeIcon(name: .mistVeil, size: isList ? 24 : 32, style: .relief)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if asset.sourceAvailability == .missingExternalFile {
            ZStack {
                if isList {
                    JadeGlyph(.locateFile, size: 32)
                } else {
                    StatusBadge(kind: .missingSource, text: missingSourceLabel)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .jadeSurface(.inset, radius: cornerRadius)
        } else if asset.isMultiFileBundle {
            WeftMultiFileFolderThumbnail(
                filePaths: asset.allExternalFilePaths,
                bundleThumbnails: store.filePathThumbnails,
                fallbackThumbnail: store.thumbnails[asset.id],
                isMasked: false,
                isList: isList,
                cornerRadius: cornerRadius
            )
        } else if let thumb = store.thumbnails[asset.id] {
            let isVideo = icon == .video
            let isDocumentCrop = asset.kind == .file && !isVideo && icon != .image
            // Pure stateless fast path (0 `@State` / 0 `@Environment` / 0 per-card `.animation` nodes)
            // so 24-card 120 Hz Grid ↔ List morphs stay lock-smooth; recessed base prevents blank frames.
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
        } else if asset.kind == .file {
            ZStack {
                if !isList {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(JadePalette.recessedWell)
                }
                if extensionBadge == "ZIP" {
                    JadeArchiveBadge(width: 48, height: 52)
                } else if icon != .document {
                    JadeGlyph(icon, size: 46)
                } else if let fileIcon = fileIconProvider() {
                    Image(nsImage: fileIcon)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 46, height: 46)
                } else {
                    JadeGlyph(icon, size: 46)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            .clipShape(.rect(cornerRadius: cornerRadius))
        } else {
            ZStack(alignment: isList ? .center : .topLeading) {
                if !isList {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(JadePalette.recessedWell)
                }
                if isList {
                    JadeGlyph(icon, size: 46)
                } else {
                    let snippet = String(model.visibleSummary(isPeeking: false).prefix(360))
                    if !snippet.isEmpty {
                        Text(snippet)
                            .font(JadeTypography.caption)
                            .foregroundStyle(JadePalette.secondaryInk)
                            .lineLimit(5)
                            .multilineTextAlignment(.leading)
                            .padding(10)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    } else {
                        JadeGlyph(icon, size: 46)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            .clipShape(.rect(cornerRadius: cornerRadius))
        }
    }
}

