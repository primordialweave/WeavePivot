import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveDesignSystem
import WeaveMediaUI


// MARK: - Track B: Built-in Native Clipboard Settings View

struct ClipboardPluginSettingsView: View {
    let controller: ApplicationController
    let onOpenPrivacy: () -> Void

    @Environment(\.jadeWarmTabActivity) private var warmTabActivity
    @State var newExcludedBundleID: String = ""
    @State var showingAppPicker = false
    @State var discoveredApps: [DiscoverableApp] = []
    @State var appPickerScanTask: Task<Void, Never>?
    @State var appPickerFilter: String = ""
    @State var newSensitivePattern: String = ""
    @State var sensitiveSandboxInput: String = ""
    @State var sensitiveSandboxResult: SensitiveSandboxResult?
    @State var sensitiveSandboxTask: Task<Void, Never>?
    @State var clipboardDialog: ClipboardSettingsDialog?
    @State var checkingClipboardChange = false
    @State var clipboardAccessibilityTrusted = false
    @State var excludedAppsExpanded = false
    @State var advancedPrivacyExpanded = false
    @State var plainTextAppsExpanded = false
    @State var showingPlainTextAppPicker = false
    @State var plainTextAppPickerFilter: String = ""
    @State var showingRuleEditorSheet = false
    @State var editingRuleID: UUID? = nil
    @State var ruleNameDraft: String = ""
    @State var ruleKindDraft: AssetKind? = nil
    @State var ruleSmartGroupDraft: ClipboardRuleSmartGroup? = nil
    @State var ruleSourceBundleDraft: String = ""
    @State var ruleRegexDraft: String = ""
    @State var ruleActionTypeDraft: Int = 0
    @State var ruleTagDraft: String = ""
    @State var ruleBoardIDDraft: UUID? = nil
    @State var ruleTransformDraft: TextTransformKind = .cleanTrackingURL
    @State var ruleWorkflowIDDraft: UUID? = nil
    @State var showingBackupExportSheet = false
    @State var showingBackupImportSheet = false
    @State var backupScopeDraft: ClipboardBackupScope = .pinnedAndBoards
    @State var backupPasswordDraft: String = ""
    @State var backupPasswordConfirmDraft: String = ""
    @State var backupErrorMessage: String? = nil
    @State var isRunningBackup = false

    enum ClipboardSettingsDialog: Identifiable {
        case destructive(id: UUID = UUID(), model: ConfirmSheetModel, apply: @MainActor () -> Void)
        case notice(
            id: UUID = UUID(),
            tone: JadeNoticeTone,
            icon: JadeIconName? = nil,
            title: String,
            message: String,
            confirmTitle: String,
            cancelTitle: String? = nil,
            apply: (@MainActor () -> Void)? = nil
        )

        var id: UUID {
            switch self {
            case .destructive(let id, _, _): id
            case .notice(let id, _, _, _, _, _, _, _): id
            }
        }
    }

