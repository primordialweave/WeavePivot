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
    private enum OverviewFilter: Hashable {
        case all
        case favorites
        case workshop(ToolboxWorkshopCategory)
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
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
    @State private var cachedClipboardSuggestion: ToolboxClipboardSuggestion?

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
        VStack(spacing: 0) {
            if let pluginTool = activePluginTool {
                pluginWorkbenchView(for: pluginTool)
                    .transition(JadeMotion.revealTransition(reduceMotion: reduceMotion, offsetY: 4))
            } else if let tool = store.activeTool {
                workbenchView(for: tool)
                    .transition(JadeMotion.revealTransition(reduceMotion: reduceMotion, offsetY: 4))
            } else {
                overviewView
                    .transition(JadeMotion.revealTransition(reduceMotion: reduceMotion, offsetY: -4))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .jadeSurface(.shell, radius: 21)
        .foregroundStyle(JadePalette.ink)
        .animation(JadeMotion.resolve(JadeMotion.page, reduceMotion: reduceMotion), value: store.activeTool)
        .animation(JadeMotion.resolve(JadeMotion.page, reduceMotion: reduceMotion), value: activePluginTool?.id)
        .task {
            store.observeTasks()
        }
        .onJadeWarmTabActiveChange(initial: true) { active in
            guard active else { return }
            Task { @MainActor in
                guard warmTabActivity.isActive else { return }
                let next = bridge.clipboardSuggestion()
                if next != cachedClipboardSuggestion {
                    cachedClipboardSuggestion = next
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            guard warmTabActivity.isActive, store.activeTool == nil, activePluginTool == nil else { return }
            let next = bridge.clipboardSuggestion()
            if next != cachedClipboardSuggestion {
                cachedClipboardSuggestion = next
            }
        }
        .onChange(of: store.activeTool) { _, newTool in
            if newTool == nil, warmTabActivity.isActive {
                let next = bridge.clipboardSuggestion()
                if next != cachedClipboardSuggestion {
                    cachedClipboardSuggestion = next
                }
            }
        }
        .onExitCommand {
            if activePluginTool != nil {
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

    // MARK: - Style B Overview Grid (`activeTool == nil`)

    private var overviewView: some View {
        let suggestion = cachedClipboardSuggestion
        return VStack(spacing: 0) {
            overviewTopBar
            JadeDivider(opacity: 0.22)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    if let suggestion, trimmedSearchQuery.isEmpty {
                        smartSuggestionStrip(suggestion)
                            .transition(JadeMotion.revealTransition(reduceMotion: reduceMotion, offsetY: -4))
                    } else if let pluginSuggestion = pluginSuggestions.first, trimmedSearchQuery.isEmpty {
                        pluginSuggestionStrip(pluginSuggestion)
                            .transition(JadeMotion.revealTransition(reduceMotion: reduceMotion, offsetY: -4))
                    }

                    if activeFilter == .all && trimmedSearchQuery.isEmpty {
                        let favorites = ToolboxToolID.allCases.filter { store.favoriteTools.contains($0) }
                        if !favorites.isEmpty {
                            workshopSection(
                                title: localize("toolbox.category.favorites"),
                                tools: favorites
                            )
                        }
                        ForEach(ToolboxWorkshopCategory.allCases) { workshop in
                            workshopSection(
                                title: localize(workshop.localizationKey),
                                tools: ToolboxToolID.tools(in: workshop)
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
                        } else {
                            if !visible.isEmpty {
                                toolGrid(tools: visible)
                            }
                            if !visiblePlugins.isEmpty {
                                pluginToolsSection(visiblePlugins)
                            }
                        }
                    }
                }
                .padding(18)
                .animation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion), value: activeFilter)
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
            JadePill(
                localize("toolbox.filter.all"),
                icon: .toolbox,
                selected: activeFilter == .all,
                height: 34,
                horizontalPadding: 11
            ) {
                withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion)) {
                    activeFilter = .all
                }
            }

            if !store.favoriteTools.isEmpty || activeFilter == .favorites {
                JadePill(
                    localize("toolbox.category.favorites"),
                    icon: .starFilled,
                    selected: activeFilter == .favorites,
                    height: 34,
                    horizontalPadding: 11
                ) {
                    withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion)) {
                        activeFilter = .favorites
                    }
                }
            }

            ForEach(ToolboxWorkshopCategory.allCases) { workshop in
                JadePill(
                    localize(workshop.localizationKey),
                    icon: workshop.jadeIcon,
                    selected: activeFilter == .workshop(workshop),
                    height: 34,
                    horizontalPadding: 11
                ) {
                    withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion)) {
                        activeFilter = .workshop(workshop)
                    }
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
                selected: true,
                height: 30,
                horizontalPadding: 12
            ) {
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
                selected: true,
                height: 30,
                horizontalPadding: 12
            ) {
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
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 196, maximum: 268), spacing: 12)],
                spacing: 12
            ) {
                ForEach(tools) { tool in
                    Button {
                        withAnimation(JadeMotion.resolve(JadeMotion.page, reduceMotion: reduceMotion)) {
                            activePluginTool = tool
                            pluginToolSnapshot = nil
                        }
                        Task { @MainActor in
                            pluginToolSnapshot = await renderPluginTool?(tool.pluginID, tool.id, [:])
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
                    .jadeHoverTrigger()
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
                        Task { @MainActor in
                            if let updated = await onPluginToolAction?(event) {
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

    private func workshopSection(title: String, tools: [ToolboxToolID]) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            JadeSectionHeader(title, showsRule: true)
            toolGrid(tools: tools)
        }
    }

    private func toolGrid(tools: [ToolboxToolID]) -> some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 196, maximum: 268), spacing: 12)],
            spacing: 12
        ) {
            ForEach(tools) { tool in
                ToolboxOverviewToolCard(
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
                JadeActionBanner(tone: .error, message: error)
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
                        ScrollView {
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
        case "toolbox.pdfMerge", "toolbox.pdfSplit", "toolbox.pdfToImages":
            "toolbox.tool.pdf.title"
        case "toolbox.batchOCR":
            "toolbox.tool.ocr.title"
        case "toolbox.aiCutout":
            "toolbox.tool.cutout.title"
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
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(JadePressableStyle(scale: 0.985))
        .onHover { isHovered = $0 }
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
            shape.strokeBorder(
                isTargeted ? JadePalette.gemMid : JadePalette.divider.opacity(0.24),
                style: StrokeStyle(lineWidth: isTargeted ? 1.8 : 1, dash: [6, 5])
            )
            .allowsHitTesting(false)
        }
        .scaleEffect(isTargeted && !reduceMotion ? 1.01 : 1.0)
        .animation(JadeMotion.resolve(JadeMotion.interactive, reduceMotion: reduceMotion), value: isTargeted)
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
                    ScrollView {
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

enum ToolboxFileDialogHelpers {
    @MainActor
    static func chooseFiles(types: [UTType], allowsMultiple: Bool, canChooseDirectories: Bool = false) -> [URL] {
        let panel = NSOpenPanel()
        if !types.isEmpty {
            panel.allowedContentTypes = types
        }
        panel.allowsMultipleSelection = allowsMultiple
        panel.canChooseFiles = true
        panel.canChooseDirectories = canChooseDirectories
        guard panel.runModal() == .OK else { return [] }
        return panel.urls
    }

    @MainActor
    static func chooseFolder() -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        return panel.runModal() == .OK ? panel.url : nil
    }

    @MainActor
    static func chooseSaveFile(defaultName: String, types: [UTType]) -> URL? {
        let panel = NSSavePanel()
        if !types.isEmpty {
            panel.allowedContentTypes = types
        }
        panel.nameFieldStringValue = defaultName
        panel.canCreateDirectories = true
        return panel.runModal() == .OK ? panel.url : nil
    }

    @MainActor
    static func saveData(_ data: Data, defaultFilename: String, allowedType: UTType) -> URL? {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [allowedType]
        panel.nameFieldStringValue = defaultFilename
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        do {
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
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
