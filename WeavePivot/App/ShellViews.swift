import AppKit
import SwiftUI
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveDesignSystem
import WeaveArchiveConvertPlugin
import WeaveCapturePlugin
import WeaveClipboardPlugin
import WeaveDeskPlugin
import WeaveFlowPlugin

enum ShellHubSidebarTab: String, CaseIterable, Hashable, Identifiable {
    case desk
    case flow
    case clipboard
    case captures
    case toolbox
    case settings

    var id: String { rawValue }

    var jadeIcon: JadeIconName {
        switch self {
        case .desk: .desk
        case .flow: .flow
        case .clipboard: .clipboard
        case .captures: .capture
        case .toolbox: .toolbox
        case .settings: .settings
        }
    }
}

struct ShellHubView: View {
    let controller: ApplicationController
    weak var chromeWindow: NSWindow?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @State private var searchFocusRequest = 0
    @State private var searchResignFocusRequest = 0
    @State private var flowSearchQuery = ""
    @State private var captureSearchQuery = ""
    @State private var toolboxSearchQuery = ""
    @State private var settingsSearchQuery = ""
    @State private var dynamicPluginSearchQueries: [String: String] = [:]
    @State private var showingPluginSearchPopover = false
    /// Non-observable direction carrier (`+1` downward, `-1` upward) read synchronously by
    /// `JadeWarmTabDeck` without triggering extra `ShellHubView.body` invalidation passes.
    @State private var navigationDirectionBox = ShellNavigationDirectionBox()

    private enum ShellHubDeckKey: Hashable {
        case builtIn(ShellHubSidebarTab)
        case dynamicPlugin(String)
    }

    private struct ShellHubDeckInvalidationToken: Equatable {
        let languageCode: String
        let accent: JadeMaterial
        let resolvedScheme: ColorScheme
        let appearance: AppearancePreferences
        let searchQuery: String
        let disabledPluginIDs: Set<String>
        let automated: Bool
        let reduceMotion: Bool
        let reduceTransparency: Bool
        let highContrast: Bool
    }

    private var currentThemeSignature: String {
        let appearanceState = controller.appearanceState
        let scheme = appearanceState.resolvedColorScheme
        return "\(scheme == .dark ? "d" : "l")|\(appearanceState.appearancePreferences.backdropStyle.rawValue)|\(appearanceState.language.rawValue)"
    }

    private var activeDeckKey: ShellHubDeckKey {
        if let dynamicID = controller.appearanceState.selectedDynamicPluginTabID {
            return .dynamicPlugin(dynamicID)
        }
        return .builtIn(activeTab)
    }

    private func searchQuery(for deckKey: ShellHubDeckKey) -> String {
        switch deckKey {
        case .builtIn(let tab): searchQuery(for: tab)
        case .dynamicPlugin(let pluginID): dynamicPluginSearchQueries[pluginID] ?? ""
        }
    }

    private func sidebarOrderIndex(forBuiltIn tab: ShellHubSidebarTab) -> Int {
        if let idx = primaryTabs.firstIndex(of: tab) {
            return idx
        }
        return primaryTabs.count + controller.pluginState.activeDeclarativeHubTabs.count
    }

    private func sidebarOrderIndex(forDynamicPluginID pluginID: String) -> Int? {
        guard let idx = controller.pluginState.activeDeclarativeHubTabs.firstIndex(where: { $0.pluginID == pluginID }) else {
            return nil
        }
        return primaryTabs.count + idx
    }

    private var currentSidebarOrderIndex: Int {
        if let dynamicID = controller.appearanceState.selectedDynamicPluginTabID,
           let idx = sidebarOrderIndex(forDynamicPluginID: dynamicID) {
            return idx
        }
        return sidebarOrderIndex(forBuiltIn: activeTab)
    }

    private func recordNavigationDirection(to targetIndex: Int) {
        let dir = JadeSharedAxisSpec.direction(from: currentSidebarOrderIndex, to: targetIndex)
        navigationDirectionBox.direction = dir
    }

    private var primaryTabs: [ShellHubSidebarTab] {
        let pluginState = controller.pluginState
        var tabs: [ShellHubSidebarTab] = [.desk]
        if pluginState.isPluginEnabled(FlowPlugin.pluginID) { tabs.append(.flow) }
        if pluginState.isPluginEnabled(ClipboardPlugin.pluginID) { tabs.append(.clipboard) }
        if pluginState.isPluginEnabled(CapturePlugin.pluginID) { tabs.append(.captures) }
        if pluginState.isPluginEnabled(ArchiveConvertPlugin.pluginID) { tabs.append(.toolbox) }
        return tabs
    }

    private var activeTab: ShellHubSidebarTab {
        let tab = controller.appearanceState.selectedHubTab
        if tab == .settings { return .settings }
        return primaryTabs.contains(tab) ? tab : .desk
    }

    private var activeSearchBinding: Binding<String> {
        if let dynamicID = controller.appearanceState.selectedDynamicPluginTabID {
            return Binding(
                get: { dynamicPluginSearchQueries[dynamicID] ?? "" },
                set: { newValue in
                    dynamicPluginSearchQueries[dynamicID] = newValue
                    controller.updateWorkspacePluginSearch(query: newValue)
                }
            )
        }
        let base: Binding<String> = switch activeTab {
        case .desk:
            Binding(
                get: { controller.deskStore.searchText },
                set: { newValue in
                    controller.deskStore.searchText = newValue
                    Task { await controller.deskStore.updateSearch(newValue) }
                }
            )
        case .flow:
            $flowSearchQuery
        case .clipboard:
            Binding(
                get: { controller.clipboardStore.searchQuery },
                set: { controller.clipboardStore.searchQuery = $0 }
            )
        case .captures:
            $captureSearchQuery
        case .toolbox:
            $toolboxSearchQuery
        case .settings:
            $settingsSearchQuery
        }
        return Binding(
            get: { base.wrappedValue },
            set: { newValue in
                base.wrappedValue = newValue
                controller.updateWorkspacePluginSearch(query: newValue)
            }
        )
    }

