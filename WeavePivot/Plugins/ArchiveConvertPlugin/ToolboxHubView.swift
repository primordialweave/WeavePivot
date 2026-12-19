import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveFlowEngine
import WeaveDesignSystem
import WeaveMediaUI

// MARK: - Tool Visual Metadata (`TBX-P1-00`)

extension ToolboxToolID {
    var jadeIcon: JadeIconName {
        switch self {
        case .pdfToolbox: .filePDF
        case .zipTool: .archive
        case .batchOCR: .ocr
        case .batchRename: .batchRename
        case .imageConvert: .convert
        case .aiCutout: .subjectCutout
        case .imageStitch: .imageStitch
        case .exifScrubber: .exifScrub
        case .mediaTranscode: .mediaTranscode
        case .structuredData: .jsonBraces
        case .universalCodec: .base64
        case .jwtInspector: .jwtToken
        case .textRedactor: .textRedact
        case .textDiff: .layoutSplit
        case .timestampCron: .timestampCron
        case .hashRandom: .hashChecksum
        case .regexLab: .regexSparkles
        case .qrBarcode: .qrCode
        case .colorWorkbench: .eyedropper
        case .iconSlicer: .iconSlicer
        }
    }
}

extension ToolboxWorkshopCategory {
    var jadeIcon: JadeIconName {
        switch self {
        case .documents: .document
        case .media: .image
        case .developer: .code
        case .visual: .palette
        }
    }
}

/// Phase 1 Refactored Toolbox (`ARCH-01`, `TBX-P1-00..12`).
/// Style B architecture: Unified `.shell(21)` Workshop Overview Grid -> Full-Width Focused Workbench.
public struct ToolboxHubView: View {
    private enum OverviewFilter: Hashable, Sendable {
        case all
        case favorites
        case workshop(ToolboxWorkshopCategory)
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.jadeSurfacePalette) private var surfacePalette
    @Environment(\.jadeWarmTabActivity) private var warmTabActivity
    @Bindable var store: ArchiveConvertStore
    let searchQuery: String
    let bridge: ToolboxHostBridge
    let localize: (String) -> String
    let pluginTools: [PluginToolboxToolDescriptor]
    let renderPluginTool: (@MainActor (String, String, [String: PluginSettingValue]) async -> JadeDeclarativeViewSnapshot?)?
    let onPluginToolAction: (@MainActor (JadeDeclarativeActionEvent) async -> JadeDeclarativeViewSnapshot?)?
    let pluginSuggestions: [PluginContextSuggestion]
    let onExecutePluginSuggestion: (@MainActor (PluginContextSuggestion) -> Void)?

    @State private var activeFilter: OverviewFilter = .all
    @State private var showingTasksPopover = false
    @State private var activePluginTool: PluginToolboxToolDescriptor?
    @State private var pluginToolSnapshot: JadeDeclarativeViewSnapshot?
    @State private var pluginToolRequestGeneration: UInt64 = 0
    @State private var cachedClipboardSuggestion: ToolboxClipboardSuggestion?
    @State private var suggestionRefreshTask: Task<Void, Never>?
    @State private var lastSuggestionRefreshUptime: TimeInterval = 0
    @State private var cascadeWave = JadeSimpleCascadeWave()
    @State private var filterChoreography = JadeCardChoreographyCoordinator<ToolboxToolID>()
    @State private var overviewWidth: CGFloat = 0
    @State private var hasObservedInitialTabMount = false

    public init(
        store: ArchiveConvertStore,
        searchQuery: String = "",
        bridge: ToolboxHostBridge = ToolboxHostBridge(),
        localize: @escaping (String) -> String,
        pluginTools: [PluginToolboxToolDescriptor] = [],
        renderPluginTool: (@MainActor (String, String, [String: PluginSettingValue]) async -> JadeDeclarativeViewSnapshot?)? = nil,
        onPluginToolAction: (@MainActor (JadeDeclarativeActionEvent) async -> JadeDeclarativeViewSnapshot?)? = nil,
        pluginSuggestions: [PluginContextSuggestion] = [],
        onExecutePluginSuggestion: (@MainActor (PluginContextSuggestion) -> Void)? = nil
    ) {
        self.store = store
        self.searchQuery = searchQuery
        self.bridge = bridge
        self.localize = localize
        self.pluginTools = pluginTools
        self.renderPluginTool = renderPluginTool
        self.onPluginToolAction = onPluginToolAction
        self.pluginSuggestions = pluginSuggestions
        self.onExecutePluginSuggestion = onExecutePluginSuggestion
    }

