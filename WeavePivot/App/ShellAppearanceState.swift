import AppKit
import Observation
import SwiftUI
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveDesignSystem

/// Disambiguates which `ShellSettingsView` host (standalone window vs. Hub `.settings` tab)
/// should consume a pending `requestedSettingsDestination` jump.
enum SettingsDestinationTarget: Equatable, Sendable {
    case any
    case hub
    case standalone

    func shouldConsume(
        standaloneWindow: Bool,
        standaloneVisible: Bool,
        hubSelectedTab: ShellHubSidebarTab
    ) -> Bool {
        switch self {
        case .standalone:
            standaloneWindow
        case .hub:
            !standaloneWindow && hubSelectedTab == .settings
        case .any:
            standaloneWindow || (!standaloneVisible && hubSelectedTab == .settings)
        }
    }
}

/// Focused `@Observable` UI state domain for Shell appearance, theme/material, language,
/// Weave Island/Weft visual preferences, and Hub/Settings navigation (`Stage 3 Wave 1B`).
/// Strictly independent of `Plugins/*` concrete types (`BKD-08`).
@MainActor
@Observable
final class ShellAppearanceState {
    var appearancePreferences: AppearancePreferences = .defaults
    var islandPreferences: IslandPreferences = .defaults
    var weftHoverZoomEnabled: Bool = UserSettings.defaults.weftHoverZoomEnabled
    var weftSize: WeaveWeftSize = UserSettings.defaults.weftSize
    var accentMaterial: JadeMaterial = .imperialEmerald
    var systemIsDark: Bool = false
    var language: ShellLanguage = .system
    var selectedHubTab: ShellHubSidebarTab = .desk {
        didSet {
            guard selectedHubTab != oldValue, selectedHubTab != .settings else { return }
            onHubTabChanged?(selectedHubTab)
        }
    }
    var selectedDynamicPluginTabID: String?
    var requestedSettingsDestination: SettingsDestination?
    var requestedSettingsTarget: SettingsDestinationTarget = .any
    var requestedCaptureSelectionID: UUID?

    @ObservationIgnored var onHubTabChanged: ((ShellHubSidebarTab) -> Void)?

    var resolvedColorScheme: ColorScheme {
        appearancePreferences.themeMode.resolvedColorScheme(
            systemScheme: systemIsDark ? .dark : .light
        )
    }

    var weftHoverEnabled: Bool {
        islandPreferences.hoverAction == .revealWeft
    }

    var islandGoldRimStyle: DormantGoldRimStyle {
        islandPreferences.rimStyle
    }

    func text(_ key: String) -> String {
        ShellL10n.text(key, language: language)
    }

    /// Selectively mirrors visual fields from `UserSettings` using value-equality guards
    /// so non-appearance setting updates never invalidate appearance observers.
    func sync(from settings: UserSettings) {
        if appearancePreferences != settings.appearance {
            appearancePreferences = settings.appearance
        }
        if islandPreferences != settings.island {
            islandPreferences = settings.island
        }
        if weftHoverZoomEnabled != settings.weftHoverZoomEnabled {
            weftHoverZoomEnabled = settings.weftHoverZoomEnabled
        }
        if weftSize != settings.weftSize {
            weftSize = settings.weftSize
        }
    }

    func syncLanguage(_ next: ShellLanguage) {
        if language != next {
            language = next
        }
    }

    static func detectSystemDarkMode(defaults: UserDefaults? = nil) -> Bool {
        if let style = SettingsStore.systemInterfaceStyle(defaults: defaults) {
            return style.caseInsensitiveCompare("dark") == .orderedSame
        }
        if NSApp?.appearance == nil,
           let match = NSApp?.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) {
            return match == .darkAqua
        }
        return false
    }
}
