import AppKit
import SwiftUI

extension ApplicationController {
    private func builtInPluginForSettings(_ pluginID: String) -> (any SettingsContributing)? {
        switch pluginID {
        case DeskPlugin.pluginID: return deskPlugin
        case ClipboardPlugin.pluginID: return clipboardPlugin
        case CapturePlugin.pluginID: return capturePlugin
        case FlowPlugin.pluginID: return flowPlugin
        case ArchiveConvertPlugin.pluginID: return archiveConvertPlugin
        case QuickNotePlugin.pluginID: return quickNotePlugin
        case CalendarPlugin.pluginID: return calendarPlugin
        case MediaControlPlugin.pluginID: return mediaControlPlugin
        default: return nil
        }
    }

    func pluginSettingsManifest(for pluginID: String) -> PluginManifest? {
        pluginSnapshots.first(where: { $0.id == pluginID })?.manifest
            ?? builtInPluginForSettings(pluginID)?.manifest
    }

    func pluginSettingsDescriptor(for pluginID: String) -> PluginSettingsDescriptor? {
        if let snapshot = pluginSnapshots.first(where: { $0.id == pluginID }) {
            return pluginSettingsDescriptor(for: snapshot)
        }
        guard isPluginEnabled(pluginID), let plugin = builtInPluginForSettings(pluginID),
              !isSafeModeActive || !plugin.manifest.canDisable else { return nil }
        return plugin.settingsDescriptor
    }

    func pluginSettingsDescriptor(for snapshot: PluginSnapshot) -> PluginSettingsDescriptor? {
        let pluginID = snapshot.id
        guard isPluginEnabled(pluginID) else { return nil }
        guard snapshot.state != .disabled, !snapshot.state.isQuarantined,
              !isSafeModeActive || !snapshot.manifest.canDisable else { return nil }
        if let descriptor = snapshot.settingsDescriptor, descriptor.pluginID == pluginID { return descriptor }
        guard snapshot.supportsMenuBarPin
                || isPluginPinnedToMenuBar(pluginID)
                || snapshot.manifest.declaresNetworkCapability else { return nil }
        return PluginSettingsDescriptor(
            pluginID: pluginID,
            titleKey: snapshot.manifest.displayNameKey,
            iconName: snapshot.manifest.iconName ?? "plugins",
            order: 90,
            presentation: .declarative(PluginSettingsSchema(sections: []))
        )
    }
}

/// Hosts a plugin's declarative or built-in settings and the shared host controls.
struct PluginSettingsHostView: View {
    let controller: ApplicationController
    let pluginID: String
    let onOpenPrivacy: () -> Void
    let onPluginDisabled: () -> Void