    struct SensitiveSandboxResult {
        let input: String
        let patterns: [String]
        let match: SensitiveContentMatch?
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            clipboardRecordingSettings
            clipboardRetentionSettings
            clipboardPasteSettings
            clipboardAutomationRulesSettings
            clipboardIntelligenceSettings
        }
        .jadeModal(isPresented: $showingRuleEditorSheet) {
            automationRuleEditorSheet
        }
        .jadeModal(isPresented: $showingBackupExportSheet) {
            clipboardBackupExportSheet
        }
        .jadeModal(isPresented: $showingBackupImportSheet) {
            clipboardBackupImportSheet
        }
        .jadeModal(item: $clipboardDialog) { dialog in
            switch dialog {
            case .destructive(_, let model, let apply):
                ConfirmSheet(
                    model: model,
                    safeCancelFocus: true,
                    onCancel: { clipboardDialog = nil },
                    onConfirm: {
                        clipboardDialog = nil
                        apply()
                    }
                )
                .padding(16)
            case .notice(_, let tone, let icon, let title, let message, let confirmTitle, let cancelTitle, let apply):
                let dismissAction: (@MainActor () -> Void)? = cancelTitle == nil ? nil : { @MainActor in
                    clipboardDialog = nil
                }
                JadeAlertDialog(
                    tone: tone,
                    icon: icon,
                    title: title,
                    message: message,
                    confirmTitle: confirmTitle,
                    cancelTitle: cancelTitle,
                    onCancel: dismissAction,
                    onConfirm: {
                        clipboardDialog = nil
                        apply?()
                    }
                )
            }
        }
        .onAppear { updateClipboardAccessibilityState() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            guard warmTabActivity.isActive else { return }
            Task { @MainActor in
                await JadeTransitionActivity.shared.waitUntilTransitionsSettle()
                guard !Task.isCancelled, warmTabActivity.isActive else { return }
                controller.clipboardStore.refreshCaptureState()
                updateClipboardAccessibilityState()
            }
        }
        .onJadeWarmTabActiveChange { active in
            if active {
                Task { @MainActor in
                    guard warmTabActivity.isActive else { return }
                    controller.clipboardStore.refreshCaptureState()
                    updateClipboardAccessibilityState()
                }
            } else {
                appPickerScanTask?.cancel()
                appPickerScanTask = nil
                sensitiveSandboxTask?.cancel()
                sensitiveSandboxTask = nil
            }
        }
        .onDisappear {
            appPickerScanTask?.cancel()
            appPickerScanTask = nil
            sensitiveSandboxTask?.cancel()
            sensitiveSandboxTask = nil
        }
    }

    var clipboardRecordingSettings: some View {
        let store = controller.clipboardStore
        let currentSettings = controller.currentUserSettings
        return VStack(alignment: .leading, spacing: 10) {
            JadeSectionHeader(controller.text("settings.clipboard.recordingSection"), showsRule: true)
            VStack(alignment: .leading, spacing: 12) {
                clipboardRecordingStatus
                JadeDivider(opacity: 0.22)

                VStack(alignment: .leading, spacing: 8) {
                    Text(controller.text("settings.clipboard.captureTypes"))
                        .font(JadeTypography.captionMedium)
                        .foregroundStyle(JadePalette.secondaryInk)
                        .accessibilityAddTraits(.isHeader)
                    HStack(alignment: .top, spacing: 16) {
                        VStack(alignment: .leading, spacing: 8) {
                            clipboardTypeCheckbox("clipboard.filter.text", \.captureTextEnabled)
                            clipboardTypeCheckbox("clipboard.filter.image", \.captureImagesEnabled)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        VStack(alignment: .leading, spacing: 8) {
                            clipboardTypeCheckbox("clipboard.filter.link", \.captureLinksEnabled)
                            clipboardTypeCheckbox("clipboard.filter.file", \.captureFilesEnabled)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(10)
                    .jadeSurface(.inset, radius: 12)
                }

                JadeDivider(opacity: 0.16)
                clipboardRecordingToggle("settings.clipboard.recordOtherDevices", \.captureUniversalClipboardEnabled)
                JadeDivider(opacity: 0.16)
                clipboardRecordingToggle("settings.clipboard.autoOCR", \.clipboardAutoOCRImagesEnabled)
                    .disabled(!currentSettings.captureImagesEnabled)
                    .opacity(currentSettings.captureImagesEnabled ? 1 : 0.48)
            }
            .padding(14)
            .jadeSurface(.card, radius: 16)

            clipboardExcludedAppsSettings(currentSettings)
        }
        .onAppear { store.refreshCaptureState() }
    }

    var clipboardRetentionSettings: some View {
        let store = controller.clipboardStore
        let settings = controller.currentUserSettings
        return VStack(alignment: .leading, spacing: 10) {
            JadeSectionHeader(controller.text("settings.clipboard.retentionSection"), showsRule: true)
            VStack(alignment: .leading, spacing: 12) {
                SettingsSegmentedRow(
                    title: controller.text("settings.clipboard.storageMode"),
                    options: [
                        controller.text("settings.clipboard.storageLocal"),
                        controller.text("settings.clipboard.storageSession")
                    ],
                    selection: Binding(
                        get: { store.isMemoryOnly ? 1 : 0 },
                        set: { index in requestClipboardStorageMode(index == 1) }
                    )
                )
                .disabled(controller.isStorageDegraded)
                .opacity(controller.isStorageDegraded ? 0.55 : 1.0)

                JadeDivider(opacity: 0.16)
                SettingsDropdownRow(
                    title: controller.text("settings.clipboard.retentionDays"),
                    selection: Binding(
                        get: { clipboardRetentionLabel(settings.clipboardRetentionDays) },
                        set: { option in
                            guard let days = UserSettings.allowedRetentionDays.first(where: {
                                clipboardRetentionLabel($0) == option
                            }) else { return }
                            requestClipboardRetentionChange(
                                \.clipboardRetentionDays,
                                value: days,
                                canRemoveHistory: UserSettings.isStricterRetention(
                                    next: days,
                                    previous: settings.clipboardRetentionDays
                                )
                            )
                        }
                    ),
                    options: UserSettings.allowedRetentionDays.map(clipboardRetentionLabel)
                )

                SettingsDropdownRow(
                    title: controller.text("settings.clipboard.maxItems"),
                    selection: Binding(
                        get: { clipboardItemCountLabel(settings.clipboardMaxItems) },
                        set: { option in
                            guard let count = UserSettings.allowedMaxItems.first(where: {
                                clipboardItemCountLabel($0) == option
                            }) else { return }
                            requestClipboardRetentionChange(
                                \.clipboardMaxItems,
                                value: count,
                                canRemoveHistory: UserSettings.isStricterRetention(
                                    next: count,
                                    previous: settings.clipboardMaxItems
                                )
                            )
                        }
                    ),
                    options: UserSettings.allowedMaxItems.map(clipboardItemCountLabel)
                )

                SettingsDropdownRow(
                    title: controller.text("settings.clipboard.ephemeralBurn"),
                    selection: Binding(
                        get: { ephemeralBurnDisplayName(settings.ephemeralBurnMinutes) },
                        set: { option in
                            let minutes = ephemeralBurnMinutes(fromDisplayName: option)
                            requestClipboardRetentionChange(
                                \.ephemeralBurnMinutes,
                                value: minutes,
                                canRemoveHistory: (minutes ?? Int.max) < (settings.ephemeralBurnMinutes ?? Int.max)
                            )
                        }
                    ),
                    options: [ephemeralBurnDisplayName(nil)] + UserSettings.allowedEphemeralBurnMinutes.map(ephemeralBurnDisplayName)
                )

                JadeDivider(opacity: 0.18)
                HStack(spacing: 8) {
                    JadePill(
                        controller.text("settings.clipboard.backup.export"),
                        icon: .export,
                        emphasis: .soft,
                        height: 34,
                        horizontalPadding: 11
                    ) {
                        backupScopeDraft = .pinnedAndBoards
                        backupPasswordDraft = ""
                        backupPasswordConfirmDraft = ""
                        backupErrorMessage = nil
                        showingBackupExportSheet = true
                    }
                    .disabled(store.mistEnabled)

                    JadePill(
                        controller.text("settings.clipboard.backup.import"),
                        icon: .importFile,
                        emphasis: .soft,
                        height: 34,
                        horizontalPadding: 11
                    ) {
                        backupPasswordDraft = ""
                        backupErrorMessage = nil
                        showingBackupImportSheet = true
                    }
                    .disabled(store.mistEnabled)

                    Spacer(minLength: 0)
                    JadeCommandMenu(
                        title: controller.text(store.isMemoryOnly ? "settings.clipboard.clearSession" : "clipboard.clear"),
                        icon: .trash,
                        height: 34
                    ) {
                        JadeMenuEntry.item(controller.text("clipboard.clear.lastFive"), icon: .clock) {
                            requestClipboardClear(.since(Date().addingTimeInterval(-300)), title: "clipboard.clear.lastFive")
                        }
                        JadeMenuEntry.item(controller.text("clipboard.clear.lastFifteen"), icon: .clearRecent) {
                            requestClipboardClear(.since(Date().addingTimeInterval(-900)), title: "clipboard.clear.lastFifteen")
                        }
                        JadeMenuEntry.item(controller.text("clipboard.clear.onlyUnpinned"), icon: .clearUnpinned) {
                            requestClipboardClear(.unpinned, title: "clipboard.clear.onlyUnpinned")
                        }
                        if store.isMemoryOnly {
                            JadeMenuEntry.item(controller.text("settings.clipboard.clearSession"), icon: .clearRecent) {
                                requestClipboardClear(.all, title: "settings.clipboard.clearSession")
                            }
                            if store.hasSavedClipboardHistoryStore {
                                JadeMenuEntry.item(controller.text("settings.clipboard.clearSaved"), icon: .trash) {
                                    requestClipboardClear(.all, title: "settings.clipboard.clearSaved", savedHistory: true)
                                }
                            }
                        } else {
                            JadeMenuEntry.item(controller.text("clipboard.clear.confirmTitle"), icon: .trash) {
                                requestClipboardClear(.all, title: "clipboard.clear.confirmTitle")
                            }
                        }
                    }
                }
            }
            .disabled(checkingClipboardChange)
            .padding(14)
            .jadeSurface(.card, radius: 16)
        }
    }

    var clipboardPasteSettings: some View {
        let currentSettings = controller.currentUserSettings
        return VStack(alignment: .leading, spacing: 10) {
            JadeSectionHeader(controller.text("settings.clipboard.pasteSection"), showsRule: true)
            VStack(alignment: .leading, spacing: 12) {
                SettingsSegmentedRow(
                    title: controller.text("settings.clipboard.returnAction"),
                    options: [
                        controller.text("settings.clipboard.actionCopy"),
                        controller.text("settings.clipboard.actionPaste")
                    ],
                    selection: Binding(
                        get: { currentSettings.clipboardAutoPasteEnabled ? 1 : 0 },
                        set: { setClipboardPreference(\.clipboardAutoPasteEnabled, $0 == 1) }
                    )
                )
                if currentSettings.clipboardAutoPasteEnabled && !clipboardAccessibilityTrusted {
                    HStack(spacing: 8) {
                        JadeTagPill(
                            title: controller.text("settings.clipboard.directPasteFallback"),
                            icon: .warning,
                            material: .amberHoney,
                            emphasis: .soft
                        )
                        Spacer(minLength: 0)
                        JadePill(
                            controller.text("settings.clipboard.grantAccessibility"),
                            icon: .accessibility,
                            emphasis: .soft,
                            height: 30,
                            horizontalPadding: 11
                        ) {
                            controller.presentPermissionCenter(focusing: .accessibility, openSystemSettings: true)
                            updateClipboardAccessibilityState()
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .jadeSurface(.inset, radius: 11)
                }

                JadeDivider(opacity: 0.16)
                SettingsSegmentedRow(
                    title: controller.text("settings.clipboard.defaultFormat"),
                    options: [
                        controller.text("settings.clipboard.formatOriginal"),
                        controller.text("settings.clipboard.formatPlainText")
                    ],
                    selection: Binding(
                        get: { currentSettings.clipboardPrefersPlainText ? 1 : 0 },
                        set: { setClipboardPreference(\.clipboardPrefersPlainText, $0 == 1) }
                    )
                )

                JadeDivider(opacity: 0.16)
                SettingsToggleCardRow(
                    title: controller.text("settings.clipboard.keepBrowserHTML"),
                    isOn: Binding(
                        get: { currentSettings.clipboardPreservesBrowserHTML },
                        set: { enabled in setClipboardPreference(\.clipboardPreservesBrowserHTML, enabled) }
                    )
                )

                JadeDivider(opacity: 0.16)
                SettingsToggleCardRow(
                    title: controller.text("settings.clipboard.moveToTopOnPaste"),
                    isOn: Binding(
                        get: { currentSettings.clipboardMoveToTopOnPaste },
                        set: { enabled in setClipboardPreference(\.clipboardMoveToTopOnPaste, enabled) }
                    )
                )

                JadeDivider(opacity: 0.16)
                SettingsToggleCardRow(
                    title: controller.text("settings.clipboard.allowUniversalHandoff"),
                    isOn: Binding(
                        get: { currentSettings.clipboardAllowUniversalHandoffOnCopy },
                        set: { enabled in setClipboardPreference(\.clipboardAllowUniversalHandoffOnCopy, enabled) }
                    )
                )

                if !currentSettings.clipboardPrefersPlainText {
                    JadeDivider(opacity: 0.18)
                    clipboardPlainTextAppsControl(currentSettings)
                }
            }
            .padding(14)
            .jadeSurface(.card, radius: 16)
        }
    }

    func clipboardPlainTextAppsControl(_ currentSettings: UserSettings) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(controller.text("settings.clipboard.plainTextApps"))
                    .font(JadeTypography.label)
                    .foregroundStyle(JadePalette.ink)
                Spacer(minLength: 0)
                JadePill(controller.text("settings.clipboard.pickApp"), icon: .sourceApp, emphasis: .soft, height: 28, horizontalPadding: 10) {
                    plainTextAppPickerFilter = ""
                    if discoveredApps.isEmpty {
                        discoveredApps = InstalledAppScanner.discoverApps(includeApplicationsFolder: false)
                    }
                    showingPlainTextAppPicker.toggle()
                    appPickerScanTask?.cancel()
                    if showingPlainTextAppPicker {
                        appPickerScanTask = Task { @MainActor in
                            let scanned = await InstalledAppScanner.discoverAppsAsync(includeApplicationsFolder: true)
                            guard !Task.isCancelled else { return }
                            discoveredApps = scanned
                        }
                    }
                }
                .jadePopover(isPresented: $showingPlainTextAppPicker, edge: .bottom) {
                    plainTextAppPickerPopover(currentSettings: currentSettings)
                }
            }

            if !currentSettings.clipboardPlainTextBundleIDs.isEmpty {
                JadeFoundationDisclosure(
                    title: String(
                        format: controller.text("settings.clipboard.plainTextAppsCount"),
                        currentSettings.clipboardPlainTextBundleIDs.count
                    ),
                    icon: .text,
                    expanded: $plainTextAppsExpanded,
                    expandedLabel: controller.text("gallery.base.expanded"),
                    collapsedLabel: controller.text("gallery.base.collapsed")
                ) {
                    VStack(spacing: 6) {
                        ForEach(currentSettings.clipboardPlainTextBundleIDs.sorted(), id: \.self) { bundleID in
                            let info = SourceAppMetadataResolver.shared.resolve(bundleID: bundleID, fallbackName: bundleID)
                            HStack(spacing: 8) {
                                if let icon = info.icon {
                                    Image(nsImage: icon)
                                        .resizable()
                                        .scaledToFit()
                                        .frame(width: 18, height: 18)
                                        .accessibilityHidden(true)
                                }
                                Text(info.displayName)
                                    .font(JadeTypography.label)
                                    .lineLimit(1)
                                    .jadeTooltip(bundleID)
                                Spacer(minLength: 0)
                                JadeIconButton(icon: .trash, title: controller.text("settings.clipboard.plainTextAppRemove"), size: 28) {
                                    var updated = controller.settingsStore.current.userSettings
                                    updated.clipboardPlainTextBundleIDs.remove(bundleID)
                                    controller.updateClipboardSettings(updated)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .jadeSurface(.inset, radius: 10)
                        }
                    }
                }
            }
        }
    }

    func plainTextAppPickerPopover(currentSettings: UserSettings) -> some View {
        let query = plainTextAppPickerFilter.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = discoveredApps.filter { app in
            query.isEmpty
                || app.displayName.lowercased().contains(query)
                || app.bundleID.lowercased().contains(query)
        }
        return VStack(alignment: .leading, spacing: 8) {
            JadeTextField(
                placeholder: controller.text("settings.clipboard.searchApps"),
                text: $plainTextAppPickerFilter,
                icon: .search,
                height: 32,
                clearLabel: controller.text("component.search.clear")
            )
            JadeScrollViewport {
                VStack(spacing: 4) {
                    ForEach(filtered) { app in
                        let selected = currentSettings.clipboardPlainTextBundleIDs.contains(app.bundleID)
                        let info = SourceAppMetadataResolver.shared.resolve(bundleID: app.bundleID, fallbackName: app.displayName)
                        JadeSelectableRow(
                            app.displayName,
                            selected: selected,
                            height: 30,
                            radius: 8,
                            fontSize: 13.5,
                            horizontalPadding: 8,
                            spacing: 8
                        ) {
                            var updated = controller.settingsStore.current.userSettings
                            if updated.clipboardPlainTextBundleIDs.contains(app.bundleID) {
                                updated.clipboardPlainTextBundleIDs.remove(app.bundleID)
                            } else {
                                updated.clipboardPlainTextBundleIDs.insert(app.bundleID)
                            }
                            controller.updateClipboardSettings(updated)
                        } leading: {
                            if let icon = info.icon {
                                Image(nsImage: icon)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: 18, height: 18)
                                    .accessibilityHidden(true)
                            }
                        } trailing: {
                            if selected {
                                JadeIcon(name: .checkCircle, size: 16, style: .relief)
                            }
                        }
                    }
                }
            }
            .frame(height: 240)
        }
        .padding(12)
        .frame(width: 300)
    }

    var clipboardAutomationRulesSettings: some View {
        let currentSettings = controller.currentUserSettings
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                JadeSectionHeader(controller.text("settings.clipboard.rulesSection"), showsRule: true)
                JadePill(controller.text("settings.clipboard.rulesAdd"), icon: .plus, emphasis: .soft, height: 28, horizontalPadding: 10) {
                    editingRuleID = nil
                    ruleNameDraft = ""
                    ruleKindDraft = .link
                    ruleSmartGroupDraft = nil
                    ruleSourceBundleDraft = ""
                    ruleRegexDraft = ""
                    ruleActionTypeDraft = 3
                    ruleTagDraft = ""
                    ruleBoardIDDraft = currentSettings.clipboardPinboards.first?.id
                    ruleTransformDraft = .cleanTrackingURL
                    ruleWorkflowIDDraft = controller.workflowOrchestrator.workflows.first?.id
                    showingRuleEditorSheet = true
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                SettingsToggleCardRow(
                    title: controller.text("settings.clipboard.rulesEnabled"),
                    isOn: Binding(
                        get: { currentSettings.clipboardAutomationRulesEnabled },
                        set: { enabled in setClipboardPreference(\.clipboardAutomationRulesEnabled, enabled) }
                    )
                )

                ForEach(currentSettings.clipboardAutomationRules) { rule in
                    HStack(spacing: 8) {
                        JadeIcon(name: .bolt, size: 15, style: .duoJade, active: rule.isEnabled)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(rule.name.isEmpty ? ruleActionSummary(rule.action, settings: currentSettings) : rule.name)
                                .font(JadeTypography.label)
                                .foregroundStyle(JadePalette.ink)
                                .lineLimit(1)
                            Text(ruleConditionSummary(rule) + " → " + ruleActionSummary(rule.action, settings: currentSettings))
                                .font(JadeTypography.caption)
                                .foregroundStyle(JadePalette.secondaryInk)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 6)
                        Toggle(rule.name, isOn: Binding(
                            get: { rule.isEnabled },
                            set: { enabled in
                                var updated = controller.settingsStore.current.userSettings
                                if let idx = updated.clipboardAutomationRules.firstIndex(where: { $0.id == rule.id }) {
                                    updated.clipboardAutomationRules[idx].isEnabled = enabled
                                    controller.updateClipboardSettings(updated)
                                }
                            }
                        ))
                        .labelsHidden()
                        .toggleStyle(.jadeSwitch)
                        JadeIconButton(icon: .pencil, title: controller.text("settings.clipboard.ruleEdit"), size: 28) {
                            openRuleEditor(for: rule, settings: currentSettings)
                        }
                        JadeIconButton(icon: .trash, title: controller.text("settings.clipboard.ruleDelete"), size: 28) {
                            var updated = controller.settingsStore.current.userSettings
                            updated.clipboardAutomationRules.removeAll { $0.id == rule.id }
                            controller.updateClipboardSettings(updated)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .jadeSurface(.inset, radius: 11)
                    .opacity(currentSettings.clipboardAutomationRulesEnabled ? 1 : 0.55)
                }
            }
            .padding(14)
            .jadeSurface(.card, radius: 16)
        }
    }

    var clipboardIntelligenceSettings: some View {
        let store = controller.clipboardStore
        let currentSettings = controller.currentUserSettings
        let availability = store.onDeviceIntelligenceAvailability
        return VStack(alignment: .leading, spacing: 10) {
            JadeSectionHeader(controller.text("settings.clipboard.ai.section"), showsRule: true)
            VStack(alignment: .leading, spacing: 10) {
                SettingsToggleCardRow(
                    title: controller.text("settings.clipboard.ai.enabled"),
                    isOn: Binding(
                        get: { currentSettings.clipboardOnDeviceIntelligenceEnabled },
                        set: { enabled in setClipboardPreference(\.clipboardOnDeviceIntelligenceEnabled, enabled) }
                    )
                )
                SettingsAppleIntelligenceStatusPill(
                    availability: availability,
                    controller: controller
                )
            }
            .padding(14)
            .jadeSurface(.card, radius: 16)
        }
    }

}
