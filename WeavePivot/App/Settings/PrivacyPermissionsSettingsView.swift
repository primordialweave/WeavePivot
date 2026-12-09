import AppKit
import SwiftUI
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveDesignSystem

/// Transparent Privacy & Permissions trust center (`ADR-006`, `ADR-016`, `ADR-022`).
/// Strictly passive status inspection on appear/activate — zero unsolicited OS authorization popups.
struct PrivacyPermissionsSettingsView: View {
    @Environment(\.jadeWarmTabActivity) private var warmTabActivity
    let controller: ApplicationController
    let onOpenClipboardSettings: () -> Void
    var onOpenPluginSettings: (String) -> Void = { _ in }

    @State private var accessibilityGranted = false
    @State private var screenRecordingGranted = false
    @State private var calendarPermissionState: PermissionState = .notDetermined
    @State private var automationPermissionState: PermissionState = .notDetermined
    @State private var capabilityAuditExpanded = false
    @State private var passiveProbeTask: Task<Void, Never>?

    private var auditEntries: [OSPermissionAuditEntry] {
        let pluginState = controller.pluginState
        if !pluginState.permissionAuditEntries.isEmpty {
            return pluginState.permissionAuditEntries
        }
        var fallback: [OSPermissionAuditEntry] = []
        if pluginState.isPluginEnabled(BuiltInPluginID.clipboard) {
            fallback.append(OSPermissionAuditEntry(
                permission: .pasteboardRead,
                requesters: [
                    PluginPermissionRequester(
                        pluginID: BuiltInPluginID.clipboard,
                        displayNameKey: "island.action.clipboard",
                        capability: .pasteboardObserve,
                        isOptional: false,
                        isPluginActive: true
                    )
                ]
            ))
            fallback.append(OSPermissionAuditEntry(
                permission: .accessibility,
                requesters: [
                    PluginPermissionRequester(
                        pluginID: BuiltInPluginID.clipboard,
                        displayNameKey: "island.action.clipboard",
                        capability: .accessibilityEventPost,
                        isOptional: true,
                        isPluginActive: true
                    )
                ]
            ))
        }
        if pluginState.isPluginEnabled(BuiltInPluginID.capture) {
            fallback.append(OSPermissionAuditEntry(
                permission: .screenRecording,
                requesters: [
                    PluginPermissionRequester(
                        pluginID: BuiltInPluginID.capture,
                        displayNameKey: "capture.sidebar.title",
                        capability: .screenCapture,
                        isOptional: false,
                        isPluginActive: true
                    )
                ]
            ))
        }
        return fallback
    }