    private var activeSearchPrompt: String {
        if controller.appearanceState.selectedDynamicPluginTabID != nil {
            return controller.text("nav.search.placeholder")
        }
        switch activeTab {
        case .desk: return controller.text("desk.search.placeholder")
        case .flow: return controller.text("flow.search.placeholder")
        case .clipboard: return controller.text("clipboard.search.placeholder")
        case .captures: return controller.text("capture.search.placeholder")
        case .toolbox: return controller.text("toolbox.search.placeholder")
        case .settings: return controller.text("settings.search.placeholder")
        }
    }

    var body: some View {
        let appearanceState = controller.appearanceState
        let pluginState = controller.pluginState
        let runtimeState = controller.runtimeState
        let _ = appearanceState.language
        let accent = appearanceState.accentMaterial
        let appearance = appearanceState.appearancePreferences
        let isCompactSidebar = appearance.sidebarStyle == .compactIcons
        let sidebarWidth = isCompactSidebar ? JadeLayout.compactSidebarWidth : JadeLayout.sidebarWidth
        let resolvedScheme = appearanceState.resolvedColorScheme
        let disableMotion = reduceMotion || controller.suppressesMotion

        ZStack(alignment: .leading) {
            JadeWallpaper()
                .ignoresSafeArea()

            // Full-height celadon rail containing the Jade window controls and sidebar navigation.
            ZStack(alignment: .leading) {
                sidebarSurface
                    .frame(width: sidebarWidth)
                    .padding([.leading, .vertical], JadeLayout.windowInset)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .animation(
                JadeMotion.resolve(JadeMotion.page, reduceMotion: disableMotion, rhythm: appearance.motionRhythm),
                value: isCompactSidebar
            )

            HStack(spacing: 11) {
                sidebar(compact: isCompactSidebar)
                    .frame(width: sidebarWidth)
                    .padding(.top, 42)
                    .overlay(alignment: .topLeading) {
                        if let chromeWindow {
                            JadeWindowControls(window: chromeWindow, compact: isCompactSidebar, localize: controller.text)
                                .frame(width: sidebarWidth, height: 36, alignment: isCompactSidebar ? .center : .leading)
                                .padding(.leading, isCompactSidebar ? 0 : 9)
                        }
                    }
                    .animation(
                        JadeMotion.resolve(JadeMotion.page, reduceMotion: disableMotion, rhythm: appearance.motionRhythm),
                        value: isCompactSidebar
                    )
                VStack(spacing: 8) {
                    workspaceTopBar(accent: accent, colorScheme: resolvedScheme)
                        .zIndex(3)
                    if pluginState.isSafeModeActive {
                        JadeActionBanner(
                            tone: .warning,
                            message: appearanceState.text("safemode.banner.notice")
                        )
                    }
                    if runtimeState.isStorageDegraded {
                        JadeActionBanner(
                            tone: .warning,
                            message: appearanceState.text("storage.fallback.memoryOnlyNotice")
                        )
                    }
                    let deckKey = activeDeckKey
                    let prewarmDeckKeys: [ShellHubDeckKey] = [.desk, .clipboard, .captures]
                        .filter { primaryTabs.contains($0) }
                        .map { .builtIn($0) }
                        .filter { $0 != deckKey }
                    let deckToken = ShellHubDeckInvalidationToken(
                        languageCode: appearanceState.language.rawValue,
                        accent: accent,
                        resolvedScheme: resolvedScheme,
                        appearance: appearance,
                        searchQuery: searchQuery(for: deckKey),
                        disabledPluginIDs: pluginState.disabledPluginIDs,
                        automated: controller.automated,
                        reduceMotion: disableMotion,
                        reduceTransparency: reduceTransparency,
                        highContrast: colorSchemeContrast == .increased
                    )
                    JadeWarmTabDeck(
                        activeKey: deckKey,
                        direction: navigationDirectionBox.direction,
                        evictionSignature: currentThemeSignature,
                        invalidationToken: deckToken,
                        rhythm: appearance.motionRhythm,
                        disableMotion: disableMotion,
                        maxCachedSlots: 6,
                        prewarmKeys: prewarmDeckKeys
                    ) { key in
                        Group {
                            switch key {
                            case .builtIn(let tab):
                                ShellWarmTabSlot(
                                    tab: tab,
                                    controller: controller,
                                    languageCode: appearanceState.language.rawValue,
                                    searchQuery: searchQuery(for: tab),
                                    disabledPluginIDs: pluginState.disabledPluginIDs
                                )
                            case .dynamicPlugin(let dynamicPluginID):
                                DynamicPluginHubPane(
                                    controller: controller,
                                    pluginID: dynamicPluginID,
                                    searchQuery: dynamicPluginSearchQueries[dynamicPluginID] ?? ""
                                )
                            }
                        }
                        .foregroundStyle(JadePalette.ink)
                        .tint(accent.resolvedSpec(for: resolvedScheme).body)
                        .environment(\.jadeAccentMaterial, accent)
                        .environment(\.jadeAppearance, appearance)
                        .environment(\.jadeTypography, JadeTypographyScale(preferences: appearance))
                        .environment(\.jadeLanguage, appearanceState.language)
                        .environment(\.colorScheme, resolvedScheme)
                        .fontDesign(appearance.fontStyle.swiftUIDesign)
                        .disabled(controller.automated)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(JadeLayout.windowInset)
            .ignoresSafeArea(.container, edges: .top)
        }
        .background {
            HStack {
                Button(appearanceState.text("nav.search.placeholder")) {
                    searchFocusRequest += 1
                }
                .keyboardShortcut("f", modifiers: .command)
                Button(appearanceState.text("nav.search.placeholder")) {
                    searchFocusRequest += 1
                }
                .keyboardShortcut("k", modifiers: .command)
                Button(appearanceState.text("settings.title")) {
                    controller.pendingSettingsLaunchSource = controller.makeHubSettingsLaunchSource()
                    controller.apply(.openSettings)
                }
                .keyboardShortcut(",", modifiers: .command)
            }
            .opacity(0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .foregroundStyle(JadePalette.ink)
        .tint(accent.resolvedSpec(for: resolvedScheme).body)
        .environment(\.jadeAccentMaterial, accent)
        .environment(\.jadeAppearance, appearance)
        .environment(\.jadeTypography, JadeTypographyScale(preferences: appearance))
        .environment(\.jadeLanguage, appearanceState.language)
        .environment(\.colorScheme, resolvedScheme)
        .fontDesign(appearance.fontStyle.swiftUIDesign)
        .onChange(of: pluginState.disabledPluginIDs) { _, _ in
            if appearanceState.selectedHubTab != .settings && !primaryTabs.contains(appearanceState.selectedHubTab) {
                appearanceState.selectedHubTab = .desk
            }
        }
        .onChange(of: activeTab) { oldTab, newTab in
            let dir = JadeSharedAxisSpec.direction(
                from: sidebarOrderIndex(forBuiltIn: oldTab),
                to: sidebarOrderIndex(forBuiltIn: newTab)
            )
            navigationDirectionBox.direction = dir
            showingPluginSearchPopover = false
            controller.invalidateWorkspacePluginSearch()
            if NSApp?.keyWindow?.firstResponder is NSTextView {
                searchResignFocusRequest += 1
            }
        }
        .onChange(of: appearanceState.selectedDynamicPluginTabID) { oldID, newID in
            let fromIndex = oldID.flatMap { sidebarOrderIndex(forDynamicPluginID: $0) }
                ?? sidebarOrderIndex(forBuiltIn: activeTab)
            let toIndex = newID.flatMap { sidebarOrderIndex(forDynamicPluginID: $0) }
                ?? sidebarOrderIndex(forBuiltIn: activeTab)
            let dir = JadeSharedAxisSpec.direction(from: fromIndex, to: toIndex)
            navigationDirectionBox.direction = dir
            showingPluginSearchPopover = false
            controller.invalidateWorkspacePluginSearch()
            if NSApp?.keyWindow?.firstResponder is NSTextView {
                searchResignFocusRequest += 1
            }
        }
        .task(id: "\(resolvedScheme == .dark ? "d" : "l")|\(accent.rawValue)") {
            guard !controller.automated else { return }
            try? await Task.sleep(for: .milliseconds(700), tolerance: .milliseconds(80))
            guard !Task.isCancelled else { return }
            let coreWorkspaceIcons: [JadeIconName] = [
                .pin, .pinFilled, .copy, .trash, .search, .list, .grid, .sortOrder,
                .plus, .clipboard, .capture, .scrollCapture, .screenRecord, .pinOnScreen,
                .export, .saveToDesk, .document, .image, .text, .link, .files, .video
            ]
            JadeIconPrewarmer.prewarm(
                icons: coreWorkspaceIcons,
                size: 22,
                style: .duoJade,
                accentMaterial: accent,
                useSemanticMaterial: false,
                colorScheme: resolvedScheme
            )
        }
        .disabled(controller.automated)
    }

    /// The leading region moves the window without covering the workspace actions.
    private func workspaceTopBar(accent: JadeMaterial, colorScheme: ColorScheme) -> some View {
        HStack(spacing: 10) {
            JadeWindowDragRegion()

            ShellWorkspaceTopBarActions(
                controller: controller,
                accent: accent,
                colorScheme: colorScheme
            )

            ShellWorkspaceSearchField(
                prompt: activeSearchPrompt,
                clearLabel: controller.text("component.search.clear"),
                text: activeSearchBinding,
                focusRequest: searchFocusRequest,
                resignFocusRequest: searchResignFocusRequest
            )
            .frame(width: 268, height: 36)
            .onChange(of: controller.pluginState.workspacePluginSearchResults) { _, results in
                showingPluginSearchPopover = !results.isEmpty && !activeSearchBinding.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
            .jadePopover(isPresented: $showingPluginSearchPopover, edge: .bottom) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(controller.text("search.plugins.sectionTitle"))
                        .font(JadeTypography.captionMedium)
                        .foregroundStyle(JadePalette.muted)
                        .padding(.horizontal, 8)
                        .padding(.top, 4)

                    ForEach(controller.pluginState.workspacePluginSearchResults.prefix(8)) { hit in
                        JadeSelectableRow(
                            hit.title,
                            selected: false,
                            height: 32,
                            radius: 9,
                            fontSize: 13.5,
                            horizontalPadding: 8,
                            spacing: 8
                        ) {
                            showingPluginSearchPopover = false
                            controller.openPluginSearchResult(hit)
                        } leading: {
                            JadeIcon(
                                name: JadeIconName.resolve(hit.iconName, fallback: .plugins),
                                size: 15,
                                style: .duoJade,
                                useSemanticMaterial: true
                            )
                        } trailing: {
                            if let label = hit.categoryLabel {
                                JadeTagPill(title: label, material: .blueWater, emphasis: .soft)
                            }
                        }
                    }
                }
                .padding(8)
                .frame(minWidth: 260, maxWidth: 320)
            }
        }
        .frame(height: 38)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("workspace-custom-topbar")
    }

    private var sidebarSurface: some View {
        Color.clear
            .jadeSurface(.floatingGlass, radius: 23, skipTopLeftCornerFiligree: true)
    }

    private func sidebar(compact: Bool) -> some View {
        VStack(spacing: 6) {
            VStack(spacing: 4) {
                JadeBrandMark()
                    .frame(width: compact ? 38 : 54, height: compact ? 38 : 54)
                if !compact {
                    VStack(spacing: -2) {
                        Image("brand-weavepivot-wordmark-zh")
                            .renderingMode(.template)
                            .resizable()
                            .scaledToFit()
                            .frame(height: 29)
                            .foregroundStyle(JadePalette.ink)
                        Image("brand-weavepivot-wordmark-en")
                            .renderingMode(.template)
                            .resizable()
                            .scaledToFit()
                            .frame(height: 17.5)
                            .foregroundStyle(JadePalette.ink)
                    }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(controller.text("app.name"))
            .padding(.top, compact ? 6 : 2)
            .padding(.bottom, compact ? 10 : 12)

            ForEach(primaryTabs) { tab in
                sidebarNavButton(tab, compact: compact)
            }

            if !controller.pluginState.activeDeclarativeHubTabs.isEmpty {
                JadeDivider(opacity: 0.22)
                    .padding(.vertical, 3)
                    .padding(.horizontal, 4)
                ForEach(controller.pluginState.activeDeclarativeHubTabs, id: \.pluginID) { entry in
                    dynamicPluginSidebarButton(pluginID: entry.pluginID, descriptor: entry.descriptor, compact: compact)
                }
            }

            Spacer(minLength: 0)

            sidebarNavButton(.settings, compact: compact)
                .jadeWindowPortalAnchor(id: "hub.sidebar.settings", cornerRadius: 12)
                .padding(.bottom, 10)
        }
        .padding(.horizontal, compact ? 8 : 10)
        .frame(maxHeight: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(controller.text("nav.sidebar.label"))
        .accessibilityIdentifier("workspace-sidebar")
    }

    private func dynamicPluginSidebarButton(pluginID: String, descriptor: HubSidebarDescriptor, compact: Bool) -> some View {
        let selected = controller.appearanceState.selectedDynamicPluginTabID == pluginID
        let title = controller.localizedPluginText(descriptor.titleKey, pluginID: pluginID)
        let icon = JadeIconName.resolve(descriptor.iconName, fallback: .plugins)
        return ShellSidebarNavItem(
            title: title,
            icon: icon,
            count: nil,
            selected: selected,
            compact: compact
        ) {
            if let targetIndex = sidebarOrderIndex(forDynamicPluginID: pluginID) {
                recordNavigationDirection(to: targetIndex)
            }
            controller.appearanceState.selectedDynamicPluginTabID = pluginID
        }
        .accessibilityIdentifier("page-plugin-\(pluginID)")
    }

    private func sidebarNavButton(_ tab: ShellHubSidebarTab, compact: Bool) -> some View {
        let selected = controller.appearanceState.selectedDynamicPluginTabID == nil && activeTab == tab
        let title = tabTitle(for: tab)

        return ShellSidebarNavItem(
            title: title,
            icon: tab.jadeIcon,
            count: nil,
            selected: selected,
            compact: compact
        ) {
            recordNavigationDirection(to: sidebarOrderIndex(forBuiltIn: tab))
            controller.appearanceState.selectedDynamicPluginTabID = nil
            controller.appearanceState.selectedHubTab = tab
        }
        .accessibilityIdentifier("page-\(tab.rawValue)")
    }

    private func tabTitle(for tab: ShellHubSidebarTab) -> String {
        switch tab {
        case .desk: controller.text("island.action.desk")
        case .flow: controller.text("flow.sidebar.title")
        case .clipboard: controller.text("island.action.clipboard")
        case .captures: controller.text("capture.sidebar.title")
        case .toolbox: controller.text("toolbox.sidebar.title")
        case .settings: controller.text("settings.title").replacingOccurrences(of: "…", with: "")
        }
    }

    private func searchQuery(for tab: ShellHubSidebarTab) -> String {
        switch tab {
        case .desk, .clipboard: ""
        case .flow: flowSearchQuery
        case .captures: captureSearchQuery
        case .toolbox: toolboxSearchQuery
        case .settings: settingsSearchQuery
        }
    }
}

/// Non-observable direction carrier (`+1` downward, `-1` upward) shared by `JadeWarmTabDeck`
/// so tab direction updates never trigger extra `ShellHubView.body` invalidation passes.
@MainActor
private final class ShellNavigationDirectionBox {
    var direction: Int = 1
}

/// Equatable boundary for each built-in Hub detail pane inside `JadeWarmTabDeck`.
private struct ShellWarmTabSlot: View, Equatable {
    let tab: ShellHubSidebarTab
    let controller: ApplicationController
    let languageCode: String
    let searchQuery: String
    let disabledPluginIDs: Set<String>

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.tab == rhs.tab &&
        lhs.controller === rhs.controller &&
        lhs.languageCode == rhs.languageCode &&
        lhs.searchQuery == rhs.searchQuery &&
        lhs.disabledPluginIDs == rhs.disabledPluginIDs
    }

    var body: some View {
        switch tab {
        case .desk:
            DeskHubView(
                store: controller.deskStore,
                localize: { key in controller.localizedPluginText(key) },
                matchingFlowsForAssets: controller.isPluginEnabled(FlowPlugin.pluginID)
                    ? { @MainActor assets in controller.matchingFlows(for: assets) }
                    : nil,
                onSendOrderedAssetsToFlow: controller.isPluginEnabled(FlowPlugin.pluginID)
                    ? { @MainActor ids in controller.sendOrderedSelectionToFlow(ids, from: .deskResident) }
                    : nil,
                onRunFlowForOrderedAssets: controller.isPluginEnabled(FlowPlugin.pluginID)
                    ? { @MainActor workflowID, ids in controller.runFlowDirectly(workflowID: workflowID, orderedAssetIDs: ids, scope: .deskResident) }
                    : nil,
                onRunRuleSuggestion: { @MainActor suggestion in
                    controller.acceptFlowRuleSuggestion(suggestion)
                },
                onDisableRuleSuggestions: { @MainActor in
                    controller.disableAutoRuleSuggestions()
                },
                onStartCapture: controller.isPluginEnabled(CapturePlugin.pluginID)
                    ? { @MainActor in controller.captureRegion(nil) }
                    : nil,
                onOpenAssetWindow: { controller.openDeskAssetWindow($0) },
                openAssetWindowIDs: {
                    controller.assetWindows.portalAssetIDs(in: .deskResident, repository: controller.deskStore.repository)
                },
                pluginContextActions: { @MainActor asset in
                    controller.deskContextActions(for: asset)
                },
                onExecutePluginContextAction: { @MainActor pluginID, actionID, assets in
                    controller.executeDeskPluginContextAction(pluginID: pluginID, actionID: actionID, assets: assets)
                },
                pluginSuggestions: controller.pluginState.deskPluginSuggestions,
                onExecutePluginSuggestion: { @MainActor suggestion in
                    controller.executePluginContextSuggestion(suggestion)
                }
            )
            .environment(\.deskRunResultsPresentation, controller.deskRunResults)
        case .flow:
            FlowHubView(
                runner: controller.flowRunner,
                orchestrator: controller.workflowOrchestrator,
                searchQuery: searchQuery,
                initialWorkspaceMode: controller.flowWorkspaceMode,
                onWorkspaceModeChanged: { mode in
                    controller.setFlowWorkspaceMode(mode)
                },
                activePluginIDs: Set(controller.pluginState.pluginSnapshots.filter(\.state.isActive).map(\.id)),
                disabledPluginIDs: Set(controller.pluginState.pluginSnapshots.filter { !$0.state.isActive }.map(\.id)),
                pluginCapabilitiesByID: Dictionary(
                    uniqueKeysWithValues: controller.pluginState.pluginSnapshots.map { ($0.id, Array($0.manifest.allDeclaredCapabilities)) }
                ),
                localize: { key in controller.localizedPluginText(key) },
                onCopyText: { text in
                    controller.writeSuppressedTextToPasteboard(text)
                },
                onCopyImage: { data in
                    controller.copyFlowOutputImageData(data)
                },
                onPinImage: { data in
                    controller.pinFlowOutputImageData(data)
                },
                onPickDeskAssets: {
                    controller.deskStore.items
                },
                onOpenShortcutSettings: {
                    controller.openShortcutSettings()
                },
                onOpenPluginSettings: {
                    controller.openPluginsSettings(nil)
                },
                shortcutDisplayForWorkflow: { workflowID in
                    controller.shortcutDisplayString(forWorkflowID: workflowID)
                },
                onShowToast: { message, isError in
                    controller.showFlowToast(message, isError: isError)
                },
                onOpenDeskRun: controller.isPluginEnabled(DeskPlugin.pluginID)
                    ? { @MainActor in controller.openDeskRunResult($0) }
                    : nil,
                workspaceProfileOptions:
                    WorkspaceProfile.allCases
                        .filter { $0 != .allRound }
                        .map { FlowWorkspaceProfileOption(id: $0.rawValue, title: controller.text($0.localizationKey)) }
                    + controller.pluginState.customWorkspaceProfiles.map {
                        FlowWorkspaceProfileOption(id: $0.id.uuidString, title: $0.name)
                    }
            )
        case .clipboard:
            ClipboardHubView(
                store: controller.clipboardStore,
                onSendToFlow: controller.isPluginEnabled(FlowPlugin.pluginID)
                    ? { @MainActor ids in controller.sendSelectionToFlow(ids, from: .clipboardHistory) }
                    : nil,
                matchingFlowsForAssets: controller.isPluginEnabled(FlowPlugin.pluginID)
                    ? { @MainActor assets in controller.matchingFlows(for: assets) }
                    : nil,
                onRunFlowForAssets: controller.isPluginEnabled(FlowPlugin.pluginID)
                    ? { @MainActor workflowID, ids in controller.runFlowDirectly(workflowID: workflowID, assetIDs: ids, scope: .clipboardHistory) }
                    : nil,
                onExcludeSource: { bundleID in controller.excludeClipboardSource(bundleID) },
                onOpenAssetWindow: { controller.openClipboardAssetWindow($0) },
                openAssetWindowIDs: {
                    controller.assetWindows.portalAssetIDs(
                        in: .clipboardHistory,
                        repository: controller.clipboardStore.repository
                    )
                }
            ) { key in
                controller.text(key)
            }
        case .captures:
            CaptureHubView(
                deskStore: controller.deskStore,
                permissionState: controller.captureCoordinator.permissionState,
                searchQuery: searchQuery,
                localize: { key in controller.text(key) },
                onStartCapture: { controller.captureRegion(nil) },
                onStartScrollingCapture: { controller.captureScrolling(nil) },
                onStartQuickRecording: { options in
                    guard !controller.automated, controller.isPluginEnabled(CapturePlugin.pluginID) else { return }
                    _ = controller.captureCoordinator.beginQuickRecording(options: options)
                },
                quickRecordingShortcut: controller.captureCoordinator.quickRecordingShortcut(),
                onReopenLastPin: { _ = controller.captureCoordinator.reopenLastClosedPin() },
                onOpenPermissionSettings: { controller.captureCoordinator.openPermissionSettings() },
                onPinAsset: { asset in
                    Task { @MainActor in
                        await controller.captureCoordinator.pinAssetToScreen(asset)
                    }
                },
                onPinDiffComparison: { before, after in
                    controller.captureCoordinator.pinDiffComparison(before: before, after: after)
                },
                onExportDiffGIF: { before, after, style in
                    await controller.captureCoordinator.exportDiffGIFToDesk(before: before, after: after, style: style)
                },
                lastRecordingResult: controller.captureCoordinator.lastRecordingResult,
                onTrimLastRecording: { range in
                    await controller.captureCoordinator.trimLastRecording(range: range)
                },
                onLoadRecordingVideo: { assetID in
                    await controller.captureCoordinator.recordingVideoURL(for: assetID)
                },
                onTrimRecordingVideo: { assetID, range in
                    await controller.captureCoordinator.trimRecordingVideo(assetID: assetID, range: range)
                },
                requestedSelectionID: controller.appearanceState.requestedCaptureSelectionID,
                onClearRequestedSelection: { controller.appearanceState.requestedCaptureSelectionID = nil },
                onExtractText: { asset in
                    Task { @MainActor in
                        _ = await controller.captureCoordinator.extractText(from: asset)
                    }
                },
                onSmartRedactScan: { image in
                    await controller.captureCoordinator.smartRedactCandidates(for: image)
                },
                onAnalyzeVision: { image in
                    await controller.captureCoordinator.analyzeVisionIntelligence(for: image)
                },
                onForegroundCutout: { image, sourceBundleID in
                    await controller.captureCoordinator.extractForegroundSubjectToDesk(from: image, sourceBundleID: sourceBundleID)
                },
                onLoadProject: { asset in
                    await controller.captureCoordinator.loadEditableProject(for: asset)
                },
                onSaveProject: { asset, originalImage, document in
                    await controller.captureCoordinator.saveEditableProject(
                        for: asset,
                        originalImage: originalImage,
                        document: document
                    )
                },
                onRevertProject: { asset in
                    await controller.captureCoordinator.revertAssetToOriginal(asset)
                },
                onExportProject: { _, originalImage, document in
                    await controller.captureCoordinator.exportRenderedCapture(
                        originalImage: originalImage,
                        document: document,
                        options: controller.captureCoordinator.outputOptions
                    )
                },
                onCollectToDesk: { asset in
                    await controller.collectCaptureAssetToDesk(asset)
                },
                onSendToFlow: controller.isPluginEnabled(FlowPlugin.pluginID)
                    ? { @MainActor asset in
                        let scope: RetentionScope = asset.scopes.contains(.deskResident) ? .deskResident : .captureHistory
                        controller.sendSelectionToFlow([asset.id], from: scope)
                    }
                    : nil,
                matchingFlowsForAsset: controller.isPluginEnabled(FlowPlugin.pluginID)
                    ? { @MainActor asset in controller.matchingFlows(for: [asset]) }
                    : nil,
                onRunFlowForAsset: controller.isPluginEnabled(FlowPlugin.pluginID)
                    ? { @MainActor workflowID, asset in
                        let scope: RetentionScope = asset.scopes.contains(.deskResident) ? .deskResident : .captureHistory
                        controller.runFlowDirectly(workflowID: workflowID, assetIDs: [asset.id], scope: scope)
                    }
                    : nil
            )
        case .toolbox:
            ToolboxHubView(
                store: controller.archiveConvertStore,
                searchQuery: searchQuery,
                bridge: controller.makeToolboxHostBridge(),
                localize: { key in controller.localizedPluginText(key) },
                pluginTools: controller.pluginState.activeToolboxTools,
                renderPluginTool: { @MainActor pluginID, toolID, values in
                    await controller.renderToolboxPluginTool(pluginID: pluginID, toolID: toolID, fieldValues: values)
                },
                onPluginToolAction: { @MainActor event in
                    await controller.handleToolboxPluginAction(event)
                },
                pluginSuggestions: controller.pluginState.toolboxPluginSuggestions,
                onExecutePluginSuggestion: { @MainActor suggestion in
                    controller.executePluginContextSuggestion(suggestion)
                }
            )
        case .settings:
            ShellSettingsView(
                controller: controller,
                standaloneWindow: false,
                searchQuery: searchQuery
            )
        }
    }
}

/// Isolated top-right Hub action cluster (Mist veil, Workspace Profiles, Theme Mode).
/// Owning popover & Mist state here ensures clicking any of the 3 buttons never invalidates `ShellHubView.body`.
private struct ShellWorkspaceTopBarActions: View {
    let controller: ApplicationController
    let accent: JadeMaterial
    let colorScheme: ColorScheme

    @State private var showingProfileMenu = false
    @State private var showingThemeMenu = false

    var body: some View {
        JadeIconGroup {
            JadeIconButton(
                icon: .mistVeil,
                title: controller.text("island.action.mist"),
                selected: controller.clipboardStore.mistEnabled,
                size: 32,
                standAlone: false,
                tooltipPlacement: .bottom
            ) {
                if showingProfileMenu { showingProfileMenu = false }
                if showingThemeMenu { showingThemeMenu = false }
                controller.setMistEnabled(!controller.clipboardStore.mistEnabled)
            }

            JadeIconButton(
                icon: .workspaceProfiles,
                title: controller.text("settings.plugins.profilesSection"),
                selected: showingProfileMenu,
                size: 32,
                standAlone: false,
                tooltipPlacement: .bottom
            ) {
                if showingThemeMenu { showingThemeMenu = false }
                showingProfileMenu.toggle()
            }
            .jadePopover(isPresented: $showingProfileMenu, edge: .bottom) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(controller.text("settings.plugins.profilesSection"))
                        .font(JadeTypography.captionMedium)
                        .foregroundStyle(JadePalette.muted)
                        .padding(.horizontal, 8)
                        .padding(.top, 4)

                    ForEach(WorkspaceProfile.allCases) { profile in
                        let selected = controller.pluginState.activeWorkspaceProfile == profile && controller.pluginState.activeCustomProfileID == nil
                        JadeSelectableRow(
                            controller.text(profile.localizationKey),
                            selected: selected,
                            height: 30,
                            radius: 9,
                            fontSize: 14,
                            horizontalPadding: 8,
                            spacing: 8
                        ) {
                            showingProfileMenu = false
                            Task { @MainActor in await controller.applyWorkspaceProfile(profile) }
                        } leading: {
                            JadeIcon(
                                name: .check,
                                size: 13,
                                style: .engraved,
                                monochromeColor: accent.resolvedSoftSelectionSpec(for: colorScheme).foreground
                            )
                            .opacity(selected ? 1 : 0)
                            .frame(width: 15)
                        }
                    }

                    if !controller.pluginState.customWorkspaceProfiles.isEmpty {
                        JadeDivider(opacity: 0.22)
                            .padding(.vertical, 3)
                        ForEach(controller.pluginState.customWorkspaceProfiles) { custom in
                            let selected = controller.pluginState.activeCustomProfileID == custom.id
                            JadeSelectableRow(
                                custom.name,
                                selected: selected,
                                height: 30,
                                radius: 9,
                                fontSize: 14,
                                horizontalPadding: 8,
                                spacing: 8
                            ) {
                                showingProfileMenu = false
                                Task { @MainActor in await controller.applyCustomWorkspaceProfile(custom) }
                            } leading: {
                                JadeIcon(
                                    name: .check,
                                    size: 13,
                                    style: .engraved,
                                    monochromeColor: accent.resolvedSoftSelectionSpec(for: colorScheme).foreground
                                )
                                .opacity(selected ? 1 : 0)
                                .frame(width: 15)
                            }
                        }
                    }
                }
                .padding(8)
                .frame(minWidth: 184)
            }

            JadeIconButton(
                icon: .palette,
                title: controller.text("nav.appearance.themeMode"),
                selected: showingThemeMenu,
                size: 32,
                standAlone: false,
                tooltipPlacement: .bottom
            ) {
                if showingProfileMenu { showingProfileMenu = false }
                showingThemeMenu.toggle()
            }
            .jadePopover(isPresented: $showingThemeMenu, edge: .bottom) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(controller.text("nav.appearance.themeMode"))
                        .font(JadeTypography.captionMedium)
                        .foregroundStyle(JadePalette.muted)
                        .padding(.horizontal, 8)
                        .padding(.top, 4)

                    ForEach(AppearanceThemeMode.allCases) { mode in
                        let selected = controller.appearanceState.appearancePreferences.themeMode == mode
                        let title: String = switch mode {
                        case .celadonLight: controller.text("settings.appearance.theme.celadonLight")
                        case .obsidianDark: controller.text("settings.appearance.theme.obsidianDark")
                        case .system: controller.text("settings.appearance.theme.system")
                        }
                        JadeSelectableRow(
                            title,
                            selected: selected,
                            height: 30,
                            radius: 9,
                            fontSize: 14,
                            horizontalPadding: 8,
                            spacing: 8
                        ) {
                            showingThemeMenu = false
                            controller.updateAppearance { $0.themeMode = mode }
                        } leading: {
                            JadeIcon(
                                name: .check,
                                size: 13,
                                style: .engraved,
                                monochromeColor: accent.resolvedSoftSelectionSpec(for: colorScheme).foreground
                            )
                            .opacity(selected ? 1 : 0)
                            .frame(width: 15)
                        } trailing: {
                            Group {
                                switch mode {
                                case .celadonLight:
                                    Circle().fill(Color(red: 0.78, green: 0.94, blue: 0.87))
                                case .obsidianDark:
                                    Circle().fill(Color(red: 0.08, green: 0.16, blue: 0.14))
                                case .system:
                                    HStack(spacing: 0) {
                                        Rectangle().fill(Color(red: 0.78, green: 0.94, blue: 0.87))
                                        Rectangle().fill(Color(red: 0.08, green: 0.16, blue: 0.14))
                                    }
                                    .clipShape(Circle())
                                }
                            }
                            .overlay {
                                Circle()
                                    .strokeBorder(JadePalette.deep.opacity(0.32), lineWidth: 0.8)
                            }
                            .frame(width: 12, height: 12)
                        }
                    }
                }
                .padding(8)
                .frame(minWidth: 184)
            }
        }
    }
}

private struct ShellSidebarNavItem: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    let title: String
    let icon: JadeIconName
    let count: Int?
    let selected: Bool
    var compact: Bool = false
    let action: () -> Void

    var body: some View {
        let isDark = colorScheme == .dark
        let selectedInk = accentMaterial.resolvedSoftSelectionSpec(for: colorScheme).foreground
        let button = Button(action: action) {
            Group {
                if compact {
                    JadeIcon(
                        name: icon,
                        size: 25,
                        style: selected ? .relief : .duoJade
                    )
                    .frame(width: 48, height: 44)
                } else {
                    HStack(spacing: 10) {
                        JadeIcon(
                            name: icon,
                            size: 27,
                            style: selected ? .relief : .duoJade
                        )
                        .frame(width: 29)

                        Text(title)
                            .font(selected ? JadeTypography.navItemSelected : JadeTypography.navItem)
                            .lineLimit(1)
                            .minimumScaleFactor(0.84)

                        Spacer(minLength: 2)

                        if let count {
                            JadeBadge(count: count, style: selected ? .selected : .subtle, compact: true)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 11)
                    .frame(height: 47)
                }
            }
            .environment(\.jadeIconHovered, isHovered)
            .environment(\.jadeIconSuppressLocalHover, true)
            .foregroundStyle(selected ? selectedInk : JadePalette.ink)
            .background {
                if selected {
                    JadeSelectionLozenge(radius: compact ? 14 : 15, hovered: isHovered)
                } else if isHovered {
                    RoundedRectangle(cornerRadius: compact ? 14 : 15, style: .continuous)
                        .fill(.white.opacity(isDark ? 0.09 : 0.38))
                        .overlay {
                            RoundedRectangle(cornerRadius: compact ? 14 : 15, style: .continuous)
                                .strokeBorder(.white.opacity(isDark ? 0.16 : 0.58), lineWidth: 0.8)
                        }
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: compact ? 14 : 15, style: .continuous))
        }
        .buttonStyle(JadePressableStyle(scale: 0.98))
        .onHover { JadeScrollActivity.shared.applyHover($0, to: &isHovered) }
        .animation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion), value: isHovered)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])