    private var trimmedSearchQuery: String {
        searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func matchesTool(_ tool: ToolboxToolID) -> Bool {
        let q = trimmedSearchQuery
        guard !q.isEmpty else { return true }
        let lowered = q.lowercased()
        let haystack = "\(localize(tool.titleKey)) \(localize(tool.badgeKey)) \(tool.searchKeywords)"
        if haystack.lowercased().contains(lowered) { return true }
        return ClipboardPinyinHelper.matchesPinyin(query: lowered, in: haystack)
    }

    private var activeTaskCount: Int {
        store.tasks.filter { $0.state == .running || $0.state == .queued }.count
    }

    private func matchesPluginTool(_ tool: PluginToolboxToolDescriptor) -> Bool {
        let q = trimmedSearchQuery
        guard !q.isEmpty else { return true }
        let lowered = q.lowercased()
        let haystack = "\(localize(tool.titleKey)) \(tool.badgeKey.map(localize) ?? "") \(tool.keywords) \(tool.pluginID)"
        if haystack.lowercased().contains(lowered) { return true }
        return ClipboardPinyinHelper.matchesPinyin(query: lowered, in: haystack)
    }

    private var filteredPluginTools: [PluginToolboxToolDescriptor] {
        guard activeFilter == .all else { return [] }
        return pluginTools.filter(matchesPluginTool)
    }

    public var body: some View {
        ZStack(alignment: .topLeading) {
            if let pluginTool = activePluginTool {
                pluginWorkbenchView(for: pluginTool)
                    .jadeStageReveal(wave: cascadeWave, layer: .primary)
                    .transition(JadeStageChoreography.workbenchDrillTransition(reduceMotion: reduceMotion))
            } else if let tool = store.activeTool {
                workbenchView(for: tool)
                    .jadeStageReveal(wave: cascadeWave, layer: .primary)
                    .transition(JadeStageChoreography.workbenchDrillTransition(reduceMotion: reduceMotion))
            } else {
                overviewView
                    .transition(JadeStageChoreography.overviewZoomTransition(reduceMotion: reduceMotion))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            Color.clear.jadeSurface(.shell, radius: 21)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .foregroundStyle(JadePalette.ink)
        .animation(JadeMotion.resolve(JadeMotion.page, reduceMotion: reduceMotion), value: store.activeTool)
        .animation(JadeMotion.resolve(JadeMotion.page, reduceMotion: reduceMotion), value: activePluginTool?.id)
        .task {
            store.observeTasks()
        }
        .onJadeWarmTabActiveChange(initial: true) { active in
            if active {
                if hasObservedInitialTabMount {
                    if !bridge.isMistEnabled && isEnabled {
                        cascadeWave.trigger(isTabEntry: true, reduceMotion: reduceMotion)
                    }
                } else {
                    hasObservedInitialTabMount = true
                }
                let now = ProcessInfo.processInfo.systemUptime
                guard lastSuggestionRefreshUptime <= 0 || (now - lastSuggestionRefreshUptime) >= 3.0 else { return }
                suggestionRefreshTask?.cancel()
                suggestionRefreshTask = Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 220_000_000)
                    guard !Task.isCancelled, warmTabActivity.isActive else { return }
                    let currentNow = ProcessInfo.processInfo.systemUptime
                    guard lastSuggestionRefreshUptime <= 0 || (currentNow - lastSuggestionRefreshUptime) >= 3.0 else { return }
                    lastSuggestionRefreshUptime = currentNow
                    refreshClipboardSuggestion()
                }
            } else {
                cascadeWave.snapSettled()
                suggestionRefreshTask?.cancel()
                suggestionRefreshTask = nil
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            lastSuggestionRefreshUptime = 0
            guard warmTabActivity.isActive, store.activeTool == nil, activePluginTool == nil else { return }
            suggestionRefreshTask?.cancel()
            suggestionRefreshTask = Task { @MainActor in
                await JadeTransitionActivity.shared.waitUntilTransitionsSettle()
                guard !Task.isCancelled, warmTabActivity.isActive, store.activeTool == nil, activePluginTool == nil else {
                    return
                }
                refreshClipboardSuggestion()
            }
        }
        .onChange(of: store.activeTool) { _, newTool in
            if newTool == nil, warmTabActivity.isActive {
                refreshClipboardSuggestion()
            }
        }
        .onChange(of: bridge.isMistEnabled) { _, mistEnabled in
            if mistEnabled {
                cachedClipboardSuggestion = nil
            } else if warmTabActivity.isActive, store.activeTool == nil, activePluginTool == nil {
                refreshClipboardSuggestion()
            }
        }
        .onExitCommand {
            if NSApp?.keyWindow?.firstResponder is NSTextView {
                return
            }
            if activePluginTool != nil {
                pluginToolRequestGeneration &+= 1
                withAnimation(JadeMotion.resolve(JadeMotion.page, reduceMotion: reduceMotion)) {
                    activePluginTool = nil
                    pluginToolSnapshot = nil
                }
            } else if store.activeTool != nil {
                withAnimation(JadeMotion.resolve(JadeMotion.page, reduceMotion: reduceMotion)) {
                    store.returnToOverview()
                }
            }
        }
    }

    private func refreshClipboardSuggestion() {
        guard !bridge.isMistEnabled else {
            cachedClipboardSuggestion = nil
            return
        }
        let next = bridge.clipboardSuggestion()
        if next != cachedClipboardSuggestion {
            cachedClipboardSuggestion = next
        }
    }

    // MARK: - Style B Overview Grid (`activeTool == nil`)

    private var overviewView: some View {
        let suggestion = bridge.isMistEnabled ? nil : cachedClipboardSuggestion
        return VStack(spacing: 0) {
            overviewTopBar
                .jadeStageReveal(wave: cascadeWave, layer: .chrome)
            JadeDivider(opacity: 0.22)

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let suggestion, trimmedSearchQuery.isEmpty {
                        smartSuggestionStrip(suggestion)
                            .transition(JadeMotion.revealTransition(reduceMotion: reduceMotion, offsetY: -4))
                    } else if !bridge.isMistEnabled, let pluginSuggestion = pluginSuggestions.first, trimmedSearchQuery.isEmpty {
                        pluginSuggestionStrip(pluginSuggestion)
                            .transition(JadeMotion.revealTransition(reduceMotion: reduceMotion, offsetY: -4))
                    }

                    if activeFilter == .all && trimmedSearchQuery.isEmpty {
                        let favorites = ToolboxToolID.allCases.filter { store.favoriteTools.contains($0) }
                        if !favorites.isEmpty {
                            workshopSection(
                                title: localize("toolbox.category.favorites"),
                                tools: favorites,
                                startCascadeIndex: 0
                            )
                        }
                        let categoryOffsets: [ToolboxWorkshopCategory: Int] = {
                            var running = favorites.count
                            var map: [ToolboxWorkshopCategory: Int] = [:]
                            for cat in ToolboxWorkshopCategory.allCases {
                                map[cat] = running
                                running += ToolboxToolID.tools(in: cat).count
                            }
                            return map
                        }()
                        ForEach(ToolboxWorkshopCategory.allCases) { workshop in
                            workshopSection(
                                title: localize(workshop.localizationKey),
                                tools: ToolboxToolID.tools(in: workshop),
                                startCascadeIndex: categoryOffsets[workshop] ?? 0
                            )
                        }
                        if !pluginTools.isEmpty {
                            pluginToolsSection(pluginTools)
                        }
                    } else {
                        let visible = filteredOverviewTools
                        let visiblePlugins = filteredPluginTools
                        if visible.isEmpty && visiblePlugins.isEmpty {
                            emptySearchPlaceholder
                                .transition(JadeCardChoreography.filterTransition(reduceMotion: reduceMotion))
                        } else {
                            if !visible.isEmpty {
                                toolGrid(tools: visible, startCascadeIndex: 0, usesFlipChoreography: true)
                            }
                            if !visiblePlugins.isEmpty {
                                pluginToolsSection(visiblePlugins)
                            }
                        }
                    }
                }
                .padding(18)
                .onGeometryChange(for: CGFloat.self) { proxy in
                    max(0, proxy.size.width - 36)
                } action: { newWidth in
                    if abs(newWidth - overviewWidth) > 0.5 {
                        overviewWidth = newWidth
                    }
                }
                .animation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion), value: activeFilter)
                .animation(
                    JadeMotion.resolve(JadeCardChoreography.filterFlightAnimation, reduceMotion: reduceMotion),
                    value: filteredOverviewTools.map(\.rawValue)
                )
                .animation(
                    JadeMotion.resolve(JadeCardChoreography.filterFlightAnimation, reduceMotion: reduceMotion),
                    value: trimmedSearchQuery.isEmpty
                )
                .onChange(of: filteredOverviewTools, initial: true) { _, visible in
                    let isFilteredSurface = activeFilter != .all || !trimmedSearchQuery.isEmpty
                    guard isFilteredSurface else {
                        filterChoreography.resetImmediately()
                        return
                    }
                    let rects = JadeGridListMorphLayout.computeItemRectPairs(
                        availableWidth: overviewWidth,
                        sectionItemCounts: [visible.count],
                        columns: .adaptive(minWidth: 196),
                        gridColumnSpacing: 12,
                        gridRowSpacing: 12,
                        listRowSpacing: 12,
                        gridItemHeight: 118,
                        listItemHeight: 118
                    )
                    var rectsByID: [ToolboxToolID: CGRect] = [:]
                    rectsByID.reserveCapacity(visible.count)
                    for (idx, tool) in visible.enumerated() where idx < rects.count {
                        rectsByID[tool] = rects[idx].gridRect
                    }
                    filterChoreography.reconcileLayout(
                        orderedIDs: visible,
                        rectsByID: rectsByID,
                        isList: false,
                        groupSignature: String(describing: activeFilter),
                        isTabActive: warmTabActivity.isActive,
                        isMorphingGridList: false,
                        usesLayoutPositionAnimation: true,
                        reduceMotion: reduceMotion
                    )
                }
                .onChange(of: activeFilter) { _, _ in
                    cascadeWave.trigger(isTabEntry: false, reduceMotion: reduceMotion)
                }
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled(false)
            .clipped()
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private var filteredOverviewTools: [ToolboxToolID] {
        let base: [ToolboxToolID] = switch activeFilter {
        case .all:
            ToolboxToolID.allCases
        case .favorites:
            ToolboxToolID.allCases.filter { store.favoriteTools.contains($0) }
        case .workshop(let cat):
            ToolboxToolID.tools(in: cat)
        }
        return base.filter(matchesTool)
    }

    private var overviewTopBar: some View {
        HStack(spacing: 7) {
            HStack(spacing: 7) {
                JadePill(
                    localize("toolbox.filter.all"),
                    icon: .toolbox,
                    selected: activeFilter == .all,
                    height: 34,
                    horizontalPadding: 11,
                    rendersSelectionBackground: false
                ) {
                    withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion)) {
                        activeFilter = .all
                    }
                }
                .jadeGlidingSelectionItem(OverviewFilter.all, in: "toolbox-filter-rail")

                if !store.favoriteTools.isEmpty || activeFilter == .favorites {
                    JadePill(
                        localize("toolbox.category.favorites"),
                        icon: .starFilled,
                        selected: activeFilter == .favorites,
                        height: 34,
                        horizontalPadding: 11,
                        rendersSelectionBackground: false
                    ) {
                        withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion)) {
                            activeFilter = .favorites
                        }
                    }
                    .jadeGlidingSelectionItem(OverviewFilter.favorites, in: "toolbox-filter-rail")
                }

