import AppKit
import SwiftUI

/// Microkernel Plugins control center with Installed management, local `.weaveplugin` offline validator,
/// and reserved offline-first Discover Marketplace section (`ADR-016`, `ADR-022`).
struct PluginsAndMarketplaceSettingsView: View {
    let controller: ApplicationController
    let onOpenPluginSettings: (String) -> Void

    @State private var selectedSegment: Int = 0
    @State private var localValidatorExpanded = false
    @State private var installReview: ExternalPluginInstallReview?
    @State private var installFeedbackMessage: String?
    @State private var newCustomProfileName: String = ""
    @State private var newCustomProfileIslandScenario: IslandScenarioPreset? = nil

    var body: some View {
        SettingsPanelShell(
            icon: .plugins,
            title: controller.text("settings.tab.plugins"),
            headerTrailing: {
                JadeSegmentedControl(
                    titles: [
                        controller.text("settings.plugins.segment.installed"),
                        controller.text("settings.plugins.segment.marketplace")
                    ],
                    selection: $selectedSegment,
                    style: .celadon,
                    height: 32,
                    fontSize: 13.5,
                    maxWidth: 236
                )
            }
        ) {
            if selectedSegment == 0 {
                installedPluginsView
            } else {
                marketplaceReservedView
            }
        }
    }