    var body: some View {
        let currentSettings = controller.currentUserSettings
        let mistShortcut = controller.islandHost.shortcutStatuses[.toggleMist]?.registeredCombination?.displayString
            ?? GlobalShortcutAction.toggleMist.defaultCombination.displayString

        return VStack(alignment: .leading, spacing: 16) {
            JadeSectionHeader(controller.text("settings.privacy.systemPermissionsSection"), showsRule: true)
            VStack(spacing: 0) {
                ForEach(Array(auditEntries.enumerated()), id: \.element.id) { index, entry in
                    if index > 0 {
                        JadeDivider()
                            .padding(.vertical, 10)
                    }
                    permissionAuditRow(entry)
                }
            }
            .padding(14)
            .jadeSurface(.card, radius: 16)

            JadeSectionHeader(controller.text("settings.privacy.shieldSection"), showsRule: true)
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    JadeIcon(name: .mistVeil, size: 20, style: .relief, useSemanticMaterial: true)
                    Text(controller.text("island.action.mist"))
                        .font(JadeTypography.label)
                    JadeKeycapBadge(mistShortcut)
                    Spacer(minLength: 8)
                    Toggle(controller.text("island.action.mist"), isOn: Binding(
                        get: { controller.clipboardStore.mistEnabled },
                        set: { controller.setMistEnabled($0) }
                    ))
                    .toggleStyle(.jadeSwitch)
                    .labelsHidden()
                }

                if controller.pluginState.isPluginEnabled(BuiltInPluginID.clipboard) {
                    JadeDivider(opacity: 0.22)
                    HStack(spacing: 10) {
                        JadeIcon(name: .clipboard, size: 18, style: .duoJade, useSemanticMaterial: true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(controller.text("settings.privacy.clipboardFilterSummaryTitle"))
                                .font(JadeTypography.label)
                            Text(clipboardFilterSummaryText(currentSettings))
                                .font(JadeTypography.caption)
                                .foregroundStyle(JadePalette.secondaryInk)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 8)
                        JadePill(
                            controller.text("settings.privacy.configure"),
                            icon: .chevronRight,
                            emphasis: .soft,
                            height: 30,
                            horizontalPadding: 11
                        ) {
                            onOpenClipboardSettings()
                        }
                    }
                }

                if !controller.pluginState.activeClipboardPolicies.isEmpty {
                    JadeDivider(opacity: 0.22)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(controller.text("settings.privacy.pluginPolicyContributors"))
                            .font(JadeTypography.captionMedium)
                            .foregroundStyle(JadePalette.secondaryInk)
                        HStack(spacing: 6) {
                            ForEach(controller.pluginState.activeClipboardPolicies) { policy in
                                JadeTagPill(
                                    title: controller.localizedPluginText(policy.ruleSetTitleKey, pluginID: policy.pluginID),
                                    icon: .shield,
                                    material: .blueWater,
                                    emphasis: .soft
                                )
                            }
                            Spacer(minLength: 0)
                        }
                    }
                }

