import AppKit
import SwiftUI
import WeavePluginKit
import WeaveServices
import WeaveDesignSystem

/// Open-ended destination model for the 8-section microkernel Settings window (ADR-022).
enum SettingsDestination: Hashable, Sendable {
    case general
    case appearance
    case island
    case plugins
    case shortcuts
    case privacy
    case plugin(id: String)
    case about
    case designSystem

    var icon: JadeIconName {
        switch self {
        case .general: .settings
        case .appearance: .palette
        case .island: .weaveIsland
        case .plugins: .plugins
        case .shortcuts: .command
        case .privacy: .shield
        case .plugin: .plugins
        case .about: .info
        case .designSystem: .designSystem
        }
    }

    var titleKey: String {
        switch self {
        case .general: "settings.tab.general"
        case .appearance: "settings.tab.appearance"
        case .island: "settings.tab.island"
        case .plugins: "settings.tab.plugins"
        case .shortcuts: "settings.tab.shortcuts"
        case .privacy: "settings.tab.privacy"
        case .plugin: "settings.tab.plugins"
        case .about: "settings.tab.about"
        case .designSystem: "settings.tab.designSystem"
        }
    }

    var accessibilityID: String {
        switch self {
        case .plugin(let id): "settings.plugin.\(id)"
        default: titleKey
        }
    }

    static let coreDestinations: [SettingsDestination] = [
        .general, .appearance, .island, .plugins, .shortcuts, .privacy
    ]

    static func footerDestinations(showDesignSystem: Bool) -> [SettingsDestination] {
        showDesignSystem ? [.about, .designSystem] : [.about]
    }
}

/// Unified Jade Settings Shell (`ADR-022`):
/// - Fixed top core destinations (`General`, `Appearance`, `Plugins`, `Shortcuts`, `Privacy & Permissions`)
/// - Dynamic middle section populated by enabled plugins with settings or menu-bar pinning
/// - Fixed bottom `About` + `#if DEBUG` `Design System`
/// - Right preview column appears ONLY on `Appearance`; all other pages use a clean 2-column layout.
struct ShellSettingsView: View {
    let controller: ApplicationController
    var standaloneWindow: Bool = false
    var searchQuery: String = ""

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Namespace private var settingsTabNamespace

    @State private var selectedDestination: SettingsDestination

    init(
        controller: ApplicationController,
        standaloneWindow: Bool = false,
        startsOnClipboard: Bool = false,
        initialDestination: SettingsDestination? = nil,
        searchQuery: String = ""
    ) {
        self.controller = controller
        self.standaloneWindow = standaloneWindow
        self.searchQuery = searchQuery
        if let initialDestination {
            _selectedDestination = State(initialValue: initialDestination)
        } else if startsOnClipboard {
            let clipboardEnabled = controller.pluginState.isPluginEnabled(BuiltInPluginID.clipboard)
            _selectedDestination = State(
                initialValue: clipboardEnabled ? .plugin(id: BuiltInPluginID.clipboard) : .plugins
            )
        } else {
            _selectedDestination = State(initialValue: .general)
        }
    }

