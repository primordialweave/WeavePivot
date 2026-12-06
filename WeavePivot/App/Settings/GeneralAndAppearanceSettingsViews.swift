import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WeavePluginKit
import WeaveServices
import WeaveDesignSystem
import WeaveMediaUI

/// Core General application-level settings across 5 domains (`ADR-022`, `ADR-027`):
/// Language & Region, Startup & Presence, Window & Displays, Sensory Feedback, and Local Storage & Preferences.
/// Module-specific Desk preferences live on `DeskPlugin`'s own settings page.
struct GeneralSettingsView: View {
    let controller: ApplicationController

    @State private var isCleaningOrphans = false
    @State private var showingResetConfirm = false

    private static let storageLimitOptionsBytes = UserSettings.allowedManagedBlobSoftLimitBytes

    var body: some View {
        let appearanceState = controller.appearanceState
        let runtimeState = controller.runtimeState
        let general = runtimeState.generalPreferences
        let density = appearanceState.appearancePreferences.density
        let softLimitBytes = Self.normalizedSoftLimit(runtimeState.clipboardManagedBlobSoftLimitBytes)

        return VStack(alignment: .leading, spacing: density.sectionSpacing) {
            // MARK: 1. Language & Region
            JadeSectionHeader(appearanceState.text("settings.general.language.section"), showsRule: true)
            VStack(spacing: 12) {
                SettingsDropdownRow(
                    title: appearanceState.text("settings.language"),
                    selection: Binding(
                        get: { languageDisplayName(appearanceState.language) },
                        set: { selected in
                            controller.apply(.chooseLanguage(languageFromDisplayName(selected)))
                        }
                    ),
                    options: [appearanceState.text("language.system"), "简体中文", "English"]
                )
            }
            .padding(density.cardPadding)
            .jadeSurface(.card, radius: 16)

            // MARK: 2. Startup & Presence
            JadeSectionHeader(controller.text("settings.general.startup.section"), showsRule: true)
            VStack(spacing: 12) {
                SettingsDropdownRow(
                    title: controller.text("settings.general.startup.defaultTab"),
                    selection: Binding(
                        get: { defaultHubTabLabel(general.defaultHubTab) },
                        set: { selected in
                            let chosen = GeneralDefaultHubTab.allCases.first { defaultHubTabLabel($0) == selected } ?? .rememberLast
                            controller.updateGeneralPreferences { $0.defaultHubTab = chosen }
                        }
                    ),
                    options: GeneralDefaultHubTab.allCases.map(defaultHubTabLabel),
                    controlMaxWidth: 220
                )

                JadeDivider()

                SettingsSegmentedRow(
                    title: controller.text("settings.general.startup.presenceMode"),
                    options: AppPresenceMode.allCases.map(presenceModeLabel),
                    selection: Binding(
                        get: { AppPresenceMode.allCases.firstIndex(of: general.appPresenceMode) ?? 0 },
                        set: { idx in
                            guard AppPresenceMode.allCases.indices.contains(idx) else { return }
                            controller.updateGeneralPreferences { $0.appPresenceMode = AppPresenceMode.allCases[idx] }
                        }
                    ),
                    controlMaxWidth: 264
                )

                JadeDivider()

                SettingsToggleCardRow(
                    title: controller.text("settings.general.startup.openHubOnLaunch"),
                    isOn: Binding(
                        get: { general.openHubWindowOnLaunch },
                        set: { flag in
                            controller.updateGeneralPreferences { $0.openHubWindowOnLaunch = flag }
                        }
                    )
                )

                JadeDivider()

                SettingsToggleCardRow(
                    title: appearanceState.text("settings.general.startup.launchAtLogin"),
                    isOn: Binding(
                        get: { runtimeState.launchAtLoginState.isEffectivelyEnabled || general.launchAtLoginEnabled },
                        set: { enabled in
                            _ = controller.setLaunchAtLoginEnabled(enabled)
                        }
                    )
                )

                if runtimeState.launchAtLoginState == .requiresApproval {
                    HStack(spacing: 10) {
                        JadeTagPill(
                            title: controller.text("settings.general.launchAtLogin.requiresApproval"),
                            icon: .warning,
                            material: .amberHoney,
                            emphasis: .soft
                        )
                        Spacer(minLength: 8)
                        JadePill(
                            controller.text("settings.general.launchAtLogin.openSystemSettings"),
                            icon: .openExternal,
                            height: 30
                        ) {
                            controller.openSystemLoginItemsSettings()
                        }
                    }
                }
            }
            .padding(density.cardPadding)
            .jadeSurface(.card, radius: 16)

            // MARK: 3. Window & Displays
            JadeSectionHeader(controller.text("settings.general.window.section"), showsRule: true)
            VStack(spacing: 12) {
                SettingsDropdownRow(
                    title: controller.text("settings.general.window.targetScreen"),
                    selection: Binding(
                        get: { targetScreenLabel(general.hubTargetScreen) },
                        set: { selected in
                            let chosen = HubWindowTargetScreen.allCases.first { targetScreenLabel($0) == selected } ?? .mouseCursor
                            controller.updateGeneralPreferences { $0.hubTargetScreen = chosen }
                        }
                    ),
                    options: HubWindowTargetScreen.allCases.map(targetScreenLabel),
                    controlMaxWidth: 224
                )

                JadeDivider()

                SettingsSegmentedRow(
                    title: controller.text("settings.general.window.spacesBehavior"),
                    options: HubWindowSpacesBehavior.allCases.map(spacesBehaviorLabel),
                    selection: Binding(
                        get: { HubWindowSpacesBehavior.allCases.firstIndex(of: general.hubSpacesBehavior) ?? 0 },
                        set: { idx in
                            guard HubWindowSpacesBehavior.allCases.indices.contains(idx) else { return }
                            controller.updateGeneralPreferences { $0.hubSpacesBehavior = HubWindowSpacesBehavior.allCases[idx] }
                        }
                    ),
                    controlMaxWidth: 264
                )

                JadeDivider()

                SettingsToggleCardRow(
                    title: controller.text("settings.general.window.autoYieldOnDrag"),
                    isOn: Binding(
                        get: { general.autoYieldHubOnExternalDrag },
                        set: { flag in
                            controller.updateGeneralPreferences { $0.autoYieldHubOnExternalDrag = flag }
                        }
                    )
                )

                JadeDivider()

                SettingsToggleCardRow(
                    title: controller.text("settings.general.window.autoHideOnFocusLoss"),
                    isOn: Binding(
                        get: { general.autoHideHubOnFocusLoss },
                        set: { flag in
                            controller.updateGeneralPreferences { $0.autoHideHubOnFocusLoss = flag }
                        }
                    )
                )
            }
            .padding(density.cardPadding)
            .jadeSurface(.card, radius: 16)

            // MARK: 4. Sensory Feedback
            JadeSectionHeader(controller.text("settings.general.feedback.section"), showsRule: true)
            VStack(spacing: 12) {
                SettingsSegmentedRow(
                    title: controller.text("settings.general.feedback.haptics"),
                    options: GeneralHapticStyle.allCases.map(hapticStyleLabel),
                    selection: Binding(
                        get: { GeneralHapticStyle.allCases.firstIndex(of: general.hapticFeedbackStyle) ?? 1 },
                        set: { idx in
                            guard GeneralHapticStyle.allCases.indices.contains(idx) else { return }
                            controller.updateGeneralPreferences { $0.hapticFeedbackStyle = GeneralHapticStyle.allCases[idx] }
                        }
                    ),
                    controlMaxWidth: 256
                )

                JadeDivider()

                SettingsToggleCardRow(
                    title: controller.text("settings.general.feedback.soundEffects"),
                    isOn: Binding(
                        get: { general.soundEffectsEnabled },
                        set: { flag in
                            controller.updateGeneralPreferences { $0.soundEffectsEnabled = flag }
                        }
                    )
                )
            }
            .padding(density.cardPadding)
            .jadeSurface(.card, radius: 16)

            // MARK: 5. Local Storage & Preferences Backup
            JadeSectionHeader(controller.text("settings.general.storage.section"), showsRule: true)
            VStack(spacing: 12) {
                SettingsSegmentedRow(
                    title: controller.text("settings.general.storage.softLimit"),
                    options: Self.storageLimitOptionsBytes.map(storageLimitLabel),
                    selection: Binding(
                        get: { Self.storageLimitOptionsBytes.firstIndex(of: softLimitBytes) ?? 1 },
                        set: { idx in
                            guard Self.storageLimitOptionsBytes.indices.contains(idx) else { return }
                            var updated = controller.currentUserSettings
                            updated.clipboardManagedBlobSoftLimitBytes = Self.storageLimitOptionsBytes[idx]
                            controller.updateClipboardSettings(updated)
                        }
                    ),
                    controlMaxWidth: 280
                )

                storageUsageBar(usedBytes: runtimeState.managedStorageBytes, limitBytes: softLimitBytes)

                JadeDivider()

                HStack(spacing: 8) {
                    JadePill(
                        controller.text("settings.general.backup.export"),
                        icon: .export,
                        height: 32
                    ) {
                        runExportPreferences()
                    }
                    .accessibilityIdentifier("settings.general.exportPreferences")

                    JadePill(
                        controller.text("settings.general.backup.import"),
                        icon: .importFile,
                        height: 32
                    ) {
                        runImportPreferences()
                    }
                    .accessibilityIdentifier("settings.general.importPreferences")

                    Spacer(minLength: 8)

                    JadePill(
                        controller.text("settings.general.backup.resetDefaults"),
                        icon: .revertOriginal,
                        emphasis: .soft,
                        height: 32
                    ) {
                        showingResetConfirm = true
                    }
                    .accessibilityIdentifier("settings.general.resetDefaults")
                }
            }
            .padding(density.cardPadding)
            .jadeSurface(.card, radius: 16)
        }
        .task {
            controller.refreshLaunchAtLoginState()
            await controller.refreshManagedStorageUsageAsync()
        }
        .sheet(isPresented: $showingResetConfirm) {
            JadeAlertDialog(
                tone: .warning,
                title: controller.text("settings.general.backup.resetConfirmTitle"),
                message: controller.text("settings.general.backup.resetConfirmMessage"),
                confirmTitle: controller.text("settings.general.backup.resetConfirmAction"),
                cancelTitle: controller.text("component.action.cancel"),
                destructive: true,
                onCancel: { showingResetConfirm = false },
                onConfirm: {
                    showingResetConfirm = false
                    Task { @MainActor in
                        await controller.resetGeneralAndWorkspacePreferencesToDefaults()
                    }
                }
            )
        }
    }