    private var snapshot: PluginSnapshot? {
        controller.pluginSnapshots.first(where: { $0.id == pluginID })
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
                            if pluginID == ClipboardPlugin.pluginID {
                                ClipboardPluginSettingsView(
                                    controller: controller,
                                    onOpenPrivacy: onOpenPrivacy
                                )
                            }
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
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .jadeSurface(.shell, radius: 21)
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
                Toggle(controller.text(descriptor.titleKey), isOn: Binding(
                    get: { controller.isPluginEnabled(pluginID) },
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

    var body: some View {
        let title = controller.text("settings.plugins.pinToMenuBar")
        let isPinned = controller.isPluginPinnedToMenuBar(pluginID)
        let canPin = controller.canPinPluginToMenuBar(pluginID)
        let supportsPinning = controller.pluginSnapshots.contains {
            $0.id == pluginID && $0.supportsMenuBarPin
        }

        Group {
            if supportsPinning || canPin || isPinned {
                SettingsToggleCardRow(
                    title: title,
                    isOn: Binding(
                        get: { controller.isPluginPinnedToMenuBar(pluginID) },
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
            } else {
                HStack {
                    Text(title)
                        .font(JadeTypography.label)
                        .foregroundStyle(JadePalette.ink)
                    Spacer(minLength: 8)
                    Text(controller.text("settings.plugins.pinToMenuBarUnavailable"))
                        .font(JadeTypography.label)
                        .foregroundStyle(JadePalette.secondaryInk)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .accessibilityIdentifier("settings.plugins.pinToMenuBar")
        .padding(14)
        .jadeSurface(.card, radius: 16)
    }
}

// MARK: - Track A: Declarative Jade Settings Schema Renderer (`ADR-022`)

struct JadeSchemaSettingsRenderer: View {
    let controller: ApplicationController
    let pluginID: String
    let schema: PluginSettingsSchema
    let footerPermissions: Set<OSPermissionKind>
    let onOpenPrivacy: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(schema.sections) { section in
                let fields = section.fields.filter { field in
                    if case .permissionLink(let permission) = field.control {
                        return !footerPermissions.contains(permission)
                    }
                    return true
                }
                if !fields.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        JadeSectionHeader(controller.text(section.titleKey), showsRule: true)
                        VStack(alignment: .leading, spacing: 12) {
                            ForEach(fields) { field in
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
            SettingsToggleCardRow(
                title: controller.text(field.titleKey),
                isOn: Binding(
                    get: {
                        controller.declarativeSettingValue(for: field, pluginID: pluginID).boolValue ?? defaultValue
                    },
                    set: { newValue in
                        controller.setDeclarativeSettingValue(.bool(newValue), for: field, pluginID: pluginID)
                    }
                )
            )
        case .segmented(let options, let defaultID):
            let currentID = controller.declarativeSettingValue(for: field, pluginID: pluginID).stringValue ?? defaultID
            SettingsSegmentedRow(
                title: controller.text(field.titleKey),
                options: options.map { controller.text($0.titleKey) },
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
            SettingsDropdownRow(
                title: controller.text(field.titleKey),
                selection: Binding(
                    get: {
                        let match = options.first(where: { $0.id == currentID }) ?? options.first
                        return match.map { controller.text($0.titleKey) } ?? ""
                    },
                    set: { title in
                        guard let match = options.first(where: { controller.text($0.titleKey) == title }) else { return }
                        controller.setDeclarativeSettingValue(.string(match.id), for: field, pluginID: pluginID)
                    }
                ),
                options: options.map { controller.text($0.titleKey) }
            )
        case .text(let placeholderKey, let defaultValue, let monospaced):
            HStack(spacing: 12) {
                Text(controller.text(field.titleKey))
                    .font(JadeTypography.label)
                    .foregroundStyle(JadePalette.ink)
                    .lineLimit(2)
                Spacer(minLength: 12)
                JadeTextField(
                    placeholder: controller.text(placeholderKey),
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
                Text(controller.text(field.titleKey))
                    .font(JadeTypography.label)
                    .foregroundStyle(JadePalette.ink)
                    .lineLimit(1)
                Spacer(minLength: 8)
                JadeSlider(
                    label: controller.text(field.titleKey),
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
                Text(controller.text(field.titleKey))
                    .font(JadeTypography.label)
                    .foregroundStyle(JadePalette.ink)
                HStack(spacing: 6) {
                    ForEach(options) { opt in
                        let active = selectedSet.contains(opt.id)
                        JadePill(
                            controller.text(opt.titleKey),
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
                Text(controller.text(field.titleKey))
                    .font(JadeTypography.label)
                    .foregroundStyle(JadePalette.ink)
                Spacer(minLength: 8)
                Text(path.isEmpty ? controller.text(placeholderKey) : URL(fileURLWithPath: path).lastPathComponent)
                    .font(JadeTypography.caption)
                    .foregroundStyle(JadePalette.muted)
                    .lineLimit(1)
                JadePill(controller.text("flow.studio.param.chooseFolder"), icon: .folderOpen, emphasis: .soft, height: 30, horizontalPadding: 10) {
                    let panel = NSOpenPanel()
                    panel.canChooseFiles = false
                    panel.canChooseDirectories = true
                    panel.canCreateDirectories = true
                    panel.allowsMultipleSelection = false
                    if panel.runModal() == .OK, let url = panel.url {
                        controller.setDeclarativeSettingValue(.string(url.path), for: field, pluginID: pluginID)
                    }
                }
            }
        case .templateText(let placeholderKey, let defaultValue, _):
            HStack(spacing: 12) {
                Text(controller.text(field.titleKey))
                    .font(JadeTypography.label)
                    .foregroundStyle(JadePalette.ink)
                    .lineLimit(2)
                Spacer(minLength: 12)
                JadeTextField(
                    placeholder: controller.text(placeholderKey),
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
                selected: !draftValue.isEmpty,
                emphasis: .soft,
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
        .task(id: "\(pluginID).\(field.id).\(controller.pluginSecretRevision)") {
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

/// Per-plugin manual opt-in outbound network access & redacted audit controls (`ADR-026`).
struct PluginNetworkAccessSection: View {
    let controller: ApplicationController
    let pluginID: String
    let policy: PluginNetworkPolicy?

    @State private var customEndpointDraft = ""
    @State private var auditEntries: [PluginNetworkAuditEntry] = []

    private var auth: PluginNetworkAuthorization {
        controller.pluginNetworkAuthorization(for: pluginID)
    }

    private var declaredDomains: [PluginNetworkDomainDeclaration] {
        policy?.domains ?? []
    }

    var body: some View {
        let currentAuth = auth
        VStack(alignment: .leading, spacing: 10) {
            JadeSectionHeader(controller.text("settings.plugin.network.section"), showsRule: true)
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    JadeIcon(name: .globe, size: 16, style: .duoJade, active: currentAuth.isEnabled)
                    Text(controller.text("settings.plugin.network.allowToggle"))
                        .font(JadeTypography.label)
                        .foregroundStyle(JadePalette.ink)
                        .lineLimit(1)
                    StatusBadge(
                        kind: currentAuth.isEnabled ? .succeeded : .paused,
                        text: controller.text(
                            currentAuth.isEnabled
                                ? "settings.plugin.network.status.enabled"
                                : "settings.plugin.network.status.offline"
                        )
                    )
                    Spacer(minLength: 10)
                    Toggle(
                        controller.text("settings.plugin.network.allowToggle"),
                        isOn: masterToggleBinding(currentAuth: currentAuth)
                    )
                    .labelsHidden()
                    .toggleStyle(.jadeSwitch)
                }
                .accessibilityIdentifier("settings.plugin.network.masterToggle")

                if !declaredDomains.isEmpty {
                    JadeDivider(opacity: 0.16)
                    VStack(alignment: .leading, spacing: 8) {
                        Text(controller.text("settings.plugin.network.domainsTitle"))
                            .font(JadeTypography.captionMedium)
                            .foregroundStyle(JadePalette.secondaryInk)
                        ForEach(declaredDomains) { domain in
                            if let normalized = domain.normalizedHost {
                                let approved = currentAuth.approvedDomains.contains(normalized)
                                let localizedReason = controller.localizedPluginText(domain.reasonKey, pluginID: pluginID)
                                HStack(spacing: 10) {
                                    Text(verbatim: normalized)
                                        .font(JadeTypography.code)
                                        .foregroundStyle(currentAuth.isEnabled ? JadePalette.ink : JadePalette.muted)
                                        .lineLimit(1)
                                    if !localizedReason.isEmpty && localizedReason != domain.reasonKey {
                                        JadeTagPill(
                                            title: localizedReason,
                                            material: .celadonJade,
                                            emphasis: .soft
                                        )
                                    }
                                    Spacer(minLength: 8)
                                    Toggle(
                                        normalized,
                                        isOn: domainToggleBinding(host: normalized, approved: approved, currentAuth: currentAuth)
                                    )
                                    .labelsHidden()
                                    .toggleStyle(.jadeSwitch)
                                    .disabled(!currentAuth.isEnabled)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .jadeSurface(.inset, radius: 10)
                            }
                        }
                    }
                }

                if policy?.allowLocalhost == true {
                    SettingsToggleCardRow(
                        title: controller.text("settings.plugin.network.allowLocalhost"),
                        isOn: Binding(
                            get: { currentAuth.allowLocalhost },
                            set: { allow in
                                var next = currentAuth
                                next.allowLocalhost = allow
                                controller.updatePluginNetworkAuthorization(next, for: pluginID)
                            }
                        )
                    )
                    .disabled(!currentAuth.isEnabled)
                    .opacity(currentAuth.isEnabled ? 1 : 0.55)
                }

                if policy?.allowUserCustomEndpoints == true {
                    JadeDivider(opacity: 0.16)
                    VStack(alignment: .leading, spacing: 8) {
                        Text(controller.text("settings.plugin.network.customEndpoints"))
                            .font(JadeTypography.captionMedium)
                            .foregroundStyle(JadePalette.secondaryInk)
                        ForEach(currentAuth.customEndpoints, id: \.self) { endpoint in
                            HStack(spacing: 8) {
                                Text(verbatim: endpoint)
                                    .font(JadeTypography.code)
                                    .foregroundStyle(JadePalette.ink)
                                    .lineLimit(1)
                                Spacer(minLength: 8)
                                JadeIconButton(
                                    icon: .xmark,
                                    title: controller.text("settings.plugin.network.removeEndpoint"),
                                    size: 24
                                ) {
                                    var next = currentAuth
                                    next.customEndpoints.removeAll { $0 == endpoint }
                                    controller.updatePluginNetworkAuthorization(next, for: pluginID)
                                }
                                .disabled(!currentAuth.isEnabled)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .jadeSurface(.inset, radius: 9)
                        }
                        HStack(spacing: 8) {
                            JadeTextField(
                                placeholder: controller.text("settings.plugin.network.customEndpointPlaceholder"),
                                text: $customEndpointDraft,
                                monospaced: true,
                                height: 32,
                                onSubmit: appendCustomEndpoint
                            )
                            .frame(maxWidth: 260)
                            .disabled(!currentAuth.isEnabled)
                            JadePill(
                                controller.text("settings.plugin.network.addEndpoint"),
                                icon: .plus,
                                emphasis: .soft,
                                height: 30,
                                horizontalPadding: 10
                            ) {
                                appendCustomEndpoint()
                            }
                            .disabled(
                                !currentAuth.isEnabled
                                    || PluginNetworkPolicy.normalizeCustomEndpointHost(customEndpointDraft) == nil
                            )
                            Spacer(minLength: 0)
                        }
                    }
                }

                JadeDivider(opacity: 0.16)
                SettingsToggleCardRow(
                    title: controller.text("settings.plugin.network.blockUnderMistShield"),
                    isOn: Binding(
                        get: { currentAuth.blockUnderMistShield },
                        set: { block in
                            var next = currentAuth
                            next.blockUnderMistShield = block
                            controller.updatePluginNetworkAuthorization(next, for: pluginID)
                        }
                    )
                )
                SettingsToggleCardRow(
                    title: controller.text("settings.plugin.network.foregroundOnly"),
                    isOn: Binding(
                        get: { currentAuth.foregroundOnly },
                        set: { fgOnly in
                            var next = currentAuth
                            next.foregroundOnly = fgOnly
                            controller.updatePluginNetworkAuthorization(next, for: pluginID)
                        }
                    )
                )

                JadeDivider(opacity: 0.16)
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        JadeIcon(name: .activityPulse, size: 14, style: .duoJade)
                        Text(controller.text("settings.plugin.network.auditTitle"))
                            .font(JadeTypography.captionMedium)
                            .foregroundStyle(JadePalette.secondaryInk)
                        if !auditEntries.isEmpty {
                            JadeTagPill(
                                title: "\(auditEntries.count)",
                                material: .imperialEmerald,
                                emphasis: .soft
                            )
                        }
                        Spacer(minLength: 8)
                        JadeIconButton(
                            icon: .refresh,
                            title: controller.text("settings.plugin.network.auditRefresh"),
                            size: 26
                        ) {
                            Task { @MainActor in
                                auditEntries = await controller.pluginNetworkAuditEntries(for: pluginID)
                            }
                        }
                        if !auditEntries.isEmpty {
                            JadePill(
                                controller.text("settings.plugin.network.auditClear"),
                                icon: .trash,
                                emphasis: .soft,
                                height: 26,
                                horizontalPadding: 9
                            ) {
                                Task { @MainActor in
                                    await controller.clearPluginNetworkAuditEntries(for: pluginID)
                                    auditEntries = []
                                }
                            }
                        }
                    }
                    if auditEntries.isEmpty {
                        Text(controller.text("settings.plugin.network.auditEmpty"))
                            .font(JadeTypography.caption)
                            .foregroundStyle(JadePalette.muted)
                    } else {
                        ForEach(auditEntries.prefix(6)) { entry in
                            HStack(spacing: 8) {
                                StatusBadge(
                                    kind: badgeKind(for: entry.outcome),
                                    text: entry.method.rawValue
                                )
                                Text(verbatim: entry.host)
                                    .font(JadeTypography.code)
                                    .foregroundStyle(JadePalette.ink)
                                    .lineLimit(1)
                                Spacer(minLength: 6)
                                Text(verbatim: auditStatusText(for: entry))
                                    .font(JadeTypography.micro.monospacedDigit())
                                    .foregroundStyle(JadePalette.muted)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .jadeSurface(.inset, radius: 9)
                        }
                    }
                }
            }
            .padding(14)
            .jadeSurface(.card, radius: 16)
        }
        .accessibilityIdentifier("settings.plugin.network.section")
        .task(id: "\(pluginID).\(controller.pluginNetworkRevision)") {
            auditEntries = await controller.pluginNetworkAuditEntries(for: pluginID)
        }
    }

    private func masterToggleBinding(currentAuth: PluginNetworkAuthorization) -> Binding<Bool> {
        Binding(
            get: { currentAuth.isEnabled },
            set: { enabled in
                var next = currentAuth
                next.isEnabled = enabled
                if enabled && next.approvedDomains.isEmpty && !declaredDomains.isEmpty {
                    next.approvedDomains = Set(declaredDomains.compactMap(\.normalizedHost))
                }
                controller.updatePluginNetworkAuthorization(next, for: pluginID)
            }
        )
    }

    private func domainToggleBinding(
        host: String,
        approved: Bool,
        currentAuth: PluginNetworkAuthorization
    ) -> Binding<Bool> {
        Binding(
            get: { approved },
            set: { allow in
                var next = currentAuth
                if allow {
                    next.approvedDomains.insert(host)
                } else {
                    next.approvedDomains.remove(host)
                }
                controller.updatePluginNetworkAuthorization(next, for: pluginID)
            }
        )
    }

    private func appendCustomEndpoint() {
        let trimmed = customEndpointDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard PluginNetworkPolicy.normalizeCustomEndpointHost(trimmed) != nil else { return }
        var next = auth
        if !next.customEndpoints.contains(trimmed) {
            next.customEndpoints.append(trimmed)
            controller.updatePluginNetworkAuthorization(next, for: pluginID)
        }
        customEndpointDraft = ""
    }

    private func badgeKind(for outcome: PluginNetworkAuditOutcome) -> StatusBadge.Kind {
        switch outcome {
        case .allowed: .succeeded
        case .blocked: .warning
        case .failed: .error
        }
    }

    private func auditStatusText(for entry: PluginNetworkAuditEntry) -> String {
        if let code = entry.statusCode {
            return "\(code) · \(entry.durationMs)ms"
        }
        if let reason = entry.reason, !reason.isEmpty {
            return reason
        }
        return "\(entry.durationMs)ms"
    }
}

struct SettingsSystemPermissionsSection: View {
    let controller: ApplicationController
    let pluginID: String
    let requirements: [PluginSystemPermissionRequirement]
    let onOpenPrivacy: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            JadeSectionHeader(controller.text("settings.privacy.systemPermissionsSection"), showsRule: true)
            VStack(alignment: .leading, spacing: 12) {
                if requirements.isEmpty {
                    Text(controller.text("settings.privacy.noSystemPermissions"))
                        .font(JadeTypography.label)
                        .foregroundStyle(JadePalette.secondaryInk)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                ForEach(requirements) { requirement in
                    SettingsSystemPermissionRow(
                        controller: controller,
                        pluginID: pluginID,
                        permission: requirement.permission,
                        isOptional: requirement.isOptional,
                        onOpenPrivacy: onOpenPrivacy
                    )
                }
            }
            .padding(14)
            .jadeSurface(.card, radius: 16)
        }
    }
}

struct SettingsSystemPermissionRow: View {
    let controller: ApplicationController
    let pluginID: String
    let permission: OSPermissionKind
    var titleKey: String? = nil
    var isOptional = false
    let onOpenPrivacy: () -> Void

    @State private var permissionState: PermissionState = .notDetermined

    private var permissionIcon: JadeIconName {
        switch permission {
        case .pasteboardRead: .clipboard
        case .accessibility: .accessibility
        case .screenRecording: .capture
        case .folderBookmark: .folderOpen
        case .calendars: .calendar
        case .automation: .music
        }
    }

    private var status: (key: String, icon: JadeIconName, material: JadeMaterial) {
        let onDemand = ("settings.privacy.status.onDemand", JadeIconName.info, JadeMaterial.celadonJade)
        let granted = ("settings.privacy.status.granted", JadeIconName.checkCircle, JadeMaterial.imperialEmerald)
        let restricted = ("settings.privacy.status.restricted", JadeIconName.warning, JadeMaterial.amberHoney)
        switch permission {
        case .pasteboardRead:
            switch controller.clipboardStore.captureState {
            case .recording, .paused, .skippingNextCopy:
                return granted
            case .systemAccessRestricted(.notDetermined):
                return ("settings.privacy.status.notDetermined", .info, .amberHoney)
            case .systemAccessRestricted:
                return restricted
            case .inactive:
                return onDemand
            }
        case .accessibility:
            if permissionState == .granted { return granted }
            if !isOptional || (pluginID == ClipboardPlugin.pluginID && controller.clipboardStore.settings.clipboardAutoPasteEnabled) {
                return ("settings.privacy.status.missing", .warning, .amberHoney)
            }
            return onDemand
        case .screenRecording:
            return permissionState == .granted ? granted : ("settings.privacy.status.notGranted", .warning, .amberHoney)
        case .folderBookmark:
            return onDemand
        case .calendars, .automation:
            switch permissionState {
            case .granted: return granted
            case .notDetermined: return onDemand
            case .denied, .revoked: return restricted
            }
        }
    }

    var body: some View {
        let presentation = status
        HStack(spacing: 8) {
            JadeIcon(name: permissionIcon, size: 17, style: .relief, useSemanticMaterial: true)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(titleKey.map { controller.localizedPluginText($0, pluginID: pluginID) } ?? controller.text(permission.titleKey))
                    .font(JadeTypography.label)
                if isOptional {
                    Text(controller.text("settings.privacy.optionalTag"))
                        .font(JadeTypography.caption)
                        .foregroundStyle(JadePalette.secondaryInk)
                }
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 6)
            JadeTagPill(
                title: controller.text(presentation.key),
                icon: presentation.icon,
                material: presentation.material,
                emphasis: .soft
            )
            JadePill(
                controller.text("settings.tab.privacy"),
                icon: .shield,
                emphasis: .soft,
                height: 30,
                horizontalPadding: 11
            ) {
                onOpenPrivacy()
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .jadeSurface(.inset, radius: 11)
        .onAppear(perform: refreshPassiveStatus)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshPassiveStatus()
        }
    }

    private func refreshPassiveStatus() {
        switch permission {
        case .pasteboardRead:
            controller.clipboardStore.refreshCaptureState()
        case .accessibility:
            permissionState = controller.clipboardStore.directPasteService.isAccessibilityTrusted ? .granted : .notDetermined
        case .screenRecording:
            permissionState = controller.isScreenRecordingGranted() ? .granted : .notDetermined
        case .folderBookmark:
            break
        case .calendars:
            permissionState = controller.calendarPermissionState()
        case .automation:
            permissionState = controller.automationPermissionState()
        }
    }
}

// MARK: - Track B: Built-in Native Clipboard Settings View

struct ClipboardPluginSettingsView: View {
    let controller: ApplicationController
    let onOpenPrivacy: () -> Void

    @State private var newExcludedBundleID: String = ""
    @State private var showingAppPicker = false
    @State private var discoveredApps: [DiscoverableApp] = []
    @State private var appPickerScanTask: Task<Void, Never>?
    @State private var appPickerFilter: String = ""
    @State private var newSensitivePattern: String = ""
    @State private var sensitiveSandboxInput: String = ""
    @State private var sensitiveSandboxResult: SensitiveSandboxResult?
    @State private var sensitiveSandboxTask: Task<Void, Never>?
    @State private var clipboardDialog: ClipboardSettingsDialog?
    @State private var checkingClipboardChange = false
    @State private var clipboardAccessibilityTrusted = false
    @State private var excludedAppsExpanded = false
    @State private var advancedPrivacyExpanded = false
    @State private var plainTextAppsExpanded = false
    @State private var showingPlainTextAppPicker = false
    @State private var plainTextAppPickerFilter: String = ""
    @State private var showingRuleEditorSheet = false
    @State private var ruleNameDraft: String = ""
    @State private var ruleKindDraft: AssetKind? = nil
    @State private var ruleSmartGroupDraft: ClipboardRuleSmartGroup? = nil
    @State private var ruleSourceBundleDraft: String = ""
    @State private var ruleRegexDraft: String = ""
    @State private var ruleActionTypeDraft: Int = 0
    @State private var ruleTagDraft: String = ""
    @State private var ruleBoardIDDraft: UUID? = nil
    @State private var ruleTransformDraft: TextTransformKind = .cleanTrackingURL
    @State private var ruleWorkflowIDDraft: UUID? = nil

    private enum ClipboardSettingsDialog: Identifiable {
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

    private struct SensitiveSandboxResult {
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
        }
        .sheet(isPresented: $showingRuleEditorSheet) {
            automationRuleEditorSheet
        }
        .sheet(item: $clipboardDialog) { dialog in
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
            controller.clipboardStore.refreshCaptureState()
            updateClipboardAccessibilityState()
        }
        .onDisappear {
            appPickerScanTask?.cancel()
            appPickerScanTask = nil
            sensitiveSandboxTask?.cancel()
            sensitiveSandboxTask = nil
        }
    }

    private var clipboardRecordingSettings: some View {
        let store = controller.clipboardStore
        let currentSettings = store.settings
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

                clipboardRecordingToggle("settings.clipboard.recordOtherDevices", \.captureUniversalClipboardEnabled)
                clipboardRecordingToggle("settings.clipboard.autoOCR", \.clipboardAutoOCRImagesEnabled)
            }
            .padding(14)
            .jadeSurface(.card, radius: 16)

            clipboardExcludedAppsSettings(currentSettings)
        }
        .onAppear { store.refreshCaptureState() }
    }

    private var clipboardRetentionSettings: some View {
        let store = controller.clipboardStore
        let settings = store.settings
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

                HStack {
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

    private var clipboardPasteSettings: some View {
        let store = controller.clipboardStore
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
                        get: { store.settings.clipboardAutoPasteEnabled ? 1 : 0 },
                        set: { setClipboardPreference(\.clipboardAutoPasteEnabled, $0 == 1) }
                    )
                )
                if store.settings.clipboardAutoPasteEnabled {
                    HStack(spacing: 8) {
                        JadeTagPill(
                            title: controller.text(clipboardAccessibilityTrusted
                                ? "settings.clipboard.accessibilityGranted" : "settings.clipboard.directPasteFallback"),
                            icon: clipboardAccessibilityTrusted ? .checkCircle : .warning,
                            material: clipboardAccessibilityTrusted ? .imperialEmerald : .amberHoney,
                            emphasis: .soft
                        )
                        Spacer(minLength: 0)
                        if !clipboardAccessibilityTrusted {
                            JadePill(
                                controller.text("settings.clipboard.grantAccessibility"),
                                icon: .accessibility,
                                emphasis: .soft,
                                height: 30,
                                horizontalPadding: 11
                            ) {
                                _ = store.directPasteService.requestAccessibilityPermission()
                                updateClipboardAccessibilityState()
                            }
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .jadeSurface(.inset, radius: 11)
                }

                SettingsSegmentedRow(
                    title: controller.text("settings.clipboard.defaultFormat"),
                    options: [
                        controller.text("settings.clipboard.formatOriginal"),
                        controller.text("settings.clipboard.formatPlainText")
                    ],
                    selection: Binding(
                        get: { store.settings.clipboardPrefersPlainText ? 1 : 0 },
                        set: { setClipboardPreference(\.clipboardPrefersPlainText, $0 == 1) }
                    )
                )

                SettingsToggleCardRow(
                    title: controller.text("settings.clipboard.keepBrowserHTML"),
                    isOn: Binding(
                        get: { store.settings.clipboardPreservesBrowserHTML },
                        set: { enabled in setClipboardPreference(\.clipboardPreservesBrowserHTML, enabled) }
                    )
                )

                SettingsToggleCardRow(
                    title: controller.text("settings.clipboard.moveToTopOnPaste"),
                    isOn: Binding(
                        get: { store.settings.clipboardMoveToTopOnPaste },
                        set: { enabled in setClipboardPreference(\.clipboardMoveToTopOnPaste, enabled) }
                    )
                )

                SettingsToggleCardRow(
                    title: controller.text("settings.clipboard.allowUniversalHandoff"),
                    isOn: Binding(
                        get: { store.settings.clipboardAllowUniversalHandoffOnCopy },
                        set: { enabled in setClipboardPreference(\.clipboardAllowUniversalHandoffOnCopy, enabled) }
                    )
                )

                JadeDivider(opacity: 0.20)
                clipboardPlainTextAppsControl(store.settings)
            }
            .padding(14)
            .jadeSurface(.card, radius: 16)
        }
    }

    private func clipboardPlainTextAppsControl(_ currentSettings: UserSettings) -> some View {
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
                                JadeIconButton(icon: .trash, title: controller.text("a11y.excludedApp.remove"), size: 28) {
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

    private func plainTextAppPickerPopover(currentSettings: UserSettings) -> some View {
        let query = plainTextAppPickerFilter.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = discoveredApps.filter { app in
            query.isEmpty
                || app.displayName.lowercased().contains(query)
                || app.bundleID.lowercased().contains(query)
        }
        return VStack(alignment: .leading, spacing: 8) {
            JadeTextField(
                placeholder: controller.text("nav.search.placeholder"),
                text: $plainTextAppPickerFilter,
                icon: .search,
                height: 32,
                clearLabel: controller.text("component.search.clear")
            )
            ScrollView {
                LazyVStack(spacing: 4) {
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

    private var clipboardAutomationRulesSettings: some View {
        let store = controller.clipboardStore
        let currentSettings = store.settings
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                JadeSectionHeader(controller.text("settings.clipboard.rulesSection"), showsRule: true)
                JadePill(controller.text("settings.clipboard.rulesAdd"), icon: .plus, emphasis: .soft, height: 28, horizontalPadding: 10) {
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

    private var automationRuleEditorSheet: some View {
        let currentSettings = controller.clipboardStore.settings
        let boards = currentSettings.clipboardPinboards
        let workflows = controller.workflowOrchestrator.workflows
        let anyLabel = controller.text("settings.clipboard.ruleMatchAny")
        let kindChoices: [(AssetKind?, String)] = [
            (nil, anyLabel),
            (.text, controller.text("clipboard.filter.text")),
            (.image, controller.text("clipboard.filter.image")),
            (.link, controller.text("clipboard.filter.link")),
            (.file, controller.text("clipboard.filter.file"))
        ]
        let smartChoices: [(ClipboardRuleSmartGroup?, String)] = [(nil, anyLabel)]
            + ClipboardRuleSmartGroup.allCases.map { ($0, controller.text($0.localizationKey)) }
        let actionChoices: [(Int, String)] = [
            (0, controller.text("settings.clipboard.ruleActionTag")),
            (1, controller.text("settings.clipboard.ruleActionBoard")),
            (2, controller.text("settings.clipboard.ruleActionPin")),
            (3, controller.text("settings.clipboard.ruleActionTransform")),
            (4, controller.text("settings.clipboard.ruleActionFlow"))
        ]
        let trimmedRegex = ruleRegexDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        let regexValid = trimmedRegex.isEmpty || ClipboardAdvancedMatcher.isValidRegex(trimmedRegex)
        let hasCondition = ruleKindDraft != nil
            || ruleSmartGroupDraft != nil
            || !ruleSourceBundleDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !trimmedRegex.isEmpty
        let resolvedAction: ClipboardRuleAction? = {
            switch ruleActionTypeDraft {
            case 0:
                let tag = ruleTagDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                return tag.isEmpty ? nil : .addTag(tag)
            case 1:
                return ruleBoardIDDraft.map { .assignToPinboard($0) }
            case 2:
                return .pinItem
            case 3:
                return .applyTextTransform(ruleTransformDraft.rawValue)
            case 4:
                return ruleWorkflowIDDraft.map { .runWorkflow($0) }
            default:
                return nil
            }
        }()

        return JadeSheetContainer(
            title: controller.text("settings.clipboard.rulesAdd"),
            icon: .bolt,
            minWidth: 460,
            idealWidth: 480
        ) {
            VStack(alignment: .leading, spacing: 11) {
                JadeTextField(
                    placeholder: controller.text("settings.clipboard.ruleNamePlaceholder"),
                    text: $ruleNameDraft,
                    height: 32,
                    clearLabel: controller.text("component.search.clear")
                )

                SettingsDropdownRow(
                    title: controller.text("settings.clipboard.ruleMatchKind"),
                    selection: Binding(
                        get: { kindChoices.first(where: { $0.0 == ruleKindDraft })?.1 ?? anyLabel },
                        set: { label in ruleKindDraft = kindChoices.first(where: { $0.1 == label })?.0 }
                    ),
                    options: kindChoices.map(\.1)
                )

                SettingsDropdownRow(
                    title: controller.text("settings.clipboard.ruleMatchSmartGroup"),
                    selection: Binding(
                        get: { smartChoices.first(where: { $0.0 == ruleSmartGroupDraft })?.1 ?? anyLabel },
                        set: { label in ruleSmartGroupDraft = smartChoices.first(where: { $0.1 == label })?.0 }
                    ),
                    options: smartChoices.map(\.1)
                )

                JadeTextField(
                    placeholder: controller.text("settings.clipboard.ruleMatchSourcePlaceholder"),
                    text: $ruleSourceBundleDraft,
                    monospaced: true,
                    height: 32,
                    clearLabel: controller.text("component.search.clear")
                )

                JadeTextField(
                    placeholder: controller.text("settings.clipboard.ruleMatchRegexPlaceholder"),
                    text: $ruleRegexDraft,
                    icon: .regexSparkles,
                    monospaced: true,
                    height: 32,
                    clearLabel: controller.text("component.search.clear")
                )
                if !regexValid {
                    Text(controller.text("settings.clipboard.customRegexError"))
                        .font(JadeTypography.caption)
                        .foregroundStyle(JadeMaterial.amberHoney.softSelectionSpec.foreground)
                }

                JadeDivider(opacity: 0.20)

                SettingsDropdownRow(
                    title: controller.text("settings.clipboard.ruleAction"),
                    selection: Binding(
                        get: { actionChoices.first(where: { $0.0 == ruleActionTypeDraft })?.1 ?? actionChoices[0].1 },
                        set: { label in ruleActionTypeDraft = actionChoices.first(where: { $0.1 == label })?.0 ?? 0 }
                    ),
                    options: actionChoices.map(\.1)
                )

                if ruleActionTypeDraft == 0 {
                    JadeTextField(
                        placeholder: controller.text("settings.clipboard.ruleTagPlaceholder"),
                        text: $ruleTagDraft,
                        height: 32,
                        clearLabel: controller.text("component.search.clear")
                    )
                } else if ruleActionTypeDraft == 1, !boards.isEmpty {
                    SettingsDropdownRow(
                        title: controller.text("clipboard.boards.section"),
                        selection: Binding(
                            get: { boards.first(where: { $0.id == ruleBoardIDDraft })?.name ?? boards[0].name },
                            set: { name in ruleBoardIDDraft = boards.first(where: { $0.name == name })?.id }
                        ),
                        options: boards.map(\.name)
                    )
                } else if ruleActionTypeDraft == 3 {
                    SettingsDropdownRow(
                        title: controller.text("clipboard.action.transform"),
                        selection: Binding(
                            get: { controller.text(ruleTransformDraft.localizationKey) },
                            set: { label in
                                if let match = TextTransformKind.allCases.first(where: { controller.text($0.localizationKey) == label }) {
                                    ruleTransformDraft = match
                                }
                            }
                        ),
                        options: TextTransformKind.allCases.map { controller.text($0.localizationKey) }
                    )
                } else if ruleActionTypeDraft == 4, !workflows.isEmpty {
                    SettingsDropdownRow(
                        title: controller.text("settings.clipboard.ruleActionFlow"),
                        selection: Binding(
                            get: { workflows.first(where: { $0.id == ruleWorkflowIDDraft })?.name ?? workflows[0].name },
                            set: { name in ruleWorkflowIDDraft = workflows.first(where: { $0.name == name })?.id }
                        ),
                        options: workflows.map(\.name)
                    )
                }
            }
        } footer: {
            Spacer()
            JadePill(controller.text("component.action.cancel"), height: 32) {
                showingRuleEditorSheet = false
            }
            .keyboardShortcut(.cancelAction)
            JadePill(controller.text("component.action.confirm"), selected: true, height: 32) {
                guard let action = resolvedAction, hasCondition, regexValid else { return }
                let rule = ClipboardAutomationRule(
                    name: ruleNameDraft,
                    isEnabled: true,
                    matchKind: ruleKindDraft,
                    matchSourceBundleID: ruleSourceBundleDraft,
                    matchSmartGroup: ruleSmartGroupDraft,
                    matchRegexPattern: trimmedRegex.isEmpty ? nil : trimmedRegex,
                    action: action
                )
                var updated = controller.settingsStore.current.userSettings
                updated.clipboardAutomationRules.append(rule)
                controller.updateClipboardSettings(updated)
                showingRuleEditorSheet = false
            }
            .keyboardShortcut(.defaultAction)
            .disabled(!hasCondition || !regexValid || resolvedAction == nil)
        }
    }

    private func ruleConditionSummary(_ rule: ClipboardAutomationRule) -> String {
        var parts: [String] = []
        if let kind = rule.matchKind {
            let key: String = switch kind {
            case .text: "clipboard.filter.text"
            case .image: "clipboard.filter.image"
            case .file: "clipboard.filter.file"
            case .link: "clipboard.filter.link"
            }
            parts.append(controller.text(key))
        }
        if let group = rule.matchSmartGroup {
            parts.append(controller.text(group.localizationKey))
        }
        if let bundle = rule.matchSourceBundleID {
            parts.append(SourceAppMetadataResolver.shared.resolve(bundleID: bundle, fallbackName: bundle).displayName)
        }
        if let regex = rule.matchRegexPattern {
            parts.append("/\(regex)/")
        }
        return parts.joined(separator: " · ")
    }

    private func ruleActionSummary(_ action: ClipboardRuleAction, settings: UserSettings) -> String {
        switch action {
        case .addTag(let tag):
            return "#\(tag)"
        case .assignToPinboard(let boardID):
            return settings.clipboardPinboards.first(where: { $0.id == boardID })?.name
                ?? controller.text("settings.clipboard.ruleActionBoard")
        case .pinItem:
            return controller.text("settings.clipboard.ruleActionPin")
        case .applyTextTransform(let raw):
            if let kind = TextTransformKind(rawValue: raw) {
                return controller.text(kind.localizationKey)
            }
            return controller.text("settings.clipboard.ruleActionTransform")
        case .runWorkflow(let wfID):
            return controller.workflowOrchestrator.workflows.first(where: { $0.id == wfID })?.name
                ?? controller.text("settings.clipboard.ruleActionFlow")
        }
    }

    private func clipboardTypeCheckbox(_ key: String, _ setting: WritableKeyPath<UserSettings, Bool>) -> some View {
        Toggle(isOn: Binding(
            get: { controller.clipboardStore.settings[keyPath: setting] },
            set: { setClipboardPreference(setting, $0) }
        )) {
            Text(controller.text(key))
                .font(JadeTypography.label)
        }
        .toggleStyle(.jadeCheckbox)
    }

    private var clipboardRecordingStatus: some View {
        let store = controller.clipboardStore
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                JadeIcon(
                    name: store.captureState.isAccessRestricted ? .permissionKey : (store.isPaused ? .pause : .clipboard),
                    size: 18,
                    style: .relief,
                    useSemanticMaterial: true
                )
                .accessibilityHidden(true)
                Text(store.captureState.localizedTitle(using: controller.text))
                    .font(JadeTypography.label)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                switch store.captureState {
                case .paused:
                    JadePill(controller.text("clipboard.resume"), icon: .play, emphasis: .soft, height: 30, horizontalPadding: 11) {
                        store.resume()
                    }
                case .skippingNextCopy:
                    JadePill(controller.text("clipboard.action.cancelSkipNextCopy"), emphasis: .soft, height: 30, horizontalPadding: 11) {
                        store.cancelSkippingNextCopy()
                    }
                case .recording:
                    JadeCommandMenu(title: controller.text("clipboard.pause"), icon: .pause, height: 30) {
                        JadeMenuEntry.item(controller.text("clipboard.pause.15m"), icon: .clock) {
                            store.pause(duration: 15 * 60)
                        }
                        JadeMenuEntry.item(controller.text("clipboard.pause.1h"), icon: .hourglass) {
                            store.pause(duration: 60 * 60)
                        }
                        JadeMenuEntry.item(controller.text("clipboard.pause.untilResume"), icon: .pause) {
                            store.pause(duration: nil)
                        }
                        if !store.isSkipNextCopyArmed {
                            JadeMenuEntry.divider(id: "settings.clipboard.skipNext.divider")
                            JadeMenuEntry.item(controller.text("clipboard.action.skipNextCopy"), icon: .skipNext) {
                                store.skipNextCopy()
                            }
                        }
                    }
                case .systemAccessRestricted(.notDetermined):
                    JadePill(controller.text("clipboard.access.start"), icon: .play, emphasis: .soft, height: 30, horizontalPadding: 11) {
                        if store.requestInitialSystemAccess() == .systemAccessRestricted(.notDetermined) {
                            JadeToastPresenter.shared.show(controller.text("clipboard.access.copyFirstHint"), tone: .info, duration: 3.2)
                        }
                    }
                case .systemAccessRestricted:
                    JadePill(controller.text("clipboard.access.openSettings"), icon: .permissionKey, emphasis: .soft, height: 30, horizontalPadding: 11) {
                        store.openSystemSettingsForClipboardAccess()
                    }
                case .inactive:
                    EmptyView()
                }
            }
            if store.captureState.isAccessRestricted {
                let hint = store.captureState == .systemAccessRestricted(.notDetermined)
                    ? "clipboard.access.startHint" : "clipboard.access.systemLocation"
                HStack(spacing: 8) {
                    Text(controller.text(hint))
                        .font(JadeTypography.caption)
                        .foregroundStyle(JadePalette.secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    JadeInlineAction(title: controller.text("settings.tab.privacy")) {
                        onOpenPrivacy()
                    }
                }
            }
        }
    }

    private func clipboardRecordingToggle(_ key: String, _ setting: WritableKeyPath<UserSettings, Bool>) -> some View {
        SettingsToggleCardRow(
            title: controller.text(key),
            isOn: Binding(
                get: { controller.clipboardStore.settings[keyPath: setting] },
                set: { setClipboardPreference(setting, $0) }
            )
        )
    }

    private func clipboardExcludedAppsSettings(_ currentSettings: UserSettings) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                JadeSectionHeader(controller.text("settings.clipboard.excludedAppsTitle"), showsRule: false)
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
                    JadeSectionHeader(controller.text("settings.clipboard.sensitiveSection"), showsRule: false)
                    sensitiveRegexSettingsContent(currentSettings: currentSettings)
                }
            }
        }
        .padding(14)
        .jadeSurface(.card, radius: 16)
    }

    private func excludedAppPickerPopover(currentSettings: UserSettings) -> some View {
        let query = appPickerFilter.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = discoveredApps.filter { app in
            query.isEmpty
                || app.displayName.lowercased().contains(query)
                || app.bundleID.lowercased().contains(query)
        }
        return VStack(alignment: .leading, spacing: 8) {
            JadeTextField(
                placeholder: controller.text("nav.search.placeholder"),
                text: $appPickerFilter,
                icon: .search,
                height: 32,
                clearLabel: controller.text("component.search.clear")
            )
            ScrollView {
                LazyVStack(spacing: 4) {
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

    private var clipboardExcludedBundleIDField: some View {
        let bundleID = newExcludedBundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        let canAdd = !bundleID.isEmpty && !controller.clipboardStore.settings.excludedClipboardBundleIDs.contains(bundleID)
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

    private func addExcludedBundleID(_ bundleID: String) {
        var updated = controller.settingsStore.current.userSettings
        guard !bundleID.isEmpty, updated.excludedClipboardBundleIDs.insert(bundleID).inserted else { return }
        controller.updateClipboardSettings(updated)
        newExcludedBundleID = ""
    }

    private func sensitiveRegexSettingsContent(currentSettings: UserSettings) -> some View {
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
                    JadeIconButton(icon: .trash, title: controller.text("a11y.step.remove"), size: 28) {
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

    private func sensitiveSandboxStatus(settings: UserSettings) -> some View {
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

    private func scheduleSensitiveSandboxEvaluation(_ settings: UserSettings) {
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

    private func clipboardExcludedAppName(_ bundleID: String) -> String {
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

    private func clipboardRetentionLabel(_ days: Int) -> String {
        if days == UserSettings.unlimitedRetentionSentinel {
            return controller.text("settings.clipboard.retentionForever")
        }
        if days == 1 { return controller.text("settings.clipboard.retention24Hours") }
        return String(format: controller.text("settings.clipboard.retentionDaysValue"), days)
    }

    private func clipboardItemCountLabel(_ count: Int) -> String {
        if count == UserSettings.unlimitedRetentionSentinel {
            return controller.text("settings.clipboard.maxItemsUnlimited")
        }
        return String(format: controller.text("settings.clipboard.maxItemsValue"), count)
    }

    private func ephemeralBurnDisplayName(_ minutes: Int?) -> String {
        guard let minutes else { return controller.text("settings.clipboard.ephemeralBurn.off") }
        return String(format: controller.text("settings.clipboard.ephemeralBurn.minutes"), minutes)
    }

    private func ephemeralBurnMinutes(fromDisplayName name: String) -> Int? {
        UserSettings.allowedEphemeralBurnMinutes.first { ephemeralBurnDisplayName($0) == name }
    }

    private func setClipboardPreference<Value>(_ keyPath: WritableKeyPath<UserSettings, Value>, _ value: Value) {
        var updated = controller.settingsStore.current.userSettings
        updated[keyPath: keyPath] = value
        controller.updateClipboardSettings(updated)
    }

    private func updateClipboardAccessibilityState() {
        clipboardAccessibilityTrusted = controller.clipboardStore.directPasteService.isAccessibilityTrusted
    }

    private func requestClipboardStorageMode(_ memoryOnly: Bool) {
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

    private func requestClipboardRetentionChange<Value: Equatable>(
        _ keyPath: WritableKeyPath<UserSettings, Value>, value: Value, canRemoveHistory: Bool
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

    private func requestClipboardClear(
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

    private func requestClipboardConfirmation(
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
