import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveDesignSystem


extension ClipboardPluginSettingsView {
    func clipboardRecordingToggle(_ key: String, _ setting: WritableKeyPath<UserSettings, Bool>) -> some View {
        SettingsToggleCardRow(
            title: controller.text(key),
            isOn: Binding(
                get: { controller.currentUserSettings[keyPath: setting] },
                set: { setClipboardPreference(setting, $0) }
            )
        )
    }

    func clipboardExcludedAppsSettings(_ currentSettings: UserSettings) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(controller.text("settings.clipboard.excludedAppsTitle"))
                    .font(JadeTypography.label)
                    .foregroundStyle(JadePalette.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                JadePill(controller.text("settings.clipboard.pickApp"), icon: .sourceApp, height: 30, horizontalPadding: 11) {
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
                    }
                }
                .jadePopover(isPresented: $showingAppPicker, edge: .bottom) {
                    excludedAppPickerPopover(currentSettings: currentSettings)
                }
            }

            if !currentSettings.excludedClipboardBundleIDs.isEmpty {
                JadeFoundationDisclosure(
                    title: String(
                        format: controller.text("settings.clipboard.excludedAppCount"),
                        currentSettings.excludedClipboardBundleIDs.count
                    ),
                    icon: .shield,
                    expanded: $excludedAppsExpanded,
                    expandedLabel: controller.text("gallery.base.expanded"),
                    collapsedLabel: controller.text("gallery.base.collapsed")
                ) {
                    VStack(spacing: 6) {
                        ForEach(currentSettings.excludedClipboardBundleIDs.sorted(), id: \.self) { bundleID in
                            let info = SourceAppMetadataResolver.shared.resolve(bundleID: bundleID, fallbackName: bundleID)
                            let name = info.displayName == bundleID ? clipboardExcludedAppName(bundleID) : info.displayName
                            HStack(spacing: 8) {
                                if let icon = info.icon {
                                    Image(nsImage: icon)
                                        .resizable()
                                        .scaledToFit()
                                        .frame(width: 18, height: 18)
                                        .accessibilityHidden(true)
                                }
                                Text(name)
                                    .font(JadeTypography.label)
                                    .lineLimit(1)
                                    .jadeTooltip(bundleID)
                                Spacer(minLength: 0)
                                JadeIconButton(icon: .trash, title: controller.text("a11y.excludedApp.remove"), size: 30) {
                                    var updated = controller.settingsStore.current.userSettings
                                    updated.excludedClipboardBundleIDs.remove(bundleID)
                                    controller.updateClipboardSettings(updated)
                                }
                                .accessibilityValue(Text(name))
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .jadeSurface(.inset, radius: 10)
                        }
                    }
                }
            }

            JadeFoundationDisclosure(
                title: controller.text("settings.clipboard.advancedPrivacy"),
                icon: .sliders,
                expanded: $advancedPrivacyExpanded,
                expandedLabel: controller.text("gallery.base.expanded"),
                collapsedLabel: controller.text("gallery.base.collapsed")
            ) {
                VStack(alignment: .leading, spacing: 10) {
                    clipboardExcludedBundleIDField
                    JadeDivider(opacity: 0.22)
                    Text(controller.text("settings.clipboard.sensitiveSection"))
                        .font(JadeTypography.captionMedium)
                        .foregroundStyle(JadePalette.secondaryInk)
                        .accessibilityAddTraits(.isHeader)
                    sensitiveRegexSettingsContent(currentSettings: currentSettings)
                }
            }
        }
        .padding(14)
        .jadeSurface(.card, radius: 16)
    }

    func excludedAppPickerPopover(currentSettings: UserSettings) -> some View {
        let query = appPickerFilter.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = discoveredApps.filter { app in
            query.isEmpty
                || app.displayName.lowercased().contains(query)
                || app.bundleID.lowercased().contains(query)
        }
        return VStack(alignment: .leading, spacing: 8) {
            JadeTextField(
                placeholder: controller.text("settings.clipboard.searchApps"),
                text: $appPickerFilter,
                icon: .search,
                height: 32,
                clearLabel: controller.text("component.search.clear")
            )
            JadeScrollViewport {
                VStack(spacing: 4) {
                    ForEach(filtered) { app in
                        let excluded = currentSettings.excludedClipboardBundleIDs.contains(app.bundleID)
                        let info = SourceAppMetadataResolver.shared.resolve(bundleID: app.bundleID, fallbackName: app.displayName)
                        JadeSelectableRow(
                            app.displayName,
                            selected: excluded,
                            height: 30,
                            radius: 8,
                            fontSize: 13.5,
                            horizontalPadding: 8,
                            spacing: 8
                        ) {
                            var updated = controller.settingsStore.current.userSettings
                            if updated.excludedClipboardBundleIDs.contains(app.bundleID) {
                                updated.excludedClipboardBundleIDs.remove(app.bundleID)
                            } else {
                                updated.excludedClipboardBundleIDs.insert(app.bundleID)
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
                            if excluded {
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

    var clipboardExcludedBundleIDField: some View {
        let bundleID = newExcludedBundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        let canAdd = !bundleID.isEmpty && !controller.currentUserSettings.excludedClipboardBundleIDs.contains(bundleID)
        return HStack(spacing: 8) {
            JadeTextField(
                placeholder: controller.text("settings.clipboard.bundleID"),
                text: $newExcludedBundleID,
                prompt: "com.example.app",
                monospaced: true,
                clearLabel: controller.text("component.search.clear"),
                onSubmit: { if canAdd { addExcludedBundleID(bundleID) } }
            )
            JadePill(controller.text("settings.clipboard.addExcluded"), icon: .plus, height: 32) {
                addExcludedBundleID(bundleID)
            }
            .disabled(!canAdd)
        }
    }

    func addExcludedBundleID(_ bundleID: String) {
        var updated = controller.settingsStore.current.userSettings
        guard !bundleID.isEmpty, updated.excludedClipboardBundleIDs.insert(bundleID).inserted else { return }
        controller.updateClipboardSettings(updated)
        newExcludedBundleID = ""
    }

    func sensitiveRegexSettingsContent(currentSettings: UserSettings) -> some View {
        let trimmedPattern = newSensitivePattern.trimmingCharacters(in: .whitespacesAndNewlines)
        let patternValid = trimmedPattern.isEmpty || ClipboardAdvancedMatcher.isValidRegex(trimmedPattern)
        let isDuplicate = currentSettings.customSensitiveRegexPatterns.contains(trimmedPattern)

        return VStack(alignment: .leading, spacing: 10) {
            SettingsToggleCardRow(
                title: controller.text("settings.clipboard.sensitiveEnabled"),
                isOn: Binding(
                    get: { currentSettings.sensitiveRegexFilterEnabled },
                    set: { enabled in
                        var updated = controller.settingsStore.current.userSettings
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
                    var updated = controller.settingsStore.current.userSettings
                    updated.customSensitiveRegexPatterns.append(trimmedPattern)
                    controller.updateClipboardSettings(updated)
                    newSensitivePattern = ""
                }
                .disabled(trimmedPattern.isEmpty || !patternValid || isDuplicate)
            }
            if !patternValid {
                Text(controller.text("settings.clipboard.customRegexError"))
                    .font(JadeTypography.caption)
                    .foregroundStyle(JadeMaterial.amberHoney.softSelectionSpec.foreground)
                    .fixedSize(horizontal: false, vertical: true)
            }

            ForEach(currentSettings.customSensitiveRegexPatterns, id: \.self) { pattern in
                HStack {
                    Text(pattern)
                        .font(JadeTypography.code)
                        .lineLimit(1)
                        .jadeTooltip(pattern)
                    Spacer()
                    JadeIconButton(icon: .trash, title: controller.text("settings.clipboard.customRegexRemove"), size: 28) {
                        var updated = controller.settingsStore.current.userSettings
                        updated.customSensitiveRegexPatterns.removeAll { $0 == pattern }
                        controller.updateClipboardSettings(updated)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .jadeSurface(.inset, radius: 10)
            }

            VStack(alignment: .leading, spacing: 8) {
                JadeTextField(
                    placeholder: controller.text("settings.clipboard.sandboxPlaceholder"),
                    text: $sensitiveSandboxInput,
                    icon: .shield,
                    monospaced: true,
                    height: 32,
                    clearLabel: controller.text("component.search.clear")
                )
                if !sensitiveSandboxInput.isEmpty {
                    sensitiveSandboxStatus(settings: currentSettings)
                }
            }
        }
        .onChange(of: sensitiveSandboxInput) { _, _ in
            scheduleSensitiveSandboxEvaluation(currentSettings)
        }
        .onChange(of: currentSettings.sensitiveRegexFilterEnabled) { _, _ in
            scheduleSensitiveSandboxEvaluation(currentSettings)
        }
        .onChange(of: currentSettings.customSensitiveRegexPatterns) { _, _ in
            scheduleSensitiveSandboxEvaluation(currentSettings)
        }
        .onDisappear {
            sensitiveSandboxTask?.cancel()
            sensitiveSandboxInput = ""
            sensitiveSandboxResult = nil
        }
    }

    func sensitiveSandboxStatus(settings: UserSettings) -> some View {
        let icon: JadeIconName
        let material: JadeMaterial
        let message: String
        if !settings.sensitiveRegexFilterEnabled {
            icon = .info
            material = .celadonJade
            message = controller.text("settings.clipboard.sandboxDisabled")
        } else if let result = sensitiveSandboxResult, result.input == sensitiveSandboxInput,
                  result.patterns == settings.customSensitiveRegexPatterns {
            if let matched = result.match {
                icon = .shield
                material = .amberHoney
                message = String(format: controller.text("settings.clipboard.sandboxMatch"), matched.ruleName)
            } else {
                icon = .checkCircle
                material = .imperialEmerald
                message = controller.text("settings.clipboard.sandboxNoMatch")
            }
        } else {
            icon = .info
            material = .blueWater
            message = controller.text("settings.clipboard.sandboxPending")
        }
        return JadeTagPill(title: message, icon: icon, material: material, emphasis: .soft)
    }

    func scheduleSensitiveSandboxEvaluation(_ settings: UserSettings) {
        sensitiveSandboxTask?.cancel()
        sensitiveSandboxResult = nil
        let input = sensitiveSandboxInput
        guard !input.isEmpty, settings.sensitiveRegexFilterEnabled else {
            sensitiveSandboxTask = nil
            return
        }
        let patterns = settings.customSensitiveRegexPatterns
        sensitiveSandboxTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(100))
            guard !Task.isCancelled else { return }
            let match = await Task.detached(priority: .userInitiated) {
                SensitiveContentFilter(customPatterns: patterns).match(in: input)
            }.value
            guard !Task.isCancelled else { return }
            sensitiveSandboxResult = SensitiveSandboxResult(input: input, patterns: patterns, match: match)
        }
    }

    func clipboardExcludedAppName(_ bundleID: String) -> String {
        switch bundleID {
        case "com.1password.1password": "1Password"
        case "com.agilebits.onepassword7": "1Password 7"
        case "com.bitwarden.desktop": "Bitwarden"
        case "org.keepassxc.keepassxc": "KeePassXC"
        case "com.dashlane.Dashlane": "Dashlane"
        case "com.lastpass.LastPass": "LastPass"
        case "com.enpass.Enpass-Desktop": "Enpass"
        default: bundleID
        }
    }

    func clipboardRetentionLabel(_ days: Int) -> String {
        if days == UserSettings.unlimitedRetentionSentinel {
            return controller.text("settings.clipboard.retentionForever")
        }
        if days == 1 { return controller.text("settings.clipboard.retention24Hours") }
        return String(format: controller.text("settings.clipboard.retentionDaysValue"), days)
    }

    func clipboardItemCountLabel(_ count: Int) -> String {
        if count == UserSettings.unlimitedRetentionSentinel {
            return controller.text("settings.clipboard.maxItemsUnlimited")
        }
        return String(format: controller.text("settings.clipboard.maxItemsValue"), count)
    }

    func ephemeralBurnDisplayName(_ minutes: Int?) -> String {
        guard let minutes else { return controller.text("settings.clipboard.ephemeralBurn.off") }
        return String(format: controller.text("settings.clipboard.ephemeralBurn.minutes"), minutes)
    }

    func ephemeralBurnMinutes(fromDisplayName name: String) -> Int? {
        UserSettings.allowedEphemeralBurnMinutes.first { ephemeralBurnDisplayName($0) == name }
    }

    func setClipboardPreference<Value>(_ keyPath: WritableKeyPath<UserSettings, Value>, _ value: Value) {
        var updated = controller.settingsStore.current.userSettings
        updated[keyPath: keyPath] = value
        controller.updateClipboardSettings(updated)
    }

    func updateClipboardAccessibilityState() {
        clipboardAccessibilityTrusted = controller.clipboardStore.directPasteService.isAccessibilityTrusted
    }

    func requestClipboardStorageMode(_ memoryOnly: Bool) {
        let store = controller.clipboardStore
        guard memoryOnly != store.isMemoryOnly, !controller.isStorageDegraded, !checkingClipboardChange else { return }
        if memoryOnly {
            clipboardDialog = .notice(
                tone: .info,
                icon: .shield,
                title: controller.text("settings.clipboard.storageSession"),
                message: controller.text("settings.clipboard.switchToSession"),
                confirmTitle: controller.text("component.action.confirm"),
                cancelTitle: controller.text("component.action.cancel")
            ) {
                setClipboardPreference(\.clipboardPersistenceEnabled, false)
            }
            return
        }

        checkingClipboardChange = true
        var next = controller.settingsStore.current.userSettings
        next.clipboardPersistenceEnabled = true
        Task {
            defer { checkingClipboardChange = false }
            let sessionCount = await store.clipboardHistoryCount(matching: .all, savedHistory: false) ?? 0
            let diskEvictCount = await store.retentionRemovalCount(for: next, savedHistory: true) ?? 0
            if sessionCount == 0 && diskEvictCount == 0 {
                setClipboardPreference(\.clipboardPersistenceEnabled, true)
                return
            }
            let summary = diskEvictCount > 0
                ? String(format: controller.text("settings.clipboard.switchToLocalWithEviction"), diskEvictCount)
                : controller.text("settings.clipboard.switchToLocal")
            requestClipboardConfirmation(
                title: "settings.clipboard.storageLocal",
                summary: summary,
                note: "clipboard.clear.preserveDesk",
                action: "component.action.confirm"
            ) {
                setClipboardPreference(\.clipboardPersistenceEnabled, true)
            }
        }
    }

    func requestClipboardRetentionChange<Value: Equatable & Sendable>(
        _ keyPath: WritableKeyPath<UserSettings, Value> & Sendable, value: Value, canRemoveHistory: Bool
    ) {
        var next = controller.settingsStore.current.userSettings
        guard next[keyPath: keyPath] != value else { return }
        guard canRemoveHistory else {
            setClipboardPreference(keyPath, value)
            return
        }
        next[keyPath: keyPath] = value
        checkingClipboardChange = true
        Task {
            defer { checkingClipboardChange = false }
            guard let count = await controller.clipboardStore.retentionRemovalCount(for: next) else {
                clipboardDialog = .notice(
                    tone: .warning,
                    title: controller.text("settings.clipboard.retentionConfirmTitle"),
                    message: controller.text("settings.clipboard.retentionPreviewFailed"),
                    confirmTitle: controller.text("component.action.confirm")
                )
                return
            }
            guard count > 0 else {
                setClipboardPreference(keyPath, value)
                return
            }
            requestClipboardConfirmation(
                title: "settings.clipboard.retentionConfirmTitle",
                summary: String(format: controller.text("settings.clipboard.retentionConfirmCount"), count),
                note: "settings.clipboard.retentionProtected",
                action: "component.action.confirm"
            ) {
                setClipboardPreference(keyPath, value)
            }
        }
    }

    func requestClipboardClear(
        _ filter: ClipboardHistoryRemoval, title: String, savedHistory: Bool = false
    ) {
        guard !checkingClipboardChange else { return }
        checkingClipboardChange = true
        let store = controller.clipboardStore
        Task {
            defer { checkingClipboardChange = false }
            guard let count = await store.clipboardHistoryCount(matching: filter, savedHistory: savedHistory) else {
                clipboardDialog = .notice(
                    tone: .warning,
                    title: controller.text(title),
                    message: controller.text("clipboard.clear.incomplete"),
                    confirmTitle: controller.text("component.action.confirm")
                )
                return
            }
            guard count > 0 else {
                JadeToastPresenter.shared.show(controller.text("clipboard.clear.noMatches"), tone: .info)
                return
            }
            let scopeKey = filter == .unpinned ? "clipboard.clear.scopeCount" : "clipboard.clear.scopeCountWithPinned"
            requestClipboardConfirmation(
                title: title,
                summary: String(format: controller.text(scopeKey), count),
                note: "clipboard.clear.preserveDesk",
                action: "clipboard.clear.confirmAction"
            ) {
                checkingClipboardChange = true
                Task {
                    defer { checkingClipboardChange = false }
                    await store.clearClipboardHistory(matching: filter, savedHistory: savedHistory)
                    if store.historyClearFailed {
                        clipboardDialog = .notice(
                            tone: .warning,
                            title: controller.text(title),
                            message: controller.text("clipboard.clear.incomplete"),
                            confirmTitle: controller.text("component.action.confirm")
                        )
                    }
                }
            }
        }
    }

    func requestClipboardConfirmation(
        title: String, summary: String, note: String, action: String, apply: @escaping @MainActor () -> Void
    ) {
        clipboardDialog = .destructive(
            model: ConfirmSheetModel(
                title: controller.text(title),
                scopeSummary: summary,
                externalFilesNotice: controller.text(note),
                confirmTitle: controller.text(action),
                cancelTitle: controller.text("component.action.cancel")
            ),
            apply: apply
        )
    }
}