                ForEach(ToolboxWorkshopCategory.allCases) { workshop in
                    JadePill(
                        localize(workshop.localizationKey),
                        icon: workshop.jadeIcon,
                        selected: activeFilter == .workshop(workshop),
                        height: 34,
                        horizontalPadding: 11,
                        rendersSelectionBackground: false
                    ) {
                        withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion)) {
                            activeFilter = .workshop(workshop)
                        }
                    }
                    .jadeGlidingSelectionItem(OverviewFilter.workshop(workshop), in: "toolbox-filter-rail")
                }
            }
            .jadeGlidingSelectionRail(
                selection: activeFilter,
                in: "toolbox-filter-rail"
            ) { _ in
                if surfacePalette == .obsidianGold {
                    JadeObsidianSculptedSurface(
                        shape: Capsule(),
                        tone: .prominent,
                        hovered: false
                    )
                } else {
                    JadeStoneSurface(
                        shape: Capsule(),
                        material: accentMaterial,
                        hovered: false,
                        elevation: 1.05
                    )
                }
            }

            Spacer(minLength: 6)

            tasksPopoverButton
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private func smartSuggestionStrip(_ suggestion: ToolboxClipboardSuggestion) -> some View {
        HStack(spacing: 10) {
            JadeIcon(name: .lightbulbHint, size: 19, style: .relief, useSemanticMaterial: true)
            JadeTagPill(
                title: localize(suggestion.toolID.titleKey),
                icon: suggestion.toolID.jadeIcon,
                emphasis: .soft
            )
            Text(localize(suggestion.reasonKey))
                .font(JadeTypography.caption)
                .foregroundStyle(JadePalette.secondaryInk)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 8)
            JadePill(
                localize("toolbox.suggest.openNow"),
                icon: .arrowRight,
                emphasis: .prominent,
                height: 30,
                horizontalPadding: 12
            ) {
                guard !bridge.isMistEnabled else { return }
                withAnimation(JadeMotion.resolve(JadeMotion.page, reduceMotion: reduceMotion)) {
                    store.applyClipboardSuggestion(suggestion)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .jadeSurface(.inset, radius: 13)
    }

    private func pluginSuggestionStrip(_ suggestion: PluginContextSuggestion) -> some View {
        HStack(spacing: 10) {
            JadeIcon(
                name: JadeIconName.resolve(suggestion.iconName, fallback: .lightbulbHint),
                size: 19,
                style: .relief,
                useSemanticMaterial: true
            )
            Text(localize(suggestion.title))
                .font(JadeTypography.caption)
                .foregroundStyle(JadePalette.secondaryInk)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 8)
            JadePill(
                localize(suggestion.actionTitle),
                icon: .arrowRight,
                emphasis: .prominent,
                height: 30,
                horizontalPadding: 12
            ) {
                guard !bridge.isMistEnabled else { return }
                onExecutePluginSuggestion?(suggestion)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .jadeSurface(.inset, radius: 13)
    }

    private func pluginToolsSection(_ tools: [PluginToolboxToolDescriptor]) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            JadeSectionHeader(localize("toolbox.category.plugins"), showsRule: true)
            JadeUniformGridLayout(.adaptive(minWidth: 196), columnSpacing: 12, rowSpacing: 12) {
                ForEach(tools) { tool in
                    Button {
                        pluginToolRequestGeneration &+= 1
                        let requestGen = pluginToolRequestGeneration
                        let expectedID = tool.id
                        withAnimation(JadeMotion.resolve(JadeMotion.page, reduceMotion: reduceMotion)) {
                            activePluginTool = tool
                            pluginToolSnapshot = nil
                        }
                        Task { @MainActor in
                            let snapshot = await renderPluginTool?(tool.pluginID, tool.id, [:])
                            guard pluginToolRequestGeneration == requestGen, activePluginTool?.id == expectedID else { return }
                            pluginToolSnapshot = snapshot
                        }
                    } label: {
                        HStack(spacing: 10) {
                            JadeGlyph(JadeIconName.resolve(tool.iconName, fallback: .toolbox), size: 38)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(localize(tool.titleKey))
                                    .font(JadeTypography.label)
                                    .foregroundStyle(JadePalette.ink)
                                    .lineLimit(1)
                                JadeTagPill(
                                    title: tool.badgeKey.map(localize) ?? tool.pluginID,
                                    material: .blueWater,
                                    emphasis: .soft
                                )
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .jadeSurface(.card, radius: 16)
                    }
                    .buttonStyle(JadePressableStyle(scale: 0.985))
                    .jadeHoverTrigger(cardLift: true)
                }
            }
        }
    }

    private func pluginWorkbenchView(for tool: PluginToolboxToolDescriptor) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                JadePill(
                    localize("toolbox.nav.back"),
                    icon: .arrowLeft,
                    emphasis: .soft,
                    height: 33,
                    horizontalPadding: 11
                ) {
                    pluginToolRequestGeneration &+= 1
                    withAnimation(JadeMotion.resolve(JadeMotion.page, reduceMotion: reduceMotion)) {
                        activePluginTool = nil
                        pluginToolSnapshot = nil
                    }
                }
                JadeIcon(
                    name: JadeIconName.resolve(tool.iconName, fallback: .toolbox),
                    size: 22,
                    style: .relief,
                    useSemanticMaterial: true
                )
                Text(localize(tool.titleKey))
                    .font(JadeTypography.panelTitle)
                    .lineLimit(1)
                JadeTagPill(title: tool.pluginID, material: .blueWater, emphasis: .soft)
                Spacer(minLength: 8)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            JadeDivider(opacity: 0.22)

            ScrollView {
                if let snapshot = pluginToolSnapshot {
                    JadeDeclarativeViewRenderer(
                        pluginID: tool.pluginID,
                        surfaceID: tool.id,
                        snapshot: snapshot,
                        resolveText: localize
                    ) { event in
                        pluginToolRequestGeneration &+= 1
                        let requestGen = pluginToolRequestGeneration
                        let expectedID = tool.id
                        Task { @MainActor in
                            if let updated = await onPluginToolAction?(event),
                               pluginToolRequestGeneration == requestGen,
                               activePluginTool?.id == expectedID {
                                pluginToolSnapshot = updated
                            }
                        }
                    }
                    .padding(18)
                } else {
                    Text(localize("toolbox.plugin.loading"))
                        .font(JadeTypography.caption)
                        .foregroundStyle(JadePalette.muted)
                        .frame(maxWidth: .infinity, minHeight: 160)
                }
            }
            .scrollIndicators(.hidden)
        }
    }

    private func workshopSection(title: String, tools: [ToolboxToolID], startCascadeIndex: Int) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            JadeSectionHeader(title, showsRule: true)
            toolGrid(tools: tools, startCascadeIndex: startCascadeIndex)
        }
    }

    private func toolGrid(
        tools: [ToolboxToolID],
        startCascadeIndex: Int,
        usesFlipChoreography: Bool = false
    ) -> some View {
        JadeUniformGridLayout(.adaptive(minWidth: 196), columnSpacing: 12, rowSpacing: 12) {
            ForEach(Array(tools.enumerated()), id: \.element.id) { offset, tool in
                let card = ToolboxOverviewToolCard(
                    tool: tool,
                    title: localize(tool.titleKey),
                    badge: localize(tool.badgeKey),
                    isFavorite: store.favoriteTools.contains(tool),
                    favoriteLabel: localize("toolbox.action.favorite"),
                    onOpen: {
                        withAnimation(JadeMotion.resolve(JadeMotion.page, reduceMotion: reduceMotion)) {
                            store.openTool(tool)
                        }
                    },
                    onToggleFavorite: {
                        store.toggleFavorite(tool)
                    }
                )
                if usesFlipChoreography {
                    card
                        .jadeCardChoreography(slot: filterChoreography.slot(for: tool))
                        .transition(JadeCardChoreography.filterTransition(reduceMotion: reduceMotion))
                } else {
                    card
                        .jadeCardCascade(
                            wave: cascadeWave,
                            index: startCascadeIndex + offset,
                            columns: 4,
                            maxItems: JadeCardChoreography.defaultGridCascadeLimit
                        )
                        .transition(JadeCardChoreography.filterTransition(reduceMotion: reduceMotion))
                }
            }
        }
    }

    private var emptySearchPlaceholder: some View {
        VStack(spacing: 8) {
            JadeIcon(name: .search, size: 32, style: .relief)
            Text(localize("component.results.none"))
                .font(JadeTypography.sectionHeader)
                .foregroundStyle(JadePalette.secondaryInk)
            Text(localize("component.results.tryAnotherSearch"))
                .font(JadeTypography.caption)
                .foregroundStyle(JadePalette.muted)
        }
        .frame(maxWidth: .infinity, minHeight: 260)
    }

    // MARK: - Style B Full-Width Focused Workbench (`activeTool != nil`)

    private func workbenchView(for tool: ToolboxToolID) -> some View {
        let switcherBinding = Binding<String>(
            get: { localize(tool.titleKey) },
            set: { chosenTitle in
                if let match = ToolboxToolID.allCases.first(where: { localize($0.titleKey) == chosenTitle }) {
                    withAnimation(JadeMotion.resolve(JadeMotion.page, reduceMotion: reduceMotion)) {
                        store.openTool(match)
                    }
                }
            }
        )

        return VStack(spacing: 0) {
            HStack(spacing: 10) {
                JadePill(
                    localize("toolbox.nav.back"),
                    icon: .arrowLeft,
                    emphasis: .soft,
                    height: 33,
                    horizontalPadding: 11
                ) {
                    withAnimation(JadeMotion.resolve(JadeMotion.page, reduceMotion: reduceMotion)) {
                        store.returnToOverview()
                    }
                }
                .accessibilityIdentifier("toolbox-back-overview")

                JadeIcon(name: tool.jadeIcon, size: 22, style: .relief, useSemanticMaterial: true)

                Text(localize(tool.titleKey))
                    .font(JadeTypography.panelTitle)
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)

                JadeIconButton(
                    icon: store.favoriteTools.contains(tool) ? .starFilled : .star,
                    title: localize("toolbox.action.favorite"),
                    selected: store.favoriteTools.contains(tool),
                    size: .small
                ) {
                    store.toggleFavorite(tool)
                }

                Spacer(minLength: 8)

                JadeDropdown(
                    label: localize("toolbox.nav.switchTool"),
                    value: switcherBinding,
                    options: ToolboxToolID.allCases.map { localize($0.titleKey) },
                    height: 33,
                    radius: 16.5,
                    fontSize: 13.5,
                    maxWidth: 196
                )

                tasksPopoverButton
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 11)

            JadeDivider(opacity: 0.22)

            if let error = store.lastErrorMessage {
                let displayError = error.hasPrefix("toolbox.") ? localize(error) : error
                JadeActionBanner(tone: .error, message: displayError)
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                    .transition(JadeMotion.revealTransition(reduceMotion: reduceMotion, offsetY: -6))
            }

            workbenchContent(for: tool)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    @ViewBuilder
    private func workbenchContent(for tool: ToolboxToolID) -> some View {
        switch tool {
        case .pdfToolbox:
            ToolboxPDFWorkbenchView(store: store, bridge: bridge, localize: localize)
        case .zipTool:
            ToolboxZIPWorkbenchView(store: store, searchQuery: trimmedSearchQuery, bridge: bridge, localize: localize)
        case .batchOCR:
            ToolboxOCRWorkbenchView(store: store, bridge: bridge, localize: localize)
        case .batchRename:
            ToolboxBatchRenameWorkbenchView(store: store, bridge: bridge, localize: localize)
        case .imageConvert:
            ToolboxImageConvertWorkbenchView(store: store, searchQuery: trimmedSearchQuery, bridge: bridge, localize: localize)
        case .aiCutout:
            ToolboxCutoutWorkbenchView(store: store, bridge: bridge, localize: localize)
        case .imageStitch:
            ToolboxStitchWorkbenchView(store: store, bridge: bridge, localize: localize)
        case .exifScrubber:
            ToolboxEXIFScrubberWorkbenchView(store: store, bridge: bridge, localize: localize)
        case .mediaTranscode:
            ToolboxMediaTranscodeWorkbenchView(store: store, bridge: bridge, localize: localize)
        case .structuredData:
            ToolboxStructuredDataWorkbenchView(store: store, bridge: bridge, localize: localize)
        case .universalCodec:
            ToolboxCodecWorkbenchView(store: store, bridge: bridge, localize: localize)
        case .jwtInspector:
            ToolboxJWTWorkbenchView(store: store, bridge: bridge, localize: localize)
        case .textRedactor:
            ToolboxTextRedactorWorkbenchView(store: store, bridge: bridge, localize: localize)
        case .textDiff:
            ToolboxTextDiffWorkbenchView(store: store, bridge: bridge, localize: localize)
        case .timestampCron:
            ToolboxTimestampCronWorkbenchView(store: store, bridge: bridge, localize: localize)
        case .hashRandom:
            ToolboxHashRandomWorkbenchView(store: store, bridge: bridge, localize: localize)
        case .regexLab:
            ToolboxRegexLabWorkbenchView(store: store, bridge: bridge, localize: localize)
        case .qrBarcode:
            ToolboxQRBarcodeWorkbenchView(store: store, bridge: bridge, localize: localize)
        case .colorWorkbench:
            ToolboxColorWorkbenchView(store: store, bridge: bridge, localize: localize)
        case .iconSlicer:
            ToolboxIconSlicerWorkbenchView(store: store, bridge: bridge, localize: localize)
        }
    }

    // MARK: - Tasks Popover Trigger

    private var tasksPopoverButton: some View {
        HStack(spacing: 4) {
            if activeTaskCount > 0 {
                JadeSpinner(size: 13)
            }
            JadeIconButton(
                icon: .clock,
                title: localize("toolbox.recent.title"),
                selected: showingTasksPopover,
                size: .regular
            ) {
                showingTasksPopover.toggle()
            }
            .overlay(alignment: .topTrailing) {
                if !store.tasks.isEmpty {
                    JadeBadge(count: store.tasks.count, style: activeTaskCount > 0 ? .selected : .subtle, compact: true)
                        .offset(x: 6, y: -5)
                        .allowsHitTesting(false)
                }
            }
            .jadePopover(isPresented: $showingTasksPopover, edge: .bottom) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 7) {
                        JadeIcon(name: .clock, size: 18, style: .relief, useSemanticMaterial: true)
                        Text(localize("toolbox.recent.title"))
                            .font(JadeTypography.sectionHeader)
                        Spacer()
                    }
                    JadeDivider(opacity: 0.22)
                    if store.tasks.isEmpty {
                        Text(localize("toolbox.recent.empty"))
                            .font(JadeTypography.caption)
                            .foregroundStyle(JadePalette.muted)
                            .frame(maxWidth: .infinity, minHeight: 72)
                    } else {
                        JadeScrollViewport {
                            VStack(spacing: 8) {
                                ForEach(store.tasks.prefix(8)) { record in
                                    TaskProgressRow(
                                        model: TaskProgressDisplayModel(
                                            record: record,
                                            title: localize(taskTitleKey(for: record.kind))
                                        ),
                                        statusText: localize(taskStatusKey(for: record.state)),
                                        cancelTitle: localize("component.action.cancel"),
                                        retryTitle: localize("component.action.retry"),
                                        onCancel: {
                                            Task { @MainActor in await store.cancelTask(id: record.id) }
                                        }
                                    )
                                }
                            }
                        }
                        .frame(maxHeight: 260)
                    }
                }
                .padding(14)
                .frame(width: 320)
            }
        }
    }

    private func taskTitleKey(for kind: String) -> String {
        switch kind {
        case "archive.extractToDesk", "archive.extractToFolder", "archive.packToDesk", "archive.packToFolder":
            "toolbox.tool.zip.title"
        case "archive.convertImages":
            "toolbox.tool.imageConvert.title"
        case "toolbox.pdfMerge", "toolbox.pdfSplit", "toolbox.pdfToImages", "toolbox.pdfImg2PDF":
            "toolbox.tool.pdf.title"
        case "toolbox.batchOCR":
            "toolbox.tool.ocr.title"
        case "toolbox.aiCutout":
            "toolbox.tool.cutout.title"
        case "toolbox.hashFile":
            "toolbox.tool.hashRandom.title"
        case "toolbox.batchRename.export", "toolbox.batchRename.inPlace", "toolbox.batchRename.undo":
            "toolbox.tool.rename.title"
        case "toolbox.exifScrub":
            "toolbox.tool.exif.title"
        case "toolbox.media.mp4", "toolbox.media.m4a", "toolbox.media.gif":
            "toolbox.tool.media.title"
        case "toolbox.iconSlice", "toolbox.iconSlice.export", "toolbox.iconSlice.zip":
            "toolbox.tool.iconSlicer.title"
        default:
            "toolbox.sidebar.title"
        }
    }

    private func taskStatusKey(for state: TaskState) -> String {
        switch state {
        case .queued, .running: "desk.task.status.running"
        case .succeeded: "desk.task.status.succeeded"
        case .failed: "desk.task.status.failed"
        case .cancelled: "desk.task.status.cancelled"
        }
    }
}