    @ViewBuilder
    private func storageUsageBar(usedBytes: Int64, limitBytes: Int64) -> some View {
        let ratio = min(1.0, max(0.0, Double(usedBytes) / Double(max(1, limitBytes))))
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Text("\(WeaveAssetFormatting.formattedByteCount(usedBytes)) / \(storageLimitLabel(limitBytes))")
                    .font(JadeTypography.caption.monospacedDigit())
                    .foregroundStyle(JadePalette.secondaryInk)
                Spacer(minLength: 8)
                JadePill(
                    controller.text("settings.general.storage.cleanOrphans"),
                    icon: .broom,
                    emphasis: .soft,
                    height: 29
                ) {
                    guard !isCleaningOrphans else { return }
                    isCleaningOrphans = true
                    Task { @MainActor in
                        defer { isCleaningOrphans = false }
                        let removed = await controller.reconcileAllManagedStorageOrphans()
                        let message = removed > 0
                            ? String(format: controller.text("settings.general.storage.cleanDone"), removed)
                            : controller.text("settings.general.storage.cleanNone")
                        JadeToastPresenter.shared.show(message, tone: .success)
                    }
                }
                .disabled(isCleaningOrphans)
                .accessibilityIdentifier("settings.general.cleanOrphans")
            }

            GeometryReader { geo in
                let fillWidth = ratio > 0 ? max(6, geo.size.width * ratio) : 0
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(JadePalette.divider.opacity(0.6))
                    if fillWidth > 0 {
                        JadeGemSurface(shape: Capsule())
                            .frame(width: fillWidth)
                    }
                }
            }
            .frame(height: 6)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .jadeSurface(.inset, radius: 10)
    }

    private func runExportPreferences() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "WeavePivot-Preferences.json"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let destinationURL = panel.url else { return }
        do {
            try controller.exportPortablePreferences(to: destinationURL)
            JadeToastPresenter.shared.show(controller.text("settings.general.backup.exportSuccess"), tone: .success)
        } catch {
            JadeToastPresenter.shared.show(controller.text("settings.general.backup.failed"), tone: .error)
        }
    }

    private func runImportPreferences() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let sourceURL = panel.url else { return }
        Task { @MainActor in
            do {
                try await controller.importPortablePreferences(from: sourceURL)
                JadeToastPresenter.shared.show(controller.text("settings.general.backup.importSuccess"), tone: .success)
            } catch {
                JadeToastPresenter.shared.show(controller.text("settings.general.backup.failed"), tone: .error)
            }
        }
    }

    private static func normalizedSoftLimit(_ raw: Int64) -> Int64 {
        if storageLimitOptionsBytes.contains(raw) { return raw }
        return UserSettings.defaultManagedBlobSoftLimitBytes
    }

    private func storageLimitLabel(_ bytes: Int64) -> String {
        let mb = bytes / (1024 * 1024)
        if mb >= 1024 {
            return "\(mb / 1024) GB"
        }
        return "\(mb) MB"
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

    private func defaultHubTabLabel(_ tab: GeneralDefaultHubTab) -> String {
        switch tab {
        case .rememberLast: controller.text("settings.general.startup.defaultTab.rememberLast")
        case .desk: controller.text("island.action.desk")
        case .clipboard: controller.text("island.action.clipboard")
        case .flow: controller.text("flow.sidebar.title")
        }
    }

    private func presenceModeLabel(_ mode: AppPresenceMode) -> String {
        switch mode {
        case .islandAndMenuBar: controller.text("settings.general.startup.presenceMode.islandOnly")
        case .dockAndMenuBar: controller.text("settings.general.startup.presenceMode.dockAndMenuBar")
        }
    }

    private func targetScreenLabel(_ policy: HubWindowTargetScreen) -> String {
        switch policy {
        case .mouseCursor: controller.text("settings.general.window.targetScreen.mouseCursor")
        case .activeWindow: controller.text("settings.general.window.targetScreen.activeWindow")
        case .primaryDisplay: controller.text("settings.general.window.targetScreen.primaryDisplay")
        }
    }

    private func spacesBehaviorLabel(_ behavior: HubWindowSpacesBehavior) -> String {
        switch behavior {
        case .moveToActiveSpace: controller.text("settings.general.window.spacesBehavior.moveToActive")
        case .stayOnAssignedSpace: controller.text("settings.general.window.spacesBehavior.stayAssigned")
        }
    }

    private func hapticStyleLabel(_ style: GeneralHapticStyle) -> String {
        switch style {
        case .off: controller.text("settings.general.feedback.haptics.off")
        case .gentle: controller.text("settings.general.feedback.haptics.gentle")
        case .crisp: controller.text("settings.general.feedback.haptics.crisp")
        }
    }
}

