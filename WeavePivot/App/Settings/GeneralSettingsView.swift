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
                    title: controller.text("settings.update.automaticCheck"),
                    isOn: Binding(
                        get: { general.automaticallyChecksForUpdates },
                        set: { flag in
                            controller.updateGeneralPreferences { $0.automaticallyChecksForUpdates = flag }
                        }
                    )
                )
                .accessibilityHint(controller.text("settings.update.automaticCheckHint"))
                .accessibilityIdentifier("settings.general.automaticallyChecksForUpdates")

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
        .jadeModal(isPresented: $showingResetConfirm) {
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
        guard let destinationURL = JadeFileDialog.save(suggestedName: "WeavePivot-Preferences.json", types: [.json]) else { return }
        do {
            try controller.exportPortablePreferences(to: destinationURL)
            JadeToastPresenter.shared.show(controller.text("settings.general.backup.exportSuccess"), tone: .success)
        } catch {
            JadeToastPresenter.shared.show(controller.text("settings.general.backup.failed"), tone: .error)
        }
    }

    private func runImportPreferences() {
        guard let sourceURL = JadeFileDialog.open(types: [.json]).first else { return }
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