// MARK: - Overview Tool Card (Clean, Zero-Clutter Layout)

private struct ToolboxOverviewToolCard: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    let tool: ToolboxToolID
    let title: String
    let badge: String
    let isFavorite: Bool
    let favoriteLabel: String
    let onOpen: () -> Void
    let onToggleFavorite: () -> Void

    var body: some View {
        Button(action: onOpen) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top) {
                    JadeIcon(
                        name: tool.jadeIcon,
                        size: 32,
                        style: .relief,
                        useSemanticMaterial: true,
                        active: isHovered
                    )
                    Spacer(minLength: 4)
                    if isFavorite || isHovered {
                        JadeIconButton(
                            icon: isFavorite ? .starFilled : .star,
                            title: favoriteLabel,
                            selected: isFavorite,
                            size: .small,
                            standAlone: false,
                            action: onToggleFavorite
                        )
                    }
                }

                VStack(alignment: .leading, spacing: 5) {
                    Text(title)
                        .font(JadeTypography.sectionHeader)
                        .foregroundStyle(JadePalette.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.86)

                    Text(badge)
                        .font(JadeTypography.micro)
                        .foregroundStyle(JadePalette.muted)
                        .lineLimit(1)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 112, alignment: .topLeading)
            .jadeSurface(.card, radius: 16, selected: isHovered)
            .scaleEffect(isHovered && !reduceMotion ? 1.012 : 1.0)
            .offset(y: isHovered && !reduceMotion ? -2 : 0)
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(JadePressableStyle(scale: 0.985))
        .onHover { JadeScrollActivity.shared.applyHover($0, to: &isHovered) }
        .animation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion), value: isHovered)
        .accessibilityIdentifier("toolbox-card-\(tool.rawValue)")
    }
}

