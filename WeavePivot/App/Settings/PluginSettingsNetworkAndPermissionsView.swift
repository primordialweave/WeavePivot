import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveDesignSystem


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
                .disabled(!currentAuth.isEnabled)
                .opacity(currentAuth.isEnabled ? 1 : 0.55)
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
                .disabled(!currentAuth.isEnabled)
                .opacity(currentAuth.isEnabled ? 1 : 0.55)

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
                                emphasis: .destructiveSoft,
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
        .task(id: "\(pluginID).\(controller.pluginState.pluginNetworkRevision)") {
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
            if !isOptional || (pluginID == BuiltInPluginID.clipboard && controller.clipboardStore.settings.clipboardAutoPasteEnabled) {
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
            Task { @MainActor in
                await JadeTransitionActivity.shared.waitUntilTransitionsSettle()
                guard !Task.isCancelled else { return }
                refreshPassiveStatus()
            }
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