                let authorizedNetCount = controller.authorizedNetworkPluginSnapshots().count
                JadeDivider(opacity: 0.22)
                HStack(spacing: 8) {
                    if authorizedNetCount == 0 {
                        JadeTagPill(
                            title: controller.text("settings.privacy.offlineOnlyBadge"),
                            icon: .shield,
                            material: .imperialEmerald,
                            emphasis: .soft
                        )
                    } else {
                        JadeTagPill(
                            title: "\(authorizedNetCount) · \(controller.text("settings.privacy.networkAuthorizedCount"))",
                            icon: .globe,
                            material: .amberHoney,
                            emphasis: .soft
                        )
                    }
                    JadeTagPill(
                        title: controller.text("settings.privacy.nonDestructiveBadge"),
                        icon: .checkCircle,
                        material: .celadonJade,
                        emphasis: .soft
                    )
                    Spacer(minLength: 0)
                }
            }
            .padding(14)
            .jadeSurface(.card, radius: 16)

            let networkCapable = controller.networkCapablePluginSnapshots()
            if !networkCapable.isEmpty {
                pluginNetworkAuditSection(networkCapable)
            }

            capabilityAuditSection
        }
        .onJadeWarmTabActiveChange(initial: true) { active in
            if active {
                Task { @MainActor in
                    guard warmTabActivity.isActive else { return }
                    refreshPassivePermissionStates()
                }
            } else {
                passiveProbeTask?.cancel()
                passiveProbeTask = nil
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            guard warmTabActivity.isActive else { return }
            refreshPassivePermissionStates()
        }
        .onDisappear {
            passiveProbeTask?.cancel()
            passiveProbeTask = nil
        }
    }

    private func permissionAuditRow(_ entry: OSPermissionAuditEntry) -> some View {
        let status = statusPresentation(for: entry.permission)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                JadeIcon(name: permissionIcon(entry.permission), size: 20, style: .relief, useSemanticMaterial: true)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text(controller.text(entry.permission.titleKey))
                        .font(JadeTypography.label)
                    Text(controller.text(entry.permission.descriptionKey))
                        .font(JadeTypography.caption)
                        .foregroundStyle(JadePalette.secondaryInk)
                        .lineLimit(2)
                }
                Spacer(minLength: 8)
                JadeTagPill(
                    title: status.label,
                    icon: status.icon,
                    material: status.material,
                    emphasis: .soft
                )
                if let actionTitle = status.actionTitle {
                    JadePill(
                        actionTitle,
                        icon: .permissionKey,
                        emphasis: .soft,
                        height: 30,
                        horizontalPadding: 11
                    ) {
                        performPermissionAction(for: entry.permission)
                    }
                }
            }

            HStack(spacing: 6) {
                ForEach(entry.requesters) { req in
                    let pluginName = controller.localizedPluginText(req.displayNameKey, pluginID: req.pluginID)
                    let suffix = req.isOptional ? " · \(controller.text("settings.privacy.optionalTag"))" : ""
                    JadeTagPill(
                        title: "\(pluginName)\(suffix)",
                        material: req.isOptional ? .blueWater : .celadonJade,
                        emphasis: .soft
                    )
                }
                Spacer(minLength: 0)
            }
            .padding(.leading, 32)
        }
    }

    private func pluginNetworkAuditSection(_ snapshots: [PluginSnapshot]) -> some View {
        let anyAuthorized = snapshots.contains { controller.pluginNetworkAuthorization(for: $0.id).isEnabled }
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                JadeSectionHeader(controller.text("settings.privacy.pluginNetworkSection"), showsRule: true)
                if anyAuthorized {
                    JadePill(
                        controller.text("settings.privacy.revokeAllNetwork"),
                        icon: .shield,
                        emphasis: .soft,
                        height: 26,
                        horizontalPadding: 10
                    ) {
                        controller.revokeAllPluginNetworkAuthorizations()
                    }
                    .accessibilityIdentifier("settings.privacy.revokeAllNetwork")
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                ForEach(snapshots) { snapshot in
                    let auth = controller.pluginNetworkAuthorization(for: snapshot.id)
                    let approvedCount = auth.effectiveAllowedHosts(policy: snapshot.manifest.networkPolicy).count
                    HStack(spacing: 10) {
                        JadeIcon(name: .globe, size: 16, style: .duoJade, active: auth.isEnabled)
                        Text(controller.localizedPluginText(snapshot.manifest.displayNameKey, pluginID: snapshot.id))
                            .font(JadeTypography.label)
                            .foregroundStyle(JadePalette.ink)
                            .lineLimit(1)
                        StatusBadge(
                            kind: auth.isEnabled ? .succeeded : .paused,
                            text: controller.text(
                                auth.isEnabled
                                    ? "settings.plugin.network.status.enabled"
                                    : "settings.plugin.network.status.offline"
                            )
                        )
                        if auth.isEnabled && approvedCount > 0 {
                            JadeTagPill(
                                title: "\(approvedCount) \(controller.text("settings.privacy.domainsApprovedCount"))",
                                material: .celadonJade,
                                emphasis: .soft
                            )
                        }
                        Spacer(minLength: 8)
                        JadePill(
                            controller.text("settings.privacy.configure"),
                            icon: .chevronRight,
                            emphasis: .soft,
                            height: 28,
                            horizontalPadding: 10
                        ) {
                            onOpenPluginSettings(snapshot.id)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .jadeSurface(.inset, radius: 10)
                }
            }
            .padding(14)
            .jadeSurface(.card, radius: 16)
        }
        .accessibilityIdentifier("settings.privacy.pluginNetworkSection")
    }

    private var capabilityAuditSection: some View {
        let activePlugins = controller.pluginState.pluginSnapshots.filter(\.state.isActive)
        return JadeFoundationDisclosure(
            title: controller.text("settings.privacy.capabilityAuditSection"),
            icon: .permissionKey,
            expanded: $capabilityAuditExpanded,
            expandedLabel: controller.text("gallery.base.expanded"),
            collapsedLabel: controller.text("gallery.base.collapsed")
        ) {
            VStack(alignment: .leading, spacing: 8) {
                Text(controller.text("settings.privacy.capabilityHonestBoundary"))
                    .font(JadeTypography.caption)
                    .foregroundStyle(JadePalette.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)

                ForEach(activePlugins) { snapshot in
                    let caps = snapshot.manifest.allDeclaredCapabilities.sorted { $0.rawValue < $1.rawValue }
                    HStack(alignment: .top, spacing: 8) {
                        Text(controller.text(snapshot.manifest.displayNameKey))
                            .font(JadeTypography.captionMedium)
                            .frame(width: 96, alignment: .leading)
                        Text(caps.map { controller.text($0.localizationKey) }.joined(separator: " · "))
                            .font(JadeTypography.caption)
                            .foregroundStyle(JadePalette.secondaryInk)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .jadeSurface(.inset, radius: 10)
                }
            }
        }
    }

    private struct PermissionStatusUI {
        let label: String
        let icon: JadeIconName
        let material: JadeMaterial
        let actionTitle: String?
    }

    private func statusPresentation(for permission: OSPermissionKind) -> PermissionStatusUI {
        switch permission {
        case .pasteboardRead:
            switch controller.clipboardStore.captureState {
            case .recording, .paused, .skippingNextCopy:
                return PermissionStatusUI(
                    label: controller.text("settings.privacy.status.granted"),
                    icon: .checkCircle,
                    material: .imperialEmerald,
                    actionTitle: nil
                )
            case .systemAccessRestricted(.notDetermined):
                return PermissionStatusUI(
                    label: controller.text("settings.privacy.status.notDetermined"),
                    icon: .info,
                    material: .amberHoney,
                    actionTitle: controller.text("clipboard.access.start")
                )
            case .systemAccessRestricted:
                return PermissionStatusUI(
                    label: controller.text("settings.privacy.status.restricted"),
                    icon: .warning,
                    material: .amberHoney,
                    actionTitle: controller.text("clipboard.access.openSettings")
                )
            case .inactive:
                return PermissionStatusUI(
                    label: controller.text("settings.privacy.status.onDemand"),
                    icon: .info,
                    material: .celadonJade,
                    actionTitle: nil
                )
            }
        case .accessibility:
            if accessibilityGranted {
                return PermissionStatusUI(
                    label: controller.text("settings.privacy.status.granted"),
                    icon: .checkCircle,
                    material: .imperialEmerald,
                    actionTitle: nil
                )
            }
            let autoPaste = controller.runtimeState.clipboardAutoPasteEnabled
            return PermissionStatusUI(
                label: controller.text(autoPaste
                    ? "settings.privacy.status.missing"
                    : "settings.privacy.status.onDemand"),
                icon: autoPaste ? .warning : .info,
                material: autoPaste ? .amberHoney : .celadonJade,
                actionTitle: controller.text("settings.clipboard.grantAccessibility")
            )
        case .screenRecording:
            if screenRecordingGranted {
                return PermissionStatusUI(
                    label: controller.text("settings.privacy.status.granted"),
                    icon: .checkCircle,
                    material: .imperialEmerald,
                    actionTitle: nil
                )
            }
            return PermissionStatusUI(
                label: controller.text("settings.privacy.status.notGranted"),
                icon: .warning,
                material: .amberHoney,
                actionTitle: controller.text("settings.privacy.requestAccess")
            )
        case .folderBookmark:
            return PermissionStatusUI(
                label: controller.text("settings.privacy.status.onDemand"),
                icon: .info,
                material: .celadonJade,
                actionTitle: controller.text("clipboard.access.openSettings")
            )
        case .calendars:
            switch calendarPermissionState {
            case .granted:
                return PermissionStatusUI(
                    label: controller.text("settings.privacy.status.granted"),
                    icon: .checkCircle,
                    material: .imperialEmerald,
                    actionTitle: nil
                )
            case .notDetermined:
                return PermissionStatusUI(
                    label: controller.text("settings.privacy.status.onDemand"),
                    icon: .info,
                    material: .celadonJade,
                    actionTitle: controller.text("settings.privacy.requestAccess")
                )
            case .denied, .revoked:
                return PermissionStatusUI(
                    label: controller.text("settings.privacy.status.restricted"),
                    icon: .warning,
                    material: .amberHoney,
                    actionTitle: controller.text("clipboard.access.openSettings")
                )
            }
        case .automation:
            switch automationPermissionState {
            case .granted:
                return PermissionStatusUI(
                    label: controller.text("settings.privacy.status.granted"),
                    icon: .checkCircle,
                    material: .imperialEmerald,
                    actionTitle: nil
                )
            case .notDetermined:
                return PermissionStatusUI(
                    label: controller.text("settings.privacy.status.onDemand"),
                    icon: .info,
                    material: .celadonJade,
                    actionTitle: controller.text("clipboard.access.openSettings")
                )
            case .denied, .revoked:
                return PermissionStatusUI(
                    label: controller.text("settings.privacy.status.restricted"),
                    icon: .warning,
                    material: .amberHoney,
                    actionTitle: controller.text("clipboard.access.openSettings")
                )
            }
        }
    }

    private func permissionIcon(_ permission: OSPermissionKind) -> JadeIconName {
        switch permission {
        case .pasteboardRead: .clipboard
        case .accessibility: .accessibility
        case .screenRecording: .capture
        case .folderBookmark: .folderOpen
        case .calendars: .calendar
        case .automation: .music
        }
    }

    private func performPermissionAction(for permission: OSPermissionKind) {
        switch permission {
        case .pasteboardRead:
            if controller.clipboardStore.captureState == .systemAccessRestricted(.notDetermined) {
                if controller.clipboardStore.requestInitialSystemAccess() == .systemAccessRestricted(.notDetermined) {
                    JadeToastPresenter.shared.show(
                        controller.text("clipboard.access.copyFirstHint"),
                        tone: .info,
                        duration: 3.2
                    )
                }
            } else {
                controller.openSystemPrivacySettings(for: .pasteboardRead)
            }
        case .accessibility:
            _ = controller.clipboardStore.directPasteService.requestAccessibilityPermission()
            refreshPassivePermissionStates()
        case .screenRecording:
            if !controller.requestScreenRecordingPermission() {
                controller.openSystemPrivacySettings(for: .screenRecording)
            }
            refreshPassivePermissionStates()
        case .folderBookmark:
            controller.openSystemPrivacySettings(for: .folderBookmark)
        case .calendars:
            if calendarPermissionState == .notDetermined {
                Task { @MainActor in
                    _ = await controller.requestCalendarPermission()
                    refreshPassivePermissionStates()
                }
            } else {
                controller.openSystemPrivacySettings(for: .calendars)
            }
        case .automation:
            controller.openSystemPrivacySettings(for: .automation)
        }
    }

    private func refreshPassivePermissionStates() {
        controller.clipboardStore.refreshCaptureState()
        accessibilityGranted = controller.clipboardStore.directPasteService.isAccessibilityTrusted
        passiveProbeTask?.cancel()
        passiveProbeTask = Task { @MainActor in
            let snapshot = await controller.probePassivePermissionsAsync()
            guard !Task.isCancelled else { return }
            screenRecordingGranted = snapshot.screenRecording
            calendarPermissionState = snapshot.calendar
            automationPermissionState = snapshot.automation
        }
    }

    private func clipboardFilterSummaryText(_ settings: UserSettings) -> String {
        let excludedCount = settings.excludedClipboardBundleIDs.count
        let regexState = controller.text(settings.sensitiveRegexFilterEnabled
            ? "settings.privacy.enabledState"
            : "settings.privacy.disabledState")
        return String(
            format: controller.text("settings.privacy.clipboardFilterSummaryValue"),
            excludedCount,
            regexState
        )
    }
}