// MARK: - Shared Workbench UI Primitives

struct ToolboxDropWell: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let title: String
    let icon: JadeIconName
    let isTargeted: Bool
    var minHeight: CGFloat = 112

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        let magnet = JadeDragPhysicsSpec.resolveDropMagnet(isTargeted: isTargeted, reduceMotion: reduceMotion)
        VStack(spacing: 8) {
            JadeIcon(name: icon, size: 30, style: .relief, useSemanticMaterial: true, active: isTargeted)
            Text(title)
                .font(JadeTypography.caption)
                .foregroundStyle(JadePalette.secondaryInk)
                .multilineTextAlignment(.center)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: minHeight)
        .jadeSurface(.inset, radius: 14)
        .overlay {
            shape
                .fill(JadePalette.gemMid.opacity(magnet.glowOpacity))
                .overlay {
                    shape.strokeBorder(
                        isTargeted ? JadePalette.gemMid : JadePalette.divider.opacity(0.24),
                        style: StrokeStyle(lineWidth: isTargeted ? 1.8 : 1, dash: [6, 5])
                    )
                }
                .allowsHitTesting(false)
        }
        .scaleEffect(magnet.scale)
        .animation(
            JadeMotion.resolve(isTargeted ? JadeMotion.micro : JadeMotion.surfaceExit, reduceMotion: reduceMotion),
            value: isTargeted
        )
        .onChange(of: isTargeted) { oldValue, newValue in
            if !oldValue && newValue {
                JadeDragFeedback.performTargetChangeHaptic(reduceMotion: reduceMotion)
            }
        }
    }
}

