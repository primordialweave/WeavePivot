import Foundation

/// V0.1 Built-in Weave Desk Plugin (`DESK-01`, `DESK-02`, ADR-016).
public final class DeskPlugin: @unchecked Sendable,
    WeavePlugin,
    IslandPanelContributing,
    HubSidebarContributing,
    QuickCommandContributing
{
    public static let pluginID = "builtin.desk"

    public let manifest: PluginManifest
    public let acceptedDropTypeIdentifiers = ["public.file-url", "public.utf8-plain-text", "public.png"]
    public let sidebarItem = HubSidebarDescriptor(
        id: "desk",
        titleKey: "island.action.desk",
        iconName: WeaveSystemIcon.fileFolder.preferredSymbolName,
        order: 5
    )
    public let quickCommands = [
        QuickCommandDescriptor(
            id: "desk.openHub",
            titleKey: "island.command.openHub",
            iconSystemName: WeaveSystemIcon.fileFolder.preferredSymbolName
        )
    ]

    public let store: DeskStore
    private var activeContext: PluginContext?

    public init(store: DeskStore) {
        self.store = store
        self.manifest = PluginManifest(
            id: Self.pluginID,
            displayNameKey: "island.action.desk",
            version: "0.1.0",
            minKernelVersion: "0.1.0",
            tier: .builtInCore,
            requiredCapabilities: [.assetStoreReadWrite, .externalFileBookmark, .pasteboardWrite],
            canDisable: false
        )
    }

    public func activate(context: PluginContext) async throws {
        guard context.hasCapability(.assetStoreReadWrite),
              context.hasCapability(.externalFileBookmark) else {
            return
        }
        activeContext = context
        await MainActor.run {
            store.observeTasks()
        }
        await store.reload()
    }

    public func deactivate() async {
        activeContext = nil
        await MainActor.run {
            store.stopObservingTasks()
        }
    }

    public var isActivated: Bool { activeContext != nil }
}
