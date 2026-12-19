import Foundation
import Observation
import UniformTypeIdentifiers
import WeavePluginKit
import WeaveKernelCore

/// Focused `@Observable` UI state domain for plugin lifecycle snapshots, enablement, workspace profiles,
/// external marketplace catalogs, permission audits, dynamic contributions, and revision counters (`Stage 3 Wave 1B`).
/// Strictly uses `WeavePluginKit` / `WeaveKernelCore` abstractions with zero `Plugins/*` concrete imports (`BKD-08`).
@MainActor
@Observable
final class PluginEcosystemState {
    var disabledPluginIDs: Set<String> = []
    var pluginSnapshots: [PluginSnapshot] = []
    var activePluginSettingsDescriptors: [PluginSettingsDescriptor] = []
    var permissionAuditEntries: [OSPermissionAuditEntry] = []
    var pluginSettingsRevision: UInt64 = 0
    var pluginNetworkRevision: UInt64 = 0
    var pluginSecretRevision: UInt64 = 0
    var pluginAutoRefreshRevision: UInt64 = 0
    var activeWorkspaceProfile: WorkspaceProfile?
    var isSafeModeActive: Bool = false
    var customWorkspaceProfiles: [CustomWorkspaceProfile] = []
    var activeCustomProfileID: UUID?
    var installedExternalPlugins: [InstalledExternalPluginRecord] = []
    var verifiedPluginCatalogs: [VerifiedPluginCatalog] = []
    var trustedCatalogKeys: [PluginCatalogTrustedKey] = []
    var activeDeclarativeHubTabs: [(pluginID: String, descriptor: HubSidebarDescriptor)] = []
    var activeToolboxTools: [PluginToolboxToolDescriptor] = []
    var activeMenuBarItems: [PluginMenuBarItemDescriptor] = []
    var activeControlCenterControls: [ControlCenterControlDescriptor] = []
    var controlCenterPreferences: ControlCenterPreferences = .defaults
    var pinnedMenuBarPluginIDs: Set<String> = []
    var pinnedPluginMenus: [PinnedPluginMenu] = []
    var uninstallingPluginIDs: Set<String> = []
    var activeClipboardPolicies: [PluginClipboardPolicyContribution] = []
    var deskPluginSuggestions: [PluginContextSuggestion] = []
    var toolboxPluginSuggestions: [PluginContextSuggestion] = []
    var workspacePluginSearchResults: [PluginSearchResult] = []
    var activeDeskContextCache: [(pluginID: String, descriptor: DeskContextActionDescriptor)] = []
    var activeAssetTransformCache: [PluginAssetTransformDescriptor] = []

    func isPluginEnabled(_ pluginID: String) -> Bool {
        if pluginID == BuiltInPluginID.desk { return true }
        return !disabledPluginIDs.contains(pluginID)
    }

    func isPluginPinnedToMenuBar(_ pluginID: String) -> Bool {
        pinnedMenuBarPluginIDs.contains(pluginID)
    }

    func canPinPluginToMenuBar(_ pluginID: String) -> Bool {
        guard !isSafeModeActive, isPluginEnabled(pluginID), !uninstallingPluginIDs.contains(pluginID) else {
            return false
        }
        return pluginSnapshots.contains {
            $0.id == pluginID && $0.supportsMenuBarPin && !$0.state.isQuarantined
        }
    }

    func isExternalPluginInstalled(_ pluginID: String) -> Bool {
        installedExternalPlugins.contains { $0.pluginID == pluginID }
    }

    func deskContextActions(for asset: WeaveAsset) -> [(pluginID: String, descriptor: DeskContextActionDescriptor)] {
        let type = asset.kind.primaryUTType
        return activeDeskContextCache.filter { $0.descriptor.supports(type) }
    }

    func pluginTransforms(for asset: WeaveAsset) -> [PluginAssetTransformDescriptor] {
        activeAssetTransformCache.filter { $0.matches(kind: asset.kind) }
    }

    func pluginSettingsDescriptor(for snapshot: PluginSnapshot) -> PluginSettingsDescriptor? {
        let pluginID = snapshot.id
        guard isPluginEnabled(pluginID) else { return nil }
        guard snapshot.state != .disabled, !snapshot.state.isQuarantined,
              !isSafeModeActive || !snapshot.manifest.canDisable else { return nil }
        if let descriptor = snapshot.settingsDescriptor, descriptor.pluginID == pluginID {
            return descriptor
        }
        guard snapshot.supportsMenuBarPin
                || isPluginPinnedToMenuBar(pluginID)
                || snapshot.manifest.declaresNetworkCapability else {
            return nil
        }
        return PluginSettingsDescriptor(
            pluginID: pluginID,
            titleKey: snapshot.manifest.displayNameKey,
            iconName: snapshot.manifest.iconName ?? "plugins",
            order: 90,
            presentation: .declarative(PluginSettingsSchema(sections: []))
        )
    }
}