/// Appearance settings owning Theme Mode (青玉浅色 / 玄墨深色 / 跟随系统), Jade material & atmosphere,
/// layout craft, typography, app & menu bar icons, and Weave Island / Golden Weft styling (`ADR-021`, `ADR-022`).
struct AppearanceSettingsView: View {
    let controller: ApplicationController
    let appearanceState: ShellAppearanceState
    var onOpenIslandSettings: (() -> Void)? = nil

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast

    init(
        controller: ApplicationController,
        appearanceState: ShellAppearanceState? = nil,
        onOpenIslandSettings: (() -> Void)? = nil
    ) {
        self.controller = controller
        self.appearanceState = appearanceState ?? controller.appearanceState
        self.onOpenIslandSettings = onOpenIslandSettings
    }

    var body: some View {
        let appearance = appearanceState.appearancePreferences
        let density = appearance.density
        let accent = appearanceState.accentMaterial
        let hasActiveA11yOverrides = reduceMotion || reduceTransparency || colorSchemeContrast == .increased

        return VStack(alignment: .leading, spacing: density.sectionSpacing) {
            // MARK: 1. Theme & Atmosphere
            JadeSectionHeader(appearanceState.text("settings.appearance.themeSection"), showsRule: true)
            VStack(alignment: .leading, spacing: density.rowSpacing + 2) {
                HStack(spacing: 10) {
                    ForEach(AppearanceThemeMode.allCases) { mode in
                        ThemeStyleCard(
                            mode: mode,
                            title: themeModeLabel(mode),
                            selected: appearance.themeMode == mode,
                            accent: accent,
                            backdrop: appearance.backdropStyle
                        ) {
                            controller.updateAppearance { $0.themeMode = mode }
                        }
                    }
                }

                JadeDivider(opacity: 0.22)

                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        Text(appearanceState.text("settings.appearance.accent"))
                            .font(JadeTypography.label)
                            .foregroundStyle(JadePalette.ink)
                        Spacer(minLength: 4)
                        JadeTagPill(
                            title: appearanceState.text("jade.material.\(accent.rawValue)"),
                            material: accent
                        )
                    }
                    HStack(spacing: 9) {
                        ForEach(JadeMaterial.accentChoices) { stone in
                            JadeColorSwatch(
                                material: stone,
                                selected: accent == stone,
                                tooltipLabel: appearanceState.text("jade.material.\(stone.rawValue)")
                            ) {
                                controller.setAccentMaterial(stone)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                }

                JadeDivider(opacity: 0.22)

                VStack(alignment: .leading, spacing: 8) {
                    Text(controller.text("settings.appearance.backdrop"))
                        .font(JadeTypography.label)
                        .foregroundStyle(JadePalette.ink)
                    HStack(spacing: 8) {
                        ForEach(WindowBackdropStyle.allCases) { style in
                            BackdropStyleCard(
                                style: style,
                                title: backdropLabel(style),
                                selected: appearance.backdropStyle == style
                            ) {
                                controller.updateAppearance { $0.backdropStyle = style }
                            }
                        }
                    }
                }

                JadeDivider(opacity: 0.22)

                SettingsSegmentedRow(
                    title: controller.text("settings.appearance.translucency"),
                    options: SurfaceTranslucencyLevel.allCases.map(translucencyLabel),
                    selection: Binding(
                        get: { SurfaceTranslucencyLevel.allCases.firstIndex(of: appearance.surfaceTranslucency) ?? 1 },
                        set: { idx in
                            guard SurfaceTranslucencyLevel.allCases.indices.contains(idx) else { return }
                            controller.updateAppearance { $0.surfaceTranslucency = SurfaceTranslucencyLevel.allCases[idx] }
                        }
                    ),
                    controlMaxWidth: 236
                )
            }
            .padding(density.cardPadding)
            .jadeSurface(.card, radius: 16)

            // MARK: 2. Craft & Layout
            JadeSectionHeader(controller.text("settings.appearance.layoutSection"), showsRule: true)
            VStack(spacing: density.rowSpacing) {
                SettingsSegmentedRow(
                    title: controller.text("settings.appearance.density"),
                    options: InterfaceDensity.allCases.map(densityLabel),
                    selection: Binding(
                        get: { InterfaceDensity.allCases.firstIndex(of: appearance.density) ?? 1 },
                        set: { idx in
                            guard InterfaceDensity.allCases.indices.contains(idx) else { return }
                            controller.updateAppearance { $0.density = InterfaceDensity.allCases[idx] }
                        }
                    ),
                    controlMaxWidth: 236
                )

                SettingsSegmentedRow(
                    title: controller.text("settings.appearance.cornerSoftness"),
                    options: CornerSoftness.allCases.map(cornerSoftnessLabel),
                    selection: Binding(
                        get: { CornerSoftness.allCases.firstIndex(of: appearance.cornerSoftness) ?? 1 },
                        set: { idx in
                            guard CornerSoftness.allCases.indices.contains(idx) else { return }
                            controller.updateAppearance { $0.cornerSoftness = CornerSoftness.allCases[idx] }
                        }
                    ),
                    controlMaxWidth: 236
                )

                JadeDivider(opacity: 0.22)

                SettingsToggleCardRow(
                    title: controller.text("settings.appearance.filigree"),
                    isOn: Binding(
                        get: { appearance.showsFiligree },
                        set: { enabled in
                            controller.updateAppearance { $0.showsFiligree = enabled }
                        }
                    )
                )

                SettingsSegmentedRow(
                    title: controller.text("settings.appearance.sidebarStyle"),
                    options: SidebarPresentationStyle.allCases.map(sidebarStyleLabel),
                    selection: Binding(
                        get: { SidebarPresentationStyle.allCases.firstIndex(of: appearance.sidebarStyle) ?? 0 },
                        set: { idx in
                            guard SidebarPresentationStyle.allCases.indices.contains(idx) else { return }
                            controller.updateAppearance { $0.sidebarStyle = SidebarPresentationStyle.allCases[idx] }
                        }
                    ),
                    controlMaxWidth: 236
                )

                SettingsSegmentedRow(
                    title: controller.text("settings.appearance.motionRhythm"),
                    options: MotionRhythm.allCases.map(motionRhythmLabel),
                    selection: Binding(
                        get: { MotionRhythm.allCases.firstIndex(of: appearance.motionRhythm) ?? 0 },
                        set: { idx in
                            guard MotionRhythm.allCases.indices.contains(idx) else { return }
                            controller.updateAppearance { $0.motionRhythm = MotionRhythm.allCases[idx] }
                        }
                    ),
                    controlMaxWidth: 236
                )
            }
            .padding(density.cardPadding)
            .jadeSurface(.card, radius: 16)

            // MARK: 3. Typography
            JadeSectionHeader(controller.text("settings.appearance.typographySection"), showsRule: true)
            VStack(spacing: density.rowSpacing) {
                SettingsDropdownRow(
                    title: controller.text("settings.appearance.fontStyle"),
                    selection: Binding(
                        get: { fontStyleLabel(appearance.fontStyle) },
                        set: { selected in
                            let chosen = InterfaceFontStyle.allCases.first { fontStyleLabel($0) == selected } ?? .system
                            controller.updateAppearance { $0.fontStyle = chosen }
                        }
                    ),
                    options: InterfaceFontStyle.allCases.map(fontStyleLabel),
                    controlMaxWidth: 224
                )

                SettingsSegmentedRow(
                    title: controller.text("settings.appearance.fontScale"),
                    options: InterfaceFontScale.allCases.map(fontScaleLabel),
                    selection: Binding(
                        get: { InterfaceFontScale.allCases.firstIndex(of: appearance.fontScale) ?? 1 },
                        set: { idx in
                            guard InterfaceFontScale.allCases.indices.contains(idx) else { return }
                            controller.updateAppearance { $0.fontScale = InterfaceFontScale.allCases[idx] }
                        }
                    ),
                    controlMaxWidth: 268
                )

                SettingsSegmentedRow(
                    title: controller.text("settings.appearance.codeFontScale"),
                    options: CodeFontScale.allCases.map(codeFontScaleLabel),
                    selection: Binding(
                        get: { CodeFontScale.allCases.firstIndex(of: appearance.codeFontScale) ?? 1 },
                        set: { idx in
                            guard CodeFontScale.allCases.indices.contains(idx) else { return }
                            controller.updateAppearance { $0.codeFontScale = CodeFontScale.allCases[idx] }
                        }
                    ),
                    controlMaxWidth: 236
                )
            }
            .padding(density.cardPadding)
            .jadeSurface(.card, radius: 16)

            // MARK: 4. App Icon & Menu Bar
            JadeSectionHeader(controller.text("settings.appearance.iconSection"), showsRule: true)
            VStack(alignment: .leading, spacing: density.rowSpacing + 2) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(controller.text("settings.appearance.appIcon"))
                        .font(JadeTypography.label)
                        .foregroundStyle(JadePalette.ink)
                    HStack(spacing: 8) {
                        ForEach(AppIconStyle.allCases) { style in
                            AppIconStyleCard(
                                style: style,
                                title: appIconLabel(style),
                                selected: appearance.appIconStyle == style,
                                isDark: colorScheme == .dark
                            ) {
                                controller.updateAppearance { $0.appIconStyle = style }
                            }
                        }
                    }
                }

                JadeDivider(opacity: 0.22)

                SettingsSegmentedRow(
                    title: controller.text("settings.appearance.menuBarIcon"),
                    options: MenuBarIconStyle.allCases.map(menuBarIconLabel),
                    selection: Binding(
                        get: { MenuBarIconStyle.allCases.firstIndex(of: appearance.menuBarIconStyle) ?? 0 },
                        set: { idx in
                            guard MenuBarIconStyle.allCases.indices.contains(idx) else { return }
                            controller.updateAppearance { $0.menuBarIconStyle = MenuBarIconStyle.allCases[idx] }
                        }
                    ),
                    controlMaxWidth: 236
                )

                SettingsToggleCardRow(
                    title: controller.text("settings.appearance.menuBarDot"),
                    isOn: Binding(
                        get: { appearance.menuBarShowsStatusDot },
                        set: { enabled in
                            controller.updateAppearance { $0.menuBarShowsStatusDot = enabled }
                        }
                    )
                )
            }
            .padding(density.cardPadding)
            .jadeSurface(.card, radius: 16)

            // MARK: 5. Golden Weft & Weave Island Shortcut
            JadeSectionHeader(controller.text("settings.weft.section"), showsRule: true)
            VStack(spacing: density.rowSpacing) {
                if let onOpenIslandSettings {
                    HStack(spacing: 10) {
                        JadeIcon(name: .weaveIsland, size: 18, style: .duoJade, useSemanticMaterial: true)
                        Text(controller.text("settings.island.customizeEntry"))
                            .font(JadeTypography.label)
                            .foregroundStyle(JadePalette.ink)
                        Spacer(minLength: 8)
                        JadePill(
                            controller.text("settings.island.openCustomization"),
                            icon: .arrowRight,
                            emphasis: .soft,
                            height: 30,
                            action: onOpenIslandSettings
                        )
                    }

                    JadeDivider(opacity: 0.22)
                }

                SettingsToggleCardRow(
                    title: appearanceState.text("settings.weft.hoverReveal"),
                    isOn: Binding(
                        get: { appearanceState.weftHoverEnabled },
                        set: { enabled in
                            controller.updateIslandPreferences { $0.hoverAction = enabled ? .revealWeft : .peekIsland }
                        }
                    )
                )

                SettingsToggleCardRow(
                    title: appearanceState.text("settings.weft.hoverZoom"),
                    isOn: Binding(
                        get: { appearanceState.weftHoverZoomEnabled },
                        set: { enabled in
                            var updated = controller.currentUserSettings
                            updated.weftHoverZoomEnabled = enabled
                            controller.updateClipboardSettings(updated)
                        }
                    )
                )

                SettingsSegmentedRow(
                    title: appearanceState.text("settings.weft.size"),
                    options: WeaveWeftSize.allCases.map(weftSizeDisplayName),
                    selection: Binding(
                        get: { WeaveWeftSize.allCases.firstIndex(of: appearanceState.weftSize) ?? 1 },
                        set: { idx in
                            guard WeaveWeftSize.allCases.indices.contains(idx) else { return }
                            var updated = controller.currentUserSettings
                            updated.weftSize = WeaveWeftSize.allCases[idx]
                            controller.updateClipboardSettings(updated)
                        }
                    ),
                    controlMaxWidth: 224
                )

                SettingsSegmentedRow(
                    title: controller.text("settings.appearance.weftLayout"),
                    options: WeftLayoutStyle.allCases.map(weftLayoutLabel),
                    selection: Binding(
                        get: { WeftLayoutStyle.allCases.firstIndex(of: appearance.weftLayoutStyle) ?? 0 },
                        set: { idx in
                            guard WeftLayoutStyle.allCases.indices.contains(idx) else { return }
                            controller.updateAppearance { $0.weftLayoutStyle = WeftLayoutStyle.allCases[idx] }
                        }
                    ),
                    controlMaxWidth: 224
                )

                SettingsSegmentedRow(
                    title: controller.text("settings.appearance.weftCardStyle"),
                    options: WeftCardStyle.allCases.map(weftCardStyleLabel),
                    selection: Binding(
                        get: { WeftCardStyle.allCases.firstIndex(of: appearance.weftCardStyle) ?? 0 },
                        set: { idx in
                            guard WeftCardStyle.allCases.indices.contains(idx) else { return }
                            controller.updateAppearance { $0.weftCardStyle = WeftCardStyle.allCases[idx] }
                        }
                    ),
                    controlMaxWidth: 224
                )
            }
            .padding(density.cardPadding)
            .jadeSurface(.card, radius: 16)

            if hasActiveA11yOverrides {
                JadeSectionHeader(controller.text("settings.appearance.accessibilitySection"), showsRule: true)
                HStack(spacing: 8) {
                    if reduceMotion {
                        JadeTagPill(
                            title: controller.text("settings.appearance.reduceMotionActive"),
                            icon: .reduceMotion,
                            material: .celadonJade,
                            emphasis: .soft
                        )
                    }
                    if reduceTransparency {
                        JadeTagPill(
                            title: controller.text("settings.appearance.reduceTransparencyActive"),
                            icon: .overlayLayers,
                            material: .celadonJade,
                            emphasis: .soft
                        )
                    }
                    if colorSchemeContrast == .increased {
                        JadeTagPill(
                            title: controller.text("settings.appearance.highContrastActive"),
                            icon: .highContrast,
                            material: .celadonJade,
                            emphasis: .soft
                        )
                    }
                    Spacer(minLength: 0)
                }
                .padding(density.cardPadding)
                .jadeSurface(.card, radius: 16)
            }

            HStack {
                Spacer(minLength: 0)
                JadePill(
                    controller.text("settings.appearance.resetDefaults"),
                    icon: .refresh,
                    emphasis: .soft,
                    height: 34
                ) {
                    controller.resetAppearanceToDefaults()
                }
                .accessibilityIdentifier("settings.appearance.reset")
            }
            .padding(.top, 2)
        }
    }

    private func themeModeLabel(_ mode: AppearanceThemeMode) -> String {
        switch mode {
        case .celadonLight: controller.text("settings.appearance.theme.celadonLight")
        case .obsidianDark: controller.text("settings.appearance.theme.obsidianDark")
        case .system: controller.text("settings.appearance.theme.system")
        }
    }

    private func backdropLabel(_ style: WindowBackdropStyle) -> String {
        switch style {
        case .landscape: controller.text("settings.appearance.backdrop.landscape")
        case .bamboo: controller.text("settings.appearance.backdrop.bamboo")
        case .celadonGlaze: controller.text("settings.appearance.backdrop.glaze")
        case .pureGradient: controller.text("settings.appearance.backdrop.gradient")
        }
    }

    private func translucencyLabel(_ level: SurfaceTranslucencyLevel) -> String {
        switch level {
        case .airy: controller.text("settings.appearance.translucency.airy")
        case .warm: controller.text("settings.appearance.translucency.balanced")
        case .solid: controller.text("settings.appearance.translucency.solid")
        }
    }

    private func densityLabel(_ density: InterfaceDensity) -> String {
        switch density {
        case .comfortable: controller.text("settings.appearance.density.comfortable")
        case .standard: controller.text("settings.appearance.density.standard")
        case .compact: controller.text("settings.appearance.density.compact")
        }
    }

    private func cornerSoftnessLabel(_ softness: CornerSoftness) -> String {
        switch softness {
        case .crisp: controller.text("settings.appearance.cornerSoftness.crisp")
        case .warm: controller.text("settings.appearance.cornerSoftness.balanced")
        case .plush: controller.text("settings.appearance.cornerSoftness.plump")
        }
    }

    private func sidebarStyleLabel(_ style: SidebarPresentationStyle) -> String {
        switch style {
        case .expanded: controller.text("settings.appearance.sidebarStyle.standard")
        case .compactIcons: controller.text("settings.appearance.sidebarStyle.compact")
        }
    }

    private func motionRhythmLabel(_ rhythm: MotionRhythm) -> String {
        switch rhythm {
        case .spring: controller.text("settings.appearance.motionRhythm.jadeSpring")
        case .snappy: controller.text("settings.appearance.motionRhythm.crisp")
        case .reduced: controller.text("settings.appearance.motionRhythm.minimal")
        }
    }

    private func fontStyleLabel(_ style: InterfaceFontStyle) -> String {
        switch style {
        case .system: controller.text("settings.appearance.fontStyle.system")
        case .rounded: controller.text("settings.appearance.fontStyle.rounded")
        case .serif: controller.text("settings.appearance.fontStyle.serif")
        case .monospaced: controller.text("settings.appearance.fontStyle.monospaced")
        }
    }

    private func fontScaleLabel(_ scale: InterfaceFontScale) -> String {
        switch scale {
        case .small: controller.text("settings.appearance.fontScale.small")
        case .standard: controller.text("settings.appearance.fontScale.standard")
        case .large: controller.text("settings.appearance.fontScale.large")
        case .extraLarge: controller.text("settings.appearance.fontScale.extraLarge")
        }
    }

    private func codeFontScaleLabel(_ scale: CodeFontScale) -> String {
        switch scale {
        case .small: controller.text("settings.appearance.fontScale.small")
        case .standard: controller.text("settings.appearance.fontScale.standard")
        case .large: controller.text("settings.appearance.fontScale.large")
        }
    }

    private func appIconLabel(_ style: AppIconStyle) -> String {
        switch style {
        case .followTheme: controller.text("settings.appearance.appIcon.followTheme")
        case .celadon: controller.text("settings.appearance.appIcon.celadon")
        case .obsidian: controller.text("settings.appearance.appIcon.obsidian")
        case .ivory: controller.text("settings.appearance.appIcon.ivory")
        }
    }

    private func menuBarIconLabel(_ style: MenuBarIconStyle) -> String {
        switch style {
        case .monochromeTemplate: controller.text("settings.appearance.menuBarIcon.monochrome")
        case .celadonTinted: controller.text("settings.appearance.menuBarIcon.celadon")
        }
    }

    private func weftLayoutLabel(_ layout: WeftLayoutStyle) -> String {
        switch layout {
        case .catenary: controller.text("settings.appearance.weftLayout.catenary")
        case .flat: controller.text("settings.appearance.weftLayout.flat")
        }
    }

    private func weftCardStyleLabel(_ style: WeftCardStyle) -> String {
        switch style {
        case .artifact: controller.text("settings.appearance.weftCardStyle.artifact")
        case .classic: controller.text("settings.appearance.weftCardStyle.classic")
        }
    }

    private func weftSizeDisplayName(_ size: WeaveWeftSize) -> String {
        switch size {
        case .small: controller.text("settings.weft.size.small")
        case .medium: controller.text("settings.weft.size.medium")
        case .large: controller.text("settings.weft.size.large")
        }
    }
}

