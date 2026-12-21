import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveDesignSystem

/// Hosts a plugin's declarative or built-in settings and the shared host controls.
struct PluginSettingsHostView: View {
    let controller: ApplicationController
    let pluginID: String
    let onOpenPrivacy: () -> Void
    let onPluginDisabled: () -> Void

    private var snapshot: PluginSnapshot? {
        controller.pluginState.pluginSnapshots.first(where: { $0.id == pluginID })
    }

    var body: some View {
        if let descriptor = controller.pluginSettingsDescriptor(for: pluginID) {
            let icon = JadeIconName.resolve(descriptor.iconName, fallback: .plugins)
            let manifest = controller.pluginSettingsManifest(for: pluginID)
            let permissions = manifest?.systemPermissionRequirements ?? []
            VStack(alignment: .leading, spacing: 0) {
                pluginHeader(descriptor: descriptor, icon: icon)
                    .padding(.horizontal, 18)
                    .padding(.top, 16)
                    .padding(.bottom, 12)

                JadeDivider(opacity: 0.22)
                    .padding(.horizontal, 16)

                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        switch descriptor.presentation {
                        case .declarative(let schema):
                            if !schema.sections.isEmpty {
                                JadeSchemaSettingsRenderer(
                                    controller: controller,
                                    pluginID: pluginID,
                                    schema: schema,
                                    footerPermissions: Set(permissions.map(\.permission)),
                                    onOpenPrivacy: onOpenPrivacy
                                )
                            }
                        case .builtInCustom:
                            if pluginID == BuiltInPluginID.clipboard {
                                ClipboardPluginSettingsView(
                                    controller: controller,
                                    onOpenPrivacy: onOpenPrivacy
                                )
                            } else if pluginID == BuiltInPluginID.translate {
                                TranslatePluginSettingsView(controller: controller)
                            }
                        }
                        if pluginID == BuiltInPluginID.menuBar {
                            MenuBarSettingsExtrasSection(controller: controller)
                                .id("menubar.extras.\(pluginID)")
                        }
                        if pluginID == BuiltInPluginID.zhiwei {
                            ZhiweiAgentIntegrationSettingsSection(controller: controller)
                                .id("zhiwei.agentExtras.\(pluginID)")
                        }
                        if let manifest {
                            PluginMenuBarPinRow(
                                controller: controller,
                                pluginID: pluginID
                            )
                            .id(pluginID)

                            if manifest.declaresNetworkCapability {
                                PluginNetworkAccessSection(
                                    controller: controller,
                                    pluginID: pluginID,
                                    policy: manifest.networkPolicy
                                )
                                .id("network.\(pluginID)")
                            }

                            SettingsSystemPermissionsSection(
                                controller: controller,
                                pluginID: pluginID,
                                requirements: permissions,
                                onOpenPrivacy: onOpenPrivacy
                            )
                        }
                    }
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                }
                .scrollIndicators(.hidden)
                .scrollClipDisabled(false)
                .clipped()
                .padding(.bottom, 8)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background {
                Color.clear.jadeSurface(.shell, radius: 21)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        } else {
            SettingsPanelShell(icon: .plugins, title: controller.text("settings.tab.plugins")) {
                Text(controller.text("settings.plugins.notEnabledNotice"))
                    .font(JadeTypography.label)
                    .foregroundStyle(JadePalette.secondaryInk)
            }
        }
    }