    private var installedPluginsView: some View {
        let profileTitle: String = {
            if let customID = controller.activeCustomProfileID,
               let custom = controller.customWorkspaceProfiles.first(where: { $0.id == customID }) {
                return custom.name
            }
            return controller.activeWorkspaceProfile.map { controller.text($0.localizationKey) }
                ?? controller.text("profile.custom")
        }()
        let profileOptions = WorkspaceProfile.allCases.map { controller.text($0.localizationKey) }
            + controller.customWorkspaceProfiles.map(\.name)
        let snapshots = effectiveSnapshots

        return VStack(alignment: .leading, spacing: 14) {
            if controller.isSafeModeActive {
                JadeActionBanner(
                    tone: .warning,
                    message: controller.text("safemode.banner.notice")
                )
            }

            VStack(alignment: .leading, spacing: 10) {
                SettingsDropdownRow(
                    title: controller.text("settings.plugins.profilesSection"),
                    selection: Binding(
                        get: { profileTitle },
                        set: { title in
                            if let match = WorkspaceProfile.allCases.first(where: { controller.text($0.localizationKey) == title }) {
                                Task { await controller.applyWorkspaceProfile(match) }
                            } else if let custom = controller.customWorkspaceProfiles.first(where: { $0.name == title }) {
                                Task { await controller.applyCustomWorkspaceProfile(custom) }
                            }
                        }
                    ),
                    options: profileOptions,
                    controlMaxWidth: 210
                )

                let activeLinkedScenario: IslandScenarioPreset? = {
                    if let customID = controller.activeCustomProfileID,
                       let custom = controller.customWorkspaceProfiles.first(where: { $0.id == customID }) {
                        return custom.islandScenario
                    }
                    return controller.activeWorkspaceProfile?.linkedIslandScenario
                }()
                let activeHidesCapture: Bool = {
                    if let customID = controller.activeCustomProfileID,
                       let custom = controller.customWorkspaceProfiles.first(where: { $0.id == customID }) {
                        return custom.hidesIslandInScreenCapture == true
                    }
                    return controller.activeWorkspaceProfile?.hidesIslandInScreenCapture == true
                }()

                if activeLinkedScenario != nil || activeHidesCapture {
                    HStack(spacing: 6) {
                        if let scenario = activeLinkedScenario {
                            JadeTagPill(
                                title: "\(controller.text("settings.tab.island")) · \(islandScenarioLabel(scenario))",
                                icon: .weaveIsland,
                                material: controller.accentMaterial,
                                emphasis: .soft
                            )
                        }
                        if activeHidesCapture {
                            JadeTagPill(
                                title: controller.text("settings.plugins.profile.captureStealthBadge"),
                                icon: .mistVeil,
                                material: .amberHoney,
                                emphasis: .soft
                            )
                        }
                        Spacer(minLength: 0)
                    }
                }

                HStack(spacing: 8) {
                    JadeTextField(
                        placeholder: controller.text("settings.plugins.customProfile.placeholder"),
                        text: $newCustomProfileName,
                        height: 32
                    )
                    .frame(maxWidth: 190)

                    JadeDropdown(
                        label: controller.text("settings.tab.island"),
                        value: Binding(
                            get: { islandScenarioOptionLabel(newCustomProfileIslandScenario) },
                            set: { selected in
                                newCustomProfileIslandScenario = IslandScenarioPreset.allCases.first {
                                    islandScenarioOptionLabel($0) == selected
                                }
                            }
                        ),
                        options: [islandScenarioOptionLabel(nil)]
                            + IslandScenarioPreset.allCases.map { islandScenarioOptionLabel($0) },
                        height: 32,
                        fontSize: 13,
                        maxWidth: 164
                    )

                    JadePill(
                        controller.text("settings.plugins.customProfile.save"),
                        icon: .save,
                        emphasis: .soft,
                        height: 32,
                        horizontalPadding: 11
                    ) {
                        let stealthOverride: Bool? = newCustomProfileIslandScenario == .minimalFocus
                            ? controller.currentUserSettings.island.hideInScreenCaptureAndSharing
                            : nil
                        if controller.saveCurrentAsCustomWorkspaceProfile(
                            name: newCustomProfileName,
                            islandScenario: newCustomProfileIslandScenario,
                            hidesIslandInScreenCapture: stealthOverride
                        ) != nil {
                            newCustomProfileName = ""
                            newCustomProfileIslandScenario = nil
                        }
                    }
                    .disabled(newCustomProfileName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    if let activeCustomID = controller.activeCustomProfileID {
                        JadeIconButton(
                            icon: .trash,
                            title: controller.text("settings.plugins.customProfile.delete"),
                            size: .small
                        ) {
                            controller.deleteCustomWorkspaceProfile(id: activeCustomID)
                        }
                        .controlSize(.small)
                    }
                    Spacer(minLength: 0)
                }
            }
            .padding(14)
            .jadeSurface(.card, radius: 16)

            VStack(spacing: 0) {
                ForEach(Array(snapshots.enumerated()), id: \.element.id) { index, snapshot in
                    if index > 0 {
                        JadeDivider()
                            .padding(.vertical, 10)
                    }
                    pluginRow(snapshot)
                }
            }
            .padding(14)
            .jadeSurface(.card, radius: 16)

            localBundleValidatorSection
        }
    }

    private func pluginRow(_ snapshot: PluginSnapshot) -> some View {
        let manifest = snapshot.manifest
        let icon = manifest.iconName.map { JadeIconName.resolve($0, fallback: .plugins) } ?? .plugins
        let isEnabled = controller.isPluginEnabled(manifest.id) && !snapshot.state.isQuarantined
        let hasSettings = controller.pluginSettingsDescriptor(for: snapshot) != nil
        let isExternalInstalled = controller.installedExternalPlugins.contains { $0.pluginID == manifest.id }

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                JadeIcon(name: icon, size: 22, style: .relief, useSemanticMaterial: true)
                    .frame(width: 24)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(controller.localizedPluginText(manifest.displayNameKey, pluginID: manifest.id))
                            .font(JadeTypography.label)
                        Text("v\(manifest.version)")
                            .font(JadeTypography.micro)
                            .foregroundStyle(JadePalette.muted)
                        JadeTagPill(
                            title: controller.text(manifest.trustLevel.localizationKey),
                            material: manifest.trustLevel == .builtInCore ? .celadonJade : .blueWater,
                            emphasis: .soft
                        )
                    }
                    if let summaryKey = manifest.summaryKey {
                        Text(controller.localizedPluginText(summaryKey, pluginID: manifest.id))
                            .font(JadeTypography.caption)
                            .foregroundStyle(JadePalette.secondaryInk)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 8)

                if isExternalInstalled {
                    JadeIconButton(
                        icon: .trash,
                        title: controller.text("settings.plugins.uninstall"),
                        size: .small
                    ) {
                        Task { try? await controller.uninstallExternalPlugin(pluginID: manifest.id) }
                    }
                    .controlSize(.small)
                }

                if hasSettings {
                    JadeIconButton(
                        icon: .settings,
                        title: controller.text("settings.plugins.openSettings"),
                        size: .small
                    ) {
                        onOpenPluginSettings(manifest.id)
                    }
                    .controlSize(.small)
                }

                if !manifest.canDisable {
                    JadeTagPill(title: controller.text("settings.plugins.coreLocked"))
                } else {
                    Toggle(controller.localizedPluginText(manifest.displayNameKey, pluginID: manifest.id), isOn: Binding(
                        get: { isEnabled },
                        set: { enabled in
                            Task { await controller.setPluginEnabled(enabled, pluginID: manifest.id) }
                        }
                    ))
                    .toggleStyle(.jadeSwitch)
                    .labelsHidden()
                }
            }