// MARK: - Visual Picker Cards

private struct ThemeStyleCard: View {
    let mode: AppearanceThemeMode
    let title: String
    let selected: Bool
    let accent: JadeMaterial
    let backdrop: WindowBackdropStyle
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                ZStack(alignment: .topTrailing) {
                    thumbnailPreview
                        .frame(height: 68)
                        .frame(maxWidth: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(
                                    selected ? accent.spec.body.opacity(0.65) : JadePalette.deep.opacity(0.14),
                                    lineWidth: selected ? 1.2 : 0.7
                                )
                        }

                    JadeCheckBadge(selected: selected, size: 18)
                        .padding(6)
                }

                Text(title)
                    .font(selected ? JadeTypography.captionMedium : JadeTypography.caption)
                    .foregroundStyle(JadePalette.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.84)
            }
            .padding(8)
            .frame(maxWidth: .infinity)
            .jadeSurface(.inset, radius: 14, selected: selected, hovered: isHovered)
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(JadePressableStyle(scale: 0.985))
        .onHover { isHovered = $0 }
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("settings.appearance.theme.\(mode.rawValue)")
    }

    @ViewBuilder
    private var thumbnailPreview: some View {
        switch mode {
        case .celadonLight:
            miniThemeSurface(isDark: false)
        case .obsidianDark:
            miniThemeSurface(isDark: true)
        case .system:
            HStack(spacing: 0) {
                miniThemeSurface(isDark: false)
                Rectangle()
                    .fill(Color.white.opacity(0.32))
                    .frame(width: 1)
                miniThemeSurface(isDark: true)
            }
        }
    }

    private func miniThemeSurface(isDark: Bool) -> some View {
        JadeWallpaper(backdropOverride: backdrop)
            .environment(\.colorScheme, isDark ? .dark : .light)
            .overlay(alignment: .bottom) {
                LinearGradient(
                    colors: [
                        .clear,
                        isDark ? Color.black.opacity(0.24) : JadePalette.deep.opacity(0.06)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 22)
            }
    }
}