    private func pluginHeader(descriptor: PluginSettingsDescriptor, icon: JadeIconName) -> some View {
        HStack(spacing: 11) {
            JadeGlyph(icon, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(controller.localizedPluginText(descriptor.titleKey, pluginID: pluginID))
                        .font(JadeTypography.panelTitle)
                        .accessibilityAddTraits(.isHeader)
                    if let manifest = snapshot?.manifest {
                        Text("v\(manifest.version)")
                            .font(JadeTypography.caption)
                            .foregroundStyle(JadePalette.muted)
                        JadeTagPill(
                            title: controller.text(manifest.trustLevel.localizationKey),
                            material: manifest.trustLevel == .builtInCore ? .celadonJade : .blueWater,
                            emphasis: .soft
                        )
                    }
                }
                if let summaryKey = snapshot?.manifest.summaryKey {
                    Text(controller.localizedPluginText(summaryKey, pluginID: pluginID))
                        .font(JadeTypography.caption)
                        .foregroundStyle(JadePalette.secondaryInk)
                }
            }
            Spacer(minLength: 8)
            if snapshot?.manifest.canDisable ?? true {
                Toggle(controller.localizedPluginText(descriptor.titleKey, pluginID: pluginID), isOn: Binding(
                    get: { controller.pluginState.isPluginEnabled(pluginID) },
                    set: { enabled in
                        Task {
                            await controller.setPluginEnabled(enabled, pluginID: pluginID)
                            if !enabled {
                                onPluginDisabled()
                            }
                        }
                    }
                ))
                .toggleStyle(.jadeSwitch)
                .labelsHidden()
            }
        }
    }
}

struct PluginMenuBarPinRow: View {
    let controller: ApplicationController
    let pluginID: String
    @State private var isSaving = false

    static func shouldShow(supportsPinning: Bool, canPin: Bool, isPinned: Bool) -> Bool {
        supportsPinning || canPin || isPinned
    }

    var body: some View {
        let pluginState = controller.pluginState
        let title = controller.text("settings.plugins.pinToMenuBar")
        let isPinned = pluginState.isPluginPinnedToMenuBar(pluginID)
        let canPin = pluginState.canPinPluginToMenuBar(pluginID)
        let supportsPinning = pluginState.pluginSnapshots.contains {
            $0.id == pluginID && $0.supportsMenuBarPin
        }

        if Self.shouldShow(supportsPinning: supportsPinning, canPin: canPin, isPinned: isPinned) {
            SettingsToggleCardRow(
                title: title,
                isOn: Binding(
                    get: { pluginState.isPluginPinnedToMenuBar(pluginID) },
                    set: { pinned in
                        guard !isSaving else { return }
                        isSaving = true
                        Task {
                            _ = await controller.setPluginPinnedToMenuBar(pinned, pluginID: pluginID)
                            isSaving = false
                        }
                    }
                )
            )
            .disabled(isSaving || (!canPin && !isPinned))
            .accessibilityIdentifier("settings.plugins.pinToMenuBar")
            .padding(14)
            .jadeSurface(.card, radius: 16)
        }
    }
}

// MARK: - Track A: Declarative Jade Settings Schema Renderer (`ADR-022`)

struct JadeSchemaSettingsRenderer: View {
    let controller: ApplicationController
    let pluginID: String
    let schema: PluginSettingsSchema
    let footerPermissions: Set<OSPermissionKind>
    let onOpenPrivacy: () -> Void

    private func pText(_ key: String) -> String {
        controller.localizedPluginText(key, pluginID: pluginID)
    }

    private struct ResolvedDropdownOption: Identifiable {
        let id: String
        let title: String
    }

    /// Merges any persisted dynamic city entries (e.g. located / custom cities from `customCitiesJSON`)
    /// or non-preset active IDs into declarative dropdown choices so Settings always reflects the real value.
    private func resolvedDropdownOptions(
        for field: PluginSettingField,
        staticOptions: [PluginSettingOption],
        currentID: String
    ) -> [ResolvedDropdownOption] {
        var result: [ResolvedDropdownOption] = []
        var seenIDs: Set<String> = []
        var seenTitles: Set<String> = []

        func appendOption(id: String, title: String) {
            let trimmedID = id.trimmingCharacters(in: .whitespacesAndNewlines)
            let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedID.isEmpty, !trimmedTitle.isEmpty else { return }
            guard !seenIDs.contains(trimmedID), !seenTitles.contains(trimmedTitle) else { return }
            seenIDs.insert(trimmedID)
            seenTitles.insert(trimmedTitle)
            result.append(ResolvedDropdownOption(id: trimmedID, title: trimmedTitle))
        }

        if field.id == "city",
           let rawJSON = controller.pluginSettingsStore.value(forKey: "customCitiesJSON", pluginID: pluginID)?.stringValue,
           let data = rawJSON.data(using: .utf8),
           let items = WeaveBoundaryDiagnostics.runOptional(
               domain: .settings,
               operation: "pluginSettings.decodeCustomCities",
               { try JSONSerialization.jsonObject(with: data) as? [[String: Any]] }
           ) {
            for item in items {
                guard let key = item["key"] as? String,
                      let label = item["label"] as? String else { continue }
                let isLocated = (item["isLocated"] as? Bool) == true || key == "located"
                let displayTitle = isLocated ? "⌖ \(label)" : label
                appendOption(id: key, title: displayTitle)
            }
        }

        for option in staticOptions {
            appendOption(id: option.id, title: pText(option.titleKey))
        }

        if !currentID.isEmpty, !seenIDs.contains(currentID) {
            appendOption(id: currentID, title: currentID)
        }

        return result
    }