    private var trimmedSearchQuery: String {
        searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func matchesSettingsSearch(title: String, keywords: String = "") -> Bool {
        let query = trimmedSearchQuery
        guard !query.isEmpty else { return true }
        let lowered = query.lowercased()
        let haystack = keywords.isEmpty ? title : "\(title) \(keywords)"
        if haystack.lowercased().contains(lowered) { return true }
        return ClipboardPinyinHelper.matchesPinyin(query: lowered, in: haystack)
    }

    private func searchKeywords(for destination: SettingsDestination) -> String {
        switch destination {
        case .general: "language startup memory storage 语言 通用 启动 存储"
        case .appearance: "theme dark light jade wallpaper weft 主题 深色 浅色 外观 玉石 金纬 动效"
        case .island: "island notch dynamic rim gesture swipe hover preview 织岛 刘海 边光 手势 悬停 预览 录屏隐身"
        case .plugins: "extensions modules 插件 模块 场景"
        case .shortcuts: "hotkey keybinding keyboard 快捷键 热键"
        case .privacy: "permission screen recording accessibility redact mist 权限 隐私 脱敏 雾隐"
        case .plugin(let id): id
        case .about: "version license 关于 版本"
        case .designSystem: "tokens components 设计系统 组件"
        }
    }

    private var showsAppearancePreview: Bool {
        selectedDestination == .appearance
    }

    private var isDesignSystemSelected: Bool {
        selectedDestination == .designSystem
    }

    private var visiblePluginSettingsDescriptors: [PluginSettingsDescriptor] {
        let snapshots = controller.pluginState.pluginSnapshots
        if snapshots.isEmpty {
            return [BuiltInPluginID.desk, BuiltInPluginID.clipboard, BuiltInPluginID.capture, BuiltInPluginID.flow].compactMap {
                controller.pluginSettingsDescriptor(for: $0)
            }
        }
        return snapshots.compactMap { controller.pluginState.pluginSettingsDescriptor(for: $0) }
            .sorted { lhs, rhs in
                if lhs.order != rhs.order { return lhs.order < rhs.order }
                return lhs.pluginID < rhs.pluginID
            }
    }

    var body: some View {
        let appearanceState = controller.appearanceState
        let runtimeState = controller.runtimeState
        let _ = appearanceState.language
        let accent = appearanceState.accentMaterial
        let appearance = appearanceState.appearancePreferences
        let resolvedScheme = appearanceState.resolvedColorScheme

        Group {
            if standaloneWindow {
                ZStack {
                    JadeWallpaper()
                        .ignoresSafeArea()
                    VStack(spacing: 8) {
                        if runtimeState.isStorageDegraded {
                            storageDegradedBanner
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
        .tint(accent.resolvedSpec(for: resolvedScheme).body)
        .environment(\.jadeAccentMaterial, accent)
        .environment(\.jadeAppearance, appearance)
        .environment(\.jadeTypography, JadeTypographyScale(preferences: appearance))
        .environment(\.jadeLanguage, appearanceState.language)
        .environment(\.colorScheme, resolvedScheme)
        .fontDesign(appearance.fontStyle.swiftUIDesign)
        .disabled(controller.automated)
        .task {
            if controller.pluginState.pluginSnapshots.isEmpty {
                await controller.refreshPluginRegistryState()
            }
            if let requested = appearanceState.requestedSettingsDestination {
                selectedDestination = requested
                appearanceState.requestedSettingsDestination = nil
            }
        }
        .onChange(of: appearanceState.requestedSettingsDestination) { _, requested in
            if let requested {
                selectedDestination = requested
                appearanceState.requestedSettingsDestination = nil
            }
        }
        .onChange(of: visiblePluginSettingsDescriptors.map(\.pluginID)) { _, activeIDs in
            if case .plugin(let currentID) = selectedDestination, !activeIDs.contains(currentID) {
                selectedDestination = .plugins
            }
        }
        .onChange(of: controller.showsDesignSystemSettings) { _, visible in
            if !visible && selectedDestination == .designSystem {
                selectedDestination = .about
            }
        }
        .onChange(of: trimmedSearchQuery) { _, query in
            guard !query.isEmpty else { return }
            let coreMatches = SettingsDestination.coreDestinations.filter {
                matchesSettingsSearch(title: controller.text($0.titleKey), keywords: searchKeywords(for: $0))
            }
            let pluginMatches = visiblePluginSettingsDescriptors.filter {
                matchesSettingsSearch(
                    title: controller.localizedPluginText($0.titleKey, pluginID: $0.pluginID),
                    keywords: $0.pluginID
                )
            }.map { SettingsDestination.plugin(id: $0.pluginID) }
            let footerMatches = SettingsDestination.footerDestinations(showDesignSystem: controller.showsDesignSystemSettings).filter {
                matchesSettingsSearch(title: controller.text($0.titleKey), keywords: searchKeywords(for: $0))
            }
            let allMatches = coreMatches + pluginMatches + footerMatches
            if let first = allMatches.first, !allMatches.contains(selectedDestination) {
                selectedDestination = first
            }
        }
    }

    private var storageDegradedBanner: some View {
        JadeActionBanner(
            tone: .warning,
            message: controller.text("storage.fallback.memoryOnlyNotice")
        )
    }

    private var settingsColumns: some View {
        let disableMotion = reduceMotion || controller.automated
        return GeometryReader { geometry in
            HStack(alignment: .top, spacing: JadeLayout.columnSpacing) {
                navigationColumn
                    .frame(width: max(180, geometry.size.width * JadeLayout.leadingColumnRatio))
                contentColumn
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                if showsAppearancePreview {
                    AppearancePreviewColumn(
                        controller: controller,
                        appearanceState: controller.appearanceState
                    )
                        .frame(width: geometry.size.width * JadeLayout.trailingColumnRatio)
                        .transition(disableMotion ? .identity : .opacity.combined(with: .move(edge: .trailing)))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .animation(
                JadeMotion.resolve(JadeMotion.page, reduceMotion: disableMotion),
                value: showsAppearancePreview
            )
        }
    }

    private var navigationColumn: some View {
        let disableMotion = reduceMotion || controller.automated
        let filteredCore = SettingsDestination.coreDestinations.filter {
            matchesSettingsSearch(title: controller.text($0.titleKey), keywords: searchKeywords(for: $0))
        }
        let activePluginSettings = visiblePluginSettingsDescriptors.filter {
            matchesSettingsSearch(
                title: controller.localizedPluginText($0.titleKey, pluginID: $0.pluginID),
                keywords: $0.pluginID
            )
        }
        let filteredFooter = SettingsDestination.footerDestinations(showDesignSystem: controller.showsDesignSystemSettings).filter {
            matchesSettingsSearch(title: controller.text($0.titleKey), keywords: searchKeywords(for: $0))
        }

        return VStack(alignment: .leading, spacing: 6) {
            ScrollView {
                VStack(alignment: .leading, spacing: 5) {
                    if filteredCore.isEmpty && activePluginSettings.isEmpty && filteredFooter.isEmpty {
                        Text(controller.text("component.results.none"))
                            .font(JadeTypography.caption)
                            .foregroundStyle(JadePalette.muted)
                            .frame(maxWidth: .infinity, minHeight: 72)
                    } else {
                        ForEach(filteredCore, id: \.self) { destination in
                            sidebarRow(
                                title: controller.text(destination.titleKey),
                                icon: destination.icon,
                                destination: destination,
                                disableMotion: disableMotion
                            )
                        }

                        if !activePluginSettings.isEmpty {
                            if !filteredCore.isEmpty {
                                JadeDivider(style: .filigree, opacity: 0.24)
                                    .padding(.vertical, 5)
                                    .padding(.horizontal, 4)
                            }

                            Text(controller.text("settings.sidebar.enabledPlugins"))
                                .font(JadeTypography.micro)
                                .foregroundStyle(JadePalette.muted)
                                .padding(.horizontal, 9)
                                .padding(.bottom, 2)
                                .accessibilityAddTraits(.isHeader)

                            ForEach(activePluginSettings) { descriptor in
                                let destination = SettingsDestination.plugin(id: descriptor.pluginID)
                                let icon = JadeIconName.resolve(descriptor.iconName, fallback: .plugins)
                                sidebarRow(
                                    title: controller.localizedPluginText(descriptor.titleKey, pluginID: descriptor.pluginID),
                                    icon: icon,
                                    destination: destination,
                                    height: 40,
                                    iconSize: 20,
                                    disableMotion: disableMotion
                                )
                            }
                        }
                    }
                }
                .padding(.bottom, 6)
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled(false)
            .clipped()

            if !filteredFooter.isEmpty {
                JadeDivider(style: .filigree, opacity: 0.24)
                    .padding(.horizontal, 4)

                VStack(spacing: 5) {
                    ForEach(filteredFooter, id: \.self) { destination in
                        sidebarRow(
                            title: controller.text(destination.titleKey),
                            icon: destination.icon,
                            destination: destination,
                            height: 42,
                            iconSize: 22,
                            disableMotion: disableMotion
                        )
                    }
                }
                .padding(.bottom, 12)
            }
        }
        .padding(.horizontal, 10)
        .padding(.top, 14)
        .frame(maxHeight: .infinity, alignment: .top)
        .jadeSurface(.shell, radius: 21)
    }

    private func sidebarRow(
        title: String,
        icon: JadeIconName,
        destination: SettingsDestination,
        height: CGFloat = 46,
        iconSize: CGFloat = 23,
        disableMotion: Bool
    ) -> some View {
        let isSelected = selectedDestination == destination
        return JadeSelectableRow(
            title,
            selected: isSelected,
            height: height,
            radius: 13,
            fontSize: 15,
            horizontalPadding: 9,
            spacing: 8,
            titleLineLimit: 2,
            selectionNamespace: settingsTabNamespace,
            selectionMatchID: "settings-tab-selection"
        ) {
            withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: disableMotion)) {
                selectedDestination = destination
            }
        } leading: {
            JadeIcon(
                name: icon,
                size: iconSize,
                style: isSelected ? .relief : .duoJade,
                useSemanticMaterial: true
            )
            .frame(width: 24)
        }
        .accessibilityIdentifier(destination.accessibilityID)
    }

    @ViewBuilder private var contentColumn: some View {
        switch selectedDestination {
        case .general:
            SettingsPanelShell(
                icon: .settings,
                title: controller.text("settings.tab.general")
            ) {
                GeneralSettingsView(controller: controller)
            }
        case .appearance:
            SettingsPanelShell(
                icon: .palette,
                title: controller.text("settings.tab.appearance")
            ) {
                AppearanceSettingsView(
                    controller: controller,
                    appearanceState: controller.appearanceState,
                    onOpenIslandSettings: { selectedDestination = .island }
                )
            }
        case .island:
            SettingsPanelShell(
                icon: .weaveIsland,
                title: controller.text("settings.tab.island")
            ) {
                IslandSettingsView(controller: controller)
            }
        case .plugins:
            PluginsAndMarketplaceSettingsView(
                controller: controller,
                pluginState: controller.pluginState,
                appearanceState: controller.appearanceState,
                onOpenPluginSettings: { pluginID in
                    selectedDestination = .plugin(id: pluginID)
                }
            )
        case .shortcuts:
            SettingsPanelShell(
                icon: .command,
                title: controller.text("settings.tab.shortcuts")
            ) {
                ShortcutsSettingsView(
                    controller: controller,
                    standaloneWindow: standaloneWindow,
                    onOpenPlugins: { selectedDestination = .plugins }
                )
            }
        case .privacy:
            SettingsPanelShell(
                icon: .shield,
                title: controller.text("settings.tab.privacy")
            ) {
                PrivacyPermissionsSettingsView(
                    controller: controller,
                    onOpenClipboardSettings: {
                        if controller.isPluginEnabled(BuiltInPluginID.clipboard) {
                            selectedDestination = .plugin(id: BuiltInPluginID.clipboard)
                        } else {
                            selectedDestination = .plugins
                        }
                    },
                    onOpenPluginSettings: { pluginID in
                        if controller.pluginSettingsDescriptor(for: pluginID) != nil {
                            selectedDestination = .plugin(id: pluginID)
                        } else {
                            selectedDestination = .plugins
                        }
                    }
                )
            }
        case .plugin(let pluginID):
            PluginSettingsHostView(
                controller: controller,
                pluginID: pluginID,
                onOpenPrivacy: { selectedDestination = .privacy },
                onPluginDisabled: { selectedDestination = .plugins }
            )
        case .about:
            aboutPanel
        case .designSystem:
            #if DEBUG || WEAVE_DEV_UI
            DesignSystemSettingsPage(text: controller.text)
            #else
            aboutPanel
            #endif
        }
    }

    private var aboutPanel: some View {
        SettingsPanelShell(icon: .info, title: controller.text("settings.tab.about")) {
            AboutSettingsView(
                controller: controller,
                onOpenPrivacy: { selectedDestination = .privacy },
                onOpenIsland: { selectedDestination = .island },
                onOpenDeskSettings: {
                    if controller.pluginSettingsDescriptor(for: BuiltInPluginID.desk) != nil {
                        selectedDestination = .plugin(id: BuiltInPluginID.desk)
                    } else {
                        selectedDestination = .plugins
                    }
                },
                onOpenPlugins: { selectedDestination = .plugins },
                onOpenShortcuts: { selectedDestination = .shortcuts }
            )
        }
    }
}

// MARK: - Shared Jade Settings Primitives

struct SettingsPanelShell<HeaderTrailing: View, Content: View>: View {
    @Environment(\.jadeAppearance) private var appearance
    let icon: JadeIconName
    let title: String
    @ViewBuilder let headerTrailing: () -> HeaderTrailing
    @ViewBuilder let content: () -> Content

    init(
        icon: JadeIconName,
        title: String,
        @ViewBuilder headerTrailing: @escaping () -> HeaderTrailing,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.icon = icon
        self.title = title
        self.headerTrailing = headerTrailing
        self.content = content
    }

    init(
        icon: JadeIconName,
        title: String,
        @ViewBuilder content: @escaping () -> Content
    ) where HeaderTrailing == EmptyView {
        self.icon = icon
        self.title = title
        self.headerTrailing = { EmptyView() }
        self.content = content
    }

    var body: some View {
        let density = appearance.density
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 11) {
                JadeGlyph(icon, size: 40)
                Text(title)
                    .font(JadeTypography.panelTitle)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 12)
                headerTrailing()
            }
            .padding(.horizontal, density.cardPadding + 2)
            .padding(.top, density.cardPadding)
            .padding(.bottom, max(8, density.rowSpacing))

            JadeDivider(opacity: 0.22)
                .padding(.horizontal, 16)

            ScrollView {
                VStack(alignment: .leading, spacing: density.sectionSpacing) {
                    content()
                }
                .padding(density.cardPadding + 2)
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled(false)
            .clipped()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .jadeSurface(.shell, radius: 21)
    }
}

struct SettingsToggleCardRow: View {
    let title: String
    @Binding var isOn: Bool

    var body: some View {
        HStack {
            Text(title)
                .font(JadeTypography.label)
                .foregroundStyle(JadePalette.ink)
            Spacer(minLength: 8)
            Toggle(title, isOn: $isOn)
                .toggleStyle(.jadeSwitch)
                .labelsHidden()
        }
    }
}

struct SettingsDropdownRow: View {
    @Environment(\.jadeAppearance) private var appearance
    let title: String
    @Binding var selection: String
    let options: [String]
    var controlMaxWidth: CGFloat = 210

    var body: some View {
        let controlHeight = max(31, 35 + appearance.density.rowHeightDelta)
        HStack(spacing: 12) {
            Text(title)
                .font(JadeTypography.label)
                .foregroundStyle(JadePalette.ink)
                .lineLimit(2)
            Spacer(minLength: 12)
            JadeDropdown(
                label: title,
                value: $selection,
                options: options,
                height: controlHeight,
                radius: controlHeight / 2,
                fontSize: 14,
                maxWidth: controlMaxWidth
            )
        }
    }
}

struct SettingsSegmentedRow: View {
    @Environment(\.jadeAppearance) private var appearance
    let title: String
    let options: [String]
    @Binding var selection: Int
    var controlMaxWidth: CGFloat = 276

    var body: some View {
        let controlHeight = max(27, 30 + appearance.density.rowHeightDelta)
        HStack(spacing: 12) {
            Text(title)
                .font(JadeTypography.label)
                .foregroundStyle(JadePalette.ink)
                .lineLimit(2)
            Spacer(minLength: 12)
            JadeSegmentedControl(
                titles: options,
                selection: $selection,
                style: .celadon,
                height: controlHeight,
                fontSize: 13,
                maxWidth: controlMaxWidth
            )
        }
    }
}
