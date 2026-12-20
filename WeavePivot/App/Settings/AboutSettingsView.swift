import AppKit
import SwiftUI
import WeavePluginKit
import WeaveKernelCore
import WeaveDesignSystem

/// Presents app identity, core triad status, runtime telemetry, and local support actions (`ADR-010`, `ADR-022`).
struct AboutSettingsView: View {
    let controller: ApplicationController
    let onOpenPrivacy: () -> Void
    var onOpenIsland: (() -> Void)? = nil
    var onOpenDeskSettings: (() -> Void)? = nil
    var onOpenPlugins: (() -> Void)? = nil
    var onOpenShortcuts: (() -> Void)? = nil
    var hostsUpdateDialog = true

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.jadeAppearance) private var appearance
    @Environment(\.jadeTypography) private var typography
    @Environment(\.jadeWarmTabActivity) private var warmTabActivity
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @State private var storageRefreshTask: Task<Void, Never>?
    @State private var lastStorageRefreshUptime: TimeInterval = 0

    static let storageRefreshDeferralNanoseconds: UInt64 = 220_000_000
    static let storageRefreshTTLSeconds: TimeInterval = 3.0

    static func shouldRefreshStorage(lastUptime: TimeInterval, now: TimeInterval, force: Bool) -> Bool {
        if force || lastUptime <= 0 { return true }
        return (now - lastUptime) >= storageRefreshTTLSeconds
    }
    #if DEBUG || WEAVE_DEV_UI
    @State private var versionTapCount = 0
    @State private var lastVersionTapAt: Date?
    #endif

    struct UpdateActionPresentation: Equatable {
        let title: String
        let emphasis: JadePill.Emphasis
    }

    static func updateActionPresentation(
        phase: AppUpdateCoordinator.Phase,
        releaseVersion: String?,
        localize: (String) -> String
    ) -> UpdateActionPresentation {
        switch phase {
        case .available:
            if let releaseVersion {
                return UpdateActionPresentation(
                    title: String(format: localize("settings.update.versionAvailable"), releaseVersion),
                    emphasis: .prominent
                )
            }
            return UpdateActionPresentation(
                title: localize("settings.update.check"),
                emphasis: .soft
            )
        case .downloading:
            return UpdateActionPresentation(
                title: localize("settings.update.downloading"),
                emphasis: .prominent
            )
        case .verifying:
            return UpdateActionPresentation(
                title: localize("settings.update.verifying"),
                emphasis: .prominent
            )
        case .installing:
            return UpdateActionPresentation(
                title: localize("settings.update.installing"),
                emphasis: .prominent
            )
        case .restarting:
            return UpdateActionPresentation(
                title: localize("settings.update.restarting"),
                emphasis: .prominent
            )
        case .installerReady:
            return UpdateActionPresentation(
                title: localize("settings.update.installerReady"),
                emphasis: .prominent
            )
        case .idle, .checking, .upToDate, .cancelling, .failed:
            return UpdateActionPresentation(
                title: localize("settings.update.check"),
                emphasis: .soft
            )
        }
    }

    static func resolvedActivePluginCount(
        snapshots: [PluginSnapshot],
        fallbackEnabledCount: Int
    ) -> Int {
        guard !snapshots.isEmpty else { return fallbackEnabledCount }
        return snapshots.filter(\.state.isActive).count
    }

    var body: some View {
        let updater = controller.appUpdater
        let density = appearance.density
        VStack(alignment: .leading, spacing: density.sectionSpacing) {
            heroPlaque(cardPadding: density.cardPadding)

            coreTriadStrip(cardPadding: density.cardPadding)

            VStack(alignment: .leading, spacing: max(8, density.rowSpacing)) {
                JadeSectionHeader(controller.text("settings.about.section.runtime"), showsRule: true)
                runtimeSpecCard(cardPadding: density.cardPadding)
            }

            VStack(alignment: .leading, spacing: max(8, density.rowSpacing)) {
                JadeSectionHeader(controller.text("settings.about.section.support"), showsRule: true)
                supportActionsCard(cardPadding: density.cardPadding)
            }

            Text(controller.text("settings.about.copyright"))
                .font(typography.caption)
                .foregroundStyle(JadePalette.secondaryInk)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onJadeWarmTabActiveChange(initial: true) { active in
            if active {
                scheduleManagedStorageRefresh(deferForTransition: true, force: false)
            } else {
                storageRefreshTask?.cancel()
                storageRefreshTask = nil
                resetDeveloperModeTapState()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            lastStorageRefreshUptime = 0
            guard warmTabActivity.isActive else { return }
            scheduleManagedStorageRefresh(deferForTransition: true, force: true)
        }
        .onDisappear {
            storageRefreshTask?.cancel()
            storageRefreshTask = nil
            resetDeveloperModeTapState()
        }
        .jadeModal(
            isPresented: Binding(
                get: { hostsUpdateDialog && updater.showsDialog },
                set: { if !$0 && hostsUpdateDialog { updater.cancelDialogOperation() } }
            ),
            isDismissDisabled: updater.phase == .installing || updater.phase == .restarting
        ) {
            AppUpdateDialog(updater: updater, localize: controller.text)
        }
    }

    // MARK: - 1. Brand & Edition Jade Plaque

    private func heroPlaque(cardPadding: CGFloat) -> some View {
        let spec = controller.appearanceState.accentMaterial.resolvedSpec(for: colorScheme)
        let showsAtmosphere = !reduceTransparency && colorSchemeContrast != .increased

        return JadeAdaptiveTwoColumnLayout(
            breakpoint: 560,
            horizontalSpacing: 18,
            verticalSpacing: 12,
            verticalAlignment: .center,
            trailingAlignedWhenSideBySide: true
        ) {
            brandIdentity
            brandActions
        }
        .padding(.horizontal, cardPadding + 4)
        .padding(.vertical, cardPadding + 3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(alignment: .topTrailing) {
            if showsAtmosphere {
                ZStack(alignment: .topTrailing) {
                    RadialGradient(
                        colors: [
                            spec.crown.opacity(colorScheme == .dark ? 0.14 : 0.11),
                            .clear
                        ],
                        center: .topLeading,
                        startRadius: 12,
                        endRadius: 320
                    )

                    Image("pattern-ruyi-cloud")
                        .renderingMode(.template)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 148)
                        .foregroundStyle(spec.body.opacity(colorScheme == .dark ? 0.08 : 0.07))
                        .offset(x: 18, y: -12)
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .jadeSurface(.card, radius: 18)
    }

    private var brandIdentity: some View {
        let appearanceState = controller.appearanceState
        let spec = appearanceState.accentMaterial.resolvedSpec(for: colorScheme)

        return HStack(alignment: .center, spacing: 18) {
            ZStack {
                if let icon = JadeAppIconRenderer.image(
                    for: appearanceState.appearancePreferences.appIconStyle,
                    isDark: colorScheme == .dark
                ) {
                    Image(nsImage: icon)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 72, height: 72)
                } else {
                    JadeBrandMark()
                        .frame(width: 72, height: 72)
                }
            }
            .frame(width: 88, height: 88)
            .jadeSurface(.inset, radius: 20)
            .overlay {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(spec.crown.opacity(colorScheme == .dark ? 0.26 : 0.34), lineWidth: 0.8)
            }
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .center, spacing: 8) {
                    Image(wordmarkAssetName)
                        .renderingMode(.template)
                        .resizable()
                        .scaledToFit()
                        .frame(height: 28)
                        .foregroundStyle(JadePalette.ink)
                        .accessibilityLabel(controller.text("app.name"))

                    Image("brand-weavepivot-seal-vermilion")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 18, height: 18)
                        .accessibilityHidden(true)
                        .allowsHitTesting(false)
                }

                Text(controller.text("settings.about.tagline"))
                    .font(typography.control)
                    .foregroundStyle(JadePalette.ink.opacity(0.9))
                    .lineLimit(1)

                if let minimum = controller.appBuildInfo.minimumSystemVersion {
                    Text(String(format: controller.text("settings.about.systemRequirement"), minimum))
                        .font(typography.caption)
                        .foregroundStyle(JadePalette.secondaryInk)
                        .lineLimit(1)
                }
            }
        }
    }

    private var brandActions: some View {
        let updater = controller.appUpdater
        let updateAction = Self.updateActionPresentation(
            phase: updater.phase,
            releaseVersion: updater.release?.version,
            localize: controller.text
        )

        return VStack(alignment: .trailing, spacing: 8) {
            if let versionLabel {
                versionBadge(versionLabel)
            }

            JadePill(
                updateAction.title,
                icon: .refresh,
                emphasis: updateAction.emphasis,
                height: 28
            ) {
                updater.openDialog()
            }
            .accessibilityIdentifier("settings.about.checkForUpdates")

            let repository = "primordialweave/WeavePivot"
            if let url = URL(string: "https://github.com/\(repository)") {
                JadePill(repository, icon: .github, emphasis: .soft, height: 28, horizontalPadding: 10) {
                    openURL(url)
                }
                .accessibilityHint(controller.text("settings.about.openGitHub"))
                .accessibilityIdentifier("settings.about.projectLink")
                .jadeTooltip(controller.text("settings.about.openGitHub"))
            }

            if controller.clipboardStore.mistEnabled {
                JadeTagPill(
                    title: controller.text("settings.about.posture.mistActive"),
                    icon: .mistVeil,
                    material: .muttonFatWhite,
                    emphasis: .prominent
                )
            }
        }
    }

    @ViewBuilder
    private func versionBadge(_ label: String) -> some View {
        let tap = developerModeTap
        let badge = HStack(spacing: 6) {
            Circle()
                .fill(controller.appearanceState.accentMaterial.resolvedSpec(for: colorScheme).body)
                .frame(width: 6.5, height: 6.5)
                .accessibilityHidden(true)

            if tap == nil {
                Text(label)
                    .font(typography.captionMedium.monospacedDigit())
                    .foregroundStyle(JadePalette.ink)
                    .textSelection(.enabled)
                    .lineLimit(1)
            } else {
                Text(label)
                    .font(typography.captionMedium.monospacedDigit())
                    .foregroundStyle(JadePalette.ink)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 6)
        .jadeSurface(.inset, radius: 11)
        .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .accessibilityIdentifier("settings.about.version")

        if let tap {
            badge.onTapGesture { tap() }
        } else {
            badge
        }
    }

    // MARK: - 2. Core Triad Architecture Strip (Island -> Desk -> Flow)

    private func coreTriadStrip(cardPadding: CGFloat) -> some View {
        let islandMetric = controller.islandHost.layout.mode == .detachedCapsule
            ? controller.text("settings.about.triad.islandDetached")
            : controller.text("settings.about.triad.islandAdaptive")
        let deskMetric = String(
            format: controller.text("settings.about.triad.deskMetric"),
            controller.deskStore.totalDeskCount,
            controller.clipboardStore.totalClipboardCount
        )
        let flowMetric = String(
            format: controller.text("settings.about.triad.flowMetric"),
            activePluginCount,
            controller.workflowOrchestrator.workflows.count
        )

        return HStack(spacing: 12) {
            AboutTriadCard(
                icon: .weaveIsland,
                title: controller.text("settings.tab.island"),
                metric: islandMetric,
                reduceMotion: reduceMotion,
                cardPadding: cardPadding,
                action: onOpenIsland
            )
            .accessibilityIdentifier("settings.about.triad.island")

            AboutTriadCard(
                icon: .desk,
                title: controller.text("island.action.desk"),
                metric: deskMetric,
                reduceMotion: reduceMotion,
                cardPadding: cardPadding,
                action: onOpenDeskSettings
            )
            .accessibilityIdentifier("settings.about.triad.desk")

            AboutTriadCard(
                icon: .flow,
                title: controller.text("settings.about.triad.flowAndPlugins"),
                metric: flowMetric,
                reduceMotion: reduceMotion,
                cardPadding: cardPadding,
                action: onOpenPlugins
            )
            .accessibilityIdentifier("settings.about.triad.flow")
        }
    }

    // MARK: - 3. Runtime & Architecture Spec Sheet

    private func runtimeSpecCard(cardPadding: CGFloat) -> some View {
        JadeUniformGridLayout(.fixed(2), columnSpacing: 10, rowSpacing: 10) {
            specCell(
                icon: .laptop,
                label: controller.text("settings.about.spec.system"),
                value: hostSystemSummary
            )

            specCell(
                icon: .componentBlock,
                label: controller.text("settings.about.spec.stack"),
                value: controller.text("settings.about.spec.stackValue")
            )

            specCell(
                icon: .fileDatabase,
                label: controller.text("settings.about.spec.storage"),
                value: storageSummary
            )

            specCell(
                icon: .dockToEdge,
                label: controller.text("settings.about.spec.presence"),
                value: presenceModeSummary
            )

            specCell(
                icon: .jadeMaterial,
                label: controller.text("settings.appearance.accent"),
                value: controller.text("jade.material.\(controller.appearanceState.accentMaterial.rawValue)"),
                swatchColor: controller.appearanceState.accentMaterial.resolvedSpec(for: colorScheme).body
            )

            specCell(
                icon: .shield,
                label: controller.text("settings.about.spec.security"),
                value: securitySummary
            )
        }
        .padding(cardPadding)
        .jadeSurface(.card, radius: 16)
    }

    private func specCell(
        icon: JadeIconName,
        label: String,
        value: String,
        swatchColor: Color? = nil
    ) -> some View {
        HStack(spacing: 10) {
            JadeIcon(name: icon, size: 17, style: .duoJade, useSemanticMaterial: true)
                .frame(width: 22, height: 22)
                .accessibilityHidden(true)

            Text(label)
                .font(typography.caption)
                .foregroundStyle(JadePalette.secondaryInk)
                .lineLimit(1)

            Spacer(minLength: 8)

            HStack(spacing: 6) {
                if let swatchColor {
                    Circle()
                        .fill(swatchColor)
                        .frame(width: 8, height: 8)
                        .accessibilityHidden(true)
                }
                Text(value)
                    .font(typography.captionMedium.monospacedDigit())
                    .foregroundStyle(JadePalette.ink)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .jadeSurface(.inset, radius: 11)
        .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .jadeHoverTrigger()
    }

    // MARK: - 4. Diagnostics & Local Governance

    private func supportActionsCard(cardPadding: CGFloat) -> some View {
        JadeAdaptiveTwoColumnLayout(
            breakpoint: 540,
            horizontalSpacing: 9,
            verticalSpacing: 9,
            verticalAlignment: .center,
            trailingAlignedWhenSideBySide: true
        ) {
            diagnosticActions
            settingsActions
        }
        .padding(cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .jadeSurface(.card, radius: 16)
    }

    private var diagnosticActions: some View {
        HStack(spacing: 9) {
            JadeBusyAction(
                title: controller.text("settings.about.copyDiagnostics"),
                icon: .copy,
                isBusy: controller.runtimeState.isCopyingDiagnostics
            ) {
                Task { await controller.copyRedactedDiagnostics() }
            }
            .jadeHoverTrigger()
            .accessibilityIdentifier("settings.about.copyDiagnostics")

            JadePill(
                controller.text("settings.about.revealDataDir"),
                icon: .folderOpen,
                emphasis: .soft,
                height: 34
            ) {
                controller.revealApplicationDataDirectoryInFinder()
            }
            .accessibilityIdentifier("settings.about.revealDataDir")
        }
    }

    private var settingsActions: some View {
        HStack(spacing: 9) {
            JadePill(
                controller.text("settings.tab.privacy"),
                icon: .permissionKey,
                emphasis: .soft,
                height: 34,
                action: onOpenPrivacy
            )
            .accessibilityIdentifier("settings.about.openPrivacy")

            if let onOpenShortcuts {
                JadePill(
                    controller.text("settings.tab.shortcuts"),
                    icon: .command,
                    emphasis: .soft,
                    height: 34,
                    action: onOpenShortcuts
                )
                .accessibilityIdentifier("settings.about.openShortcuts")
            }

            JadePill(
                controller.text("onboarding.menu.replay"),
                icon: .weaveIsland,
                emphasis: .soft,
                height: 34
            ) {
                controller.openOnboardingGuide(nil)
            }
            .accessibilityIdentifier("settings.about.openOnboarding")
        }
    }

    // MARK: - Derived Values

    private var wordmarkAssetName: String {
        let usesChinese: Bool = switch controller.appearanceState.language {
        case .en: false
        case .zhHans: true
        case .system: Bundle.main.preferredLocalizations.first?.hasPrefix("zh") ?? false
        }
        return usesChinese ? "brand-weavepivot-wordmark-zh" : "brand-weavepivot-wordmark-en"
    }

    private var versionLabel: String? {
        let build = controller.appBuildInfo
        guard let version = build.version else { return nil }
        let base: String
        if let buildNumber = build.buildNumber {
            base = String(format: controller.text("settings.about.versionWithBuild"), version, buildNumber)
        } else {
            base = String(format: controller.text("settings.about.version"), version)
        }
        return WeaveRuntimeEnvironment.isDevVariant ? "\(base) · Dev" : base
    }

    private var activePluginCount: Int {
        let pluginState = controller.pluginState
        let fallbackCount = ApplicationController.builtInPluginIDs.filter {
            pluginState.isPluginEnabled($0)
        }.count
        return Self.resolvedActivePluginCount(
            snapshots: pluginState.pluginSnapshots,
            fallbackEnabledCount: fallbackCount
        )
    }

    private var hostSystemSummary: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        let osText = v.patchVersion > 0
            ? "macOS \(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
            : "macOS \(v.majorVersion).\(v.minorVersion)"
        #if arch(arm64)
        return "\(osText) · arm64"
        #elseif arch(x86_64)
        return "\(osText) · x86_64"
        #else
        return osText
        #endif
    }

    private var storageSummary: String {
        let runtimeState = controller.runtimeState
        let modeText: String
        if runtimeState.isStorageDegraded {
            modeText = controller.text("settings.about.spec.storageDegraded")
        } else if runtimeState.clipboardPersistenceEnabled {
            modeText = controller.text("settings.about.spec.storagePersistent")
        } else {
            modeText = controller.text("settings.about.spec.storageMemoryOnly")
        }
        let usedText = WeaveAssetFormatting.formattedByteCount(runtimeState.managedStorageBytes)
        return "\(modeText) · \(usedText)"
    }

    private var presenceModeSummary: String {
        switch controller.runtimeState.generalPreferences.appPresenceMode {
        case .islandAndMenuBar:
            controller.text("settings.general.startup.presenceMode.islandOnly")
        case .dockAndMenuBar:
            controller.text("settings.general.startup.presenceMode.dockAndMenuBar")
        }
    }

    private var securitySummary: String {
        if controller.pluginState.isSafeModeActive {
            return controller.text("settings.about.spec.safeMode")
        }
        return controller.text("settings.about.spec.zeroTelemetry")
    }

    private func scheduleManagedStorageRefresh(deferForTransition: Bool, force: Bool) {
        let now = ProcessInfo.processInfo.systemUptime
        guard Self.shouldRefreshStorage(lastUptime: lastStorageRefreshUptime, now: now, force: force) else {
            return
        }
        storageRefreshTask?.cancel()
        storageRefreshTask = Task { @MainActor in
            if deferForTransition {
                // Defer disk usage scan until the 200 ms pageEnter GPU spring settles so warm
                // Settings tab switches (`09b`) stay off the main-thread frame budget.
                try? await Task.sleep(nanoseconds: Self.storageRefreshDeferralNanoseconds)
                guard !Task.isCancelled, warmTabActivity.isActive else { return }
            }
            let currentNow = ProcessInfo.processInfo.systemUptime
            guard Self.shouldRefreshStorage(lastUptime: lastStorageRefreshUptime, now: currentNow, force: force) else {
                return
            }
            lastStorageRefreshUptime = currentNow
            await controller.refreshManagedStorageUsageAsync()
            guard !Task.isCancelled else { return }
            lastStorageRefreshUptime = ProcessInfo.processInfo.systemUptime
        }
    }

    private func resetDeveloperModeTapState() {
        #if DEBUG || WEAVE_DEV_UI
        versionTapCount = 0
        lastVersionTapAt = nil
        #endif
    }

    private var developerModeTap: (() -> Void)? {
        #if DEBUG || WEAVE_DEV_UI
        return {
            let now = Date()
            if let lastTap = lastVersionTapAt, now.timeIntervalSince(lastTap) > 2.0 {
                versionTapCount = 0
            }
            lastVersionTapAt = now
            versionTapCount += 1
            guard versionTapCount == 5 else { return }
            resetDeveloperModeTapState()
            controller.toggleDeveloperMode()
            let key = controller.runtimeState.developerModeEnabled
                ? "settings.about.devModeEnabled"
                : "settings.about.devModeDisabled"
            JadeToastPresenter.shared.show(controller.text(key), tone: .info)
        }
        #else
        return nil
        #endif
    }
}

private struct AboutTriadCard: View {
    let icon: JadeIconName
    let title: String
    let metric: String
    let reduceMotion: Bool
    let cardPadding: CGFloat
    let action: (() -> Void)?

    @Environment(\.jadeTypography) private var typography
    @State private var isHovered = false

    var body: some View {
        Group {
            if let action {
                Button(action: action) {
                    cardContent(interactive: true)
                }
                .buttonStyle(JadePressableStyle(scale: 0.98))
            } else {
                cardContent(interactive: false)
            }
        }
        .onHover { hovering in
            if reduceMotion {
                isHovered = hovering
            } else {
                withAnimation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion)) {
                    isHovered = hovering
                }
            }
        }
    }

    private func cardContent(interactive: Bool) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .center, spacing: 8) {
                JadeGlyph(icon, size: 34)
                    .environment(\.jadeIconHovered, isHovered)
                    .accessibilityHidden(true)

                Spacer(minLength: 4)

                if interactive {
                    JadeIcon(
                        name: .chevronRight,
                        size: 13,
                        style: .engraved,
                        monochromeColor: isHovered ? JadePalette.ink : JadePalette.muted,
                        active: isHovered
                    )
                    .offset(x: isHovered && !reduceMotion ? 1.5 : 0)
                    .accessibilityHidden(true)
                }
            }

            Text(title)
                .font(typography.label)
                .foregroundStyle(JadePalette.ink)
                .lineLimit(1)

            Text(metric)
                .font(typography.captionMedium.monospacedDigit())
                .foregroundStyle(JadePalette.secondaryInk)
                .lineLimit(1)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .jadeSurface(.inset, radius: 9)
        }
        .padding(cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .jadeSurface(.card, radius: 16)
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