    private var fieldsByID: [String: PluginSettingField] {
        var result: [String: PluginSettingField] = [:]
        for section in schema.sections {
            for field in section.fields {
                result[field.id] = field
            }
        }
        return result
    }

    private func isFieldVisible(_ field: PluginSettingField, lookup: [String: PluginSettingField]) -> Bool {
        if case .permissionLink(let permission) = field.control, footerPermissions.contains(permission) {
            return false
        }
        guard let condition = field.visibleWhen else { return true }
        let referencedValue: PluginSettingValue?
        if let referencedField = lookup[condition.fieldID] {
            referencedValue = controller.declarativeSettingValue(for: referencedField, pluginID: pluginID)
        } else {
            referencedValue = controller.pluginSettingsStore.value(forKey: condition.fieldID, pluginID: pluginID)
        }
        let currentToken: String? = switch referencedValue {
        case .string(let value): value
        case .bool(let flag): flag ? "true" : "false"
        case .double(let number): number.rounded() == number ? "\(Int(number))" : "\(number)"
        default: nil
        }
        guard let currentToken else { return false }
        return condition.matchingValues.contains(currentToken)
    }

    var body: some View {
        let _ = controller.pluginSettingsRevision
        let lookup = fieldsByID
        VStack(alignment: .leading, spacing: 16) {
            ForEach(schema.sections) { section in
                let fields = section.fields.filter { isFieldVisible($0, lookup: lookup) }
                if !fields.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        JadeSectionHeader(pText(section.titleKey), showsRule: true)
                        VStack(alignment: .leading, spacing: 12) {
                            ForEach(Array(fields.enumerated()), id: \.element.id) { index, field in
                                if index > 0 {
                                    JadeDivider(opacity: 0.22)
                                }
                                renderField(field)
                            }
                        }
                        .padding(14)
                        .jadeSurface(.card, radius: 16)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func renderField(_ field: PluginSettingField) -> some View {
        switch field.control {
        case .toggle(let defaultValue):
            let currentBool = controller.declarativeSettingValue(for: field, pluginID: pluginID).boolValue ?? defaultValue
            let isRowDisabled = pluginID == BuiltInPluginID.menuBar
                && field.id == "hoverRevealPopoverEnabled"
                && !controller.pluginState.isPluginPinnedToMenuBar(BuiltInPluginID.menuBar)
            VStack(alignment: .leading, spacing: 6) {
                SettingsToggleCardRow(
                    title: pText(field.titleKey),
                    isOn: Binding(
                        get: {
                            controller.declarativeSettingValue(for: field, pluginID: pluginID).boolValue ?? defaultValue
                        },
                        set: { newValue in
                            controller.setDeclarativeSettingValue(.bool(newValue), for: field, pluginID: pluginID)
                        }
                    )
                )
                .disabled(isRowDisabled)
                .opacity(isRowDisabled ? 0.55 : 1)
                if pluginID == BuiltInPluginID.capture,
                   field.id == "watchSystemScreenshotsEnabled",
                   currentBool,
                   let reasonKey = controller.screenshotWatcherInactiveReasonKey {
                    Text(controller.text(reasonKey))
                        .font(JadeTypography.caption)
                        .foregroundStyle(JadeMaterial.amberHoney.softSelectionSpec.foreground)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if pluginID == BuiltInPluginID.flow,
                   field.id == "flowOnDeviceAIEnabled" {
                    SettingsAppleIntelligenceStatusPill(
                        availability: controller.workflowOrchestrator.onDeviceAIAvailability,
                        controller: controller
                    )
                    .padding(.top, 4)
                }
            }
        case .segmented(let options, let defaultID):
            let currentID = controller.declarativeSettingValue(for: field, pluginID: pluginID).stringValue ?? defaultID
            SettingsSegmentedRow(
                title: pText(field.titleKey),
                options: options.map { pText($0.titleKey) },
                selection: Binding(
                    get: { options.firstIndex(where: { $0.id == currentID }) ?? 0 },
                    set: { idx in
                        guard options.indices.contains(idx) else { return }
                        controller.setDeclarativeSettingValue(.string(options[idx].id), for: field, pluginID: pluginID)
                    }
                )
            )
        case .dropdown(let options, let defaultID):
            let currentID = controller.declarativeSettingValue(for: field, pluginID: pluginID).stringValue ?? defaultID
            let resolvedOptions = resolvedDropdownOptions(for: field, staticOptions: options, currentID: currentID)
            SettingsDropdownRow(
                title: pText(field.titleKey),
                selection: Binding(
                    get: {
                        let match = resolvedOptions.first(where: { $0.id == currentID }) ?? resolvedOptions.first
                        return match?.title ?? ""
                    },
                    set: { title in
                        guard let match = resolvedOptions.first(where: { $0.title == title }) else { return }
                        controller.setDeclarativeSettingValue(.string(match.id), for: field, pluginID: pluginID)
                    }
                ),
                options: resolvedOptions.map(\.title)
            )
        case .text(let placeholderKey, let defaultValue, let monospaced):
            HStack(spacing: 12) {
                Text(pText(field.titleKey))
                    .font(JadeTypography.label)
                    .foregroundStyle(JadePalette.ink)
                    .lineLimit(2)
                Spacer(minLength: 12)
                JadeTextField(
                    placeholder: pText(placeholderKey),
                    text: Binding(
                        get: {
                            controller.declarativeSettingValue(for: field, pluginID: pluginID).stringValue ?? defaultValue
                        },
                        set: { newValue in
                            controller.setDeclarativeSettingValue(.string(newValue), for: field, pluginID: pluginID)
                        }
                    ),
                    monospaced: monospaced,
                    height: 34,
                    clearLabel: controller.text("component.search.clear")
                )
                .frame(maxWidth: 260)
            }
        case .slider(let minVal, let maxVal, let step, let unit, let defaultValue):
            let current = controller.declarativeSettingValue(for: field, pluginID: pluginID).doubleValue ?? defaultValue
            HStack(spacing: 12) {
                Text(pText(field.titleKey))
                    .font(JadeTypography.label)
                    .foregroundStyle(JadePalette.ink)
                    .lineLimit(1)
                Spacer(minLength: 8)
                JadeSlider(
                    label: pText(field.titleKey),
                    value: Binding(
                        get: {
                            controller.declarativeSettingValue(for: field, pluginID: pluginID).doubleValue ?? defaultValue
                        },
                        set: { newValue in
                            controller.setDeclarativeSettingValue(.double(newValue), for: field, pluginID: pluginID)
                        }
                    ),
                    range: minVal...maxVal,
                    step: step,
                    display: step >= 1 ? "\(Int(current.rounded()))\(unit)" : String(format: "%.2f%@", current, unit),
                    readoutWidth: 56
                )
                .frame(maxWidth: 240)
            }
        case .multiSelect(let options, let defaultIDs):
            let selectedSet = Set(controller.declarativeSettingValue(for: field, pluginID: pluginID).stringListValue ?? defaultIDs)
            VStack(alignment: .leading, spacing: 6) {
                Text(pText(field.titleKey))
                    .font(JadeTypography.label)
                    .foregroundStyle(JadePalette.ink)
                HStack(spacing: 6) {
                    ForEach(options) { opt in
                        let active = selectedSet.contains(opt.id)
                        JadePill(
                            pText(opt.titleKey),
                            selected: active,
                            height: 28,
                            horizontalPadding: 10
                        ) {
                            var updated = selectedSet
                            if active { updated.remove(opt.id) } else { updated.insert(opt.id) }
                            controller.setDeclarativeSettingValue(.stringList(Array(updated).sorted()), for: field, pluginID: pluginID)
                        }
                    }
                }
            }
        case .folderPicker(let placeholderKey):
            let path = controller.declarativeSettingValue(for: field, pluginID: pluginID).stringValue ?? ""
            HStack(spacing: 10) {
                Text(pText(field.titleKey))
                    .font(JadeTypography.label)
                    .foregroundStyle(JadePalette.ink)
                Spacer(minLength: 8)
                Text(path.isEmpty ? pText(placeholderKey) : URL(fileURLWithPath: path).lastPathComponent)
                    .font(JadeTypography.caption)
                    .foregroundStyle(JadePalette.muted)
                    .lineLimit(1)
                JadePill(controller.text("flow.studio.param.chooseFolder"), icon: .folderOpen, emphasis: .soft, height: 30, horizontalPadding: 10) {
                    Task { @MainActor in
                        if let url = await JadeFileDialog.open(selection: .folders, canCreateFolders: true).first {
                            controller.setDeclarativeSettingValue(.string(url.path), for: field, pluginID: pluginID)
                        }
                    }
                }
            }
        case .templateText(let placeholderKey, let defaultValue, _):
            HStack(spacing: 12) {
                Text(pText(field.titleKey))
                    .font(JadeTypography.label)
                    .foregroundStyle(JadePalette.ink)
                    .lineLimit(2)
                Spacer(minLength: 12)
                JadeTextField(
                    placeholder: pText(placeholderKey),
                    text: Binding(
                        get: {
                            controller.declarativeSettingValue(for: field, pluginID: pluginID).stringValue ?? defaultValue
                        },
                        set: { newValue in
                            controller.setDeclarativeSettingValue(.string(newValue), for: field, pluginID: pluginID)
                        }
                    ),
                    monospaced: true,
                    height: 34,
                    clearLabel: controller.text("component.search.clear")
                )
                .frame(maxWidth: 260)
            }
        case .permissionLink(let permission):
            SettingsSystemPermissionRow(
                controller: controller,
                pluginID: pluginID,
                permission: permission,
                titleKey: field.titleKey,
                onOpenPrivacy: onOpenPrivacy
            )
        case .secret(let placeholderKey):
            SettingsSecretFieldRow(
                controller: controller,
                pluginID: pluginID,
                field: field,
                placeholderKey: placeholderKey
            )
        }
    }
}

/// Managed one-click AI Coding Agent Hook integration controls for 知微 (`ADR-038`, `BKD-08`).
/// Communicates exclusively through `ApplicationController` bridge methods.
private struct ZhiweiAgentIntegrationSettingsSection: View {
    let controller: ApplicationController
    @State private var busyTargetID: String?

    private func pText(_ key: String) -> String {
        controller.localizedPluginText(key, pluginID: BuiltInPluginID.zhiwei)
    }

    var body: some View {
        let status = controller.zhiweiAgentHookStatus
        VStack(alignment: .leading, spacing: 10) {
            JadeSectionHeader(pText("zhiwei.agent.settings.sectionTitle"), showsRule: true)

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    JadeTagPill(
                        title: pText(
                            status.isSocketListening
                                ? "zhiwei.agent.settings.socketReady"
                                : "zhiwei.agent.settings.socketIdle"
                        ),
                        material: status.isSocketListening ? .celadonJade : .obsidianGold,
                        emphasis: .soft
                    )
                    if status.hooksEnabled && status.inlineApprovalEnabled {
                        JadeTagPill(
                            title: pText("zhiwei.agent.settings.inlineApprovalBadge"),
                            material: .amberHoney,
                            emphasis: .soft
                        )
                    }
                    Spacer(minLength: 0)
                }

                JadeDivider()

                hookTargetRow(
                    targetID: "claudeCode",
                    title: "Claude Code",
                    installed: status.claudeCodeInstalled
                )

                hookTargetRow(
                    targetID: "codexCLI",
                    title: "Codex CLI",
                    installed: status.codexCLIInstalled
                )
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .jadeSurface(.card, radius: 16)
        }
    }

    private func hookTargetRow(targetID: String, title: String, installed: Bool) -> some View {
        HStack(spacing: 10) {
            JadeIcon(
                name: .terminalBridge,
                size: 16,
                style: .duoJade,
                material: installed ? .imperialEmerald : .celadonJade,
                active: installed
            )
            Text(title)
                .font(JadeTypography.label)
                .foregroundStyle(JadePalette.ink)
            JadeTagPill(
                title: pText(installed ? "zhiwei.agent.settings.installed" : "zhiwei.agent.settings.notInstalled"),
                material: installed ? .celadonJade : .blueWater,
                emphasis: .soft
            )
            Spacer(minLength: 8)
            if installed {
                JadePill(
                    pText("zhiwei.agent.settings.uninstall"),
                    icon: .trash,
                    emphasis: .destructiveSoft,
                    height: 28,
                    horizontalPadding: 11
                ) {
                    runHookAction(targetID: targetID, install: false)
                }
                .disabled(busyTargetID != nil)
            } else {
                JadePill(
                    pText("zhiwei.agent.settings.install"),
                    icon: .agentBot,
                    emphasis: .prominent,
                    height: 28,
                    horizontalPadding: 11
                ) {
                    runHookAction(targetID: targetID, install: true)
                }
                .disabled(busyTargetID != nil)
            }
        }
    }

    private func runHookAction(targetID: String, install: Bool) {
        guard busyTargetID == nil else { return }
        busyTargetID = targetID
        Task { @MainActor in
            defer { busyTargetID = nil }
            if install {
                await controller.installZhiweiAgentHook(targetID: targetID)
            } else {
                await controller.uninstallZhiweiAgentHook(targetID: targetID)
            }
        }
    }
}

/// Settings extras for 敛星 (`ADR-037` native switches, `MB-P4-01` JSON transfer & `MB-P4-02` Control Center guide).
/// Communicates exclusively through `ApplicationController` bridge methods (`BKD-08`).
private struct MenuBarSettingsExtrasSection: View {
    let controller: ApplicationController
    @State private var isUpdatingNativeSwitch = false
    @State private var isTransferring = false
    @State private var isScanningIndicators = false
    @State private var systemIndicators: [MenuBarSystemIndicatorViewItem] = []

    private func pText(_ key: String) -> String {
        controller.localizedPluginText(key, pluginID: BuiltInPluginID.menuBar)
    }

    var body: some View {
        let nativeStatus = controller.menuBarNativeSwitchStatus
        VStack(alignment: .leading, spacing: 16) {
            if nativeStatus.isSupportedMacOS {
                nativeSwitchesCard(status: nativeStatus)
            }
            transferCard
            if controller.menuBarShowSystemIndicatorsGuideEnabled {
                systemIndicatorsCard
                    .task {
                        await reloadSystemIndicators()
                    }
            }
        }
    }

    private func nativeSwitchesCard(status: MenuBarNativeSwitchStatusViewItem) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            JadeSectionHeader(pText("plugin.menubar.settings.nativeSwitchSection"), showsRule: true)

            HStack(spacing: 10) {
                JadeTagPill(
                    title: pText(
                        status.isAuthorized
                            ? "plugin.menubar.nativeSwitch.authorized"
                            : "plugin.menubar.nativeSwitch.unauthorized"
                    ),
                    material: status.isAuthorized ? .celadonJade : .amberHoney,
                    emphasis: .soft
                )

                if status.managedCount > 0 {
                    JadeTagPill(
                        title: String(
                            format: pText("plugin.menubar.nativeSwitch.managedCount"),
                            Int64(status.managedCount)
                        ),
                        material: .blueWater,
                        emphasis: .soft
                    )
                }

                Spacer(minLength: 8)

                if !status.isAuthorized {
                    JadePill(
                        pText("plugin.menubar.settings.authorizeNativeSwitch"),
                        icon: .folderOpen,
                        emphasis: .prominent,
                        height: 30,
                        horizontalPadding: 12
                    ) {
                        authorizeNativeSwitches()
                    }
                    .disabled(isUpdatingNativeSwitch)
                } else {
                    if status.managedCount > 0 {
                        JadePill(
                            pText("plugin.menubar.settings.restoreNativeSwitches"),
                            icon: .undo,
                            emphasis: .soft,
                            height: 30,
                            horizontalPadding: 12
                        ) {
                            restoreNativeSwitches()
                        }
                        .disabled(isUpdatingNativeSwitch)
                    }

                    JadePill(
                        pText("plugin.menubar.settings.revokeNativeSwitch"),
                        icon: .trash,
                        emphasis: .destructiveSoft,
                        height: 30,
                        horizontalPadding: 12
                    ) {
                        revokeNativeSwitches()
                    }
                    .disabled(isUpdatingNativeSwitch)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .jadeSurface(.card, radius: 16)
        }
    }

    private func authorizeNativeSwitches() {
        guard !isUpdatingNativeSwitch else { return }
        isUpdatingNativeSwitch = true
        Task { @MainActor in
            defer { isUpdatingNativeSwitch = false }
            _ = await controller.authorizeMenuBarNativeSwitches()
        }
    }

    private func restoreNativeSwitches() {
        guard !isUpdatingNativeSwitch else { return }
        isUpdatingNativeSwitch = true
        Task { @MainActor in
            defer { isUpdatingNativeSwitch = false }
            await controller.restoreMenuBarNativeSwitches()
        }
    }

    private func revokeNativeSwitches() {
        guard !isUpdatingNativeSwitch else { return }
        isUpdatingNativeSwitch = true
        Task { @MainActor in
            defer { isUpdatingNativeSwitch = false }
            await controller.revokeMenuBarNativeSwitchAuthorization()
        }
    }

    private var transferCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            JadeSectionHeader(pText("plugin.menubar.settings.transferSection"), showsRule: true)

            HStack(spacing: 10) {
                JadePill(
                    pText("plugin.menubar.settings.exportJSON"),
                    icon: .export,
                    emphasis: .soft,
                    height: 30,
                    horizontalPadding: 12
                ) {
                    exportConfiguration()
                }
                .disabled(isTransferring)

                JadePill(
                    pText("plugin.menubar.settings.importJSON"),
                    icon: .importFile,
                    emphasis: .soft,
                    height: 30,
                    horizontalPadding: 12
                ) {
                    importConfiguration()
                }
                .disabled(isTransferring)

                Spacer(minLength: 0)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .jadeSurface(.card, radius: 16)
        }
    }

    private var systemIndicatorsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            JadeSectionHeader(pText("plugin.menubar.settings.systemIndicatorsSection"), showsRule: true)

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    JadePill(
                        pText("plugin.menubar.settings.refreshSystemIndicators"),
                        icon: .refresh,
                        emphasis: .soft,
                        height: 28,
                        horizontalPadding: 10
                    ) {
                        Task {
                            await reloadSystemIndicators()
                        }
                    }
                    .disabled(isScanningIndicators)

                    JadePill(
                        pText("plugin.menubar.settings.openControlCenter"),
                        icon: .openExternal,
                        emphasis: .prominent,
                        height: 28,
                        horizontalPadding: 10
                    ) {
                        controller.openControlCenterSystemSettings()
                    }

                    Spacer(minLength: 0)
                }

                if systemIndicators.isEmpty {
                    Text(pText("plugin.menubar.settings.systemIndicatorsEmpty"))
                        .font(JadeTypography.caption)
                        .foregroundStyle(JadePalette.muted)
                } else {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(systemIndicators) { indicator in
                            HStack(spacing: 8) {
                                Text(indicator.displayName)
                                    .font(JadeTypography.label)
                                    .foregroundStyle(JadePalette.ink)
                                    .lineLimit(1)
                                Spacer(minLength: 8)
                                if let widthPoints = indicator.widthPoints {
                                    JadeTagPill(
                                        title: "\(widthPoints) pt",
                                        material: .celadonJade,
                                        emphasis: .soft
                                    )
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .jadeSurface(.inset, radius: 10)
                        }
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .jadeSurface(.card, radius: 16)
        }
    }

    private func reloadSystemIndicators() async {
        guard !isScanningIndicators else { return }
        isScanningIndicators = true
        defer { isScanningIndicators = false }
        systemIndicators = await controller.refreshMenuBarReadOnlySystemIndicators()
    }

    private func exportConfiguration() {
        Task { @MainActor in
            guard let destinationURL = await JadeFileDialog.save(
                suggestedName: "weavepivot-menubar-config.json",
                types: [.json]
            ) else {
                return
            }
            isTransferring = true
            defer { isTransferring = false }
            do {
                let data = try await controller.exportMenuBarConfigurationJSONData()
                try data.write(to: destinationURL, options: .atomic)
                JadeToastPresenter.shared.show(
                    pText("plugin.menubar.settings.exportSucceeded"),
                    tone: .success
                )
            } catch {
                JadeToastPresenter.shared.show(
                    pText("plugin.menubar.settings.exportFailed"),
                    tone: .error
                )
            }
        }
    }

    private func importConfiguration() {
        Task { @MainActor in
            guard let sourceURL = await JadeFileDialog.open(types: [.json]).first else {
                return
            }
            isTransferring = true
            defer { isTransferring = false }
            do {
                let data = try Data(contentsOf: sourceURL)
                _ = try await controller.importMenuBarConfigurationJSONData(data)
                JadeToastPresenter.shared.show(
                    pText("plugin.menubar.settings.importSucceeded"),
                    tone: .success
                )
            } catch {
                JadeToastPresenter.shared.show(
                    pText("plugin.menubar.settings.importFailed"),
                    tone: .error
                )
            }
        }
    }
}

/// Keychain-backed secret credential input (`ADR-026`). Never writes secrets into plaintext plugin JSON.
struct SettingsSecretFieldRow: View {
    let controller: ApplicationController
    let pluginID: String
    let field: PluginSettingField
    let placeholderKey: String

    @State private var draftValue = ""
    @State private var hasStoredSecret = false

    var body: some View {
        HStack(spacing: 10) {
            JadeIcon(name: .permissionKey, size: 15, style: .duoJade, active: hasStoredSecret)
            Text(controller.localizedPluginText(field.titleKey, pluginID: pluginID))
                .font(JadeTypography.label)
                .foregroundStyle(JadePalette.ink)
                .lineLimit(1)
            StatusBadge(
                kind: hasStoredSecret ? .succeeded : .info,
                text: controller.text(hasStoredSecret ? "settings.plugin.secret.saved" : "settings.plugin.secret.notSet")
            )
            Spacer(minLength: 8)
            JadeTextField(
                placeholder: controller.localizedPluginText(placeholderKey, pluginID: pluginID),
                text: $draftValue,
                monospaced: true,
                isSecure: true,
                height: 32,
                onSubmit: saveDraft
            )
            .frame(maxWidth: 190)

            JadePill(
                controller.text("settings.plugin.secret.save"),
                icon: .check,
                emphasis: draftValue.isEmpty ? .soft : .prominent,
                height: 30,
                horizontalPadding: 10
            ) {
                saveDraft()
            }
            .disabled(draftValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

            if hasStoredSecret {
                JadeIconButton(
                    icon: .trash,
                    title: controller.text("settings.plugin.secret.clear"),
                    size: 30
                ) {
                    Task { @MainActor in
                        try? await controller.deletePluginSecret(forKey: field.id, pluginID: pluginID)
                        hasStoredSecret = await controller.hasPluginSecret(forKey: field.id, pluginID: pluginID)
                    }
                }
            }
        }
        .accessibilityIdentifier("settings.plugin.secret.\(field.id)")
        .task(id: "\(pluginID).\(field.id).\(controller.pluginState.pluginSecretRevision)") {
            hasStoredSecret = await controller.hasPluginSecret(forKey: field.id, pluginID: pluginID)
        }
    }

    private func saveDraft() {
        let trimmed = draftValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        draftValue = ""
        Task { @MainActor in
            try? await controller.setPluginSecret(trimmed, forKey: field.id, pluginID: pluginID)
            hasStoredSecret = await controller.hasPluginSecret(forKey: field.id, pluginID: pluginID)
        }
    }
}
