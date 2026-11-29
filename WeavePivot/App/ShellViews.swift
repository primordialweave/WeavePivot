import AppKit
import SwiftUI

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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var sidebarSelectionNamespace
    @State private var showingProfileMenu = false
    @State private var showingAboutPopover = false
    @State private var searchFocusRequest = 0

    private var primaryTabs: [ShellHubSidebarTab] {
        var tabs: [ShellHubSidebarTab] = [.desk]
        if controller.isPluginEnabled(FlowPlugin.pluginID) { tabs.append(.flow) }
        if controller.isPluginEnabled(ClipboardPlugin.pluginID) { tabs.append(.clipboard) }
        if controller.isPluginEnabled(CapturePlugin.pluginID) { tabs.append(.captures) }
        if controller.isPluginEnabled(ArchiveConvertPlugin.pluginID) { tabs.append(.toolbox) }
        return tabs
    }

    private var activeTab: ShellHubSidebarTab {
        if controller.selectedHubTab == .settings { return .settings }
        return primaryTabs.contains(controller.selectedHubTab) ? controller.selectedHubTab : .desk
    }

    private var activeSearchBinding: Binding<String> {
        switch activeTab {
        case .desk:
            Binding(
                get: { controller.deskStore.searchText },
                set: { newValue in
                    controller.deskStore.searchText = newValue
                    Task { await controller.deskStore.updateSearch(newValue) }
                }
            )
        case .clipboard:
            Binding(
                get: { controller.clipboardStore.searchQuery },
                set: { controller.clipboardStore.searchQuery = $0 }
            )
        default:
            .constant("")
        }
    }

    private var activeSearchPrompt: String {
        switch activeTab {
        case .desk: controller.text("desk.search.placeholder")
        case .clipboard: controller.text("clipboard.search.placeholder")
        default: controller.text("nav.search.placeholder")
        }
    }

    var body: some View {
        let _ = controller.state.language
        let accent = controller.accentMaterial

        ZStack(alignment: .leading) {
            JadeWallpaper()
                .ignoresSafeArea()

            // Full-height Liquid-Glass celadon sidebar rail spanning from top window edge
            // behind the macOS traffic lights (`close / minimize / zoom`) down to bottom inset.
            ZStack(alignment: .leading) {
                sidebarSurface
                    .frame(width: JadeLayout.sidebarWidth)
                    .padding([.leading, .vertical], JadeLayout.windowInset)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)

            HStack(spacing: 11) {
                sidebar
                    .frame(width: JadeLayout.sidebarWidth)
                    .padding(.top, 42)
                VStack(spacing: 8) {
                    workspaceTopBar(accent: accent)
                    if controller.isStorageDegraded {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(JadePalette.zipBottom)
                            Text(controller.text("storage.fallback.memoryOnlyNotice"))
                                .font(JadeTypography.captionMedium)
                                .foregroundStyle(JadePalette.ink)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(JadePalette.zipTop.opacity(0.24))
                        )
                    }
                    ZStack {
                        detailPane(for: activeTab)
                            .transition(reduceMotion || controller.automated ? .identity : .opacity)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .animation(
                        JadeMotion.resolve(JadeMotion.page, reduceMotion: reduceMotion || controller.automated),
                        value: activeTab
                    )
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(JadeLayout.windowInset)
            .ignoresSafeArea(.container, edges: .top)
        }
        .background {
            HStack {
                if activeTab == .desk || activeTab == .clipboard {
                    Button(controller.text("nav.search.placeholder")) {
                        searchFocusRequest += 1
                    }
                    .keyboardShortcut("f", modifiers: .command)
                    Button(controller.text("nav.search.placeholder")) {
                        searchFocusRequest += 1
                    }
                    .keyboardShortcut("k", modifiers: .command)
                }
                Button(controller.text("settings.title")) {
                    controller.apply(.openSettings)
                }
                .keyboardShortcut(",", modifiers: .command)
            }
            .opacity(0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .foregroundStyle(JadePalette.ink)
        .tint(accent.spec.body)
        .environment(\.jadeAccentMaterial, accent)
        .environment(\.colorScheme, .light)
        .onChange(of: controller.disabledPluginIDs) { _, _ in
            if controller.selectedHubTab != .settings && !primaryTabs.contains(controller.selectedHubTab) {
                controller.selectedHubTab = .desk
            }
        }
        .disabled(controller.automated)
    }

    /// Custom Liquid Celadon Jade top bar replacing macOS native `.toolbar` chrome.
    /// The empty leading `Spacer` stays non-hit-testing so the transparent titlebar drags the window natively.
    private func workspaceTopBar(accent: JadeMaterial) -> some View {
        HStack(spacing: 10) {
            Spacer(minLength: 0)

            JadeIconGroup {
                JadeIconButton(
                    icon: .mistVeil,
                    title: controller.text("island.action.mist"),
                    selected: controller.clipboardStore.mistEnabled,
                    size: 32,
                    standAlone: false,
                    tooltipPlacement: .bottom
                ) {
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
                            let selected = controller.activeWorkspaceProfile == profile
                            Button {
                                showingProfileMenu = false
                                Task { @MainActor in await controller.applyWorkspaceProfile(profile) }
                            } label: {
                                HStack(spacing: 8) {
                                    JadeIcon(name: .check, size: 13, style: .engraved, monochromeColor: accent.softSelectionSpec.foreground)
                                        .opacity(selected ? 1 : 0)
                                        .frame(width: 15)
                                    Text(controller.text(profile.localizationKey))
                                        .font(.system(size: 14, weight: selected ? .semibold : .regular))
                                        .foregroundStyle(selected ? accent.softSelectionSpec.foreground : JadePalette.ink)
                                    Spacer(minLength: 6)
                                }
                                .padding(.horizontal, 8)
                                .frame(height: 30)
                                .background {
                                    if selected {
                                        JadeSelectionLozenge(radius: 9)
                                    }
                                }
                                .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .focusEffectDisabled()
                        }
                    }
                    .padding(8)
                    .frame(minWidth: 184)
                }

                JadeIconButton(
                    icon: .profile,
                    title: controller.text("settings.tab.about"),
                    selected: showingAboutPopover,
                    size: 32,
                    standAlone: false,
                    tooltipPlacement: .bottom
                ) {
                    showingAboutPopover.toggle()
                }
                .jadePopover(isPresented: $showingAboutPopover, edge: .bottom) {
                    VStack(spacing: 8) {
                        JadeBrandMark().frame(width: 56, height: 56)
                        VStack(spacing: -2) {
                            Image("brand-weavepivot-wordmark-zh")
                                .renderingMode(.template)
                                .resizable()
                                .scaledToFit()
                                .frame(height: 26)
                                .foregroundStyle(JadePalette.ink)
                            Image("brand-weavepivot-wordmark-en")
                                .renderingMode(.template)
                                .resizable()
                                .scaledToFit()
                                .frame(height: 15.5)
                                .foregroundStyle(JadePalette.muted)
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(controller.text("app.name")) WeavePivot")
                        Text(controller.text("settings.about.version"))
                            .font(JadeTypography.caption)
                            .foregroundStyle(JadePalette.muted)
                        Text(controller.text("settings.about.localOnly"))
                            .font(JadeTypography.caption)
                            .foregroundStyle(JadePalette.secondaryInk)
                            .multilineTextAlignment(.center)
                    }
                    .padding(16)
                    .frame(width: 220)
                }
            }

            if activeTab == .desk || activeTab == .clipboard {
                ShellWorkspaceSearchField(
                    prompt: activeSearchPrompt,
                    clearLabel: controller.text("component.search.clear"),
                    text: activeSearchBinding,
                    focusRequest: searchFocusRequest
                )
                .frame(width: 268, height: 36)
                .transition(
                    reduceMotion || controller.automated
                        ? .identity
                        : .opacity.combined(with: .scale(scale: 0.96, anchor: .trailing))
                )
            }
        }
        .frame(height: 38)
        .animation(
            JadeMotion.resolve(JadeMotion.enter, reduceMotion: reduceMotion || controller.automated),
            value: activeTab == .desk || activeTab == .clipboard
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("workspace-custom-topbar")
    }

    private var sidebarSurface: some View {
        Color.clear
            .jadeSurface(.floatingGlass, radius: 23, skipTopLeftCornerFiligree: true)
    }

    private var sidebar: some View {
        VStack(spacing: 6) {
            VStack(spacing: 4) {
                JadeBrandMark().frame(width: 54, height: 54)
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
                        .foregroundStyle(JadePalette.muted)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(controller.text("app.name")) WeavePivot")
            .padding(.top, 2)
            .padding(.bottom, 12)

            ForEach(primaryTabs) { tab in
                sidebarNavButton(tab)
            }

            Spacer(minLength: 0)

            sidebarNavButton(.settings)
                .padding(.bottom, 10)
        }
        .padding(.horizontal, 10)
        .frame(maxHeight: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(controller.text("nav.sidebar.label"))
        .accessibilityIdentifier("workspace-sidebar")
    }

    private func sidebarNavButton(_ tab: ShellHubSidebarTab) -> some View {
        let selected = activeTab == tab
        let title = tabTitle(for: tab)

        return ShellSidebarNavItem(
            title: title,
            icon: tab.jadeIcon,
            count: nil,
            selected: selected,
            selectionNamespace: sidebarSelectionNamespace
        ) {
            withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion || controller.automated)) {
                controller.selectedHubTab = tab
            }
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

    @ViewBuilder
    private func detailPane(for tab: ShellHubSidebarTab) -> some View {
        switch tab {
        case .desk:
            DeskHubView(
                store: controller.deskStore,
                localize: { key in controller.text(key) },
                onToggleMist: { enabled in controller.setMistEnabled(enabled) },
                onSendToFlow: controller.isPluginEnabled(FlowPlugin.pluginID)
                    ? { @MainActor ids in controller.sendSelectionToFlow(ids, from: .deskResident) }
                    : nil,
                onRunRuleSuggestion: { @MainActor suggestion in
                    controller.acceptFlowRuleSuggestion(suggestion)
                },
                onDisableRuleSuggestions: { @MainActor in
                    controller.disableAutoRuleSuggestions()
                },
                onStartCapture: controller.isPluginEnabled(CapturePlugin.pluginID)
                    ? { @MainActor in controller.captureRegion(nil) }
                    : nil
            )
        case .flow:
            FlowHubView(
                runner: controller.flowRunner,
                orchestrator: controller.workflowOrchestrator,
                initialWorkspaceMode: controller.flowWorkspaceMode,
                onWorkspaceModeChanged: { mode in
                    controller.setFlowWorkspaceMode(mode)
                },
                localize: { key in controller.text(key) },
                onCopyText: { text in
                    controller.writeSuppressedTextToPasteboard(text)
                }
            )
        case .clipboard:
            ClipboardHubView(
                store: controller.clipboardStore,
                onToggleMist: { enabled in controller.setMistEnabled(enabled) },
                onSendToFlow: controller.isPluginEnabled(FlowPlugin.pluginID)
                    ? { @MainActor ids in controller.sendSelectionToFlow(ids, from: .clipboardHistory) }
                    : nil
            ) { key in
                controller.text(key)
            }
        case .captures:
            CaptureHubView(
                deskStore: controller.deskStore,
                permissionState: controller.captureCoordinator.permissionState,
                localize: { key in controller.text(key) },
                onStartCapture: { controller.captureRegion(nil) },
                onOpenPermissionSettings: { controller.captureCoordinator.openPermissionSettings() },
                onPinAsset: { asset in
                    Task { @MainActor in
                        await controller.captureCoordinator.pinAssetToScreen(asset)
                    }
                },
                onExtractText: { asset in
                    Task { @MainActor in
                        _ = await controller.captureCoordinator.extractText(from: asset)
                    }
                }
            )
        case .toolbox:
            ToolboxHubView(
                store: controller.archiveConvertStore,
                localize: { key in controller.text(key) }
            )
        case .settings:
            ShellSettingsView(controller: controller, standaloneWindow: false)
        }
    }
}

private struct ShellSidebarNavItem: View {
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    let title: String
    let icon: JadeIconName
    let count: Int?
    let selected: Bool
    let selectionNamespace: Namespace.ID
    let action: () -> Void

    var body: some View {
        let selectedInk = accentMaterial.softSelectionSpec.foreground
        Button(action: action) {
            HStack(spacing: 10) {
                JadeIcon(
                    name: icon,
                    size: 27,
                    style: selected || isHovered ? .relief : .duoJade,
                    active: isHovered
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
            .foregroundStyle(selected ? selectedInk : JadePalette.ink)
            .background {
                if selected {
                    JadeSelectionLozenge(radius: 15, hovered: isHovered)
                        .matchedGeometryEffect(id: "sidebar-selection", in: selectionNamespace)
                } else if isHovered {
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .fill(.white.opacity(0.38))
                        .overlay {
                            RoundedRectangle(cornerRadius: 15, style: .continuous)
                                .strokeBorder(.white.opacity(0.58), lineWidth: 0.8)
                        }
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
        }
        .buttonStyle(JadePressableStyle(scale: 0.98))
        .onHover { isHovered = $0 }
        .animation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion), value: isHovered)
        .animation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion), value: selected)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - Unified 3-Column Jade Settings View (`JadeLayout`)

struct ShellSettingsView: View {
    private enum TabSelection: String, CaseIterable, Hashable, Identifiable {
        case general, clipboard, shortcuts, plugins, designSystem, about

        var id: String { rawValue }

        var icon: JadeIconName {
            switch self {
            case .general: .palette
            case .clipboard: .clipboard
            case .shortcuts: .command
            case .plugins: .plugins
            case .designSystem: .designSystem
            case .about: .info
            }
        }

        var titleKey: String {
            switch self {
            case .general: "settings.tab.general"
            case .clipboard: "settings.tab.clipboard"
            case .shortcuts: "settings.tab.shortcuts"
            case .plugins: "settings.tab.plugins"
            case .designSystem: "settings.tab.designSystem"
            case .about: "settings.tab.about"
            }
        }
    }

    let controller: ApplicationController
    var standaloneWindow: Bool = false

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Namespace private var settingsTabNamespace
    @State private var selectedTab: TabSelection = .general
    @State private var newExcludedBundleID: String = ""
    @State private var showingAppPicker = false
    @State private var discoveredApps: [DiscoverableApp] = []
    @State private var appPickerScanTask: Task<Void, Never>?
    @State private var appPickerFilter: String = ""
    @State private var newSensitivePattern: String = ""
    @State private var sensitiveSandboxInput: String = ""
    @State private var sensitiveSandboxMatch: SensitiveContentMatch?
    @State private var sensitiveSandboxTask: Task<Void, Never>?
    @State private var recordingAction: GlobalShortcutAction?
    @State private var recorderMonitor: Any?
    @State private var recordingWindow: NSWindow?
    @State private var diagnosticsCopied: Bool = false

    var body: some View {
        let _ = controller.state.language
        let accent = controller.accentMaterial

        Group {
            if standaloneWindow {
                ZStack {
                    JadeWallpaper()
                        .ignoresSafeArea()
                    VStack(spacing: 8) {
                        if controller.isStorageDegraded {
                            HStack(spacing: 8) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundStyle(JadePalette.zipBottom)
                                Text(controller.text("storage.fallback.memoryOnlyNotice"))
                                    .font(JadeTypography.captionMedium)
                                    .foregroundStyle(JadePalette.ink)
                                    .lineLimit(2)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(JadePalette.zipTop.opacity(0.24))
                            )
                        }
                        settingsColumns
                    }
                    .padding(12)
                }
            } else {
                settingsColumns
            }
        }
        .foregroundStyle(JadePalette.ink)
        .tint(accent.spec.body)
        .environment(\.jadeAccentMaterial, accent)
        .environment(\.colorScheme, .light)
        .disabled(controller.automated)
        .onChange(of: selectedTab) { _, tab in
            if tab != .shortcuts {
                stopRecordingShortcut()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { notification in
            guard let window = notification.object as? NSWindow else { return }
            if let recordingWindow {
                if window === recordingWindow {
                    stopRecordingShortcut()
                }
            } else if let shellKind = (window as? ShellWindow)?.kind,
                      shellKind == .settings || (!standaloneWindow && shellKind == .hub) {
                stopRecordingShortcut()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { notification in
            if let window = notification.object as? NSWindow,
               window === recordingWindow {
                stopRecordingShortcut()
            }
        }
        .onDisappear {
            stopRecordingShortcut()
            appPickerScanTask?.cancel()
            appPickerScanTask = nil
            sensitiveSandboxTask?.cancel()
            sensitiveSandboxTask = nil
        }
    }

    private var settingsColumns: some View {
        let disableMotion = reduceMotion || controller.automated
        return GeometryReader { geometry in
            HStack(alignment: .top, spacing: JadeLayout.columnSpacing) {
                navigationColumn
                    .frame(width: max(170, geometry.size.width * JadeLayout.leadingColumnRatio))
                contentColumn
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                if selectedTab != .designSystem {
                    previewColumn
                        .frame(width: geometry.size.width * JadeLayout.trailingColumnRatio)
                        .transition(disableMotion ? .identity : .opacity.combined(with: .move(edge: .trailing)))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .animation(JadeMotion.resolve(JadeMotion.page, reduceMotion: disableMotion), value: selectedTab == .designSystem)
        }
    }

    private var navigationColumn: some View {
        let disableMotion = reduceMotion || controller.automated
        return VStack(spacing: 6) {
            ForEach(TabSelection.allCases) { tab in
                JadeSelectableRow(
                    controller.text(tab.titleKey),
                    selected: selectedTab == tab,
                    height: 46,
                    radius: 14,
                    fontSize: 15.5,
                    horizontalPadding: 9,
                    spacing: 8,
                    titleLineLimit: 2,
                    selectionNamespace: settingsTabNamespace,
                    selectionMatchID: "settings-tab-selection"
                ) {
                    withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: disableMotion)) {
                        selectedTab = tab
                    }
                } leading: {
                    JadeIcon(
                        name: tab.icon,
                        size: 24,
                        style: selectedTab == tab ? .relief : .duoJade,
                        useSemanticMaterial: true
                    )
                    .frame(width: 25)
                }
                .accessibilityIdentifier(tab.titleKey)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.top, 16)
        .frame(maxHeight: .infinity, alignment: .top)
        .jadeSurface(.shell, radius: 21)
    }

    @ViewBuilder private var contentColumn: some View {
        switch selectedTab {
        case .designSystem:
            DesignSystemSettingsPage(text: controller.text)
        case .general: settingsPanel { generalTab }
        case .clipboard: settingsPanel { clipboardTab }
        case .shortcuts: settingsPanel { shortcutsTab }
        case .plugins: settingsPanel { pluginsTab }
        case .about: settingsPanel { aboutTab }
        }
    }

    private func settingsPanel(@ViewBuilder content: () -> some View) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 11) {
                    JadeGlyph(selectedTab.icon, size: 42)
                    Text(controller.text(selectedTab.titleKey))
                        .font(JadeTypography.panelTitle)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 0)
                }

                content()
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .scrollIndicators(.hidden)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .jadeSurface(.shell, radius: 21)
    }

    private var previewColumn: some View {
        let accent = controller.accentMaterial
        let currentSettings = controller.clipboardStore.settings
        return VStack(alignment: .leading, spacing: 12) {
            JadeSectionHeader(controller.text("settings.appearance.preview"), showsRule: true)
            themePreview
                .frame(height: 196)

            JadeSectionHeader(controller.text("settings.appearance.quick"), showsRule: true)
            VStack(spacing: 10) {
                HStack(spacing: 6) {
                    JadeIcon(name: .globe, size: 22, style: .relief, useSemanticMaterial: true)
                        .frame(width: 23)
                    Text(controller.text("settings.language"))
                        .font(JadeTypography.label)
                        .lineLimit(1)
                        .frame(width: 64, alignment: .leading)
                    JadeDropdown(
                        label: controller.text("settings.language"),
                        value: Binding(
                            get: { languageDisplayName(controller.state.language) },
                            set: { selected in
                                controller.apply(.chooseLanguage(languageFromDisplayName(selected)))
                            }
                        ),
                        options: [
                            controller.text("language.system"),
                            "简体中文",
                            "English"
                        ],
                        height: 35,
                        radius: 17.5,
                        fontSize: 13.5,
                        horizontalPadding: 9
                    )
                }
                .frame(height: 39)

                HStack(spacing: 6) {
                    JadeIcon(name: .mistVeil, size: 22, style: .relief, useSemanticMaterial: true)
                        .frame(width: 23)
                    Text(controller.text("island.action.mist"))
                        .font(JadeTypography.label)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Toggle(controller.text("island.action.mist"), isOn: Binding(
                        get: { controller.clipboardStore.mistEnabled },
                        set: { controller.setMistEnabled($0) }
                    ))
                    .toggleStyle(.jadeSwitch)
                    .labelsHidden()
                }
                .frame(height: 39)

                HStack(spacing: 6) {
                    JadeIcon(name: .moveFolder, size: 22, style: .relief, useSemanticMaterial: true)
                        .frame(width: 23)
                    Text(controller.text("settings.desk.copyOnImport"))
                        .font(JadeTypography.caption)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    Spacer(minLength: 0)
                    Toggle(controller.text("settings.desk.copyOnImport"), isOn: Binding(
                        get: { currentSettings.deskCopyExternalFilesOnImport },
                        set: { copyOnImport in
                            var updated = currentSettings
                            updated.deskCopyExternalFilesOnImport = copyOnImport
                            controller.updateClipboardSettings(updated)
                        }
                    ))
                    .toggleStyle(.jadeSwitch)
                    .labelsHidden()
                }
                .frame(height: 39)

                HStack(spacing: 6) {
                    JadeIcon(name: .sketchGem, size: 22, style: .relief, useSemanticMaterial: true)
                        .frame(width: 23)
                    Text(controller.text("jade.material.\(accent.rawValue)"))
                        .font(JadeTypography.captionMedium)
                        .foregroundStyle(JadePalette.secondaryInk)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    JadeTagPill(title: controller.text("jade.material.\(accent.rawValue)"), material: accent)
                }
                .frame(height: 36)
            }
            .padding(.horizontal, 2)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.top, 16)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .jadeSurface(.shell, radius: 21)
    }

    private var themePreview: some View {
        let tint = controller.accentMaterial.spec.body
        return ZStack(alignment: .top) {
            JadeWallpaper()
            VStack(spacing: 6) {
                HStack(spacing: 5) {
                    HStack(spacing: 3) {
                        Circle().fill(.red).frame(width: 5, height: 5)
                        Circle().fill(.yellow).frame(width: 5, height: 5)
                        Circle().fill(.green).frame(width: 5, height: 5)
                    }
                    .padding(.leading, 5)
                    .frame(width: 48, alignment: .leading)
                    Spacer(minLength: 0)
                    HStack(spacing: 4) {
                        JadeIcon(name: .eye, size: 6.5, style: .engraved, monochromeColor: JadePalette.deep)
                        JadeIcon(name: .workspaceProfiles, size: 6.5, style: .engraved, monochromeColor: JadePalette.deep)
                        JadeIcon(name: .profile, size: 6.5, style: .engraved, monochromeColor: JadePalette.deep)
                    }
                    .padding(.horizontal, 5)
                    .frame(height: 12)
                    .background(.white.opacity(0.68), in: Capsule())
                }
                .padding(.horizontal, 2)

                HStack(alignment: .top, spacing: 8) {
                    VStack(spacing: 2) {
                        JadeBrandMark().frame(width: 16, height: 16)
                            .padding(.vertical, 2)
                        ForEach([JadeIconName.desk, .flow, .clipboard, .capture, .toolbox], id: \.self) { icon in
                            HStack(spacing: 4) {
                                JadeIcon(name: icon, size: 7, style: .engraved, monochromeColor: JadePalette.deep)
                                Capsule().fill(JadePalette.deep.opacity(0.30)).frame(height: 3)
                            }
                            .padding(.horizontal, 4)
                            .frame(height: 11)
                            .background(icon == .desk ? tint.opacity(0.28) : .clear, in: .rect(cornerRadius: 3))
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(3)
                    .frame(width: 48)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(JadePalette.milky.opacity(0.46))
                            .overlay {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(.white.opacity(0.76), lineWidth: 0.8)
                            }
                    )

                    VStack(spacing: 5) {
                        HStack(spacing: 5) {
                            ForEach(0..<3, id: \.self) { _ in Capsule().fill(tint.opacity(0.35)).frame(height: 10) }
                        }
                        HStack(spacing: 5) {
                            ForEach([JadeIconName.desk, .sliders, .play, .clipboard], id: \.self) { icon in
                                JadeIcon(name: icon, size: 12, style: .engraved, monochromeColor: .white)
                                    .frame(height: 20)
                                    .frame(maxWidth: .infinity)
                                    .background(tint.opacity(0.78), in: .rect(cornerRadius: 4))
                            }
                        }
                        .padding(6)
                        .background(.white.opacity(0.54), in: .rect(cornerRadius: 7))
                    }
                    .padding(8)
                    .background(.white.opacity(0.64), in: .rect(cornerRadius: 8))
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
        .clipShape(.rect(cornerRadius: 13))
        .padding(6)
        .jadeSurface(.card, radius: 17)
        .accessibilityHidden(true)
    }

    // MARK: - Real Settings Tabs

    private var generalTab: some View {
        let currentSettings = controller.clipboardStore.settings
        return VStack(alignment: .leading, spacing: 14) {
            JadeSectionHeader(controller.text("settings.appearance.section"), showsRule: true)

            VStack(spacing: 12) {
                HStack(spacing: 10) {
                    Text(controller.text("settings.appearance.accent"))
                        .font(JadeTypography.label)
                        .foregroundStyle(JadePalette.secondaryInk)
                        .frame(width: 116, alignment: .leading)
                    HStack(spacing: 10) {
                        ForEach(JadeMaterial.accentChoices) { stone in
                            JadeColorSwatch(
                                material: stone,
                                selected: controller.accentMaterial == stone,
                                tooltipLabel: controller.text("jade.material.\(stone.rawValue)")
                            ) {
                                controller.setAccentMaterial(stone)
                            }
                        }
                    }
                    Spacer(minLength: 4)
                    JadeTagPill(
                        title: controller.text("jade.material.\(controller.accentMaterial.rawValue)"),
                        material: controller.accentMaterial
                    )
                }

                HStack(spacing: 10) {
                    Text(controller.text("settings.language"))
                        .font(JadeTypography.label)
                        .foregroundStyle(JadePalette.secondaryInk)
                        .frame(width: 116, alignment: .leading)
                    JadeDropdown(
                        label: controller.text("settings.language"),
                        value: Binding(
                            get: { languageDisplayName(controller.state.language) },
                            set: { selected in
                                controller.apply(.chooseLanguage(languageFromDisplayName(selected)))
                            }
                        ),
                        options: [controller.text("language.system"), "简体中文", "English"],
                        height: 36,
                        radius: 18,
                        fontSize: 14.5
                    )
                }

                toggleCardRow(
                    title: controller.text("island.action.mist"),
                    isOn: Binding(
                        get: { controller.clipboardStore.mistEnabled },
                        set: { controller.setMistEnabled($0) }
                    )
                )
            }
            .padding(14)
            .jadeSurface(.card, radius: 16)

            JadeSectionHeader(controller.text("settings.desk.section"), showsRule: true)

            VStack(spacing: 12) {
                toggleCardRow(
                    title: controller.text("settings.desk.copyOnImport"),
                    isOn: Binding(
                        get: { currentSettings.deskCopyExternalFilesOnImport },
                        set: { copyOnImport in
                            var updated = currentSettings
                            updated.deskCopyExternalFilesOnImport = copyOnImport
                            controller.updateClipboardSettings(updated)
                        }
                    )
                )
                toggleCardRow(
                    title: controller.text("settings.desk.autoRuleSuggestions"),
                    isOn: Binding(
                        get: { currentSettings.deskAutoRuleSuggestionsEnabled },
                        set: { enabled in
                            var updated = currentSettings
                            updated.deskAutoRuleSuggestionsEnabled = enabled
                            controller.updateClipboardSettings(updated)
                        }
                    )
                )
            }
            .padding(14)
            .jadeSurface(.card, radius: 16)
        }
    }

    private var clipboardTab: some View {
        let currentSettings = controller.clipboardStore.settings
        let bundleIDToAdd = newExcludedBundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        return VStack(alignment: .leading, spacing: 14) {
            VStack(spacing: 12) {
                toggleCardRow(
                    title: controller.text("clipboard.mode.memoryOnly"),
                    isOn: Binding(
                        get: { controller.clipboardStore.isMemoryOnly },
                        set: { memoryOnly in
                            guard !controller.isStorageDegraded else { return }
                            var updated = currentSettings
                            updated.clipboardPersistenceEnabled = !memoryOnly
                            controller.updateClipboardSettings(updated)
                        }
                    )
                )
                .disabled(controller.isStorageDegraded)
                .opacity(controller.isStorageDegraded ? 0.55 : 1.0)

                toggleCardRow(
                    title: controller.text("settings.clipboard.autoPaste"),
                    isOn: Binding(
                        get: { currentSettings.clipboardAutoPasteEnabled },
                        set: { enabled in
                            var updated = currentSettings
                            updated.clipboardAutoPasteEnabled = enabled
                            controller.updateClipboardSettings(updated)
                        }
                    )
                )

                if currentSettings.clipboardAutoPasteEnabled {
                    let trusted = controller.clipboardStore.directPasteService.isAccessibilityTrusted
                    HStack(spacing: 8) {
                        JadeTagPill(
                            title: controller.text(
                                trusted
                                    ? "settings.clipboard.accessibilityGranted"
                                    : "settings.clipboard.accessibilityRequired"
                            ),
                            icon: trusted ? .checkCircle : .warning,
                            material: trusted ? .imperialEmerald : .amberHoney,
                            emphasis: .soft
                        )
                        Spacer(minLength: 0)
                        if !trusted {
                            JadePill(
                                controller.text("settings.clipboard.grantAccessibility"),
                                icon: .permissionKey,
                                emphasis: .soft,
                                height: 30,
                                horizontalPadding: 11
                            ) {
                                _ = controller.clipboardStore.directPasteService.requestAccessibilityPermission()
                            }
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .jadeSurface(.inset, radius: 11)
                }

                HStack(spacing: 10) {
                    Text(controller.text("settings.clipboard.retentionDays"))
                        .font(JadeTypography.label)
                        .foregroundStyle(JadePalette.secondaryInk)
                        .frame(width: 148, alignment: .leading)
                    JadeDropdown(
                        label: controller.text("settings.clipboard.retentionDays"),
                        value: Binding(
                            get: { "\(currentSettings.clipboardRetentionDays)" },
                            set: { value in
                                if let days = Int(value) {
                                    var updated = currentSettings
                                    updated.clipboardRetentionDays = days
                                    controller.updateClipboardSettings(updated)
                                }
                            }
                        ),
                        options: UserSettings.allowedRetentionDays.map { "\($0)" },
                        height: 36,
                        radius: 18,
                        fontSize: 14.5
                    )
                }

                HStack(spacing: 10) {
                    Text(controller.text("settings.clipboard.maxItems"))
                        .font(JadeTypography.label)
                        .foregroundStyle(JadePalette.secondaryInk)
                        .frame(width: 148, alignment: .leading)
                    JadeDropdown(
                        label: controller.text("settings.clipboard.maxItems"),
                        value: Binding(
                            get: { "\(currentSettings.clipboardMaxItems)" },
                            set: { value in
                                if let count = Int(value) {
                                    var updated = currentSettings
                                    updated.clipboardMaxItems = count
                                    controller.updateClipboardSettings(updated)
                                }
                            }
                        ),
                        options: UserSettings.allowedMaxItems.map { "\($0)" },
                        height: 36,
                        radius: 18,
                        fontSize: 14.5
                    )
                }
            }
            .padding(14)
            .jadeSurface(.card, radius: 16)

            JadeSectionHeader(controller.text("settings.weft.section"), showsRule: true)

            VStack(spacing: 12) {
                HStack(spacing: 10) {
                    Text(controller.text("settings.weft.goldRimStyle"))
                        .font(JadeTypography.label)
                        .foregroundStyle(JadePalette.secondaryInk)
                        .frame(width: 148, alignment: .leading)
                    JadeDropdown(
                        label: controller.text("settings.weft.goldRimStyle"),
                        value: Binding(
                            get: { goldRimDisplayName(currentSettings.islandGoldRimStyle) },
                            set: { selected in
                                var updated = currentSettings
                                updated.islandGoldRimStyle = goldRimStyle(fromDisplayName: selected)
                                controller.updateClipboardSettings(updated)
                            }
                        ),
                        options: DormantGoldRimStyle.allCases.map { goldRimDisplayName($0) },
                        height: 36,
                        radius: 18,
                        fontSize: 14.5
                    )
                }

                toggleCardRow(
                    title: controller.text("settings.weft.hoverReveal"),
                    isOn: Binding(
                        get: { currentSettings.weftHoverEnabled },
                        set: { enabled in
                            var updated = currentSettings
                            updated.weftHoverEnabled = enabled
                            controller.updateClipboardSettings(updated)
                        }
                    )
                )

                toggleCardRow(
                    title: controller.text("settings.weft.hoverZoom"),
                    isOn: Binding(
                        get: { currentSettings.weftHoverZoomEnabled },
                        set: { enabled in
                            var updated = currentSettings
                            updated.weftHoverZoomEnabled = enabled
                            controller.updateClipboardSettings(updated)
                        }
                    )
                )

                HStack(spacing: 10) {
                    Text(controller.text("settings.weft.size"))
                        .font(JadeTypography.label)
                        .foregroundStyle(JadePalette.secondaryInk)
                        .frame(width: 148, alignment: .leading)
                    JadeDropdown(
                        label: controller.text("settings.weft.size"),
                        value: Binding(
                            get: { weftSizeDisplayName(currentSettings.weftSize) },
                            set: { selected in
                                var updated = currentSettings
                                updated.weftSize = weftSize(fromDisplayName: selected)
                                controller.updateClipboardSettings(updated)
                            }
                        ),
                        options: WeaveWeftSize.allCases.map { weftSizeDisplayName($0) },
                        height: 36,
                        radius: 18,
                        fontSize: 14.5
                    )
                }
            }
            .padding(14)
            .jadeSurface(.card, radius: 16)

            JadeSectionHeader(controller.text("settings.clipboard.captureTypes"), showsRule: true)

            VStack(spacing: 10) {
                toggleCardRow(
                    title: controller.text("clipboard.filter.text"),
                    isOn: Binding(
                        get: { currentSettings.captureTextEnabled },
                        set: { enabled in
                            var updated = currentSettings
                            updated.captureTextEnabled = enabled
                            controller.updateClipboardSettings(updated)
                        }
                    )
                )
                toggleCardRow(
                    title: controller.text("clipboard.filter.image"),
                    isOn: Binding(
                        get: { currentSettings.captureImagesEnabled },
                        set: { enabled in
                            var updated = currentSettings
                            updated.captureImagesEnabled = enabled
                            controller.updateClipboardSettings(updated)
                        }
                    )
                )
                toggleCardRow(
                    title: controller.text("clipboard.filter.link"),
                    isOn: Binding(
                        get: { currentSettings.captureLinksEnabled },
                        set: { enabled in
                            var updated = currentSettings
                            updated.captureLinksEnabled = enabled
                            controller.updateClipboardSettings(updated)
                        }
                    )
                )
                toggleCardRow(
                    title: controller.text("clipboard.filter.file"),
                    isOn: Binding(
                        get: { currentSettings.captureFilesEnabled },
                        set: { enabled in
                            var updated = currentSettings
                            updated.captureFilesEnabled = enabled
                            controller.updateClipboardSettings(updated)
                        }
                    )
                )
                toggleCardRow(
                    title: controller.text("settings.clipboard.universalClipboard"),
                    isOn: Binding(
                        get: { currentSettings.captureUniversalClipboardEnabled },
                        set: { enabled in
                            var updated = currentSettings
                            updated.captureUniversalClipboardEnabled = enabled
                            controller.updateClipboardSettings(updated)
                        }
                    )
                )
                HStack(spacing: 10) {
                    Text(controller.text("settings.clipboard.ephemeralBurn"))
                        .font(JadeTypography.label)
                        .foregroundStyle(JadePalette.secondaryInk)
                        .frame(width: 148, alignment: .leading)
                    JadeDropdown(
                        label: controller.text("settings.clipboard.ephemeralBurn"),
                        value: Binding(
                            get: { ephemeralBurnDisplayName(currentSettings.ephemeralBurnMinutes) },
                            set: { choice in
                                var updated = currentSettings
                                updated.ephemeralBurnMinutes = ephemeralBurnMinutes(fromDisplayName: choice)
                                controller.updateClipboardSettings(updated)
                            }
                        ),
                        options: [ephemeralBurnDisplayName(nil)] + UserSettings.allowedEphemeralBurnMinutes.map { ephemeralBurnDisplayName($0) },
                        height: 36,
                        radius: 18,
                        fontSize: 14.5
                    )
                }
                toggleCardRow(
                    title: controller.text("settings.capture.autoHangToWeft"),
                    isOn: Binding(
                        get: { currentSettings.captureAutoHangToWeft },
                        set: { enabled in
                            var updated = currentSettings
                            updated.captureAutoHangToWeft = enabled
                            controller.updateClipboardSettings(updated)
                        }
                    )
                )
                toggleCardRow(
                    title: controller.text("settings.capture.watchSystemScreenshots"),
                    isOn: Binding(
                        get: { currentSettings.watchSystemScreenshotsEnabled },
                        set: { enabled in
                            var updated = currentSettings
                            updated.watchSystemScreenshotsEnabled = enabled
                            controller.updateClipboardSettings(updated)
                        }
                    )
                )
            }
            .padding(14)
            .jadeSurface(.card, radius: 16)

            JadeSectionHeader(controller.text("settings.clipboard.excludedApps"), showsRule: true)

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    JadeTextField(
                        placeholder: controller.text("settings.clipboard.bundleID"),
                        text: $newExcludedBundleID,
                        prompt: "com.example.app",
                        monospaced: true,
                        clearLabel: controller.text("component.search.clear")
                    )
                    JadePill(
                        controller.text("settings.clipboard.addExcluded"),
                        icon: .plus,
                        emphasis: .soft,
                        height: 34,
                        horizontalPadding: 12
                    ) {
                        guard !bundleIDToAdd.isEmpty, !currentSettings.excludedClipboardBundleIDs.contains(bundleIDToAdd) else { return }
                        var updated = currentSettings
                        updated.excludedClipboardBundleIDs.insert(bundleIDToAdd)
                        controller.updateClipboardSettings(updated)
                        newExcludedBundleID = ""
                    }
                    .disabled(bundleIDToAdd.isEmpty || currentSettings.excludedClipboardBundleIDs.contains(bundleIDToAdd))

                    JadePill(
                        controller.text("settings.clipboard.pickApp"),
                        icon: .desktop,
                        emphasis: .regular,
                        height: 34,
                        horizontalPadding: 11
                    ) {
                        appPickerFilter = ""
                        if discoveredApps.isEmpty {
                            discoveredApps = InstalledAppScanner.discoverApps(includeApplicationsFolder: false)
                        }
                        showingAppPicker.toggle()
                        appPickerScanTask?.cancel()
                        if showingAppPicker {
                            appPickerScanTask = Task { @MainActor in
                                let scanned = await InstalledAppScanner.discoverAppsAsync(includeApplicationsFolder: true)
                                guard !Task.isCancelled else { return }
                                discoveredApps = scanned
                            }
                        } else {
                            appPickerScanTask = nil
                        }
                    }
                    .jadePopover(isPresented: $showingAppPicker, edge: .bottom) {
                        excludedAppPickerPopover(currentSettings: currentSettings)
                    }
                }

                ForEach(Array(currentSettings.excludedClipboardBundleIDs).sorted(), id: \.self) { bundleID in
                    let appInfo = SourceAppMetadataResolver.shared.resolve(bundleID: bundleID, fallbackName: bundleID)
                    HStack(spacing: 8) {
                        if let icon = appInfo.icon {
                            Image(nsImage: icon)
                                .resizable()
                                .scaledToFit()
                                .frame(width: 16, height: 16)
                                .accessibilityHidden(true)
                        }
                        Text(appInfo.displayName == bundleID ? bundleID : "\(appInfo.displayName) · \(bundleID)")
                            .font(JadeTypography.code)
                            .lineLimit(1)
                        Spacer()
                        JadeIconButton(icon: .trash, title: controller.text("a11y.excludedApp.remove"), size: 30) {
                            var updated = currentSettings
                            updated.excludedClipboardBundleIDs.remove(bundleID)
                            controller.updateClipboardSettings(updated)
                        }
                        .accessibilityValue(Text(bundleID))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .jadeSurface(.inset, radius: 10)
                }
            }
            .padding(14)
            .jadeSurface(.card, radius: 16)

            JadeSectionHeader(controller.text("settings.clipboard.sensitiveSection"), showsRule: true)

            sensitiveRegexSettingsCard(currentSettings: currentSettings)
        }
    }

    private func excludedAppPickerPopover(currentSettings: UserSettings) -> some View {
        let query = appPickerFilter.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = discoveredApps.filter { app in
            query.isEmpty
                || app.displayName.lowercased().contains(query)
                || app.bundleID.lowercased().contains(query)
        }
        return VStack(alignment: .leading, spacing: 8) {
            JadeTextField(
                placeholder: controller.text("nav.search.placeholder"),
                text: $appPickerFilter,
                icon: .search,
                height: 32,
                clearLabel: controller.text("component.search.clear")
            )
            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(filtered) { app in
                        let excluded = currentSettings.excludedClipboardBundleIDs.contains(app.bundleID)
                        let info = SourceAppMetadataResolver.shared.resolve(bundleID: app.bundleID, fallbackName: app.displayName)
                        Button {
                            var updated = currentSettings
                            if excluded {
                                updated.excludedClipboardBundleIDs.remove(app.bundleID)
                            } else {
                                updated.excludedClipboardBundleIDs.insert(app.bundleID)
                            }
                            controller.updateClipboardSettings(updated)
                        } label: {
                            HStack(spacing: 8) {
                                if let icon = info.icon {
                                    Image(nsImage: icon)
                                        .resizable()
                                        .scaledToFit()
                                        .frame(width: 18, height: 18)
                                }
                                Text(app.displayName)
                                    .font(JadeTypography.label)
                                    .lineLimit(1)
                                Spacer(minLength: 4)
                                if excluded {
                                    JadeIcon(name: .checkCircle, size: 16, style: .relief)
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background {
                                if excluded {
                                    JadeSelectionLozenge(radius: 8)
                                }
                            }
                            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .focusEffectDisabled()
                    }
                }
            }
            .frame(height: 240)
        }
        .padding(12)
        .frame(width: 300)
    }

    private func sensitiveRegexSettingsCard(currentSettings: UserSettings) -> some View {
        let trimmedPattern = newSensitivePattern.trimmingCharacters(in: .whitespacesAndNewlines)
        let patternValid = trimmedPattern.isEmpty || ClipboardAdvancedMatcher.isValidRegex(trimmedPattern)
        let sandboxMatch = sensitiveSandboxInput.isEmpty ? nil : sensitiveSandboxMatch

        return VStack(alignment: .leading, spacing: 10) {
            toggleCardRow(
                title: controller.text("settings.clipboard.sensitiveEnabled"),
                isOn: Binding(
                    get: { currentSettings.sensitiveRegexFilterEnabled },
                    set: { enabled in
                        var updated = currentSettings
                        updated.sensitiveRegexFilterEnabled = enabled
                        controller.updateClipboardSettings(updated)
                    }
                )
            )

            HStack(spacing: 8) {
                JadeTextField(
                    placeholder: controller.text("settings.clipboard.customRegexPlaceholder"),
                    text: $newSensitivePattern,
                    icon: .regexSparkles,
                    monospaced: true,
                    height: 32,
                    clearLabel: controller.text("component.search.clear")
                )
                JadePill(
                    controller.text("settings.clipboard.addExcluded"),
                    icon: .plus,
                    emphasis: .soft,
                    height: 32,
                    horizontalPadding: 11
                ) {
                    guard !trimmedPattern.isEmpty,
                          patternValid,
                          !currentSettings.customSensitiveRegexPatterns.contains(trimmedPattern) else { return }
                    var updated = currentSettings
                    updated.customSensitiveRegexPatterns.append(trimmedPattern)
                    controller.updateClipboardSettings(updated)
                    newSensitivePattern = ""
                }
                .disabled(trimmedPattern.isEmpty || !patternValid)
            }

            ForEach(currentSettings.customSensitiveRegexPatterns, id: \.self) { pattern in
                HStack {
                    Text(pattern)
                        .font(JadeTypography.code)
                        .lineLimit(1)
                    Spacer()
                    JadeIconButton(icon: .trash, title: controller.text("a11y.step.remove"), size: 28) {
                        var updated = currentSettings
                        updated.customSensitiveRegexPatterns.removeAll { $0 == pattern }
                        controller.updateClipboardSettings(updated)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .jadeSurface(.inset, radius: 10)
            }

            HStack(spacing: 8) {
                JadeTextField(
                    placeholder: controller.text("settings.clipboard.sandboxPlaceholder"),
                    text: $sensitiveSandboxInput,
                    icon: .shield,
                    monospaced: true,
                    height: 32,
                    clearLabel: controller.text("component.search.clear")
                )

                if !sensitiveSandboxInput.isEmpty {
                    JadeTagPill(
                        title: sandboxMatch != nil
                            ? controller.text("settings.clipboard.sandboxBlocked")
                            : controller.text("settings.clipboard.sandboxAllowed"),
                        icon: sandboxMatch != nil ? .shield : .checkCircle,
                        material: sandboxMatch != nil ? .amberHoney : .imperialEmerald,
                        emphasis: .soft
                    )
                }
            }
        }
        .padding(14)
        .jadeSurface(.card, radius: 16)
        .onChange(of: sensitiveSandboxInput) { _, _ in
            scheduleSensitiveSandboxEvaluation()
        }
        .onChange(of: currentSettings.sensitiveRegexFilterEnabled) { _, _ in
            scheduleSensitiveSandboxEvaluation()
        }
        .onChange(of: currentSettings.customSensitiveRegexPatterns) { _, _ in
            scheduleSensitiveSandboxEvaluation()
        }
    }

    private func scheduleSensitiveSandboxEvaluation() {
        sensitiveSandboxTask?.cancel()
        let input = sensitiveSandboxInput
        guard !input.isEmpty else {
            sensitiveSandboxMatch = nil
            sensitiveSandboxTask = nil
            return
        }
        let filter = controller.clipboardStore.broker.sensitiveFilter
        sensitiveSandboxTask = Task { @MainActor in
            let match = await Task.detached(priority: .userInitiated) {
                filter.match(in: input)
            }.value
            guard !Task.isCancelled else { return }
            sensitiveSandboxMatch = match
        }
    }

    private var shortcutsTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(spacing: 10) {
                ForEach(GlobalShortcutAction.allCases) { action in
                    let status = controller.islandHost.shortcutStatuses[action] ?? .registered(action.defaultCombination)
                    let isRecording = recordingAction == action
                    let actionTitle = controller.text(action.titleKey)
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 10) {
                            Text(actionTitle)
                                .font(JadeTypography.label)
                            Spacer(minLength: 12)
                            if isRecording {
                                JadeTagPill(
                                    title: controller.text("settings.shortcuts.recording"),
                                    icon: .command,
                                    material: .celadonJade,
                                    emphasis: .soft
                                )
                                JadePill(controller.text("settings.shortcuts.cancelRecording"), height: 32, horizontalPadding: 12) {
                                    stopRecordingShortcut()
                                }
                            } else {
                                if let combination = displayCombination(for: status) {
                                    WeaveKeycapBadge(combination.displayString)
                                }
                                JadePill(controller.text("settings.shortcuts.rebind"), icon: .command, emphasis: .soft, height: 32, horizontalPadding: 12) {
                                    startRecordingShortcut(for: action)
                                }
                                .accessibilityLabel("\(controller.text("settings.shortcuts.rebind")) \(actionTitle)")
                            }
                        }
                        .accessibilityElement(children: .contain)
                        if !isRecording, let conflict = status.conflict {
                            HStack(spacing: 6) {
                                JadeIcon(name: .warning, size: 16, style: .relief, material: .amberHoney)
                                Text(controller.text(conflict.localizationKey))
                                    .font(JadeTypography.caption)
                                    .foregroundStyle(JadeMaterial.amberHoney.softSelectionSpec.foreground)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                    if action != GlobalShortcutAction.allCases.last {
                        JadeDivider()
                    }
                }
            }
            .padding(14)
            .jadeSurface(.card, radius: 16)

            JadePill(controller.text("settings.shortcuts.resetDefaults"), icon: .refresh, height: 36) {
                stopRecordingShortcut()
                controller.resetShortcuts()
            }
        }
    }

    private var pluginsTab: some View {
        let entries: [(id: String, titleKey: String, icon: JadeIconName)] = [
            (ClipboardPlugin.pluginID, "island.action.clipboard", .clipboard),
            (CapturePlugin.pluginID, "capture.sidebar.title", .capture),
            (FlowPlugin.pluginID, "flow.sidebar.title", .flow),
            (ArchiveConvertPlugin.pluginID, "toolbox.sidebar.title", .toolbox)
        ]
        let profileTitle = controller.activeWorkspaceProfile.map { controller.text($0.localizationKey) }
            ?? controller.text("profile.custom")

        return VStack(alignment: .leading, spacing: 14) {
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    Text(controller.text("settings.plugins.profilesSection"))
                        .font(JadeTypography.label)
                        .foregroundStyle(JadePalette.secondaryInk)
                    Spacer()
                    JadeDropdown(
                        label: controller.text("settings.plugins.profilesSection"),
                        value: Binding(
                            get: { profileTitle },
                            set: { title in
                                if let match = WorkspaceProfile.allCases.first(where: { controller.text($0.localizationKey) == title }) {
                                    Task { await controller.applyWorkspaceProfile(match) }
                                }
                            }
                        ),
                        options: WorkspaceProfile.allCases.map { controller.text($0.localizationKey) },
                        height: 36,
                        radius: 18,
                        fontSize: 14.5,
                        fixedWidth: 210
                    )
                }
            }
            .padding(14)
            .jadeSurface(.card, radius: 16)

            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    JadeIcon(name: .desk, size: 22, style: .relief)
                    Text(controller.text("island.action.desk"))
                        .font(JadeTypography.label)
                    Spacer()
                    JadeTagPill(title: controller.text("settings.plugins.coreLocked"))
                }

                ForEach(entries, id: \.id) { entry in
                    JadeDivider()
                    HStack(spacing: 10) {
                        JadeIcon(name: entry.icon, size: 22, style: .relief, useSemanticMaterial: true)
                        Text(controller.text(entry.titleKey))
                            .font(JadeTypography.label)
                        Spacer()
                        Toggle(controller.text(entry.titleKey), isOn: Binding(
                            get: { controller.isPluginEnabled(entry.id) },
                            set: { enabled in
                                Task { await controller.setPluginEnabled(enabled, pluginID: entry.id) }
                            }
                        ))
                        .toggleStyle(.jadeSwitch)
                        .labelsHidden()
                    }
                }
            }
            .padding(14)
            .jadeSurface(.card, radius: 16)
        }
    }

    private var aboutTab: some View {
        let usesEnglishWordmark: Bool = switch controller.state.language {
        case .en: true
        case .zhHans: false
        case .system: !(Locale.preferredLanguages.first?.hasPrefix("zh") ?? false)
        }
        let wordmarkAsset = usesEnglishWordmark ? "brand-weavepivot-wordmark-en" : "brand-weavepivot-wordmark-zh"
        let hideDecorativeArt = reduceTransparency || colorSchemeContrast == .increased
        let cardShape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return VStack(spacing: 16) {
            VStack(spacing: 12) {
                Image("brand-weavepivot-mark-primary")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 76, height: 76)
                    .accessibilityHidden(true)

                Image(wordmarkAsset)
                    .resizable()
                    .scaledToFit()
                    .frame(height: 30)
                    .accessibilityLabel(controller.text("app.name"))
                    .overlay(alignment: .trailing) {
                        Image("brand-weavepivot-seal-vermilion")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 20, height: 20)
                            .offset(x: 28)
                            .accessibilityHidden(true)
                            .allowsHitTesting(false)
                    }

                VStack(spacing: 5) {
                    Text(controller.text("settings.about.version"))
                    Text(controller.text("settings.about.copyright"))
                    Text(controller.text("settings.about.localOnly"))
                }
                .font(JadeTypography.caption)
                .foregroundStyle(JadePalette.secondaryInk)
                .multilineTextAlignment(.center)
            }
            .padding(24)
            .frame(maxWidth: .infinity)
            .background {
                if !hideDecorativeArt {
                    Image("bg-celadon-empty")
                        .resizable()
                        .scaledToFill()
                        .opacity(0.24)
                        .clipShape(cardShape)
                        .accessibilityHidden(true)
                        .allowsHitTesting(false)
                }
            }
            .jadeSurface(.card, radius: 18)

            JadePill(
                controller.text(diagnosticsCopied ? "settings.about.diagnosticsCopied" : "settings.about.copyDiagnostics"),
                icon: diagnosticsCopied ? .check : .copy,
                emphasis: diagnosticsCopied ? .prominent : .soft,
                height: 38
            ) {
                Task {
                    let json = await controller.buildDiagnosticJSON()
                    controller.writeSuppressedTextToPasteboard(json)
                    diagnosticsCopied = true
                    try? await Task.sleep(for: .seconds(1.5))
                    diagnosticsCopied = false
                }
            }
        }
    }

    private func toggleCardRow(title: String, isOn: Binding<Bool>) -> some View {
        HStack {
            Text(title)
                .font(JadeTypography.label)
                .foregroundStyle(JadePalette.ink)
            Spacer(minLength: 8)
            Toggle(title, isOn: isOn)
                .toggleStyle(.jadeSwitch)
                .labelsHidden()
        }
    }

    private func languageDisplayName(_ language: ShellLanguage) -> String {
        switch language {
        case .system: controller.text("language.system")
        case .zhHans: "简体中文"
        case .en: "English"
        }
    }

    private func languageFromDisplayName(_ name: String) -> ShellLanguage {
        if name == "简体中文" { return .zhHans }
        if name == "English" { return .en }
        return .system
    }

    private func goldRimDisplayName(_ style: DormantGoldRimStyle) -> String {
        switch style {
        case .pulseOnEvent: controller.text("settings.weft.goldRim.pulse")
        case .ambientFlow: controller.text("settings.weft.goldRim.ambient")
        case .hidden: controller.text("settings.weft.goldRim.hidden")
        }
    }

    private func goldRimStyle(fromDisplayName name: String) -> DormantGoldRimStyle {
        DormantGoldRimStyle.allCases.first { goldRimDisplayName($0) == name } ?? .pulseOnEvent
    }

    private func weftSizeDisplayName(_ size: WeaveWeftSize) -> String {
        switch size {
        case .small: controller.text("settings.weft.size.small")
        case .medium: controller.text("settings.weft.size.medium")
        case .large: controller.text("settings.weft.size.large")
        }
    }

    private func weftSize(fromDisplayName name: String) -> WeaveWeftSize {
        WeaveWeftSize.allCases.first { weftSizeDisplayName($0) == name } ?? .medium
    }

    private func ephemeralBurnDisplayName(_ minutes: Int?) -> String {
        guard let minutes else { return controller.text("settings.clipboard.ephemeralBurn.off") }
        return String(format: controller.text("settings.clipboard.ephemeralBurn.minutes"), minutes)
    }

    private func ephemeralBurnMinutes(fromDisplayName name: String) -> Int? {
        UserSettings.allowedEphemeralBurnMinutes.first { ephemeralBurnDisplayName($0) == name }
    }

    private func displayCombination(for status: ShortcutBindingStatus) -> KeyCombination? {
        switch status {
        case .registered(let combination), .conflicted(let combination, _):
            combination
        case .unassigned:
            nil
        }
    }

    private func startRecordingShortcut(for action: GlobalShortcutAction) {
        stopRecordingShortcut()
        guard let activeWindow = NSApp?.keyWindow else { return }
        recordingWindow = activeWindow
        recordingAction = action
        recorderMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak activeWindow] event in
            guard let activeWindow, event.window === activeWindow, selectedTab == .shortcuts else { return event }
            if event.keyCode == 53 {
                stopRecordingShortcut()
                return nil
            }
            var mods: ShortcutModifiers = []
            if event.modifierFlags.contains(.control) { mods.insert(.control) }
            if event.modifierFlags.contains(.option) { mods.insert(.option) }
            if event.modifierFlags.contains(.shift) { mods.insert(.shift) }
            if event.modifierFlags.contains(.command) { mods.insert(.command) }
            let combo = KeyCombination(keyCode: UInt32(event.keyCode), modifiers: mods)
            controller.rebindShortcut(combo, for: action)
            stopRecordingShortcut()
            return nil
        }
    }

    private func stopRecordingShortcut() {
        if let recorderMonitor {
            NSEvent.removeMonitor(recorderMonitor)
            self.recorderMonitor = nil
        }
        recordingWindow = nil
        recordingAction = nil
    }
}
