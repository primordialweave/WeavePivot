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
    @State private var pendingRevokeAllNetwork = false
    @State private var passiveProbeTask: Task<Void, Never>?
    @State private var lastPassiveProbeUptime: TimeInterval = 0

    static let passiveProbeDeferralNanoseconds: UInt64 = 220_000_000
    static let passiveProbeTTLSeconds: TimeInterval = 3.0

    static func shouldRunPassiveProbe(lastUptime: TimeInterval, now: TimeInterval, force: Bool) -> Bool {
        if force || lastUptime <= 0 { return true }
        return (now - lastUptime) >= passiveProbeTTLSeconds
    }

    private var auditEntries: [OSPermissionAuditEntry] {
        LivePermissionSnapshot.canonicalOrder(controller.resolvedPermissionAuditEntries())
    }

    static func isAccessibilityRequired(
        requesters: [PluginPermissionRequester],
        autoPasteEnabled: Bool
    ) -> Bool {
        autoPasteEnabled || requesters.contains(where: { !$0.isOptional })
    }

    static func registeredMistShortcutDisplay(
        statuses: [GlobalShortcutAction: ShortcutBindingStatus]
    ) -> String? {
        statuses[.toggleMist]?.registeredCombination?.displayString
    }

    var body: some View {
        let currentSettings = controller.currentUserSettings
        let mistShortcut = Self.registeredMistShortcutDisplay(statuses: controller.islandHost.shortcutStatuses)

        return VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                JadeSectionHeader(controller.text("settings.privacy.systemPermissionsSection"), showsRule: true)
                JadePill(
                    controller.text("settings.permissionCenter.openButton"),
                    icon: .shield,
                    emphasis: .soft,
                    height: 28,
                    horizontalPadding: 10
                ) {
                    controller.presentPermissionCenter(focusing: nil, openSystemSettings: false)
                }
                .jadeWindowPortalAnchor(id: "settings.privacy.permissionCenter", cornerRadius: 14)
                .accessibilityIdentifier("settings.privacy.openPermissionCenter")
            }
            VStack(spacing: 0) {
                if auditEntries.isEmpty {
                    Text(controller.text("settings.privacy.noSystemPermissions"))
                        .font(JadeTypography.label)
                        .foregroundStyle(JadePalette.secondaryInk)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    ForEach(Array(auditEntries.enumerated()), id: \.element.id) { index, entry in
                        if index > 0 {
                            JadeDivider()
                                .padding(.vertical, 10)
                        }
                        permissionAuditRow(entry)
                    }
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
                    if let mistShortcut {
                        JadeKeycapBadge(mistShortcut)
                    }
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
                        PrivacyTagWrapLayout(horizontalSpacing: 6, verticalSpacing: 6) {
                            ForEach(controller.pluginState.activeClipboardPolicies) { policy in
                                JadeTagPill(
                                    title: controller.localizedPluginText(policy.ruleSetTitleKey, pluginID: policy.pluginID),
                                    icon: .shield,
                                    material: JadePluginTagPalette.material(forPluginID: policy.pluginID),
                                    emphasis: .soft
                                )
                            }
                        }
                    }
                }

                let authorizedNetCount = controller.authorizedNetworkPluginSnapshots().count
                JadeDivider(opacity: 0.22)
                PrivacyTagWrapLayout(horizontalSpacing: 8, verticalSpacing: 6) {
                    if authorizedNetCount == 0 {
                        JadeTagPill(
                            title: controller.text("settings.privacy.offlineOnlyBadge"),
                            icon: .shield,
                            material: .imperialEmerald,
                            emphasis: .soft
                        )
                    } else {
                        JadeTagPill(
                            title: String(format: controller.text("settings.privacy.networkAuthorizedCount"), authorizedNetCount),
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
                schedulePassivePermissionRefresh(deferForTransition: true, force: false)
            } else {
                passiveProbeTask?.cancel()
                passiveProbeTask = nil
                pendingRevokeAllNetwork = false
            }
        }
        .onChange(of: controller.permissionCenter.model.snapshot) { _, snapshot in
            guard controller.permissionCenter.model.hasLoadedInitialSnapshot else { return }
            applyLivePermissionSnapshot(snapshot)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            lastPassiveProbeUptime = 0
            guard warmTabActivity.isActive else { return }
            schedulePassivePermissionRefresh(deferForTransition: true, force: true)
        }
        .onDisappear {
            passiveProbeTask?.cancel()
            passiveProbeTask = nil
            pendingRevokeAllNetwork = false
        }
    }

    private func permissionAuditRow(_ entry: OSPermissionAuditEntry) -> some View {
        let status = statusPresentation(for: entry)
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

            if !entry.requesters.isEmpty {
                PrivacyTagWrapLayout(horizontalSpacing: 6, verticalSpacing: 6) {
                    ForEach(entry.requesters) { req in
                        let pluginName = controller.localizedPluginText(req.displayNameKey, pluginID: req.pluginID)
                        let suffix = req.isOptional ? " · \(controller.text("settings.privacy.optionalTag"))" : ""
                        JadeTagPill(
                            title: "\(pluginName)\(suffix)",
                            material: JadePluginTagPalette.material(forPluginID: req.pluginID),
                            emphasis: .soft
                        )
                    }
                }
                .padding(.leading, 32)
            }
        }
    }

    private func pluginNetworkAuditSection(_ snapshots: [PluginSnapshot]) -> some View {
        let anyAuthorized = snapshots.contains { controller.pluginNetworkAuthorization(for: $0.id).isEnabled }
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                JadeSectionHeader(controller.text("settings.privacy.pluginNetworkSection"), showsRule: true)
                if anyAuthorized {
                    if pendingRevokeAllNetwork {
                        JadePill(
                            controller.text("settings.privacy.confirmRevokeAllNetwork"),
                            icon: .shield,
                            emphasis: .destructive,
                            height: 26,
                            horizontalPadding: 10
                        ) {
                            pendingRevokeAllNetwork = false
                            controller.revokeAllPluginNetworkAuthorizations()
                        }
                        JadePill(
                            controller.text("component.action.cancel"),
                            emphasis: .regular,
                            height: 26,
                            horizontalPadding: 10
                        ) {
                            pendingRevokeAllNetwork = false
                        }
                    } else {
                        JadePill(
                            controller.text("settings.privacy.revokeAllNetwork"),
                            icon: .shield,
                            emphasis: .destructiveSoft,
                            height: 26,
                            horizontalPadding: 10
                        ) {
                            pendingRevokeAllNetwork = true
                        }
                        .accessibilityIdentifier("settings.privacy.revokeAllNetwork")
                    }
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
                                title: String(format: controller.text("settings.privacy.domainsApprovedCount"), approvedCount),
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
                        JadeTagPill(
                            title: controller.localizedPluginText(snapshot.manifest.displayNameKey, pluginID: snapshot.id),
                            material: JadePluginTagPalette.material(forPluginID: snapshot.id),
                            emphasis: .soft
                        )
                        .frame(minWidth: 74, alignment: .leading)
                        PrivacyTagWrapLayout(horizontalSpacing: 5, verticalSpacing: 5) {
                            ForEach(caps) { cap in
                                JadeTagPill(
                                    title: controller.text(cap.localizationKey),
                                    material: JadePluginTagPalette.material(for: cap),
                                    emphasis: .soft
                                )
                            }
                        }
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

    private func statusPresentation(for entry: OSPermissionAuditEntry) -> PermissionStatusUI {
        switch entry.permission {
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
            let isRequired = Self.isAccessibilityRequired(
                requesters: entry.requesters,
                autoPasteEnabled: controller.runtimeState.clipboardAutoPasteEnabled
            )
            return PermissionStatusUI(
                label: controller.text(isRequired
                    ? "settings.privacy.status.missing"
                    : "settings.privacy.status.onDemand"),
                icon: isRequired ? .warning : .info,
                material: isRequired ? .amberHoney : .celadonJade,
                actionTitle: controller.text("settings.privacy.grantAccess")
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
                actionTitle: controller.text("settings.privacy.grantAccess")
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
        if LivePermissionSnapshot.supportsDragToSystemSettings(permission) {
            controller.presentPermissionCenter(focusing: permission, openSystemSettings: true)
            schedulePassivePermissionRefresh(deferForTransition: false, force: true)
        } else {
            controller.triggerPermissionGrantFlow(for: permission) {
                schedulePassivePermissionRefresh(deferForTransition: false, force: true)
            }
        }
    }

    private func applyLivePermissionSnapshot(_ snapshot: LivePermissionSnapshot) {
        accessibilityGranted = snapshot.accessibility
        screenRecordingGranted = snapshot.screenRecording
        calendarPermissionState = snapshot.calendars
        automationPermissionState = snapshot.automation
        controller.clipboardStore.refreshCaptureState()
        lastPassiveProbeUptime = ProcessInfo.processInfo.systemUptime
    }

    private func schedulePassivePermissionRefresh(deferForTransition: Bool, force: Bool) {
        let now = ProcessInfo.processInfo.systemUptime
        guard Self.shouldRunPassiveProbe(lastUptime: lastPassiveProbeUptime, now: now, force: force) else {
            return
        }
        passiveProbeTask?.cancel()
        passiveProbeTask = Task { @MainActor in
            if deferForTransition {
                // Defer passive permission IPC/TCC checks until the 200 ms pageEnter GPU spring settles
                // so warm Settings tab switches (`09b`) keep Frame 0–16 strictly off the main-thread budget.
                try? await Task.sleep(nanoseconds: Self.passiveProbeDeferralNanoseconds)
                guard !Task.isCancelled, warmTabActivity.isActive else { return }
            }
            let currentNow = ProcessInfo.processInfo.systemUptime
            guard Self.shouldRunPassiveProbe(lastUptime: lastPassiveProbeUptime, now: currentNow, force: force) else {
                return
            }
            lastPassiveProbeUptime = currentNow
            controller.clipboardStore.refreshCaptureState()
            let snapshot = await controller.probePassivePermissionsAsync()
            guard !Task.isCancelled, warmTabActivity.isActive else { return }
            if accessibilityGranted != snapshot.accessibility {
                accessibilityGranted = snapshot.accessibility
            }
            if screenRecordingGranted != snapshot.screenRecording {
                screenRecordingGranted = snapshot.screenRecording
            }
            if calendarPermissionState != snapshot.calendar {
                calendarPermissionState = snapshot.calendar
            }
            if automationPermissionState != snapshot.automation {
                automationPermissionState = snapshot.automation
            }
            lastPassiveProbeUptime = ProcessInfo.processInfo.systemUptime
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

private struct PrivacyTagWrapLayout: Layout {
    var horizontalSpacing: CGFloat = 6
    var verticalSpacing: CGFloat = 6

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var currentX: CGFloat = 0
        var currentY: CGFloat = 0
        var rowHeight: CGFloat = 0
        var measuredWidth: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if currentX > 0 && currentX + size.width > maxWidth {
                currentX = 0
                currentY += rowHeight + verticalSpacing
                rowHeight = 0
            }
            measuredWidth = max(measuredWidth, currentX + size.width)
            rowHeight = max(rowHeight, size.height)
            currentX += size.width + horizontalSpacing
        }

        return CGSize(width: min(maxWidth, measuredWidth), height: currentY + rowHeight)
    }

    func explicitAlignment(
        of _: HorizontalAlignment,
        in _: CGRect,
        proposal _: ProposedViewSize,
        subviews _: Subviews,
        cache _: inout ()
    ) -> CGFloat? {
        nil
    }

    func explicitAlignment(
        of _: VerticalAlignment,
        in _: CGRect,
        proposal _: ProposedViewSize,
        subviews _: Subviews,
        cache _: inout ()
    ) -> CGFloat? {
        nil
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        var currentX = bounds.minX
        var currentY = bounds.minY
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if currentX > bounds.minX && currentX + size.width > bounds.maxX {
                currentX = bounds.minX
                currentY += rowHeight + verticalSpacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: currentX, y: currentY), proposal: ProposedViewSize(size))
            rowHeight = max(rowHeight, size.height)
            currentX += size.width + horizontalSpacing
        }
    }
}
