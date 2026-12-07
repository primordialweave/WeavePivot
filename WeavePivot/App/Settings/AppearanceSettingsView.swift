import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WeavePluginKit
import WeaveServices
import WeaveDesignSystem
import WeaveMediaUI

/// Core General application-level settings across 5 domains (`ADR-022`, `ADR-027`):
/// Language & Region, Startup & Presence, Window & Displays, Sensory Feedback, and Local Storage & Preferences.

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