            if case .quarantined(let failures, let reason) = snapshot.state {
                HStack(spacing: 8) {
                    JadeTagPill(
                        title: "\(controller.text("settings.plugins.quarantined")) (\(failures)×): \(reason)",
                        icon: .warning,
                        material: .amberHoney,
                        emphasis: .soft
                    )
                    JadePill(
                        controller.text("settings.plugins.liftQuarantine"),
                        icon: .refresh,
                        emphasis: .soft,
                        height: 28,
                        horizontalPadding: 10
                    ) {
                        Task { await controller.clearPluginQuarantineAndReenable(pluginID: manifest.id) }
                    }
                }
                .padding(.leading, 34)
            } else if case .failed(let reason) = snapshot.state {
                JadeTagPill(
                    title: "\(controller.text("settings.plugins.failed")): \(reason)",
                    icon: .errorCircle,
                    material: .cinnabarRed,
                    emphasis: .soft
                )
            } else if !manifest.allDeclaredCapabilities.isEmpty {
                let sortedCaps = manifest.allDeclaredCapabilities.sorted { $0.rawValue < $1.rawValue }
                HStack(spacing: 6) {
                    ForEach(sortedCaps.prefix(4)) { cap in
                        JadeTagPill(
                            title: controller.text(cap.localizationKey),
                            material: manifest.optionalCapabilities.contains(cap) ? .blueWater : .celadonJade,
                            emphasis: .soft
                        )
                    }
                    if sortedCaps.count > 4 {
                        JadeTagPill(
                            title: "+\(sortedCaps.count - 4)",
                            material: .celadonJade,
                            emphasis: .soft
                        )
                        .jadeTooltip(sortedCaps.dropFirst(4).map { controller.text($0.localizationKey) }.joined(separator: " · "))
                    }
                }
                .padding(.leading, 34)
            }
        }
    }

    private var localBundleValidatorSection: some View {
        JadeFoundationDisclosure(
            title: controller.text("settings.plugins.localValidator.title"),
            icon: .folderOpen,
            expanded: $localValidatorExpanded,
            expandedLabel: controller.text("gallery.base.expanded"),
            collapsedLabel: controller.text("gallery.base.collapsed")
        ) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    JadePill(
                        controller.text("settings.plugins.localValidator.choose"),
                        icon: .folderOpen,
                        emphasis: .soft,
                        height: 32,
                        horizontalPadding: 12
                    ) {
                        chooseLocalBundleForValidation()
                    }
                    if installReview != nil {
                        JadeIconButton(
                            icon: .xmark,
                            title: controller.text("component.search.clear"),
                            size: .small
                        ) {
                            installReview = nil
                            installFeedbackMessage = nil
                        }
                        .controlSize(.small)
                    }
                    Spacer(minLength: 0)
                }

                if let review = installReview {
                    validationReviewCard(review)
                }
                if let feedback = installFeedbackMessage {
                    Text(feedback)
                        .font(JadeTypography.caption)
                        .foregroundStyle(JadePalette.secondaryInk)
                }
            }
        }
    }

    private func validationReviewCard(_ review: ExternalPluginInstallReview) -> some View {
        let report = review.validationReport
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                JadeTagPill(
                    title: controller.text(report.isValid
                        ? "settings.plugins.localValidator.passed"
                        : "settings.plugins.localValidator.failed"),
                    icon: report.isValid ? .checkCircle : .errorCircle,
                    material: report.isValid ? .imperialEmerald : .cinnabarRed,
                    emphasis: .soft
                )
                Text(report.bundleURL.lastPathComponent)
                    .font(JadeTypography.code)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }

            if let manifest = report.manifest {
                HStack(spacing: 8) {
                    Text(manifest.id)
                        .font(JadeTypography.code)
                    Text("v\(manifest.version)")
                        .font(JadeTypography.caption)
                        .foregroundStyle(JadePalette.secondaryInk)
                    JadeTagPill(title: manifest.tier.rawValue, material: .blueWater, emphasis: .soft)
                    JadeTagPill(
                        title: controller.text("settings.privacy.offlineOnlyBadge"),
                        icon: .shield,
                        material: .imperialEmerald,
                        emphasis: .soft
                    )
                }
            }

            if let diff = review.capabilityDiff, review.canInstall {
                VStack(alignment: .leading, spacing: 6) {
                    Text(controller.text("settings.plugins.capabilityDiff.title"))
                        .font(JadeTypography.captionMedium)
                        .foregroundStyle(JadePalette.ink)
                    let added = diff.addedRequired.union(diff.addedOptional).sorted { $0.rawValue < $1.rawValue }
                    if !added.isEmpty {
                        HStack(spacing: 6) {
                            Text(controller.text("settings.plugins.capabilityDiff.added"))
                                .font(JadeTypography.micro)
                                .foregroundStyle(JadePalette.muted)
                            ForEach(added.prefix(4)) { cap in
                                JadeTagPill(
                                    title: controller.text(cap.localizationKey),
                                    material: .amberHoney,
                                    emphasis: .soft
                                )
                            }
                        }
                    }
                    HStack(spacing: 8) {
                        JadePill(
                            controller.text("settings.plugins.capabilityDiff.approveAndInstall"),
                            icon: .checkCircle,
                            selected: true,
                            height: 30,
                            horizontalPadding: 12
                        ) {
                            Task { @MainActor in
                                do {
                                    _ = try await controller.installExternalPluginBundle(
                                        at: report.bundleURL,
                                        approvedCapabilities: true
                                    )
                                    installFeedbackMessage = controller.text("settings.plugins.installSuccess")
                                    installReview = nil
                                } catch {
                                    installFeedbackMessage = "\(controller.text("settings.plugins.installFailed")): \(LogRedactor.redact(String(describing: error)))"
                                }
                            }
                        }
                        Spacer(minLength: 0)
                    }
                }
                .padding(8)
                .jadeSurface(.card, radius: 11)
            }

            if !report.issues.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(report.issues.enumerated()), id: \.offset) { _, issue in
                        Text("• \(describeIssue(issue))")
                            .font(JadeTypography.caption)
                            .foregroundStyle(JadeMaterial.amberHoney.softSelectionSpec.foreground)
                    }
                }
            }
        }
        .padding(10)
        .jadeSurface(.inset, radius: 12)
    }

    private var marketplaceReservedView: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    JadeIcon(name: .plugins, size: 22, style: .relief, useSemanticMaterial: true)
                    Text(controller.text("settings.plugins.marketplace.title"))
                        .font(JadeTypography.sectionHeader)
                    Spacer(minLength: 0)
                    JadeTagPill(
                        title: controller.text("settings.privacy.offlineOnlyBadge"),
                        icon: .shield,
                        material: .imperialEmerald,
                        emphasis: .soft
                    )
                }

                Text(controller.text("settings.plugins.marketplace.summary"))
                    .font(JadeTypography.caption)
                    .foregroundStyle(JadePalette.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)

                VStack(alignment: .leading, spacing: 6) {
                    marketplaceGuaranteeRow(.shield, key: "settings.plugins.marketplace.ruleOffline")
                    marketplaceGuaranteeRow(.permissionKey, key: "settings.plugins.marketplace.ruleAudit")
                    marketplaceGuaranteeRow(.designSystem, key: "settings.plugins.marketplace.ruleJadeUI")
                }
                .padding(10)
                .jadeSurface(.inset, radius: 12)

                HStack(spacing: 10) {
                    JadePill(
                        controller.text("settings.plugins.localValidator.choose"),
                        icon: .folderOpen,
                        emphasis: .soft,
                        height: 34,
                        horizontalPadding: 13
                    ) {
                        selectedSegment = 0
                        localValidatorExpanded = true
                        chooseLocalBundleForValidation()
                    }
                    Spacer(minLength: 0)
                }
            }
            .padding(14)
            .jadeSurface(.card, radius: 16)
        }
    }

    private func marketplaceGuaranteeRow(_ icon: JadeIconName, key: String) -> some View {
        HStack(spacing: 8) {
            JadeIcon(name: icon, size: 15, style: .duoJade, useSemanticMaterial: true)
                .frame(width: 18)
            Text(controller.text(key))
                .font(JadeTypography.caption)
                .foregroundStyle(JadePalette.ink)
            Spacer(minLength: 0)
        }
    }

    private func chooseLocalBundleForValidation() {
        guard !controller.automated else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.treatsFilePackagesAsDirectories = true
        panel.message = controller.text("settings.plugins.localValidator.panelPrompt")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task { @MainActor in
            installFeedbackMessage = nil
            installReview = await controller.reviewExternalPluginBundle(at: url)
        }
    }

    private func describeIssue(_ issue: PluginPackageIssue) -> String {
        switch issue {
        case .notADirectory: controller.text("settings.plugins.issue.notDirectory")
        case .invalidExtension(let ext):
            String(format: controller.text("settings.plugins.issue.invalidExtension"), ext)
        case .symlinkRejected(let name):
            String(format: controller.text("settings.plugins.issue.symlink"), name)
        case .missingManifest: controller.text("settings.plugins.issue.missingManifest")
        case .manifestTooLarge: controller.text("settings.plugins.issue.manifestTooLarge")
        case .manifestDecodeFailed: controller.text("settings.plugins.issue.manifestDecode")
        case .manifestValidationFailed: controller.text("settings.plugins.issue.manifestFields")
        case .reservedBuiltInTierRejected: controller.text("settings.plugins.issue.reservedTier")
        case .incompatibleKernelVersion(let req, let cur):
            String(format: controller.text("settings.plugins.issue.incompatibleKernel"), req.description, cur.description)
        case .disallowedCapabilities(let caps):
            String(
                format: controller.text("settings.plugins.issue.disallowedCapabilities"),
                caps.map(\.rawValue).sorted().joined(separator: ", ")
            )
        case .missingEntryPoint(let entry):
            String(format: controller.text("settings.plugins.issue.missingEntry"), entry)
        }
    }

    private func islandScenarioLabel(_ scenario: IslandScenarioPreset) -> String {
        switch scenario {
        case .minimalFocus: controller.text("settings.island.scenario.minimalFocus")
        case .warmJade: controller.text("settings.island.scenario.warmJade")
        case .powerCollector: controller.text("settings.island.scenario.powerCollector")
        }
    }

    private func islandScenarioOptionLabel(_ scenario: IslandScenarioPreset?) -> String {
        if let scenario {
            return islandScenarioLabel(scenario)
        }
        return controller.text("settings.plugins.customProfile.islandUnchanged")
    }

    private var effectiveSnapshots: [PluginSnapshot] {
        if !controller.pluginSnapshots.isEmpty {
            return controller.pluginSnapshots
        }
        let plugins: [any WeavePlugin] = [
            controller.deskPlugin,
            controller.clipboardPlugin,
            controller.capturePlugin,
            controller.flowPlugin,
            controller.archiveConvertPlugin
        ]
        return plugins.map { plugin in
            let enabled = controller.isPluginEnabled(plugin.manifest.id)
            return PluginSnapshot(
                manifest: plugin.manifest,
                state: enabled ? .active : .disabled,
                contributionPoints: [],
                grantedCapabilities: enabled ? plugin.manifest.requiredCapabilities : [],
                optionalGrantedCapabilities: enabled ? plugin.manifest.optionalCapabilities : [],
                shortcutDescriptors: (plugin as? any ShortcutContributing)?.shortcutDescriptors ?? [],
                settingsDescriptor: (plugin as? any SettingsContributing)?.settingsDescriptor
            )
        }
    }
}