struct ToolboxDeskImagePickerButton: View {
    let title: String
    let emptyTitle: String
    let assets: [WeaveAsset]
    let onPick: (WeaveAsset) -> Void

    @State private var isPresented = false

    var body: some View {
        JadePill(title, icon: .desk, emphasis: .soft, height: 33, horizontalPadding: 11) {
            isPresented.toggle()
        }
        .jadePopover(isPresented: $isPresented, edge: .bottom) {
            VStack(alignment: .leading, spacing: 6) {
                if assets.isEmpty {
                    Text(emptyTitle)
                        .font(JadeTypography.caption)
                        .foregroundStyle(JadePalette.muted)
                        .frame(maxWidth: .infinity, minHeight: 56)
                } else {
                    JadeScrollViewport {
                        VStack(spacing: 3) {
                            ForEach(assets.prefix(24)) { asset in
                                JadeSelectableRow(
                                    asset.defaultDisplayTitle,
                                    selected: false,
                                    height: 30,
                                    radius: 9,
                                    fontSize: 13.5,
                                    horizontalPadding: 8,
                                    spacing: 8
                                ) {
                                    isPresented = false
                                    onPick(asset)
                                } leading: {
                                    JadeIcon(name: JadeIconName.forAsset(asset), size: 15, style: .duoJade, useSemanticMaterial: true)
                                }
                            }
                        }
                    }
                    .frame(maxHeight: 240)
                }
            }
            .padding(8)
            .frame(width: 260)
        }
    }
}

