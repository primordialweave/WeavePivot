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
    var fixedTheme: ShellWindowThemeSnapshot? = nil

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.jadeWarmTabActivity) private var enclosingWarmTabActivity

    @State private var selectedDestination: SettingsDestination
    @State private var navigationDirection: Int = 1
    @State private var navigationCause: JadeWarmTabNavigationCause = .pointerClick

    private struct PluginSearchKeywordCacheKey: Hashable {
        let pluginID: String
        let languageCode: String
    }

    @MainActor
    private static var cachedPluginSearchKeywords: [PluginSearchKeywordCacheKey: String] = [:]

    init(
        controller: ApplicationController,
        standaloneWindow: Bool = false,
        startsOnClipboard: Bool = false,
        initialDestination: SettingsDestination? = nil,
        searchQuery: String = "",
        chromeWindow: NSWindow? = nil,
        fixedTheme: ShellWindowThemeSnapshot? = nil
    ) {
        self.controller = controller
        self.standaloneWindow = standaloneWindow
        self.searchQuery = searchQuery
        self.chromeWindow = chromeWindow
        self.fixedTheme = fixedTheme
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

    private func matchesSettingsSearch(title: String, keywords: @autoclosure () -> String = "") -> Bool {
        let query = trimmedSearchQuery
        guard !query.isEmpty else { return true }
        let lowered = query.lowercased()
        let resolvedKeywords = keywords()
        let haystack = resolvedKeywords.isEmpty ? title : "\(title) \(resolvedKeywords)"
        if haystack.lowercased().contains(lowered) { return true }
        return ClipboardPinyinHelper.matchesPinyin(query: lowered, in: haystack)
    }

    private func searchKeywords(for destination: SettingsDestination) -> String {
        switch destination {
        case .general: "language startup launch login dock update window screen display spaces drag hide quit confirm haptic sound storage cache clean finder backup export import reset 语言 通用 基础 启动 开机 自启 程序坞 更新 窗口 屏幕 显示器 桌面 空间 拖出 隐藏 退出 确认 触感 触觉 音效 声音 存储 缓存 清理 访达 备份 导出 导入 恢复 默认"
        case .appearance: "theme dark light jade accent color wallpaper backdrop translucency density corner radius filigree trim sidebar motion animation font typography size code icon menubar dot reset 主题 深色 浅色 外观 配色 强调色 玉石 玉色 背景 通透 密度 圆角 纹饰 边框 侧栏 动画 动效 字体 字号 等宽 代码 图标 菜单栏 圆点 恢复 默认"
        case .island: "island notch dynamic rim glow gesture swipe hover click preview wukong ruyi companion hair clone satellite gold weft card layout size zoom motion ripple haptic trackpad drag magnet shake pouch widget bento compartment tab display monitor notchless pill fullscreen screen capture recording hide reset 织岛 刘海 悟空 如意棒 陪伴 猴毛 分身 灵珠 金纬 卡片 尺寸 放大 黑金 边光 配色 预设 手势 滑动 悬停 单击 预览 动画 水波 触控板 震动 拖拽 吸附 摇晃 暂存囊 插件 微件 顶部 舱室 标签页 编排 多屏 显示器 无刘海 胶囊 全屏 录屏 共享屏幕 隐藏 重置 恢复 默认"
        case .plugins: "extensions modules plugins marketplace catalog profile workspace scene coding capture focus presentation install uninstall quarantine ed25519 signing key weaveplugin 插件 扩展 模块 市场 发现 工作场景 场景 编码 截图 采集 专注 演示 安装 卸载 隔离 验签 公钥 权限 本地包"
        case .shortcuts: "hotkey keybinding keyboard shortcut record rebind clear reset conflict island clipboard capture mist quick menu paste queue scrolling fullscreen delayed 快捷键 热键 键位 录制 修改 清除 恢复 默认 冲突 织岛 剪贴板 截图 录屏 雾隐 长图 队列"
        case .privacy: "permission screen recording accessibility redact mist calendar automation clipboard folder network revoke offline helper excluded apps 权限 隐私 脱敏 雾隐 屏幕录制 辅助功能 日历 自动化 剪贴板 文件夹 联网 撤权 离线 权限助手 排除应用 敏感过滤"
        case .plugin(let id):
            cachedSearchKeywordsForPlugin(id)
        case .about: "version build license gpl copyright github open source update check diagnostics logs data folder storage architecture system developer 关于 版本 构建 开源 协议 版权 更新 检查更新 诊断 日志 数据目录 存储 架构 系统 开发者"
        case .designSystem: "tokens components 设计系统 组件"
        }
    }

    private func cachedSearchKeywordsForPlugin(_ pluginID: String) -> String {
        let key = PluginSearchKeywordCacheKey(
            pluginID: pluginID,
            languageCode: controller.appearanceState.language.rawValue
        )
        if let cached = Self.cachedPluginSearchKeywords[key] {
            return cached
        }
        let computed = Self.pluginSearchKeywords(
            pluginID: pluginID,
            descriptor: controller.pluginSettingsDescriptor(for: pluginID),
            summaryKey: controller.pluginState.pluginSnapshots.first(where: { $0.id == pluginID })?.manifest.summaryKey,
            localize: { tokenKey in controller.localizedPluginText(tokenKey, pluginID: pluginID) }
        )
        if Self.cachedPluginSearchKeywords.count >= 64 {
            Self.cachedPluginSearchKeywords.removeAll(keepingCapacity: true)
        }
        Self.cachedPluginSearchKeywords[key] = computed
        return computed
    }

    static func pluginSearchKeywords(
        pluginID: String,
        descriptor: PluginSettingsDescriptor?,
        summaryKey: String?,
        localize: (String) -> String
    ) -> String {
        var tokens: [String] = [pluginID]
        if let summaryKey {
            tokens.append(localize(summaryKey))
        }
        if let descriptor {
            tokens.append(localize(descriptor.titleKey))
            switch descriptor.presentation {
            case .declarative(let schema):
                for section in schema.sections {
                    tokens.append(localize(section.titleKey))
                    for field in section.fields {
                        tokens.append(field.id)
                        tokens.append(localize(field.titleKey))
                        switch field.control {
                        case .segmented(let options, _), .dropdown(let options, _), .multiSelect(let options, _):
                            for option in options {
                                tokens.append(localize(option.titleKey))
                            }
                        default:
                            break
                        }
                    }
                }
            case .builtInCustom:
                if pluginID == BuiltInPluginID.clipboard {
                    let clipboardKeys = [
                        "settings.clipboard.recordingSection",
                        "settings.clipboard.captureTypes",
                        "settings.clipboard.recordOtherDevices",
                        "settings.clipboard.autoOCR",
                        "settings.clipboard.excludedAppsTitle",
                        "settings.clipboard.advancedPrivacy",
                        "settings.clipboard.sensitiveSection",
                        "settings.clipboard.sensitiveEnabled",
                        "settings.clipboard.retentionSection",
                        "settings.clipboard.storageMode",
                        "settings.clipboard.storageLocal",
                        "settings.clipboard.storageSession",
                        "settings.clipboard.retentionDays",
                        "settings.clipboard.maxItems",
                        "settings.clipboard.ephemeralBurn",
                        "settings.clipboard.backup.export",
                        "settings.clipboard.backup.import",
                        "settings.clipboard.pasteSection",
                        "settings.clipboard.returnAction",
                        "settings.clipboard.actionCopy",
                        "settings.clipboard.actionPaste",
                        "settings.clipboard.defaultFormat",
                        "settings.clipboard.formatOriginal",
                        "settings.clipboard.formatPlainText",
                        "settings.clipboard.keepBrowserHTML",
                        "settings.clipboard.moveToTopOnPaste",
                        "settings.clipboard.allowUniversalHandoff",
                        "settings.clipboard.plainTextApps",
                        "settings.clipboard.rulesSection",
                        "settings.clipboard.rulesEnabled",
                        "settings.clipboard.ai.section",
                        "settings.clipboard.ai.enabled"
                    ]
                    tokens.append(contentsOf: clipboardKeys.map(localize))
                    tokens.append(
                        "ocr regex handoff universal clipboard weaveclip backup burn ephemeral plain text html direct paste automation rules apple intelligence 通用剪贴板 阅后即焚 自动焚毁 正则 排除应用 加密备份 直接粘贴 纯文本 自动化规则 本机智能 apple智能"
                    )
                }
            }
        }
        return tokens.joined(separator: " ")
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

    private func selectDestination(
        _ destination: SettingsDestination,
        cause: JadeWarmTabNavigationCause = .pointerClick
    ) {
        guard destination != selectedDestination else { return }
        let order = orderedDestinations
        navigationDirection = JadeSharedAxisSpec.direction(
            from: order.firstIndex(of: selectedDestination),
            to: order.firstIndex(of: destination)
        )
        navigationCause = cause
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
        let theme = fixedTheme ?? (chromeWindow as? ShellWindow)?.themeLatch.snapshot ?? appearanceState.themeSnapshot
        let accent = theme.accent
        let appearance = theme.appearance
        let resolvedScheme = theme.resolvedScheme
        let language = theme.language

        let chromeTheme = SettingsChromeThemeModifier(
            accent: accent,
            appearance: appearance,
            language: language,
            resolvedScheme: resolvedScheme
        )

        Group {
            if standaloneWindow {
                ZStack {
                    JadeWallpaper(useGPULayer: true)
                        .modifier(chromeTheme)
                        .ignoresSafeArea()
                    VStack(spacing: 8) {
                        if runtimeState.isStorageDegraded {
                            storageDegradedBanner
                                .modifier(chromeTheme)
                        }
                        settingsColumns(theme: theme)
                    }
                    .padding([.horizontal, .bottom], 12)
                    .padding(.top, 52)
                    .ignoresSafeArea(.container, edges: .top)
                }
            } else {
                settingsColumns(theme: theme)
            }
        }
        .disabled(controller.automated)
        .task {
            if controller.pluginState.pluginSnapshots.isEmpty {
                await controller.refreshPluginRegistryState()
            }
            if let requested = appearanceState.requestedSettingsDestination,
               appearanceState.requestedSettingsTarget.shouldConsume(
                   standaloneWindow: standaloneWindow,
                   standaloneVisible: controller.windows.settings?.isVisible == true,
                   hubSelectedTab: controller.appearanceState.selectedHubTab
               ) {
                selectedDestination = requested
                appearanceState.requestedSettingsDestination = nil
                appearanceState.requestedSettingsTarget = .any
            }
            // Yield until any active Window Portal spring finishes before decoding wallpaper thumbnails.
            await JadeTransitionActivity.shared.waitUntilTransitionsSettle(pollIntervalMs: 80, maxWaitMs: 1_500)
            guard !Task.isCancelled else { return }
            JadeWallpaper.prewarmAllBackdropThumbnails()
        }
        .background {
            SettingsDestinationRequestObserver(
                appearanceState: appearanceState,
                controller: controller,
                standaloneWindow: standaloneWindow
            ) { requested in
                selectDestination(requested, cause: .deepLink)
            }
        }
        .onChange(of: visiblePluginSettingsDescriptors.map(\.pluginID)) { _, activeIDs in
            if case .plugin(let currentID) = selectedDestination, !activeIDs.contains(currentID) {
                selectDestination(.plugins, cause: .deepLink)
            }
        }
        .onChange(of: controller.showsDesignSystemSettings) { _, visible in
            if !visible && selectedDestination == .designSystem {
                selectDestination(.about, cause: .deepLink)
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
                    keywords: searchKeywords(for: .plugin(id: $0.pluginID))
                )
            }.map { SettingsDestination.plugin(id: $0.pluginID) }
            let footerMatches = SettingsDestination.footerDestinations(showDesignSystem: controller.showsDesignSystemSettings).filter {
                matchesSettingsSearch(title: controller.text($0.titleKey), keywords: searchKeywords(for: $0))
            }
            let allMatches = coreMatches + pluginMatches + footerMatches
            if let first = allMatches.first, !allMatches.contains(selectedDestination) {
                selectDestination(first, cause: .search)
            }
        }
        .jadeModal(
            isPresented: Binding(
                get: { controller.appUpdater.showsDialog },
                set: { if !$0 { controller.appUpdater.cancelDialogOperation() } }
            ),
            isDismissDisabled: controller.appUpdater.phase == .installing || controller.appUpdater.phase == .restarting
        ) {
            AppUpdateDialog(updater: controller.appUpdater, localize: controller.text)
        }
    }

    private var storageDegradedBanner: some View {
        JadeActionBanner(
            tone: .warning,
            message: controller.text("storage.fallback.memoryOnlyNotice")
        )
    }

    private func settingsColumns(theme: ShellWindowThemeSnapshot) -> some View {
        let accent = theme.accent
        let appearance = theme.appearance
        let resolvedScheme = theme.resolvedScheme
        let language = theme.language
        let evictionSig = "\(resolvedScheme == .dark ? "d" : "l")|\(appearance.backdropStyle.rawValue)|\(language.rawValue)"
        let oppositeScheme: ColorScheme = resolvedScheme == .dark ? .light : .dark
        let oppositeEvictionSig = "\(oppositeScheme == .dark ? "d" : "l")|\(appearance.backdropStyle.rawValue)|\(language.rawValue)"
        let normalizedAppearance: AppearancePreferences = {
            var copy = appearance
            copy.themeMode = resolvedScheme == .dark ? .obsidianDark : .celadonLight
            return copy
        }()
        let oppositeAppearance: AppearancePreferences = {
            var copy = appearance
            copy.themeMode = oppositeScheme == .dark ? .obsidianDark : .celadonLight
            return copy
        }()
        let disableMotion = reduceMotion || controller.suppressesMotion
        let rhythm = appearance.motionRhythm
        let highContrast = colorSchemeContrast == .increased
        let token = SettingsDeckInvalidationToken(
            languageCode: language.rawValue,
            accent: accent,
            resolvedScheme: resolvedScheme,
            appearance: normalizedAppearance,
            standaloneWindow: standaloneWindow,
            automated: controller.automated,
            reduceMotion: disableMotion,
            reduceTransparency: reduceTransparency,
            highContrast: highContrast
        )
        let oppositeToken = SettingsDeckInvalidationToken(
            languageCode: language.rawValue,
            accent: accent,
            resolvedScheme: oppositeScheme,
            appearance: oppositeAppearance,
            standaloneWindow: standaloneWindow,
            automated: controller.automated,
            reduceMotion: disableMotion,
            reduceTransparency: reduceTransparency,
            highContrast: highContrast
        )
        let chromeTheme = SettingsChromeThemeModifier(
            accent: accent,
            appearance: appearance,
            language: language,
            resolvedScheme: resolvedScheme
        )

        return HStack(alignment: .top, spacing: JadeLayout.columnSpacing) {
            navigationColumn
                .modifier(chromeTheme)
                .frame(width: standaloneWindow ? 186 : 196)
                .frame(maxHeight: .infinity, alignment: .top)

            let allowsBackgroundPrewarm = standaloneWindow || enclosingWarmTabActivity.isActive
            let allowsInnerAlternateTwin = standaloneWindow && !disableMotion
            JadeWarmTabDeck(
                activeKey: selectedDestination,
                direction: navigationDirection,
                evictionSignature: evictionSig,
                invalidationToken: token,
                rhythm: rhythm,
                disableMotion: disableMotion,
                transitionStyle: .layeredDepthDissolve(),
                navigationCause: navigationCause,
                maxCachedSlots: 7,
                prewarmKeys: allowsBackgroundPrewarm ? [.appearance, .island].filter { $0 != selectedDestination } : [],
                alternateTwinSignature: allowsInnerAlternateTwin ? oppositeEvictionSig : nil,
                alternateTwinToken: allowsInnerAlternateTwin ? oppositeToken : nil,
                alternateTwinBuilder: { destination in
                    makeSettingsDeckPage(
                        for: destination,
                        accent: accent,
                        language: language,
                        scheme: oppositeScheme,
                        pageAppearance: oppositeAppearance,
                        highContrast: highContrast
                    )
                }
            ) { destination in
                makeSettingsDeckPage(
                    for: destination,
                    accent: accent,
                    language: language,
                    scheme: resolvedScheme,
                    pageAppearance: destination == .appearance ? appearance : normalizedAppearance,
                    highContrast: highContrast
                )
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func makeSettingsDeckPage(
        for destination: SettingsDestination,
        accent: JadeMaterial,
        language: ShellLanguage,
        scheme: ColorScheme,
        pageAppearance: AppearancePreferences,
        highContrast: Bool
    ) -> some View {
        contentColumn(for: destination)
            .foregroundStyle(JadePalette.resolvedColor(.ink, isDark: scheme == .dark, highContrast: highContrast))
            .tint(accent.resolvedSpec(for: scheme).body)
            .environment(\.jadeAccentMaterial, accent)
            .environment(\.jadeAppearance, pageAppearance)
            .environment(\.jadeTypography, JadeTypographyScale(preferences: pageAppearance))
            .environment(\.jadeLanguage, language)
            .environment(\.colorScheme, scheme)
            .fontDesign(pageAppearance.fontStyle.swiftUIDesign)
            .disabled(controller.automated)
    }

    private var navigationColumn: some View {
        let disableMotion = reduceMotion || controller.suppressesMotion
        let hasSearch = !trimmedSearchQuery.isEmpty
        let allFooter = SettingsDestination.footerDestinations(showDesignSystem: controller.showsDesignSystemSettings)
        let filteredCore: [SettingsDestination] = hasSearch
            ? SettingsDestination.coreDestinations.filter {
                matchesSettingsSearch(title: controller.text($0.titleKey), keywords: searchKeywords(for: $0))
            }
            : SettingsDestination.coreDestinations
        let activePluginSettings: [PluginSettingsDescriptor] = hasSearch
            ? visiblePluginSettingsDescriptors.filter {
                matchesSettingsSearch(
                    title: controller.localizedPluginText($0.titleKey, pluginID: $0.pluginID),
                    keywords: searchKeywords(for: .plugin(id: $0.pluginID))
                )
            }
            : visiblePluginSettingsDescriptors
        let filteredFooter: [SettingsDestination] = hasSearch
            ? allFooter.filter {
                matchesSettingsSearch(title: controller.text($0.titleKey), keywords: searchKeywords(for: $0))
            }
            : allFooter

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
                                    rendersSelectionBackground: false,
                                    disableMotion: disableMotion
                                )
                                .jadeGlidingSelectionItem(destination, in: "settings-sidebar-rail")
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
                                        rendersSelectionBackground: false,
                                        disableMotion: disableMotion
                                    )
                                    .jadeGlidingSelectionItem(destination, in: "settings-sidebar-rail")
                                }
                            }
                        }
                    }
                    .jadeGlidingSelectionRail(
                        selection: selectedDestination,
                        in: "settings-sidebar-rail",
                        animatesChange: !disableMotion && navigationCause != .search && navigationCause != .keyboard
                    ) { _ in
                        JadeSelectionLozenge(radius: 13)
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
        rendersSelectionBackground: Bool = true,
        disableMotion: Bool
    ) -> some View {
        SettingsSidebarRowButton(
            title: title,
            icon: icon,
            selected: selectedDestination == destination,
            height: height,
            iconSize: iconSize,
            rendersSelectionBackground: rendersSelectionBackground,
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
                GeneralSettingsView(controller: controller, hostsUpdateDialog: false)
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
                            appearanceState: controller.appearanceState
                        )
                    }
                    AppearancePreviewColumn(
                        controller: controller,
                        appearanceState: controller.appearanceState
                    )
                    .modifier(SettingsInspectorStageModifier())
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
                onOpenShortcuts: { selectDestination(.shortcuts) },
                hostsUpdateDialog: false
            )
        }
    }
}

