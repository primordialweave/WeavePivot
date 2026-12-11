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
    weak var chromeWindow: NSWindow?

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast

    @State private var selectedDestination: SettingsDestination
    @State private var navigationDirection: Int = 1

    init(
        controller: ApplicationController,
        standaloneWindow: Bool = false,
        startsOnClipboard: Bool = false,
        initialDestination: SettingsDestination? = nil,
        searchQuery: String = "",
        chromeWindow: NSWindow? = nil
    ) {
        self.controller = controller
        self.standaloneWindow = standaloneWindow
        self.searchQuery = searchQuery
        self.chromeWindow = chromeWindow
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
        case .appearance: "theme dark light jade wallpaper weft obsidian gold classic 主题 深色 浅色 外观 玉石 金纬 如意金纬 玄金经典 动效"
        case .island: "island notch dynamic rim gesture swipe hover preview wukong ruyi gold weft 织岛 刘海 悟空 金箍棒 金纬 玄金 黑金 边光 手势 悬停 预览 录屏隐身"
        case .plugins: "extensions modules 插件 模块 场景"
        case .shortcuts: "hotkey keybinding keyboard 快捷键 热键"
        case .privacy: "permission screen recording accessibility redact mist 权限 隐私 脱敏 雾隐"
        case .plugin(let id): id
        case .about: "version license 关于 版本"
        case .designSystem: "tokens components 设计系统 组件"
        }
    }

    private struct SettingsDeckInvalidationToken: Equatable {
        let languageCode: String
        let accent: JadeMaterial
        let resolvedScheme: ColorScheme
        let appearance: AppearancePreferences
        let standaloneWindow: Bool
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

    private var orderedDestinations: [SettingsDestination] {
        SettingsDestination.coreDestinations
            + visiblePluginSettingsDescriptors.map { .plugin(id: $0.pluginID) }
            + SettingsDestination.footerDestinations(showDesignSystem: controller.showsDesignSystemSettings)
    }

    private func selectDestination(_ destination: SettingsDestination) {
        guard destination != selectedDestination else { return }
        let order = orderedDestinations
        navigationDirection = JadeSharedAxisSpec.direction(
            from: order.firstIndex(of: selectedDestination),
            to: order.firstIndex(of: destination)
        )
        // Mutate synchronously with zero SwiftUI transaction animation so `ScrollView` never enters
        // `AnimatableFrameAttribute` layout thrashing; `JadeWarmTabDeck` runs the 120 Hz GPU spring.
        selectedDestination = destination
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
                        if let chromeWindow {
                            HStack(spacing: 8) {
                                JadeWindowControls(window: chromeWindow, localize: controller.text)
                                JadeWindowDragRegion()
                            }
                            .frame(height: 34)
                        }
                        if runtimeState.isStorageDegraded {
                            storageDegradedBanner
                        }
                        settingsColumns
                    }
                    .padding(12)
                    .ignoresSafeArea(.container, edges: .top)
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
            JadeWallpaper.prewarmAllBackdropThumbnails()
            if controller.pluginState.pluginSnapshots.isEmpty {
                await controller.refreshPluginRegistryState()
            }
            if let requested = appearanceState.requestedSettingsDestination {
                selectedDestination = requested
                appearanceState.requestedSettingsDestination = nil
            }
        }
        .background {
            SettingsDestinationRequestObserver(
                appearanceState: appearanceState,
                controller: controller,
                standaloneWindow: standaloneWindow
            ) { requested in
                selectDestination(requested)
            }
        }
        .onChange(of: visiblePluginSettingsDescriptors.map(\.pluginID)) { _, activeIDs in
            if case .plugin(let currentID) = selectedDestination, !activeIDs.contains(currentID) {
                selectDestination(.plugins)
            }
        }
        .onChange(of: controller.showsDesignSystemSettings) { _, visible in
            if !visible && selectedDestination == .designSystem {
                selectDestination(.about)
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
                selectDestination(first)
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
        let appearanceState = controller.appearanceState
        let accent = appearanceState.accentMaterial
        let appearance = appearanceState.appearancePreferences
        let resolvedScheme = appearanceState.resolvedColorScheme
        let disableMotion = reduceMotion || controller.suppressesMotion
        let rhythm = appearance.motionRhythm
        let token = SettingsDeckInvalidationToken(
            languageCode: appearanceState.language.rawValue,
            accent: accent,
            resolvedScheme: resolvedScheme,
            appearance: appearance,
            standaloneWindow: standaloneWindow,
            automated: controller.automated,
            reduceMotion: disableMotion,
            reduceTransparency: reduceTransparency,
            highContrast: colorSchemeContrast == .increased
        )

        return HStack(alignment: .top, spacing: JadeLayout.columnSpacing) {
            navigationColumn
                .frame(width: standaloneWindow ? 186 : 196)
                .frame(maxHeight: .infinity, alignment: .top)

            JadeWarmTabDeck(
                activeKey: selectedDestination,
                direction: navigationDirection,
                evictionSignature: currentThemeSignature,
                invalidationToken: token,
                rhythm: rhythm,
                disableMotion: disableMotion
            ) { destination in
                contentColumn(for: destination)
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
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var navigationColumn: some View {
        let disableMotion = reduceMotion || controller.suppressesMotion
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

        return ZStack(alignment: .topLeading) {
            // Decoupled shell surface (mirrors ShellHubView.sidebarSurface): selection changes
            // never invalidate or re-rasterize the full-height shell gradient / filigree border.
            Color.clear
                .jadeSurface(.shell, radius: 21)
                .allowsHitTesting(false)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 6) {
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
                .frame(minHeight: 0, maxHeight: .infinity)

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
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private func sidebarRow(
        title: String,
        icon: JadeIconName,
        destination: SettingsDestination,
        height: CGFloat = 46,
        iconSize: CGFloat = 23,
        disableMotion: Bool
    ) -> some View {
        SettingsSidebarRowButton(
            title: title,
            icon: icon,
            selected: selectedDestination == destination,
            height: height,
            iconSize: iconSize,
            accessibilityID: destination.accessibilityID
        ) {
            selectDestination(destination)
        }
        .equatable()
    }

    @ViewBuilder
    private func contentColumn(for destination: SettingsDestination) -> some View {
        switch destination {
        case .general:
            SettingsPanelShell(
                icon: .settings,
                title: controller.text("settings.tab.general")
            ) {
                GeneralSettingsView(controller: controller)
            }
        case .appearance:
            GeometryReader { geo in
                let previewRatio = JadeLayout.trailingColumnRatio / max(0.2, 1.0 - JadeLayout.leadingColumnRatio)
                let previewWidth = max(210, min(330, geo.size.width * previewRatio))
                HStack(alignment: .top, spacing: JadeLayout.columnSpacing) {
                    SettingsPanelShell(
                        icon: .palette,
                        title: controller.text("settings.tab.appearance")
                    ) {
                        AppearanceSettingsView(
                            controller: controller,
                            appearanceState: controller.appearanceState,
                            onOpenIslandSettings: { selectDestination(.island) }
                        )
                    }
                    AppearancePreviewColumn(
                        controller: controller,
                        appearanceState: controller.appearanceState
                    )
                    .frame(width: previewWidth)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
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
                    selectDestination(.plugin(id: pluginID))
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
                    onOpenPlugins: { selectDestination(.plugins) }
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
                            selectDestination(.plugin(id: BuiltInPluginID.clipboard))
                        } else {
                            selectDestination(.plugins)
                        }
                    },
                    onOpenPluginSettings: { pluginID in
                        if controller.pluginSettingsDescriptor(for: pluginID) != nil {
                            selectDestination(.plugin(id: pluginID))
                        } else {
                            selectDestination(.plugins)
                        }
                    }
                )
            }
        case .plugin(let pluginID):
            PluginSettingsHostView(
                controller: controller,
                pluginID: pluginID,
                onOpenPrivacy: { selectDestination(.privacy) },
                onPluginDisabled: { selectDestination(.plugins) }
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
                onOpenPrivacy: { selectDestination(.privacy) },
                onOpenIsland: { selectDestination(.island) },
                onOpenDeskSettings: {
                    if controller.pluginSettingsDescriptor(for: BuiltInPluginID.desk) != nil {
                        selectDestination(.plugin(id: BuiltInPluginID.desk))
                    } else {
                        selectDestination(.plugins)
                    }
                },
                onOpenPlugins: { selectDestination(.plugins) },
                onOpenShortcuts: { selectDestination(.shortcuts) }
            )
        }
    }
}

/// Zero-size observer isolating `requestedSettingsDestination` mutations so resetting it to `nil`
/// never triggers a redundant second `ShellSettingsView.body` invalidation pass.
private struct SettingsDestinationRequestObserver: View {
    let appearanceState: ShellAppearanceState
    let controller: ApplicationController
    let standaloneWindow: Bool
    let onSelect: (SettingsDestination) -> Void

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onChange(of: appearanceState.requestedSettingsDestination) { _, requested in
                guard let requested else { return }
                let standaloneVisible = controller.windows.settings?.isVisible == true
                guard standaloneWindow || (!standaloneVisible && controller.appearanceState.selectedHubTab == .settings) else {
                    return
                }
                onSelect(requested)
                appearanceState.requestedSettingsDestination = nil
            }
    }
}

/// Equatable sidebar row leaf so switching Settings tabs only diffs the 2 rows whose `selected`
/// state flipped instead of all 12+ rows and dividers.
private struct SettingsSidebarRowButton: View, Equatable {
    let title: String
    let icon: JadeIconName
    let selected: Bool
    let height: CGFloat
    let iconSize: CGFloat
    let accessibilityID: String
    let action: () -> Void

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.title == rhs.title &&
        lhs.icon == rhs.icon &&
        lhs.selected == rhs.selected &&
        lhs.height == rhs.height &&
        lhs.iconSize == rhs.iconSize &&
        lhs.accessibilityID == rhs.accessibilityID
    }

    var body: some View {
        JadeSelectableRow(
            title,
            selected: selected,
            height: height,
            radius: 13,
            fontSize: 15,
            horizontalPadding: 9,
            spacing: 8,
            titleLineLimit: 2
        ) {
            action()
        } leading: {
            JadeIcon(
                name: icon,
                size: iconSize,
                style: selected ? .relief : .duoJade,
                useSemanticMaterial: true
            )
            .frame(width: 24)
        }
        .accessibilityIdentifier(accessibilityID)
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
                LazyVStack(alignment: .leading, spacing: density.sectionSpacing) {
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
