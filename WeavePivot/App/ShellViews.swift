import SwiftUI

enum ShellHubSidebarTab: String, CaseIterable, Hashable, Identifiable {
    case desk
    case flow
    case clipboard
    case captures
    case toolbox

    var id: String { rawValue }
}

struct ShellHubView: View {
    let controller: ApplicationController

    private var visibleTabs: [ShellHubSidebarTab] {
        var tabs: [ShellHubSidebarTab] = [.desk]
        if controller.isPluginEnabled(FlowPlugin.pluginID) {
            tabs.append(.flow)
        }
        if controller.isPluginEnabled(ClipboardPlugin.pluginID) {
            tabs.append(.clipboard)
        }
        if controller.isPluginEnabled(CapturePlugin.pluginID) {
            tabs.append(.captures)
        }
        if controller.isPluginEnabled(ArchiveConvertPlugin.pluginID) {
            tabs.append(.toolbox)
        }
        return tabs
    }

    var body: some View {
        let _ = controller.state.language
        let activeTab = visibleTabs.contains(controller.selectedHubTab) ? controller.selectedHubTab : .desk
        let selectionBinding = Binding<ShellHubSidebarTab>(
            get: { activeTab },
            set: { controller.selectedHubTab = $0 }
        )
        NavigationSplitView {
            List(visibleTabs, selection: selectionBinding) { tab in
                switch tab {
                case .desk:
                    Label {
                        Text(controller.text("island.action.desk"))
                    } icon: {
                        WeaveIcons.feature(.weaveDesk)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 15, height: 15)
                            .foregroundStyle(WeaveColorToken.jadeDeep.color)
                    }
                    .tag(tab)
                case .flow:
                    Label {
                        Text(controller.text("flow.sidebar.title"))
                    } icon: {
                        WeaveIcons.feature(.weaveFlow)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 15, height: 15)
                            .foregroundStyle(WeaveColorToken.jadeDeep.color)
                    }
                    .tag(tab)
                case .clipboard:
                    Label {
                        Text(controller.text("island.action.clipboard"))
                    } icon: {
                        WeaveIcons.system(.clipboardHistory)
                            .foregroundStyle(WeaveColorToken.jadeDeep.color)
                    }
                    .tag(tab)
                case .captures:
                    Label {
                        Text(controller.text("capture.sidebar.title"))
                    } icon: {
                        WeaveIcons.system(.captureRegion)
                            .foregroundStyle(WeaveColorToken.jadeDeep.color)
                    }
                    .tag(tab)
                case .toolbox:
                    Label {
                        Text(controller.text("toolbox.sidebar.title"))
                    } icon: {
                        WeaveIcons.system(.archiveBrowse)
                            .foregroundStyle(WeaveColorToken.jadeDeep.color)
                    }
                    .tag(tab)
                }
            }
            .navigationSplitViewColumnWidth(min: 220, ideal: 232, max: 250)
            .safeAreaInset(edge: .bottom) {
                HStack {
                    JadeButton(controller.text("settings.title"), variant: .quiet) {
                        controller.apply(.openSettings)
                    }
                    .keyboardShortcut(",", modifiers: .command)
                    Spacer()
                }
                .padding(.horizontal, CGFloat(WeaveSpacing.sm.rawValue))
                .padding(.vertical, CGFloat(WeaveSpacing.xs.rawValue))
            }
        } detail: {
            switch activeTab {
            case .desk:
                DeskHubView(
                    store: controller.deskStore,
                    localize: { key in controller.text(key) },
                    onToggleMist: { enabled in controller.setMistEnabled(enabled) },
                    onSendToFlow: controller.isPluginEnabled(FlowPlugin.pluginID)
                        ? { @MainActor ids in controller.sendSelectionToFlow(ids) }
                        : nil,
                    onRunRuleSuggestion: { @MainActor suggestion in
                        controller.acceptFlowRuleSuggestion(suggestion)
                    },
                    onDisableRuleSuggestions: { @MainActor in
                        controller.disableAutoRuleSuggestions()
                    }
                )
            case .flow:
                FlowHubView(
                    runner: controller.flowRunner,
                    orchestrator: controller.workflowOrchestrator,
                    localize: { key in controller.text(key) },
                    onCopyText: { text in
                        CaptureCoordinator.defaultTextPasteboardWrite(text)
                    }
                )
            case .clipboard:
                ClipboardHubView(store: controller.clipboardStore) { key in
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
            }
        }
        .onChange(of: controller.disabledPluginIDs) { _, _ in
            if !visibleTabs.contains(controller.selectedHubTab) {
                controller.selectedHubTab = .desk
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .disabled(controller.automated)
    }
}

struct ShellSettingsView: View {
    let controller: ApplicationController
    @State private var newExcludedBundleID: String = ""
    @State private var recordingAction: GlobalShortcutAction?
    @State private var recorderMonitor: Any?
    @State private var lastConflictKey: String?
    @State private var diagnosticsCopied: Bool = false

    var body: some View {
        let _ = controller.state.language
        TabView {
            generalTab
                .tabItem { Text(controller.text("settings.tab.general")) }

            clipboardTab
                .tabItem { Text(controller.text("settings.tab.clipboard")) }

            shortcutsTab
                .tabItem { Text(controller.text("settings.tab.shortcuts")) }

            pluginsTab
                .tabItem { Text(controller.text("settings.tab.plugins")) }

            aboutTab
                .tabItem { Text(controller.text("settings.tab.about")) }
        }
        .padding(20)
        .frame(minWidth: 560, minHeight: 440)
        .disabled(controller.automated)
        .onDisappear {
            stopRecordingShortcut()
        }
    }

    private var generalTab: some View {
        let currentSettings = controller.clipboardStore.settings
        return Form {
            Picker(controller.text("settings.language"), selection: Binding(
                get: { controller.state.language },
                set: { controller.apply(.chooseLanguage($0)) }
            )) {
                Text(controller.text("language.system")).tag(ShellLanguage.system)
                Text("English").tag(ShellLanguage.en)
                Text("简体中文").tag(ShellLanguage.zhHans)
            }

            Toggle(controller.text("island.action.mist"), isOn: Binding(
                get: { controller.clipboardStore.mistEnabled },
                set: { controller.setMistEnabled($0) }
            ))

            Section(controller.text("settings.desk.section")) {
                Toggle(controller.text("settings.desk.copyOnImport"), isOn: Binding(
                    get: { currentSettings.deskCopyExternalFilesOnImport },
                    set: { copyOnImport in
                        var updated = currentSettings
                        updated.deskCopyExternalFilesOnImport = copyOnImport
                        controller.updateClipboardSettings(updated)
                    }
                ))
                Toggle(controller.text("settings.desk.autoRuleSuggestions"), isOn: Binding(
                    get: { currentSettings.deskAutoRuleSuggestionsEnabled },
                    set: { enabled in
                        var updated = currentSettings
                        updated.deskAutoRuleSuggestionsEnabled = enabled
                        controller.updateClipboardSettings(updated)
                    }
                ))
            }
        }
        .formStyle(.grouped)
    }

    private var clipboardTab: some View {
        let currentSettings = controller.clipboardStore.settings
        return Form {
            Toggle(controller.text("clipboard.mode.memoryOnly"), isOn: Binding(
                get: { controller.clipboardStore.isMemoryOnly },
                set: { memoryOnly in
                    var updated = currentSettings
                    updated.clipboardPersistenceEnabled = !memoryOnly
                    controller.updateClipboardSettings(updated)
                }
            ))

            Picker(controller.text("settings.clipboard.retentionDays"), selection: Binding(
                get: { currentSettings.clipboardRetentionDays },
                set: { days in
                    var updated = currentSettings
                    updated.clipboardRetentionDays = days
                    controller.updateClipboardSettings(updated)
                }
            )) {
                ForEach(UserSettings.allowedRetentionDays, id: \.self) { days in
                    Text("\(days)").tag(days)
                }
            }

            Picker(controller.text("settings.clipboard.maxItems"), selection: Binding(
                get: { currentSettings.clipboardMaxItems },
                set: { maxItems in
                    var updated = currentSettings
                    updated.clipboardMaxItems = maxItems
                    controller.updateClipboardSettings(updated)
                }
            )) {
                ForEach(UserSettings.allowedMaxItems, id: \.self) { count in
                    Text("\(count)").tag(count)
                }
            }

            Section(controller.text("settings.clipboard.excludedApps")) {
                HStack {
                    TextField("com.example.app", text: $newExcludedBundleID)
                        .textFieldStyle(.roundedBorder)
                    JadeButton(controller.text("settings.clipboard.addExcluded"), variant: .secondary) {
                        let trimmed = newExcludedBundleID.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !trimmed.isEmpty else { return }
                        var updated = currentSettings
                        updated.excludedClipboardBundleIDs.insert(trimmed)
                        controller.updateClipboardSettings(updated)
                        newExcludedBundleID = ""
                    }
                }

                ForEach(Array(currentSettings.excludedClipboardBundleIDs).sorted(), id: \.self) { bundleID in
                    HStack {
                        Text(bundleID)
                            .font(WeaveTypography.caption.monospacedDigitFont)
                        Spacer()
                        Button {
                            var updated = currentSettings
                            updated.excludedClipboardBundleIDs.remove(bundleID)
                            controller.updateClipboardSettings(updated)
                        } label: {
                            Image(systemName: "minus.circle")
                                .foregroundStyle(WeaveColorToken.stateError.color)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(controller.text("a11y.excludedApp.remove"))
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private var shortcutsTab: some View {
        VStack(alignment: .leading, spacing: CGFloat(WeaveSpacing.sm.rawValue)) {
            if let lastConflictKey {
                StatusBadge(kind: .warning, text: controller.text(lastConflictKey))
            }

            List {
                ForEach(GlobalShortcutAction.allCases) { action in
                    let status = controller.islandHost.shortcutStatuses[action] ?? .registered(action.defaultCombination)
                    HStack {
                        Text(controller.text(action.titleKey))
                            .font(WeaveTypography.body.font)
                        Spacer()
                        shortcutStatusView(action: action, status: status)
                        JadeButton(
                            recordingAction == action
                                ? controller.text("settings.shortcuts.recording")
                                : controller.text("settings.shortcuts.rebind"),
                            variant: recordingAction == action ? .primary : .secondary
                        ) {
                            if recordingAction == action {
                                stopRecordingShortcut()
                            } else {
                                startRecordingShortcut(for: action)
                            }
                        }
                    }
                }
            }

            HStack {
                Spacer()
                JadeButton(controller.text("settings.shortcuts.resetDefaults"), variant: .secondary) {
                    lastConflictKey = nil
                    stopRecordingShortcut()
                    controller.resetShortcuts()
                }
            }
        }
    }

    private var pluginsTab: some View {
        let entries: [(id: String, titleKey: String, canDisable: Bool, version: String)] = [
            (DeskPlugin.pluginID, "island.action.desk", false, "1.0.0"),
            (FlowPlugin.pluginID, "flow.sidebar.title", true, "1.0.0"),
            (ClipboardPlugin.pluginID, "island.action.clipboard", true, "1.0.0"),
            (CapturePlugin.pluginID, "island.action.capture", true, "1.0.0"),
            (ArchiveConvertPlugin.pluginID, "toolbox.sidebar.title", true, "1.0.0")
        ]
        return Form {
            Section(controller.text("settings.plugins.profilesSection")) {
                HStack(spacing: CGFloat(WeaveSpacing.xs.rawValue)) {
                    ForEach(WorkspaceProfile.allCases) { profile in
                        let isActive = controller.activeWorkspaceProfile == profile
                        JadeButton(
                            controller.text(profile.localizationKey),
                            variant: isActive ? .primary : .secondary
                        ) {
                            Task { @MainActor in
                                await controller.applyWorkspaceProfile(profile)
                            }
                        }
                    }
                }
            }

            Section {
                ForEach(entries, id: \.id) { entry in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(controller.text(entry.titleKey))
                                .font(WeaveTypography.body.font.weight(.medium))
                            Text("\(controller.text("settings.plugins.tier.builtInCore")) · v\(entry.version)")
                                .font(WeaveTypography.caption.font)
                                .foregroundStyle(WeaveColorToken.textSecondary.color)
                        }
                        Spacer()
                        if !entry.canDisable {
                            StatusBadge(kind: .info, text: controller.text("settings.plugins.coreLocked"))
                        }
                        Toggle("", isOn: Binding(
                            get: { controller.isPluginEnabled(entry.id) },
                            set: { enabled in
                                Task { @MainActor in
                                    await controller.setPluginEnabled(enabled, pluginID: entry.id)
                                }
                            }
                        ))
                        .labelsHidden()
                        .disabled(!entry.canDisable)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private var aboutTab: some View {
        let usesEnglishWordmark: Bool = switch controller.state.language {
        case .en: true
        case .zhHans: false
        case .system: !(Locale.preferredLanguages.first?.hasPrefix("zh") ?? false)
        }
        let wordmarkAsset = usesEnglishWordmark ? "brand-weavepivot-wordmark-en" : "brand-weavepivot-wordmark-zh"
        return VStack(spacing: CGFloat(WeaveSpacing.md.rawValue)) {
            Spacer()
            Image("brand-weavepivot-mark-primary")
                .resizable()
                .scaledToFit()
                .frame(width: 68, height: 68)
                .accessibilityLabel(controller.text("app.name"))

            HStack(spacing: CGFloat(WeaveSpacing.sm.rawValue)) {
                Image(wordmarkAsset)
                    .resizable()
                    .scaledToFit()
                    .frame(height: 28)
                Image("brand-weavepivot-seal-vermilion")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 22, height: 22)
            }

            Text(controller.text("settings.about.version"))
                .font(WeaveTypography.compactLabel.monospacedDigitFont)
                .foregroundStyle(WeaveColorToken.textSecondary.color)

            Text(controller.text("settings.about.copyright"))
                .font(WeaveTypography.caption.font)
                .foregroundStyle(WeaveColorToken.textSecondary.color)

            StatusBadge(kind: .info, text: controller.text("settings.about.localOnly"))

            HStack(spacing: CGFloat(WeaveSpacing.sm.rawValue)) {
                JadeButton(
                    controller.text("settings.about.copyDiagnostics"),
                    systemIcon: .clipboardCopy,
                    variant: .secondary
                ) {
                    Task { @MainActor in
                        let json = await controller.buildDiagnosticJSON()
                        CaptureCoordinator.defaultTextPasteboardWrite(json)
                        diagnosticsCopied = true
                    }
                }
                if diagnosticsCopied {
                    StatusBadge(kind: .succeeded, text: controller.text("settings.about.diagnosticsCopied"))
                }
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private func shortcutStatusView(action: GlobalShortcutAction, status: ShortcutBindingStatus) -> some View {
        switch status {
        case .registered(let combo):
            Text(combo.displayString)
                .font(WeaveTypography.compactLabel.monospacedDigitFont)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(WeaveColorToken.surfacePanelSubtle.color, in: Capsule())
        case .conflicted(let combo, let conflict):
            HStack(spacing: 4) {
                Text(combo.displayString)
                    .font(WeaveTypography.compactLabel.monospacedDigitFont)
                StatusBadge(kind: .warning, text: controller.text(conflict.localizationKey))
            }
        case .unassigned:
            Text("—")
                .font(WeaveTypography.compactLabel.font)
                .foregroundStyle(WeaveColorToken.textSecondary.color)
        }
    }

    private func startRecordingShortcut(for action: GlobalShortcutAction) {
        stopRecordingShortcut()
        recordingAction = action
        lastConflictKey = nil
        recorderMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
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
            let result = controller.rebindShortcut(combo, for: action)
            if case .conflicted(_, let conflict) = result {
                lastConflictKey = conflict.localizationKey
            } else {
                lastConflictKey = nil
            }
            stopRecordingShortcut()
            return nil
        }
    }

    private func stopRecordingShortcut() {
        if let recorderMonitor {
            NSEvent.removeMonitor(recorderMonitor)
            self.recorderMonitor = nil
        }
        recordingAction = nil
    }
}