enum ToolboxFileSaveOutcome: Sendable {
    case saved(URL)
    case cancelled
    case failed(String)
}

enum ToolboxFileDialogHelpers {
    @MainActor
    static func chooseFiles(types: [UTType], allowsMultiple: Bool, canChooseDirectories: Bool = false) async -> [URL] {
        await JadeFileDialog.open(
            selection: canChooseDirectories ? .filesAndFolders : .files,
            types: types,
            allowsMultiple: allowsMultiple
        )
    }

    @MainActor
    static func chooseFolder() async -> URL? {
        await JadeFileDialog.open(selection: .folders, canCreateFolders: true).first
    }

    @MainActor
    static func chooseSaveFile(defaultName: String, types: [UTType]) async -> URL? {
        await JadeFileDialog.save(suggestedName: defaultName, types: types)
    }

    @MainActor
    static func saveData(_ data: Data, defaultFilename: String, allowedType: UTType) async -> ToolboxFileSaveOutcome {
        guard let url = await JadeFileDialog.save(suggestedName: defaultFilename, types: [allowedType]) else {
            return .cancelled
        }
        return await Task.detached(priority: .userInitiated) {
            do {
                try data.write(to: url, options: .atomic)
                return .saved(url)
            } catch {
                return .failed(LogRedactor.redact(error.localizedDescription))
            }
        }.value
    }

