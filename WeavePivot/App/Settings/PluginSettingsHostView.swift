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
        guard snapshot.supportsMenuBarPin || isPluginPinnedToMenuBar(pluginID) else { return nil }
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
                        if manifest != nil {
                            PluginMenuBarPinRow(
                                controller: controller,
                                pluginID: pluginID
                            )
                            .id(pluginID)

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
        }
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
                                canRemoveHistory: days < settings.clipboardRetentionDays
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
                                canRemoveHistory: count < settings.clipboardMaxItems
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
            }
            .padding(14)
            .jadeSurface(.card, radius: 16)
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
        if days == 1 { return controller.text("settings.clipboard.retention24Hours") }
        return String(format: controller.text("settings.clipboard.retentionDaysValue"), days)
    }

    private func clipboardItemCountLabel(_ count: Int) -> String {
        String(format: controller.text("settings.clipboard.maxItemsValue"), count)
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
