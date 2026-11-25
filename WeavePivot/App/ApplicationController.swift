import AppKit
import Observation

/// Composition/lifecycle root connecting Shell, `PluginRegistry`, `WeaveKernel/StageHosts`, and V0.1 plugins.
@MainActor
@Observable
final class ApplicationController: NSObject {
    /// The only property the SwiftUI shell views observe for shell lifecycle & language.
    private(set) var state = ShellState()
    let automated: Bool
    @ObservationIgnored var exitCode: Int32 = 0
    @ObservationIgnored let pluginRegistry = PluginRegistry()
    @ObservationIgnored let taskEngine = TaskEngine()
    @ObservationIgnored lazy var windows = ShellWindowController(controller: self)
    @ObservationIgnored lazy var menus = ShellMenuController(controller: self)

    @ObservationIgnored lazy var clipboardStore: ClipboardStore = {
        do {
            if automated {
                let isolatedBoard = NSPasteboard(
                    name: NSPasteboard.Name("com.willxue.pw.weavepivot.smoke.\(ProcessInfo.processInfo.processIdentifier)")
                )
                return try ClipboardStore.makeDefault(memoryOnly: true, board: isolatedBoard)
            }
            return try ClipboardStore.makeDefault(memoryOnly: false, board: .general)
        } catch {
            let blobStore = try! ManagedBlobStore(mode: .memoryOnly)
            let repo = try! SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobStore)
            let isolated = NSPasteboard(
                name: NSPasteboard.Name("com.willxue.pw.weavepivot.fallback.\(ProcessInfo.processInfo.processIdentifier)")
            )
            return ClipboardStore(repository: repo, broker: PasteboardBroker(board: isolated))
        }
    }()

    @ObservationIgnored lazy var deskStore = DeskStore(
        repository: clipboardStore.repository,
        taskEngine: taskEngine,
        localize: { [weak self] key in self?.text(key) ?? key }
    )

    @ObservationIgnored lazy var captureCoordinator: CaptureCoordinator = {
        if automated {
            let noOp = NoOpAutomatedCaptureBroker()
            return CaptureCoordinator(
                repository: clipboardStore.repository,
                permissionProvider: noOp,
                capturer: noOp,
                localize: { [weak self] key in self?.text(key) ?? key }
            )
        }
        return CaptureCoordinator(
            repository: clipboardStore.repository,
            permissionProvider: SystemScreenCapturePermissionProvider(),
            capturer: SystemScreenCaptureBroker(),
            localize: { [weak self] key in self?.text(key) ?? key }
        )
    }()

    @ObservationIgnored lazy var clipboardPlugin = ClipboardPlugin(
        store: clipboardStore,
        liveMonitoring: !automated
    )
    @ObservationIgnored lazy var deskPlugin = DeskPlugin(store: deskStore)
    @ObservationIgnored lazy var capturePlugin = CapturePlugin(coordinator: captureCoordinator)
    @ObservationIgnored private var taskStreamObserver: Task<Void, Never>?

    @ObservationIgnored lazy var islandHost = IslandStageHost(
        localize: { [weak self] key in self?.text(key) ?? key },
        onOpenHub: { [weak self] in self?.apply(.openHub) },
        onOpenSettings: { [weak self] in self?.apply(.openSettings) },
        onShortcutAction: { [weak self] action in
            guard let self else { return }
            switch action {
            case .openHub:
                self.apply(.openHub)
            case .captureRegion:
                self.captureRegion(nil)
            case .toggleIsland, .showClipboard, .toggleMist:
                break
            }
        },
        onFilesCollected: { [weak self] urls in
            guard let self else { return }
            Task { @MainActor in
                _ = await self.deskStore.ingestDroppedURLs(urls)
                await self.clipboardStore.reload()
            }
        },
        onSearchHitExecuted: { [weak self] hit in
            guard let self else { return }
            if hit.group == .clipboard || hit.group == .desk {
                Task { @MainActor in
                    _ = await self.clipboardStore.copyBackByID(hit.id)
                }
            }
        },
        onToggleMistRequested: { [weak self] enabled in
            self?.setMistEnabled(enabled)
        }
    )

    init(automated: Bool) { self.automated = automated; super.init() }

    func text(_ key: String) -> String { ShellL10n.text(key, language: state.language) }

    func launch() {
        menus.install()
        wirePluginCallbacks()
        startObservingTaskEngine()
        islandHost.install(liveMonitoring: !automated)
        Task { @MainActor [weak self] in
            await self?.activateCorePlugins()
        }
    }

    func activateCorePlugins() async {
        for plugin in [deskPlugin as any WeavePlugin, clipboardPlugin, capturePlugin] {
            do {
                try await pluginRegistry.register(plugin)
            } catch PluginRegistryError.duplicatePluginID {
                // Already registered.
            } catch {
                // Single plugin registration failure never breaks shell startup.
            }
        }
        _ = await pluginRegistry.activateAllEnabled()
    }

    func deactivatePluginsForTeardown() async {
        await pluginRegistry.deactivateAll()
    }

    func setMistEnabled(_ enabled: Bool) {
        clipboardStore.setMistEnabled(enabled)
        deskStore.setMistEnabled(enabled)
        islandHost.setMistEnabled(enabled)
    }

    func apply(_ action: ShellAction) {
        for effect in state.apply(action) {
            switch effect {
            case .showHub: windows.showHub(activate: !automated)
            case .showSettings: windows.showSettings(activate: !automated)
            case .closeHub: windows.closeHub()
            case .closeSettings: windows.closeSettings()
            case .relabel:
                menus.relabel()
                windows.relabel()
                islandHost.relabel()
            case .terminate:
                cleanUp()
                // The smoke owner must record its result before stopping the run loop.
                if !automated { NSApp.terminate(nil) }
            }
        }
    }

    @objc func toggleIsland(_ sender: Any?) { islandHost.toggleFromUserAction() }
    @objc func captureRegion(_ sender: Any?) {
        guard !automated else { return }
        _ = captureCoordinator.beginInteractiveCapture()
    }
    @objc func openHub(_ sender: Any?) { apply(.openHub) }
    @objc func openSettings(_ sender: Any?) { apply(.openSettings) }
    @objc func quit(_ sender: Any?) { apply(.quit) }

    func cleanUp() {
        taskStreamObserver?.cancel()
        taskStreamObserver = nil
        captureCoordinator.shutDown()
        clipboardStore.stopMonitoring()
        deskStore.stopObservingTasks()
        islandHost.shutDown()
        windows.shutDown()
        menus.uninstall()
        Task { [pluginRegistry] in
            await pluginRegistry.deactivateAll()
        }
    }

    func finishAutomation() { if automated { stopRunLoop() } }

    private func startObservingTaskEngine() {
        guard taskStreamObserver == nil else { return }
        let stream = taskEngine.snapshots()
        taskStreamObserver = Task { @MainActor [weak self] in
            for await records in stream {
                guard !Task.isCancelled, let self else { break }
                let active = records.filter { !$0.state.isTerminal }.count
                self.islandHost.setActiveTaskCount(active)
            }
        }
    }

    private func wirePluginCallbacks() {
        clipboardStore.onSearchCatalogUpdated = { [weak self] items in
            self?.islandHost.registerSearchItems(items)
        }
        clipboardStore.onWingClaimChanged = { [weak self] claim in
            guard let self else { return }
            if let claim {
                self.islandHost.submitWingClaim(claim)
            } else {
                self.islandHost.withdrawWingClaims(forPluginID: ClipboardPlugin.pluginID)
            }
        }
        clipboardStore.onDeliberateCollect = { [weak self] summary in
            guard let self else { return }
            Task { @MainActor in
                await self.deskStore.reload()
            }
            self.islandHost.triggerDeliberateCollect(summary: summary, sourcePoint: nil, sourceScreenID: nil)
        }
        clipboardStore.onRepositoryChanged = { [weak self] repo in
            guard let self else { return }
            self.captureCoordinator.replaceRepository(repo)
            Task { @MainActor in
                await self.deskStore.replaceRepository(repo)
            }
        }
        captureCoordinator.onAssetCollected = { [weak self] asset in
            guard let self else { return }
            Task { @MainActor in
                await self.deskStore.reload()
            }
            self.islandHost.triggerDeliberateCollect(
                summary: asset.defaultDisplayTitle,
                sourcePoint: nil,
                sourceScreenID: nil
            )
        }
    }

    private func stopRunLoop() {
        NSApp.stop(nil)
        if let wake = NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [],
                                         timestamp: 0, windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0) {
            NSApp.postEvent(wake, atStart: false)
        }
    }
}