/// Applies theme/appearance environment strictly to Settings chrome siblings (`JadeWallpaper`,
/// window controls, left navigation rail) rather than above `JadeWarmTabDeck`, preventing macOS 26
/// `PlatformViewChild` environment bridging from invalidating parked alternate-theme Settings slots.
private struct SettingsChromeThemeModifier: ViewModifier {
    @Environment(\.colorSchemeContrast) private var contrast
    let accent: JadeMaterial
    let appearance: AppearancePreferences
    let language: ShellLanguage
    let resolvedScheme: ColorScheme

    func body(content: Content) -> some View {
        content
            .foregroundStyle(JadePalette.resolvedColor(.ink, isDark: resolvedScheme == .dark, highContrast: contrast == .increased))
            .tint(accent.resolvedSpec(for: resolvedScheme).body)
            .environment(\.jadeAccentMaterial, accent)
            .environment(\.jadeAppearance, appearance)
            .environment(\.jadeTypography, JadeTypographyScale(preferences: appearance))
            .environment(\.jadeLanguage, language)
            .environment(\.colorScheme, resolvedScheme)
            .fontDesign(appearance.fontStyle.swiftUIDesign)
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
                guard appearanceState.requestedSettingsTarget.shouldConsume(
                    standaloneWindow: standaloneWindow,
                    standaloneVisible: controller.windows.settings?.isVisible == true,
                    hubSelectedTab: controller.appearanceState.selectedHubTab
                ) else {
                    return
                }
                onSelect(requested)
                appearanceState.requestedSettingsDestination = nil
                appearanceState.requestedSettingsTarget = .any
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
    let rendersSelectionBackground: Bool
    let accessibilityID: String
    let action: () -> Void

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.title == rhs.title &&
        lhs.icon == rhs.icon &&
        lhs.selected == rhs.selected &&
        lhs.height == rhs.height &&
        lhs.iconSize == rhs.iconSize &&
        lhs.rendersSelectionBackground == rhs.rendersSelectionBackground &&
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
            titleLineLimit: 2,
            rendersSelectionBackground: rendersSelectionBackground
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled
    let icon: JadeIconName
    let title: String
    @ViewBuilder let headerTrailing: () -> HeaderTrailing
    @ViewBuilder let content: () -> Content
    @State private var stageWave = JadeSimpleCascadeWave()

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
            .jadeStageReveal(wave: stageWave, layer: .chrome)

            JadeDivider(opacity: 0.22)
                .padding(.horizontal, 16)

            ScrollView {
                VStack(alignment: .leading, spacing: density.sectionSpacing) {
                    content()
                }
                .padding(density.cardPadding + 2)
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .jadeStageReveal(
                    wave: stageWave,
                    layer: .primary,
                    animatesScale: false,
                    animatesOpacity: false
                )
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled(false)
            .clipped()
            .padding(.bottom, 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            // Keep the static shell surface behind the scroll viewport so scrolling does not re-clip the shell.
            Color.clear.jadeSurface(.shell, radius: 21)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .onJadeWarmTabActivation { active, kind in
            // Settings warm returns stay calm (outer `.layeredDepthDissolve` only, zero inner cascade)
            // while cold first reveal / evicted re-entry runs a subtle aligned reveal.
            if active && kind == .coldSwitch {
                if isEnabled {
                    stageWave.trigger(isTabEntry: true, reduceMotion: reduceMotion)
                }
            } else {
                stageWave.snapSettled()
            }
        }
    }
}

private struct SettingsInspectorStageModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled
    @State private var stageWave = JadeSimpleCascadeWave()

    func body(content: Content) -> some View {
        content
            .jadeStageReveal(wave: stageWave, layer: .inspector)
            .onJadeWarmTabActivation { active, kind in
                if active && kind == .coldSwitch {
                    if isEnabled {
                        stageWave.trigger(isTabEntry: true, reduceMotion: reduceMotion)
                    }
                } else {
                    stageWave.snapSettled()
                }
            }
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

struct SettingsAppleIntelligenceStatusPill: View {
    let availability: ClipboardIntelligenceAvailability
    let controller: ApplicationController

    var body: some View {
        HStack(spacing: 8) {
            JadeTagPill(
                title: controller.text(availability.localizationKey),
                icon: .lightbulbHint,
                material: availability.usesAppleIntelligence ? .imperialEmerald : .celadonJade,
                emphasis: .soft
            )
            Spacer(minLength: 0)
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