private struct BackdropStyleCard: View {
    let style: WindowBackdropStyle
    let title: String
    let selected: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                ZStack(alignment: .topTrailing) {
                    JadeWallpaper(backdropOverride: style)
                        .frame(height: 44)
                        .frame(maxWidth: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(JadePalette.deep.opacity(0.14), lineWidth: 0.7)
                        }

                    JadeCheckBadge(selected: selected, size: 15)
                        .padding(4)
                }

                Text(title)
                    .font(selected ? JadeTypography.micro : JadeTypography.micro)
                    .fontWeight(selected ? .semibold : .regular)
                    .foregroundStyle(selected ? JadePalette.ink : JadePalette.secondaryInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
            }
            .padding(6)
            .frame(maxWidth: .infinity)
            .jadeSurface(.inset, radius: 12, selected: selected, hovered: isHovered)
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(JadePressableStyle(scale: 0.98))
        .onHover { isHovered = $0 }
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("settings.appearance.backdrop.\(style.rawValue)")
    }
}

private struct AppIconStyleCard: View {
    let style: AppIconStyle
    let title: String
    let selected: Bool
    let isDark: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                ZStack(alignment: .topTrailing) {
                    iconThumbnail
                        .frame(width: 44, height: 44)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 2)

                    JadeCheckBadge(selected: selected, size: 15)
                }

                Text(title)
                    .font(JadeTypography.micro)
                    .fontWeight(selected ? .semibold : .regular)
                    .foregroundStyle(selected ? JadePalette.ink : JadePalette.secondaryInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
            }
            .padding(7)
            .frame(maxWidth: .infinity)
            .jadeSurface(.inset, radius: 12, selected: selected, hovered: isHovered)
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(JadePressableStyle(scale: 0.98))
        .onHover { isHovered = $0 }
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("settings.appearance.icon.\(style.rawValue)")
    }

    @ViewBuilder
    private var iconThumbnail: some View {
        if style == .followTheme,
           let lightImg = JadeAppIconRenderer.image(for: .celadon, isDark: false),
           let darkImg = JadeAppIconRenderer.image(for: .obsidian, isDark: true) {
            ZStack {
                Image(nsImage: lightImg)
                    .resizable()
                    .scaledToFit()
                    .mask(alignment: .leading) {
                        Rectangle().frame(width: 22)
                    }
                Image(nsImage: darkImg)
                    .resizable()
                    .scaledToFit()
                    .mask(alignment: .trailing) {
                        Rectangle().frame(width: 22)
                    }
            }
            .frame(width: 44, height: 44)
        } else if let img = JadeAppIconRenderer.image(for: style, isDark: isDark) {
            Image(nsImage: img)
                .resizable()
                .scaledToFit()
                .frame(width: 44, height: 44)
        } else {
            JadeBrandMark(styleOverride: style)
                .frame(width: 42, height: 42)
        }
    }
}

