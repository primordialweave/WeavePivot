import AppKit
import SwiftUI
import UniformTypeIdentifiers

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