        if compact {
            button.jadeTooltip(title, placement: .automatic)
        } else {
            button
        }
    }
}

/// Hosts any dynamically registered `HubDeclarativeViewProviding` plugin page inside the main Hub shell (`ADR-016`, `ADR-022`).
private struct DynamicPluginHubPane: View {
    let controller: ApplicationController
    let pluginID: String
    let searchQuery: String

    @State private var snapshot: JadeDeclarativeViewSnapshot?

    private var title: String {
        if let title = snapshot?.title, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return controller.localizedPluginText(title, pluginID: pluginID)
        }
        if let manifest = controller.pluginSettingsManifest(for: pluginID) {
            return controller.localizedPluginText(manifest.displayNameKey, pluginID: pluginID)
        }
        return controller.text("settings.tab.plugins")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                JadeGlyph(
                    snapshot.map { JadeIconName.resolve($0.iconName, fallback: .plugins) } ?? .plugins,
                    size: 38
                )
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(JadeTypography.panelTitle)
                        .accessibilityAddTraits(.isHeader)
                    if let subtitle = snapshot?.subtitle {
                        Text(controller.localizedPluginText(subtitle, pluginID: pluginID))
                            .font(JadeTypography.caption)
                            .foregroundStyle(JadePalette.secondaryInk)
                    }
                }
                Spacer(minLength: 8)
                if let autoRefresh = controller.pluginAutoRefreshSettingFields(for: pluginID) {
                    let autoEnabled = controller.isPluginAutoRefreshEnabled(for: pluginID)
                    HStack(spacing: 10) {
                        HStack(spacing: 6) {
                            Text(controller.localizedPluginText(autoRefresh.toggle.titleKey, pluginID: pluginID))
                                .font(JadeTypography.captionMedium)
                                .foregroundStyle(JadePalette.secondaryInk)
                                .lineLimit(1)
                            Toggle(
                                controller.localizedPluginText(autoRefresh.toggle.titleKey, pluginID: pluginID),
                                isOn: Binding(
                                    get: { controller.isPluginAutoRefreshEnabled(for: pluginID) },
                                    set: { next in
                                        controller.setPluginAutoRefresh(enabled: next, pluginID: pluginID)
                                    }
                                )
                            )
                            .toggleStyle(.jadeSwitch)
                            .labelsHidden()
                        }

                        if autoEnabled, let intervalField = autoRefresh.interval,
                           let options = intervalDropdownOptions(for: intervalField) {
                            let currentMinutes = "\(controller.pluginAutoRefreshIntervalMinutes(for: pluginID))"
                            let optionTitles = options.map { controller.localizedPluginText($0.titleKey, pluginID: pluginID) }
                            let currentIndex = options.firstIndex(where: { $0.id == currentMinutes }) ?? 0
                            let currentTitle = optionTitles.indices.contains(currentIndex) ? optionTitles[currentIndex] : (optionTitles.first ?? "")
                            JadeDropdown(
                                label: controller.localizedPluginText(intervalField.titleKey, pluginID: pluginID),
                                value: Binding(
                                    get: { currentTitle },
                                    set: { picked in
                                        if let idx = optionTitles.firstIndex(of: picked),
                                           options.indices.contains(idx),
                                           let minutes = Int(options[idx].id) {
                                            controller.setPluginAutoRefresh(
                                                enabled: true,
                                                intervalMinutes: minutes,
                                                pluginID: pluginID
                                            )
                                        }
                                    }
                                ),
                                options: optionTitles,
                                height: 28,
                                radius: 14,
                                fontSize: 12.5,
                                maxWidth: 108
                            )
                        }
                    }
                }
                if controller.pluginSettingsDescriptor(for: pluginID) != nil {
                    JadeIconButton(
                        icon: .settings,
                        title: controller.text("nav.plugin.openSettings"),
                        size: 30
                    ) {
                        controller.openPluginSettings(pluginID: pluginID)
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 14)
            .padding(.bottom, 10)

            JadeDivider(opacity: 0.22)
                .padding(.horizontal, 16)

            ScrollView {
                if let snapshot {
                    JadeDeclarativeViewRenderer(
                        pluginID: pluginID,
                        surfaceID: "hub",
                        snapshot: snapshot,
                        resolveText: { controller.localizedPluginText($0, pluginID: pluginID) }
                    ) { event in
                        Task { @MainActor in
                            if let next = await controller.handleDeclarativeHubAction(event) {
                                self.snapshot = next
                            }
                        }
                    }
                    .padding(18)
                } else {
                    Text(controller.text("toolbox.plugin.loading"))
                        .font(JadeTypography.caption)
                        .foregroundStyle(JadePalette.muted)
                        .frame(maxWidth: .infinity, minHeight: 160)
                }
            }
            .scrollIndicators(.hidden)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .jadeSurface(.shell, radius: 21)
        .task(id: "\(pluginID)::\(searchQuery)::\(controller.pluginSettingsRevision)::\(controller.pluginNetworkRevision)::\(controller.pluginAutoRefreshRevision)") {
            snapshot = await controller.renderDeclarativeHubView(pluginID: pluginID, searchQuery: searchQuery)
        }
    }

    private func intervalDropdownOptions(for field: PluginSettingField) -> [PluginSettingOption]? {
        switch field.control {
        case .dropdown(let options, _), .segmented(let options, _):
            return options.isEmpty ? nil : options
        default:
            return nil
        }
    }
}