// MARK: - Pure Read-Only Live Preview Column

/// Strictly read-only live multi-specimen preview column shown exclusively on the Appearance tab (`ADR-022`).
/// Contains zero interactive controls — every specimen reflects active theme, backdrop, accent, surface,
/// typography, icon, menu bar, island, and Golden Weft preferences in real time.
struct AppearancePreviewColumn: View {
    let controller: ApplicationController
    let appearanceState: ShellAppearanceState
    @Environment(\.colorScheme) private var colorScheme

    init(
        controller: ApplicationController,
        appearanceState: ShellAppearanceState? = nil
    ) {
        self.controller = controller
        self.appearanceState = appearanceState ?? controller.appearanceState
    }

    var body: some View {
        let accent = appearanceState.accentMaterial
        let appearance = appearanceState.appearancePreferences
        let isDark = colorScheme == .dark
        let goldRimActive = appearanceState.islandGoldRimStyle != .hidden

        return VStack(alignment: .leading, spacing: 12) {
            JadeSectionHeader(appearanceState.text("settings.appearance.preview"), showsRule: true)

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    windowAndIslandPreview(
                        accent: accent,
                        appearance: appearance,
                        goldRimActive: goldRimActive,
                        isDark: isDark
                    )
                    .frame(height: 218)

                    typographyAndSurfaceSpecimen(
                        accent: accent,
                        appearance: appearance
                    )

                    iconAndMenuBarSpecimen(
                        appearance: appearance,
                        isDark: isDark
                    )
                }
                .padding(.bottom, 12)
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled(false)
            .clipped()
        }
        .padding(.horizontal, 14)
        .padding(.top, 16)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .jadeSurface(.shell, radius: 21)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(appearanceState.text("settings.appearance.preview"))
    }

    private func windowAndIslandPreview(
        accent: JadeMaterial,
        appearance: AppearancePreferences,
        goldRimActive: Bool,
        isDark: Bool
    ) -> some View {
        let tint = accent.resolvedSpec(for: colorScheme).body
        let surfaceAlpha = isDark
            ? (0.64 + (appearance.surfaceTranslucency.cardOpacityFactor - 1.0) * 0.55)
            : (0.64 * appearance.surfaceTranslucency.cardOpacityFactor)
        let cardFill = isDark
            ? Color(red: 0.10, green: 0.17, blue: 0.15).opacity(min(0.94, max(0.42, surfaceAlpha)))
            : Color.white.opacity(min(0.92, max(0.42, surfaceAlpha)))
        let innerFill = isDark
            ? Color(red: 0.14, green: 0.22, blue: 0.20).opacity(min(0.88, max(0.36, surfaceAlpha * 0.9)))
            : Color.white.opacity(min(0.84, max(0.36, surfaceAlpha * 0.85)))
        let borderColor = isDark ? Color.white.opacity(0.16) : Color.white.opacity(0.76)
        let miniCorner = max(4, 8 * appearance.cornerSoftness.radiusMultiplier)
        let isCompactSidebar = appearance.sidebarStyle == .compactIcons
        let islandTrailing = appearance.detachedCapsulePosition == .trailing
        let flatWeft = appearance.weftLayoutStyle == .flat

        return ZStack(alignment: .top) {
            JadeWallpaper()

            VStack(spacing: 4) {
                // Mini Weave Island + Golden Weft preview
                VStack(spacing: 0) {
                    HStack {
                        UnevenRoundedRectangle(
                            topLeadingRadius: 0,
                            bottomLeadingRadius: 7,
                            bottomTrailingRadius: 7,
                            topTrailingRadius: 0,
                            style: .continuous
                        )
                        .fill(Color.black)
                        .frame(width: 68, height: 13)
                        .overlay {
                            if goldRimActive {
                                UnevenRoundedRectangle(
                                    topLeadingRadius: 0,
                                    bottomLeadingRadius: 7,
                                    bottomTrailingRadius: 7,
                                    topTrailingRadius: 0,
                                    style: .continuous
                                )
                                .stroke(
                                    LinearGradient(
                                        colors: [
                                            Color(red: 181.0 / 255.0, green: 126.0 / 255.0, blue: 34.0 / 255.0),
                                            Color(red: 216.0 / 255.0, green: 162.0 / 255.0, blue: 54.0 / 255.0),
                                            Color(red: 181.0 / 255.0, green: 126.0 / 255.0, blue: 34.0 / 255.0)
                                        ],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    ),
                                    lineWidth: 1.5
                                )
                                .padding(.top, -1)
                            }
                        }
                        .padding(.trailing, islandTrailing ? 14 : 0)
                    }
                    .frame(maxWidth: .infinity, alignment: islandTrailing ? .trailing : .center)

                    // Mini Golden Weft cord + hanging artifact/classic charms
                    ZStack(alignment: .topLeading) {
                        Path { p in
                            p.move(to: CGPoint(x: 10, y: 2))
                            if flatWeft {
                                p.addLine(to: CGPoint(x: 196, y: 2))
                            } else {
                                p.addQuadCurve(to: CGPoint(x: 196, y: 2), control: CGPoint(x: 103, y: 11))
                            }
                        }
                        .stroke(
                            Color(red: 223.0 / 255.0, green: 190.0 / 255.0, blue: 122.0 / 255.0).opacity(0.85),
                            lineWidth: 1.0
                        )

                        miniWeftCharms(
                            artifactStyle: appearance.weftCardStyle == .artifact,
                            flatWeft: flatWeft,
                            isDark: isDark,
                            tint: tint
                        )
                    }
                    .frame(width: 206, height: 22)
                }

                VStack(spacing: appearance.density == .compact ? 4 : 6) {
                    HStack(spacing: 5) {
                        HStack(spacing: 3) {
                            Circle().fill(Color(red: 0.96, green: 0.37, blue: 0.34)).frame(width: 5, height: 5)
                            Circle().fill(Color(red: 0.98, green: 0.74, blue: 0.24)).frame(width: 5, height: 5)
                            Circle().fill(Color(red: 0.16, green: 0.78, blue: 0.38)).frame(width: 5, height: 5)
                        }
                        .padding(.leading, 4)
                        Spacer(minLength: 0)
                        HStack(spacing: 4) {
                            JadeIcon(name: .mistVeil, size: 6.5, style: .engraved, monochromeColor: JadePalette.deep)
                            JadeIcon(name: .workspaceProfiles, size: 6.5, style: .engraved, monochromeColor: JadePalette.deep)
                            JadeIcon(name: .palette, size: 6.5, style: .engraved, monochromeColor: JadePalette.deep)
                        }
                        .padding(.horizontal, 5)
                        .frame(height: 12)
                        .background(cardFill, in: Capsule())
                    }
                    .padding(.horizontal, 2)

                    HStack(alignment: .top, spacing: 7) {
                        VStack(spacing: 3) {
                            JadeBrandMark()
                                .frame(width: isCompactSidebar ? 13 : 16, height: isCompactSidebar ? 13 : 16)
                                .padding(.vertical, 2)
                            ForEach([JadeIconName.desk, .flow, .clipboard, .capture, .toolbox], id: \.self) { icon in
                                HStack(spacing: 4) {
                                    JadeIcon(name: icon, size: 7, style: .engraved, monochromeColor: JadePalette.deep)
                                    if !isCompactSidebar {
                                        Capsule().fill(JadePalette.deep.opacity(0.32)).frame(height: 3)
                                    }
                                }
                                .padding(.horizontal, isCompactSidebar ? 0 : 4)
                                .frame(maxWidth: .infinity)
                                .frame(height: 11)
                                .background(icon == .desk ? tint.opacity(0.30) : .clear, in: .rect(cornerRadius: 3.5))
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(3)
                        .frame(width: isCompactSidebar ? 24 : 46)
                        .background(
                            RoundedRectangle(cornerRadius: miniCorner, style: .continuous)
                                .fill(cardFill)
                                .overlay {
                                    RoundedRectangle(cornerRadius: miniCorner, style: .continuous)
                                        .strokeBorder(borderColor, lineWidth: 0.7)
                                }
                        )

                        VStack(spacing: appearance.density == .compact ? 4 : 6) {
                            HStack(spacing: 5) {
                                ForEach(0..<3, id: \.self) { _ in
                                    Capsule().fill(tint.opacity(0.36)).frame(height: 9)
                                }
                            }
                            HStack(spacing: 5) {
                                ForEach([JadeIconName.desk, .sliders, .play, .clipboard], id: \.self) { icon in
                                    JadeIcon(name: icon, size: 11, style: .engraved, monochromeColor: .white)
                                        .frame(height: 20)
                                        .frame(maxWidth: .infinity)
                                        .background(tint.opacity(0.84), in: .rect(cornerRadius: max(3, miniCorner * 0.55)))
                                }
                            }
                            .padding(5)
                            .background(innerFill, in: .rect(cornerRadius: max(4, miniCorner * 0.85)))

                            VStack(alignment: .leading, spacing: 3) {
                                Capsule().fill(JadePalette.ink.opacity(0.45)).frame(width: 66, height: 3.5)
                                Capsule().fill(JadePalette.muted.opacity(0.38)).frame(height: 3)
                                Capsule().fill(JadePalette.muted.opacity(0.28)).frame(width: 84, height: 3)
                            }
                            .padding(6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(innerFill, in: .rect(cornerRadius: max(4, miniCorner * 0.85)))
                        }
                        .padding(7)
                        .background(
                            RoundedRectangle(cornerRadius: miniCorner, style: .continuous)
                                .fill(cardFill)
                                .overlay {
                                    RoundedRectangle(cornerRadius: miniCorner, style: .continuous)
                                        .strokeBorder(borderColor, lineWidth: 0.7)
                                }
                        )
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 10)
            }
        }
        .clipShape(.rect(cornerRadius: max(8, 13 * appearance.cornerSoftness.radiusMultiplier)))
        .padding(6)
        .jadeSurface(.card, radius: 17)
    }

    @ViewBuilder
    private func miniWeftCharms(
        artifactStyle: Bool,
        flatWeft: Bool,
        isDark: Bool,
        tint: Color
    ) -> some View {
        let positions: [CGFloat] = [38, 82, 124, 168]
        let gold = Color(red: 218.0 / 255.0, green: 182.0 / 255.0, blue: 108.0 / 255.0)
        ForEach(Array(positions.enumerated()), id: \.offset) { idx, x in
            let t = (x - 10) / 186
            let cordY: CGFloat = flatWeft ? 2 : (2 + 18 * t * (1 - t))
            let centerY = cordY + 8.5

            if !artifactStyle {
                RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                    .fill(isDark ? Color(red: 0.14, green: 0.24, blue: 0.21) : Color.white.opacity(0.92))
                    .overlay {
                        RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                            .strokeBorder(tint.opacity(0.45), lineWidth: 0.7)
                    }
                    .frame(width: 18, height: 13)
                    .position(x: x, y: centerY)
            } else {
                Group {
                    switch idx {
                    case 0:
                        // Mini Song scroll painting with top/bottom gold dowels
                        VStack(spacing: 0) {
                            Capsule().fill(gold).frame(width: 21, height: 2)
                            Rectangle()
                                .fill(isDark ? Color(red: 0.13, green: 0.22, blue: 0.19) : Color(red: 0.96, green: 0.94, blue: 0.89))
                                .overlay {
                                    Rectangle().fill(tint.opacity(0.50)).padding(2)
                                }
                                .frame(width: 17, height: 10)
                            Capsule().fill(gold).frame(width: 21, height: 2)
                        }
                    case 1:
                        // Mini Xuan paper folded note with hairline rules
                        WeftFoldedXuanShape(foldSize: 4.5, cornerRadius: 2)
                            .fill(isDark ? Color(red: 0.10, green: 0.16, blue: 0.22) : Color(red: 0.985, green: 0.965, blue: 0.915))
                            .overlay {
                                WeftFoldedXuanShape(foldSize: 4.5, cornerRadius: 2)
                                    .strokeBorder(gold.opacity(0.65), lineWidth: 0.7)
                            }
                            .frame(width: 18, height: 13)
                    case 2:
                        // Mini notched blue-water jade link plaque
                        WeftNotchedPlaqueShape()
                            .fill(isDark ? Color(red: 0.08, green: 0.25, blue: 0.30) : Color(red: 0.84, green: 0.95, blue: 0.98))
                            .overlay {
                                WeftNotchedPlaqueShape()
                                    .strokeBorder(Color(red: 0.28, green: 0.68, blue: 0.78).opacity(0.8), lineWidth: 0.7)
                            }
                            .frame(width: 18, height: 14)
                    default:
                        // Mini thread-bound folio with dark left spine
                        HStack(spacing: 0) {
                            Rectangle()
                                .fill(isDark ? Color(red: 0.08, green: 0.18, blue: 0.15) : Color(red: 0.22, green: 0.42, blue: 0.36))
                                .frame(width: 4)
                            Rectangle()
                                .fill(isDark ? Color(red: 0.13, green: 0.23, blue: 0.20) : Color(red: 0.91, green: 0.96, blue: 0.94))
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 2.5, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                                .strokeBorder(gold.opacity(0.45), lineWidth: 0.6)
                        }
                        .frame(width: 18, height: 13)
                    }
                }
                .position(x: x, y: centerY)
            }
        }
    }

    private func typographyAndSurfaceSpecimen(
        accent: JadeMaterial,
        appearance: AppearancePreferences
    ) -> some View {
        let themeName: String = switch appearance.themeMode {
        case .celadonLight: appearanceState.text("settings.appearance.theme.celadonLight")
        case .obsidianDark: appearanceState.text("settings.appearance.theme.obsidianDark")
        case .system: appearanceState.text("settings.appearance.theme.system")
        }
        let backdropName: String = switch appearance.backdropStyle {
        case .landscape: appearanceState.text("settings.appearance.backdrop.landscape")
        case .bamboo: appearanceState.text("settings.appearance.backdrop.bamboo")
        case .celadonGlaze: appearanceState.text("settings.appearance.backdrop.glaze")
        case .pureGradient: appearanceState.text("settings.appearance.backdrop.gradient")
        }

        return VStack(alignment: .leading, spacing: appearance.density == .compact ? 6 : 8) {
            HStack(spacing: 6) {
                Text(themeName)
                    .font(JadeTypography.cardTitle)
                    .foregroundStyle(JadePalette.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.86)
                Spacer(minLength: 4)
                Text(backdropName)
                    .font(JadeTypography.micro)
                    .foregroundStyle(JadePalette.muted)
                    .lineLimit(1)
            }

            HStack(spacing: 6) {
                JadeTagPill(
                    title: appearanceState.text("jade.material.\(accent.rawValue)"),
                    material: accent
                )
                .fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 0)
            }
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .jadeSurface(.card, radius: 15)
    }

    private func iconAndMenuBarSpecimen(
        appearance: AppearancePreferences,
        isDark: Bool
    ) -> some View {
        let dotColor = ShellMenuController.statusDotColor(
            showsDot: appearance.menuBarShowsStatusDot,
            mistEnabled: true,
            clipboardPaused: false
        )
        let menuImage = ShellMenuController.menuBarIconImage(
            style: appearance.menuBarIconStyle,
            statusDotColor: dotColor,
            accessibilityDescription: appearanceState.text("app.name")
        )

        return HStack(spacing: 10) {
            if let icon = JadeAppIconRenderer.image(for: appearance.appIconStyle, isDark: isDark) {
                Image(nsImage: icon)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 42, height: 42)
            } else {
                JadeBrandMark()
                    .frame(width: 40, height: 40)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(appearanceState.text("settings.appearance.preview.iconAndBar"))
                    .font(JadeTypography.captionMedium)
                    .foregroundStyle(JadePalette.ink)
                    .lineLimit(1)

                HStack(spacing: 8) {
                    if let menuImage {
                        Image(nsImage: menuImage)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 20, height: 18)
                    }
                    Capsule()
                        .fill(JadePalette.muted.opacity(0.34))
                        .frame(width: 28, height: 4)
                    Spacer(minLength: 0)
                    Text("09:41")
                        .font(JadeTypography.micro)
                        .foregroundStyle(JadePalette.secondaryInk)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .jadeSurface(.inset, radius: 9)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .jadeSurface(.card, radius: 15)
    }
}
