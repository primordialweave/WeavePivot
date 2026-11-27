import Foundation

/// V0.1 Built-in Clipboard History & Phrases Plugin (CLIP-01..03, ADR-016).
/// Implements `WeavePlugin` + IslandWing / IslandPanel / HubSidebar / QuickCommand contributions
/// with strict zero-cost teardown upon deactivation.
public final class ClipboardPlugin: @unchecked Sendable,
    WeavePlugin,
    IslandWingContributing,
    IslandPanelContributing,
    HubSidebarContributing,
    QuickCommandContributing
{
    public static let pluginID = "builtin.clipboard"

    public let manifest: PluginManifest
    public let islandWingSlotID = "clipboard.wing"
    public let acceptedDropTypeIdentifiers = ["public.file-url", "public.utf8-plain-text", "public.url"]
    public let sidebarItem = HubSidebarDescriptor(
        id: "clipboard",
        titleKey: "island.action.clipboard",
        iconName: WeaveSystemIcon.clipboardHistory.preferredSymbolName,
        order: 10
    )
    public let quickCommands = [
        QuickCommandDescriptor(
            id: "clipboard.showHistory",
            titleKey: "shortcut.action.showClipboard",
            iconSystemName: WeaveSystemIcon.clipboardHistory.preferredSymbolName
        ),
        QuickCommandDescriptor(
            id: "clipboard.toggleMist",
            titleKey: "shortcut.action.toggleMist",
            iconSystemName: WeaveSystemIcon.archiveEncrypted.preferredSymbolName
        )
    ]

    public let store: ClipboardStore
    public let liveMonitoring: Bool
    private var activeContext: PluginContext?

    public init(store: ClipboardStore, liveMonitoring: Bool) {
        self.store = store
        self.liveMonitoring = liveMonitoring
        self.manifest = PluginManifest(
            id: Self.pluginID,
            displayNameKey: "island.action.clipboard",
            version: "1.0.0",
            minKernelVersion: "0.1.0",
            tier: .builtInCore,
            requiredCapabilities: [.pasteboardObserve, .pasteboardWrite, .assetStoreReadWrite, .localVision],
            canDisable: true
        )
    }

    public func activate(context: PluginContext) async throws {
        guard context.hasCapability(.assetStoreReadWrite),
              context.hasCapability(.pasteboardObserve),
              context.hasCapability(.pasteboardWrite) else {
            return
        }
        activeContext = context
        _ = try? await store.repository.reconcileOrphanedBlobs()
        await store.reload()
        if liveMonitoring {
            await MainActor.run {
                store.startMonitoring()
            }
        }
    }

    public func deactivate() async {
        activeContext = nil
        await MainActor.run {
            store.stopMonitoring()
            store.onWingClaimChanged?(nil)
        }
    }

    public var isActivated: Bool { activeContext != nil }
}