    static func handleDroppedFileURLs(
        _ providers: [NSItemProvider],
        apply: @escaping @MainActor ([URL]) -> Void
    ) -> Bool {
        let fileProviders = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        guard !fileProviders.isEmpty else { return false }

        final class Collector: @unchecked Sendable {
            private let lock = NSLock()
            private var urls: [URL] = []
            private var remaining: Int

            init(total: Int) { self.remaining = total }

            func finish(url: URL?) -> [URL]? {
                lock.lock()
                defer { lock.unlock() }
                if let url { urls.append(url) }
                remaining -= 1
                return remaining == 0 ? urls : nil
            }
        }

        let collector = Collector(total: fileProviders.count)
        for provider in fileProviders {
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                let url: URL?
                if let data = item as? Data {
                    url = URL(dataRepresentation: data, relativeTo: nil)
                } else if let rawURL = item as? URL {
                    url = rawURL
                } else {
                    url = nil
                }
                if let batch = collector.finish(url: url), !batch.isEmpty {
                    Task { @MainActor in
                        apply(batch)
                    }
                }
            }
        }
        return true
    }
}

/// Decodes encoded image bytes off `@MainActor` and caches the resulting `NSImage` across view re-evaluations.
struct ToolboxDecodedDataImage<CacheKey: Hashable, Content: View, Placeholder: View>: View {
    let data: Data?
    let cacheKey: CacheKey
    @ViewBuilder let content: (NSImage) -> Content
    @ViewBuilder let placeholder: () -> Placeholder

    @State private var decodedImage: NSImage?

    var body: some View {
        Group {
            if let decodedImage {
                content(decodedImage)
            } else {
                placeholder()
            }
        }
        .task(id: cacheKey) {
            guard let data else {
                decodedImage = nil
                return
            }
            let cg = await Task.detached(priority: .userInitiated) {
                ToolboxImageStudioService.decodeCGImage(from: data)
            }.value
            guard !Task.isCancelled else { return }
            if let cg {
                decodedImage = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
            } else {
                decodedImage = nil
            }
        }
    }
}

/// Compact queued-file chip with an inline remove button for batch Toolbox workbenches.
struct ToolboxRemovableFileChip: View {
    let title: String
    let icon: JadeIconName
    let removeTitle: String
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: 5) {
            JadeIcon(name: icon, size: 12, style: .duoJade, useSemanticMaterial: true)
            Text(title)
                .font(JadeTypography.caption)
                .foregroundStyle(JadePalette.ink)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: 160, alignment: .leading)
            JadeIconButton(icon: .xmark, title: removeTitle, size: 18, standAlone: false, action: onRemove)
        }
        .padding(.leading, 9)
        .padding(.trailing, 4)
        .padding(.vertical, 3)
        .jadeSurface(.inset, radius: 12)
    }
}

