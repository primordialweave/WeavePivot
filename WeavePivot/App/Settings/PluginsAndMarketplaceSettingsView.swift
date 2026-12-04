import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Microkernel Plugins control center with Installed management, local `.weaveplugin` offline validator,
/// and reserved offline-first Discover Marketplace section (`ADR-016`, `ADR-022`).
struct PluginsAndMarketplaceSettingsView: View {
    let controller: ApplicationController
    let onOpenPluginSettings: (String) -> Void

    @State private var selectedSegment: Int = 0
    @State private var localValidatorExpanded = false
    @State private var installReview: ExternalPluginInstallReview?
    @State private var installFeedbackMessage: String?
    @State private var catalogFeedbackMessage: String?
    @State private var trustedKeyIDDraft: String = ""
    @State private var trustedKeyLabelDraft: String = ""
    @State private var trustedKeyBase64Draft: String = ""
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
                    if manifest.declaresNetworkCapability {
                        JadeTagPill(
                            title: controller.text("settings.plugin.network.status.offline"),
                            icon: .globe,
                            material: .amberHoney,
                            emphasis: .soft
                        )
                    } else {
                        JadeTagPill(
                            title: controller.text("settings.privacy.offlineOnlyBadge"),
                            icon: .shield,
                            material: .imperialEmerald,
                            emphasis: .soft
                        )
                    }
                }
            }

            if let match = review.catalogMatch {
                HStack(spacing: 8) {
                    switch match {
                    case .verifiedMatch(_, let catalogID, let digest):
                        JadeTagPill(
                            title: "\(controller.text("settings.plugins.catalog.matchVerified")) · \(catalogID)",
                            icon: .checkCircle,
                            material: .imperialEmerald,
                            emphasis: .soft
                        )
                        Text(verbatim: String(digest.prefix(16)))
                            .font(JadeTypography.code)
                            .foregroundStyle(JadePalette.muted)
                    case .digestMismatch(_, _, _, let actual):
                        JadeTagPill(
                            title: controller.text("settings.plugins.catalog.matchMismatch"),
                            icon: .errorCircle,
                            material: .cinnabarRed,
                            emphasis: .soft
                        )
                        Text(verbatim: String(actual.prefix(16)))
                            .font(JadeTypography.code)
                            .foregroundStyle(JadePalette.muted)
                    case .unlisted(let digest):
                        JadeTagPill(
                            title: controller.text("settings.plugins.catalog.matchUnlisted"),
                            icon: .info,
                            material: .celadonJade,
                            emphasis: .soft
                        )
                        Text(verbatim: String(digest.prefix(16)))
                            .font(JadeTypography.code)
                            .foregroundStyle(JadePalette.muted)
                    }
                    Spacer(minLength: 0)
                }
            }

            if let diff = review.capabilityDiff, review.canInstall {
                VStack(alignment: .leading, spacing: 6) {
                    Text(controller.text("settings.plugins.capabilityDiff.title"))
                        .font(JadeTypography.captionMedium)
                        .foregroundStyle(JadePalette.ink)
                    let added = diff.addedRequired.union(diff.addedOptional).sorted { $0.rawValue < $1.rawValue }
                    if !added.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(controller.text("settings.plugins.capabilityDiff.added"))
                                .font(JadeTypography.micro)
                                .foregroundStyle(JadePalette.muted)
                            LazyVGrid(
                                columns: [GridItem(.adaptive(minimum: 120), alignment: .leading)],
                                alignment: .leading,
                                spacing: 6
                            ) {
                                ForEach(added) { cap in
                                    JadeTagPill(
                                        title: controller.text(cap.localizationKey),
                                        material: .amberHoney,
                                        emphasis: .soft
                                    )
                                }
                            }
                        }
                    }
                    let addedDomains = diff.addedNetworkDomains.sorted()
                    if !addedDomains.isEmpty || diff.addedLocalhostAccess || diff.addedCustomEndpointsAccess {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(controller.text("settings.plugins.capabilityDiff.addedDomains"))
                                .font(JadeTypography.micro)
                                .foregroundStyle(JadePalette.muted)
                            LazyVGrid(
                                columns: [GridItem(.adaptive(minimum: 140), alignment: .leading)],
                                alignment: .leading,
                                spacing: 6
                            ) {
                                ForEach(addedDomains, id: \.self) { host in
                                    JadeTagPill(
                                        title: host,
                                        icon: .globe,
                                        material: .amberHoney,
                                        emphasis: .soft
                                    )
                                }
                                if diff.addedLocalhostAccess {
                                    JadeTagPill(
                                        title: controller.text("settings.plugin.network.allowLocalhost"),
                                        icon: .globe,
                                        material: .amberHoney,
                                        emphasis: .soft
                                    )
                                }
                                if diff.addedCustomEndpointsAccess {
                                    JadeTagPill(
                                        title: controller.text("settings.plugin.network.customEndpoints"),
                                        icon: .globe,
                                        material: .amberHoney,
                                        emphasis: .soft
                                    )
                                }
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
                        controller.text("settings.plugins.catalog.importSigned"),
                        icon: .importFile,
                        selected: true,
                        emphasis: .soft,
                        height: 34,
                        horizontalPadding: 13
                    ) {
                        chooseSignedCatalogFile()
                    }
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

                if let catalogFeedbackMessage {
                    Text(catalogFeedbackMessage)
                        .font(JadeTypography.caption)
                        .foregroundStyle(JadePalette.secondaryInk)
                }
            }
            .padding(14)
            .jadeSurface(.card, radius: 16)

            // Trusted Ed25519 Catalog Signing Keys (Offline)
            VStack(alignment: .leading, spacing: 10) {
                JadeSectionHeader(controller.text("settings.plugins.catalog.trustedKeysSection"), showsRule: true)
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(controller.trustedCatalogKeys) { key in
                        HStack(spacing: 8) {
                            JadeIcon(name: .permissionKey, size: 14, style: .duoJade, active: true)
                            Text(verbatim: key.id)
                                .font(JadeTypography.code)
                                .lineLimit(1)
                            if !key.label.isEmpty {
                                JadeTagPill(title: key.label, material: .celadonJade, emphasis: .soft)
                            }
                            Spacer(minLength: 8)
                            JadeIconButton(
                                icon: .trash,
                                title: controller.text("settings.plugins.catalog.removeKey"),
                                size: .small
                            ) {
                                Task { try? await controller.removeTrustedCatalogKey(id: key.id) }
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .jadeSurface(.inset, radius: 9)
                    }
                    HStack(spacing: 8) {
                        JadeTextField(
                            placeholder: controller.text("settings.plugins.catalog.keyIDPlaceholder"),
                            text: $trustedKeyIDDraft,
                            monospaced: true,
                            height: 32
                        )
                        .frame(maxWidth: 140)
                        JadeTextField(
                            placeholder: controller.text("settings.plugins.catalog.keyBase64Placeholder"),
                            text: $trustedKeyBase64Draft,
                            monospaced: true,
                            height: 32
                        )
                        .frame(maxWidth: 230)
                        JadePill(
                            controller.text("settings.plugins.catalog.addKey"),
                            icon: .plus,
                            emphasis: .soft,
                            height: 30,
                            horizontalPadding: 10
                        ) {
                            let id = trustedKeyIDDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                            let b64 = trustedKeyBase64Draft.trimmingCharacters(in: .whitespacesAndNewlines)
                            let label = trustedKeyLabelDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !id.isEmpty, !b64.isEmpty else { return }
                            Task { @MainActor in
                                do {
                                    try await controller.addTrustedCatalogKey(
                                        PluginCatalogTrustedKey(id: id, label: label.isEmpty ? id : label, publicKeyBase64: b64)
                                    )
                                    trustedKeyIDDraft = ""
                                    trustedKeyLabelDraft = ""
                                    trustedKeyBase64Draft = ""
                                    catalogFeedbackMessage = controller.text("settings.plugins.catalog.keyAdded")
                                } catch {
                                    catalogFeedbackMessage = error.localizedDescription
                                }
                            }
                        }
                        .disabled(
                            trustedKeyIDDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                || trustedKeyBase64Draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        )
                        Spacer(minLength: 0)
                    }
                }
                .padding(14)
                .jadeSurface(.card, radius: 16)
            }

            // Verified Offline Signed Catalogs
            if !controller.verifiedPluginCatalogs.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    JadeSectionHeader(controller.text("settings.plugins.catalog.verifiedSection"), showsRule: true)
                    ForEach(controller.verifiedPluginCatalogs) { catalog in
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 8) {
                                JadeIcon(name: .shield, size: 16, style: .duoJade, active: true)
                                Text(catalog.title)
                                    .font(JadeTypography.label)
                                JadeTagPill(
                                    title: "\(controller.text("settings.plugins.catalog.ed25519Verified")) · \(catalog.signingKeyID)",
                                    icon: .checkCircle,
                                    material: .imperialEmerald,
                                    emphasis: .soft
                                )
                                Spacer(minLength: 8)
                                JadeIconButton(
                                    icon: .trash,
                                    title: controller.text("settings.plugins.catalog.removeCatalog"),
                                    size: .small
                                ) {
                                    Task { try? await controller.removeVerifiedPluginCatalog(id: catalog.id) }
                                }
                            }
                            ForEach(catalog.entries) { entry in
                                HStack(spacing: 8) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        HStack(spacing: 6) {
                                            Text(entry.displayName)
                                                .font(JadeTypography.label)
                                            Text("v\(entry.version)")
                                                .font(JadeTypography.micro)
                                                .foregroundStyle(JadePalette.muted)
                                            JadeTagPill(
                                                title: controller.text(entry.trustTier.localizationKey),
                                                material: entry.trustTier == .officialCurated ? .imperialEmerald : .blueWater,
                                                emphasis: .soft
                                            )
                                            if !entry.networkDomains.isEmpty {
                                                JadeTagPill(
                                                    title: entry.networkDomains.joined(separator: ", "),
                                                    icon: .globe,
                                                    material: .amberHoney,
                                                    emphasis: .soft
                                                )
                                            }
                                        }
                                        Text(verbatim: "\(entry.pluginID) · sha256:\(String(entry.bundleSHA256.prefix(16)))")
                                            .font(JadeTypography.code)
                                            .foregroundStyle(JadePalette.muted)
                                            .lineLimit(1)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .jadeSurface(.inset, radius: 10)
                            }
                        }
                        .padding(14)
                        .jadeSurface(.card, radius: 16)
                    }
                }
            }
        }
    }

    private func chooseSignedCatalogFile() {
        guard !controller.automated else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task { @MainActor in
            do {
                let verified = try await controller.importSignedPluginCatalog(from: url)
                catalogFeedbackMessage = "\(controller.text("settings.plugins.catalog.importSuccess")): \(verified.title)"
            } catch {
                catalogFeedbackMessage = "\(controller.text("settings.plugins.catalog.importFailed")): \(error.localizedDescription)"
            }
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
