import AppKit
import EventKit
import ImageIO
import Observation
import os
import SwiftUI
import UniformTypeIdentifiers

struct AppBuildInfo {
    let version: String?
    let buildNumber: String?
    let minimumSystemVersion: String?

    init(bundle: Bundle = .main) {
        let info = bundle.infoDictionary
        version = info?["CFBundleShortVersionString"] as? String
        buildNumber = info?["CFBundleVersion"] as? String
        minimumSystemVersion = info?["LSMinimumSystemVersion"] as? String
    }
}

struct ApplicationStorageConfiguration {
    var persistentURLs: (database: URL, blobs: URL)?
    var enablePersistentBootstrapInAutomatedMode: Bool
    var initialClipboardPersistenceOverride: Bool?
    var openHooks: SQLiteAssetRepository.OpenHooks?
    var pasteboard: NSPasteboard?

    init(
        persistentURLs: (database: URL, blobs: URL)? = nil,
        enablePersistentBootstrapInAutomatedMode: Bool = false,
        initialClipboardPersistenceOverride: Bool? = nil,
        openHooks: SQLiteAssetRepository.OpenHooks? = nil,
        pasteboard: NSPasteboard? = nil
    ) {
        self.persistentURLs = persistentURLs
        self.enablePersistentBootstrapInAutomatedMode = enablePersistentBootstrapInAutomatedMode
        self.initialClipboardPersistenceOverride = initialClipboardPersistenceOverride
        self.openHooks = openHooks
        self.pasteboard = pasteboard
    }
}

/// Composition/lifecycle root connecting Shell, `PluginRegistry`, `WeaveKernel/StageHosts`, and V0.1 plugins.
@MainActor
@Observable
final class ApplicationController: NSObject {
    /// The only property the SwiftUI shell views observe for shell lifecycle & language.
    var state = ShellState()
    var disabledPluginIDs: Set<String> = []
    var pluginSnapshots: [PluginSnapshot] = []
    var activePluginSettingsDescriptors: [PluginSettingsDescriptor] = []
    var permissionAuditEntries: [OSPermissionAuditEntry] = []
    var currentUserSettings: UserSettings = .defaults
    var pluginSettingsRevision: UInt64 = 0
    var pluginNetworkRevision: UInt64 = 0
    var pluginSecretRevision: UInt64 = 0
    var developerModeEnabled: Bool = false
    var systemIsDark: Bool = false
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
    var pinnedMenuBarPluginIDs: Set<String> = []
    var pinnedPluginMenus: [PinnedPluginMenu] = []
    var uninstallingPluginIDs: Set<String> = []
    @ObservationIgnored var pinnedMenuRefreshGeneration: UInt64 = 0
    @ObservationIgnored var pluginEcosystemConfiguration: Task<Void, Never>?
    var activeClipboardPolicies: [PluginClipboardPolicyContribution] = []
    var deskPluginSuggestions: [PluginContextSuggestion] = []
    var toolboxPluginSuggestions: [PluginContextSuggestion] = []
    var workspacePluginSearchResults: [PluginSearchResult] = []
    @ObservationIgnored var workspacePluginSearchQuery = ""
    @ObservationIgnored var workspacePluginSearchGeneration: UInt64 = 0
    var activeDeskContextCache: [(pluginID: String, descriptor: DeskContextActionDescriptor)] = []
    var activeAssetTransformCache: [PluginAssetTransformDescriptor] = []
    var selectedDynamicPluginTabID: String?

    var appearancePreferences: AppearancePreferences {
        currentUserSettings.appearance
    }

    var resolvedColorScheme: ColorScheme {
        appearancePreferences.themeMode.resolvedColorScheme(
            systemScheme: systemIsDark ? .dark : .light
        )
    }

    static let developerModeDefaultsKey = "WeavePivot.DeveloperMode"

    var showsDesignSystemSettings: Bool {
        #if DEBUG || WEAVE_DEV_UI
        return true
        #else
        return false
        #endif
    }

    func toggleDeveloperMode() {
        guard !automated else { return }
        developerModeEnabled.toggle()
        UserDefaults.standard.set(developerModeEnabled, forKey: Self.developerModeDefaultsKey)
    }
    var accentMaterial: JadeMaterial = .imperialEmerald
    var isStorageDegraded = false
    var storageDegradedReason: String?
    var selectedHubTab: ShellHubSidebarTab = .desk {
        didSet {
            guard selectedHubTab != oldValue, selectedHubTab != .settings else { return }
            let raw = selectedHubTab.rawValue
            if settingsStore.current.lastActiveHubTabRawValue != raw {
                _ = try? settingsStore.update { prefs in
                    prefs.lastActiveHubTabRawValue = raw
                }
            }
        }
    }
    var launchAtLoginState: LaunchAtLoginState = .disabled
    var managedStorageBytes: Int64 = 0
    var requestedCaptureSelectionID: UUID?
    var requestedSettingsDestination: SettingsDestination?
    var flowWorkspaceMode: FlowWorkspaceMode = .studio
    let appBuildInfo: AppBuildInfo
    private(set) var isCopyingDiagnostics = false
    let automated: Bool
    let storageConfiguration: ApplicationStorageConfiguration?

    var allowsPersistentStorage: Bool {
        !automated || storageConfiguration?.enablePersistentBootstrapInAutomatedMode == true
    }

    var resolvedPersistentStorageURLs: (database: URL, blobs: URL) {
        storageConfiguration?.persistentURLs ?? ClipboardStore.defaultStorageURLs()
    }
    @ObservationIgnored lazy var launchAtLoginController: any LaunchAtLoginControlling =
        automated ? InMemoryLaunchAtLoginController() : SystemLaunchAtLoginController()
    @ObservationIgnored var exitCode: Int32 = 0
    @ObservationIgnored lazy var pluginRegistry = PluginRegistry()
    @ObservationIgnored let kernelEventBus = KernelEventBus()
    @ObservationIgnored let assetWindows = AssetWindowController()
    @ObservationIgnored let pluginLocalizer = PluginLocalizer()
    @ObservationIgnored lazy var pluginDataStore = PluginDataStore(
        mode: automated ? .ephemeral : .persistent(rootDirectoryURL: PluginDataStore.defaultRootDirectoryURL())
    )
    @ObservationIgnored lazy var pluginSecretStore = PluginSecretStore(
        mode: automated ? .ephemeral : .keychain(servicePrefix: PluginSecretStore.defaultServicePrefix)
    )
    @ObservationIgnored lazy var pluginNetworkGateway = PluginNetworkGateway(
        secretStore: pluginSecretStore
    )
    @ObservationIgnored lazy var pluginCatalogStore = PluginCatalogStore(
        mode: automated ? .ephemeral : .persistent(directoryURL: PluginCatalogStore.defaultDirectoryURL())
    )
    @ObservationIgnored lazy var deepLinkRouter = PluginDeepLinkRouter(registry: pluginRegistry)
    @ObservationIgnored lazy var externalPluginManager = ExternalPluginManager(
        mode: automated ? .ephemeral : .persistent(directoryURL: ExternalPluginManager.defaultDirectoryURL()),
        registry: pluginRegistry,
        settingsStore: pluginSettingsStore,
        dataStore: pluginDataStore,
        secretStore: pluginSecretStore,
        networkGateway: pluginNetworkGateway,
        catalogStore: pluginCatalogStore
    )
    @ObservationIgnored var completedFeedbackTaskIDs: Set<UUID> = []
    @ObservationIgnored var pluginIntentGeneration: UInt64 = 0
    @ObservationIgnored var pendingPluginNetworkAuthSyncTask: Task<Void, Never>?
    @ObservationIgnored var hasCleanedUpSync = false
    @ObservationIgnored var asyncCleanupTask: Task<Void, Never>?
    @ObservationIgnored var mistDragCleanupTask: Task<Void, Never>?
    @ObservationIgnored var storageBootstrapGeneration: UInt64 = 0
    @ObservationIgnored var storageBootstrapTask: Task<Void, Never>?
    @ObservationIgnored var unmergedBootstrapRepositories: [SQLiteAssetRepository] = []
    @ObservationIgnored var settingsApplyGeneration: UInt64 = 0
    @ObservationIgnored var settingsApplyTask: Task<Void, Never>?
    @ObservationIgnored var startupTask: Task<Void, Never>?
    @ObservationIgnored let taskEngine = TaskEngine()
    @ObservationIgnored lazy var thumbnailService = ThumbnailService(
        mode: automated ? .memoryOnly : .persistent(cacheDirectory: ThumbnailService.defaultCacheDirectory())
    )
    @ObservationIgnored lazy var settingsStore = SettingsStore(
        mode: automated ? .ephemeral : .persistent(fileURL: SettingsStore.defaultFileURL())
    )
    @ObservationIgnored lazy var pluginSettingsStore = PluginSettingsStore(
        mode: automated ? .ephemeral : .persistent(directoryURL: PluginSettingsStore.defaultDirectoryURL())
    )
    @ObservationIgnored lazy var windows = ShellWindowController(controller: self)
    @ObservationIgnored lazy var menus = ShellMenuController(controller: self)

    @ObservationIgnored lazy var clipboardStore: ClipboardStore = {
        let savedSettings = settingsStore.current.userSettings
        let localizer: @MainActor (String) -> String = { [weak self] key in self?.text(key) ?? key }
        let board = storageConfiguration?.pasteboard ?? (
            automated
                ? NSPasteboard(
                    name: NSPasteboard.Name("com.willxue.pw.weavepivot.smoke.\(ProcessInfo.processInfo.processIdentifier)")
                )
                : .general
        )
        if !allowsPersistentStorage {
            return ClipboardStore.makeBootstrap(
                wantsPersistentClipboard: false,
                allowPersistentUpgrade: false,
                persistentDatabaseURL: nil,
                persistentBlobsURL: nil,
                board: board,
                settings: savedSettings,
                thumbnailService: thumbnailService,
                autoOCRImages: false,
                localize: localizer
            )
        }
        let wantsPersistentClipboard = storageConfiguration?.initialClipboardPersistenceOverride
            ?? savedSettings.clipboardPersistenceEnabled
        let urls = resolvedPersistentStorageURLs
        let directPaste = DirectPasteService(lastExternalPIDProvider: { [weak self] in
            guard let target = self?.lastExternalApplication, !target.isTerminated else { return nil }
            return target.processIdentifier
        })
        return ClipboardStore.makeBootstrap(
            wantsPersistentClipboard: wantsPersistentClipboard,
            allowPersistentUpgrade: true,
            persistentDatabaseURL: urls.database,
            persistentBlobsURL: urls.blobs,
            board: board,
            settings: savedSettings,
            thumbnailService: thumbnailService,
            autoOCRImages: !automated,
            directPasteService: directPaste,
            openHooks: storageConfiguration?.openHooks,
            localize: localizer
        )
    }()

    @ObservationIgnored lazy var deskStore = DeskStore(
        repository: clipboardStore.deskRepository,
        taskEngine: taskEngine,
        thumbnailService: thumbnailService,
        localize: { [weak self] key in self?.text(key) ?? key }
    )

    @ObservationIgnored lazy var captureCoordinator: CaptureCoordinator = {
        let imageWriter: @MainActor (Data, CGImage) -> Bool = { [weak self] pngData, cgImage in
            guard let self else { return false }
            return self.writeSuppressedImageToPasteboard(pngData: pngData, cgImage: cgImage)
        }
        let textWriter: @MainActor (String) -> Void = { [weak self] text in
            guard let self else {
                CaptureCoordinator.defaultTextPasteboardWrite(text)
                return
            }
            self.writeSuppressedTextToPasteboard(text)
        }
        if automated {
            let noOp = NoOpAutomatedCaptureBroker()
            return CaptureCoordinator(
                repository: clipboardStore.deskRepository,
                taskEngine: taskEngine,
                permissionProvider: noOp,
                capturer: noOp,
                pasteboardResultWriter: imageWriter,
                textPasteboardWriter: textWriter,
                localize: { [weak self] key in self?.text(key) ?? key }
            )
        }
        return CaptureCoordinator(
            repository: clipboardStore.deskRepository,
            taskEngine: taskEngine,
            permissionProvider: SystemScreenCapturePermissionProvider(),
            capturer: SystemScreenCaptureBroker(),
            pasteboardResultWriter: imageWriter,
            textPasteboardWriter: textWriter,
            localize: { [weak self] key in self?.text(key) ?? key }
        )
    }()

    /// Writes plain text to the active pasteboard while suppressing immediate self-recollection (`CR-09`).
    @discardableResult
    func writeSuppressedTextToPasteboard(_ text: String, currentHostOnly: Bool = true) -> Bool {
        let broker = clipboardStore.broker
        let options: NSPasteboard.ContentsOptions = currentHostOnly ? [.currentHostOnly] : []
        broker.board.prepareForNewContents(with: options)
        let succeeded = broker.board.setString(text, forType: .string)
        broker.suppressCurrent()
        return succeeded
    }

    /// Writes a PNG/TIFF image to the active pasteboard while suppressing immediate self-recollection (`CR-09`).
    @discardableResult
    func writeSuppressedImageToPasteboard(pngData: Data, cgImage: CGImage, currentHostOnly: Bool = true) -> Bool {
        let broker = clipboardStore.broker
        let options: NSPasteboard.ContentsOptions = currentHostOnly ? [.currentHostOnly] : []
        let item = NSPasteboardItem()
        let isPNG = pngData.starts(with: [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
            && CGImageSourceCreateWithData(pngData as CFData, nil).map {
                CGImageSourceGetStatus($0) == .statusComplete
                    && CGImageSourceGetCount($0) > 0
            } == true
        if isPNG {
            item.setData(pngData, forType: .png)
        } else if let encodedPNG = try? SystemScreenCaptureBroker.encodePNG(from: cgImage) {
            item.setData(encodedPNG, forType: .png)
        }
        let rep = NSBitmapImageRep(cgImage: cgImage)
        if let tiff = rep.tiffRepresentation {
            item.setData(tiff, forType: .tiff)
        }
        guard !item.types.isEmpty else { return false }
        broker.board.prepareForNewContents(with: options)
        let succeeded = broker.board.writeObjects([item])
        broker.suppressCurrent()
        return succeeded
    }

    @ObservationIgnored let pluginLanguageBox = PluginLanguageBox()
    @ObservationIgnored let pluginMistStateBox = PluginMistStateBox()
    @ObservationIgnored lazy var clipboardPlugin = ClipboardPlugin(
        store: clipboardStore,
        liveMonitoring: !automated,
        hostActions: makeClipboardHostActions()
    )
    @ObservationIgnored lazy var deskPlugin = DeskPlugin(store: deskStore, hostActions: makeDeskHostActions())
    @ObservationIgnored lazy var capturePlugin = CapturePlugin(
        coordinator: captureCoordinator,
        hostActions: makeCaptureHostActions()
    )
    @ObservationIgnored lazy var flowRunner = FlowPresetRunner(
        repository: clipboardStore.deskRepository,
        taskEngine: taskEngine
    )
    @ObservationIgnored lazy var workflowStore = WorkflowPersistenceStore(
        mode: automated ? .ephemeral : .persistent(fileURL: WorkflowPersistenceStore.defaultFileURL())
    )
    @ObservationIgnored lazy var workflowOrchestrator = WorkflowOrchestrator(
        repository: clipboardStore.deskRepository,
        store: workflowStore,
        taskEngine: taskEngine
    )
    @ObservationIgnored lazy var flowPlugin = FlowPlugin(
        runner: flowRunner,
        orchestrator: workflowOrchestrator,
        hostActions: makeFlowHostActions()
    )
    @ObservationIgnored lazy var archiveConvertStore = ArchiveConvertStore(
        repository: clipboardStore.deskRepository,
        taskEngine: taskEngine,
        persistsFavorites: !automated
    )

    func makeToolboxHostBridge() -> ToolboxHostBridge {
        ToolboxHostBridge(
            isMistEnabled: clipboardStore.mistEnabled,
            copyText: { [weak self] text in
                guard let self else { return }
                self.writeSuppressedTextToPasteboard(text)
                if !self.automated {
                    JadeToastPresenter.shared.show(self.text("clipboard.copied"), tone: .success)
                }
            },
            copyImage: { [weak self] pngData, cgImage in
                guard let self else { return }
                self.writeSuppressedImageToPasteboard(pngData: pngData, cgImage: cgImage)
                if !self.automated {
                    JadeToastPresenter.shared.show(self.text("clipboard.copied"), tone: .success)
                }
            },
            pinImage: { [weak self] cgImage in
                guard let self, !self.automated else { return }
                let nsImage = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
                self.jadePinManager.pin(assetID: UUID(), payload: .image(nsImage))
            },
            readClipboardText: { [weak self] in
                guard let self, !self.clipboardStore.mistEnabled else { return nil }
                if let latest = self.clipboardStore.items.first?.readableText, !latest.isEmpty {
                    return latest
                }
                guard !self.automated else { return nil }
                return self.clipboardStore.broker.board.string(forType: .string)
            },
            recentClipboardTexts: { [weak self] limit in
                guard let self, !self.clipboardStore.mistEnabled else { return [] }
                let texts = self.clipboardStore.items.compactMap { item -> String? in
                    guard let text = item.readableText, !text.isEmpty else { return nil }
                    return text
                }
                return Array(texts.prefix(max(0, limit)))
            },
            clipboardSuggestion: { [weak self] in
                guard let self, !self.clipboardStore.mistEnabled,
                      let latest = self.clipboardStore.items.first else {
                    return nil
                }
                var fileURL: URL?
                if case .externalReference(let bookmark, let lastPath) = latest.payloadLocation {
                    fileURL = ClipboardDragProviderFactory.resolveExternalURL(
                        bookmarkData: bookmark,
                        lastKnownPath: lastPath
                    )
                }
                return ToolboxContextRecommender.recommend(
                    clipboardText: latest.readableText,
                    fileURL: fileURL,
                    isImage: latest.kind == .image,
                    mistEnabled: self.clipboardStore.mistEnabled
                )
            },
            deskImageAssets: { [weak self] in
                guard let self, !self.clipboardStore.mistEnabled else { return [] }
                return self.deskStore.items.filter { $0.kind == .image }
            },
            deskFileAssets: { [weak self] in
                guard let self, !self.clipboardStore.mistEnabled else { return [] }
                return self.deskStore.items.filter { $0.kind == .file }
            },
            customSensitivePatterns: { [weak self] in
                self?.currentUserSettings.customSensitiveRegexPatterns ?? []
            },
            appendCustomSensitivePattern: { [weak self] pattern in
                guard let self else { return false }
                let trimmed = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty,
                      (try? NSRegularExpression(pattern: trimmed)) != nil else {
                    return false
                }
                var next = self.currentUserSettings
                if !next.customSensitiveRegexPatterns.contains(trimmed) {
                    next.customSensitiveRegexPatterns.append(trimmed)
                    if !self.automated {
                        self.updateClipboardSettings(next)
                    } else {
                        self.currentUserSettings = next
                    }
                }
                return true
            },
            showToast: { [weak self] message, isError in
                guard let self, !self.automated else { return }
                JadeToastPresenter.shared.show(message, tone: isError ? .error : .success)
            }
        )
    }
    @ObservationIgnored lazy var archiveConvertPlugin = ArchiveConvertPlugin(
        store: archiveConvertStore,
        hostActions: makeToolboxHostActions()
    )
    @ObservationIgnored lazy var quickNotePlugin = QuickNotePlugin(
        hostActions: makeQuickNoteHostActions()
    )
    @ObservationIgnored lazy var smokeMockCalendarProvider: MockCalendarEventProvider? = automated
        ? MockCalendarEventProvider(state: .notDetermined)
        : nil
    @ObservationIgnored lazy var calendarPlugin = CalendarPlugin(
        provider: smokeMockCalendarProvider ?? LiveEventKitCalendarProvider(),
        hostActions: makeCalendarHostActions()
    )
    @ObservationIgnored lazy var smokeMockMediaProvider: MockMediaControlProvider? = automated
        ? MockMediaControlProvider(tracks: [], automationState: .notDetermined)
        : nil
    @ObservationIgnored lazy var mediaControlPlugin = MediaControlPlugin(
        provider: smokeMockMediaProvider ?? LiveAppleEventsMediaProvider(),
        hostActions: makeMediaHostActions()
    )
    @ObservationIgnored lazy var voiceOverAnnouncer = VoiceOverAnnouncer(
        isVoiceOverEnabled: { [weak self] in
            !(self?.automated ?? true) && NSWorkspace.shared.isVoiceOverEnabled
        }
    )
    @ObservationIgnored var taskStreamObserver: Task<Void, Never>?
    @ObservationIgnored var lastWeftTopUpdatedAt: Date?
    @ObservationIgnored var lastExternalApplication: NSRunningApplication?
    @ObservationIgnored var activeAppObserver: NSObjectProtocol?
    @ObservationIgnored var systemThemeObserver: NSObjectProtocol?
    @ObservationIgnored lazy var weftHost = WeaveWeftHost(
        localize: { [weak self] key in self?.text(key) ?? key }
    )
    @ObservationIgnored lazy var quickMenuHost = ClipboardQuickMenuHost(
        localize: { [weak self] key in self?.text(key) ?? key }
    )
    @ObservationIgnored lazy var jadePinManager = JadePinOverlayManager(
        localize: { [weak self] key in self?.text(key) ?? key }
    )
    @ObservationIgnored lazy var screenshotWatcher = SystemScreenshotWatcher()

    @ObservationIgnored lazy var islandHost: IslandStageHost = makeIslandHost()

    func makeIslandHost() -> IslandStageHost {
        IslandStageHost(
            haptics: SystemHapticsPerformer(),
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
                case .captureRepeatLast:
                    self.captureRepeatLast(nil)
                case .captureFullscreen:
                    self.captureFullscreen(nil)
                case .captureDelayed:
                    self.captureDelayed(nil)
                case .captureScrolling:
                    self.captureScrolling(nil)
                case .captureQuickRecord:
                    self.captureQuickRecord(nil)
                case .pasteQueueNext:
                    Task { @MainActor in
                        if let outcome = await self.clipboardStore.popAndPasteNextFromQueue(yieldFocus: true) {
                            self.presentClipboardOutcome(outcome)
                        }
                    }
                case .clipboardQuickMenu:
                    self.toggleClipboardQuickMenu()
                case .toggleIsland, .showClipboard, .toggleMist:
                    break
                }
            },
            onFilesCollected: { [weak self] urls in
                self?.handleIslandCollectedFiles(urls)
            },
            onSearchHitExecuted: { [weak self] hit in
                guard let self else { return }
                if hit.id.hasPrefix("plugin.cmd.") {
                    let raw = String(hit.id.dropFirst("plugin.cmd.".count))
                    let parts = raw.components(separatedBy: "::")
                    if parts.count == 2 {
                        let pid = parts[0]
                        let cmdID = parts[1]
                        Task { @MainActor in
                            try? await self.pluginRegistry.executeQuickCommand(pluginID: pid, commandID: cmdID)
                        }
                    }
                    return
                }
                if hit.id.hasPrefix("flow.workflow.") {
                    let rawID = String(hit.id.dropFirst("flow.workflow.".count))
                    if let workflowID = UUID(uuidString: rawID), self.isPluginEnabled(FlowPlugin.pluginID) {
                        Task { @MainActor in
                            _ = await self.workflowOrchestrator.runWorkflow(id: workflowID, allowClipboardFallback: true)
                        }
                    }
                    return
                }
                if hit.group == .clipboard || hit.group == .desk {
                    let scope: RetentionScope = hit.group == .clipboard ? .clipboardHistory : .deskResident
                    Task { @MainActor in
                        let outcome = await self.clipboardStore.pasteOrCopyByID(hit.id, preferredScope: scope, yieldFocus: true)
                        self.presentClipboardOutcome(outcome)
                    }
                }
            },
            onToggleMistRequested: { [weak self] enabled in
                self?.setMistEnabled(enabled)
            },
            onPasteToDeskRequested: { [weak self] in
                guard let self, !self.automated else { return }
                Task { @MainActor in
                    let added = await self.deskStore.pasteFromSystemPasteboard()
                    if let first = added.first {
                        self.islandHost.triggerDeliberateCollect(summary: first.defaultDisplayTitle, sourcePoint: nil, sourceScreenID: nil)
                    }
                }
            },
            onShelfItemClicked: { [weak self] item in
                guard let self else { return }
                Task { @MainActor in
                    let outcome = await self.clipboardStore.pasteOrCopyByID(item.id, preferredScope: item.assetScope, yieldFocus: true)
                    self.presentClipboardOutcome(outcome)
                }
            }
        )
    }

    init(
        automated: Bool,
        appBuildInfo: AppBuildInfo = AppBuildInfo(),
        storageConfiguration: ApplicationStorageConfiguration? = nil
    ) {
        self.automated = automated
        self.appBuildInfo = appBuildInfo
        self.storageConfiguration = storageConfiguration
        super.init()
    }

    isolated deinit {
        storageBootstrapTask?.cancel()
        settingsApplyTask?.cancel()
        startupTask?.cancel()
        taskStreamObserver?.cancel()
        mistDragCleanupTask?.cancel()
        pluginEcosystemConfiguration?.cancel()
        pendingPluginNetworkAuthSyncTask?.cancel()
        if let activeAppObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(activeAppObserver)
        }
        if let systemThemeObserver {
            DistributedNotificationCenter.default().removeObserver(systemThemeObserver)
        }
    }

    /// Deterministically awaits completion of any in-flight cold-start persistent SQLite open/migration
    /// and any pending storage-mode transitions without polling or `Task.sleep`.
    public func waitUntilStorageReady() async {
        while true {
            if let bootstrap = storageBootstrapTask {
                await bootstrap.value
                continue
            }
            if let settingsTask = settingsApplyTask {
                await settingsTask.value
                continue
            }
            if clipboardStore.hasPendingStorageOperation {
                await clipboardStore.waitUntilStorageReady()
                continue
            }
            break
        }
    }

    func text(_ key: String) -> String { ShellL10n.text(key, language: state.language) }

    func presentClipboardOutcome(_ outcome: DirectPasteOutcome) {
        let failureKey = outcome.failureMessageKey
        guard let key = failureKey ?? outcome.successMessageKey() else { return }
        presentCopyFeedback(text(key), succeeded: failureKey == nil)
    }

    func copyRedactedDiagnostics() async {
        guard !isCopyingDiagnostics else { return }
        isCopyingDiagnostics = true
        defer { isCopyingDiagnostics = false }

        let json = await buildDiagnosticJSON()
        guard !Task.isCancelled else { return }
        let succeeded = writeSuppressedTextToPasteboard(json)
        let message = succeeded ? text("settings.about.diagnosticsCopied") : text("settings.about.diagnosticsCopyFailed")
        presentCopyFeedback(message, succeeded: succeeded)
    }

    private func presentCopyFeedback(_ message: String, succeeded: Bool) {
        guard !automated else { return }
        JadeToastPresenter.shared.show(message, tone: succeeded ? .success : .error)
        _ = voiceOverAnnouncer.announce(message)
    }

    func launch(safeMode: Bool = false) {
        configurePluginEcosystem(safeMode: safeMode)
        developerModeEnabled = automated ? false : UserDefaults.standard.bool(forKey: Self.developerModeDefaultsKey)
        disabledPluginIDs = settingsStore.current.disabledPluginIDs
        activeWorkspaceProfile = settingsStore.current.activeProfile
        accentMaterial = JadeMaterial(rawValue: settingsStore.current.accentMaterialRawValue) ?? .imperialEmerald
        islandHost.setAccentMaterial(accentMaterial)
        weftHost.setAccentMaterial(accentMaterial)
        quickMenuHost.setAccentMaterial(accentMaterial)
        if let backupURL = settingsStore.recoveredCorruptBackupURL {
            Logger(subsystem: "com.willxue.pw.weavepivot", category: "Storage")
                .warning("Settings file was corrupt and preserved at \(LogRedactor.redact(backupURL.path), privacy: .public)")
        }
        let savedPrefs = settingsStore.current
        pinnedMenuBarPluginIDs = savedPrefs.pinnedMenuBarPluginIDs
        var savedSettings = savedPrefs.userSettings
        if let persistenceOverride = storageConfiguration?.initialClipboardPersistenceOverride {
            savedSettings.clipboardPersistenceEnabled = persistenceOverride
        }
        currentUserSettings = savedSettings
        systemIsDark = automated ? false : Self.detectSystemDarkMode()
        clipboardStore.applyPersistedViewPreferences(
            viewMode: DeskViewMode(rawValue: savedPrefs.clipboardViewModeRawValue) ?? .list,
            isSortReversed: savedPrefs.clipboardSortReversed
        )
        deskStore.applyPersistedViewPreferences(
            viewMode: DeskViewMode(rawValue: savedPrefs.deskViewModeRawValue) ?? .list,
            isSortReversed: savedPrefs.deskSortReversed
        )
        flowWorkspaceMode = FlowWorkspaceMode(rawValue: savedPrefs.flowWorkspaceModeRawValue) ?? .studio
        deskStore.copyExternalFilesOnImport = savedSettings.deskCopyExternalFilesOnImport
        deskStore.setAutoRuleSuggestionsEnabled(savedSettings.deskAutoRuleSuggestionsEnabled)
        captureCoordinator.autoHangToWeft = savedSettings.captureAutoHangToWeft
        syncCaptureOutputOptions()
        islandHost.applyGoldRimSettings(savedSettings)
        weftHost.applySettings(savedSettings)
        quickMenuHost.setPinboards(savedSettings.clipboardPinboards)
        syncAppearanceRuntime()
        syncGeneralRuntime()
        refreshLaunchAtLoginState()
        selectedHubTab = resolvedPreferredHubTab()
        syncScreenshotWatcher(enabled: savedSettings.watchSystemScreenshotsEnabled)
        let initialLanguage = settingsStore.current.language
        if initialLanguage != state.language {
            _ = state.apply(.chooseLanguage(initialLanguage))
        }
        pluginLanguageBox.set(state.language)
        JadeAppearanceRuntime.shared.syncLanguage(state.language)
        islandHost.language = state.language
        menus.install()
        wirePluginCallbacks()
        startObservingExternalFrontmostApp()
        startObservingSystemTheme()
        startObservingTaskEngine()
        islandHost.install(liveMonitoring: !automated)
        weftHost.install(liveMonitoring: !automated)
        quickMenuHost.install(liveMonitoring: !automated)
        if !settingsStore.current.shortcutBindings.isEmpty {
            islandHost.applyCustomShortcutBindings(settingsStore.current.shortcutBindings)
        }
        if !automated && savedSettings.general.openHubWindowOnLaunch {
            openHubAtPreferredTab()
        }
        startAsyncStorageBootstrapIfNeeded()
        startupTask?.cancel()
        startupTask = Task { @MainActor [weak self] in
            guard let self else { return }
            if !self.automated {
                self.clipboardStore.quickLookController.cleanUpStagedFiles()
                try? await DeskDragProviderFactory.clearStagedFiles()
                try? await ClipboardDragProviderFactory.clearStagedFiles()
            }
            await self.activateCorePlugins()
            await self.refreshManagedStorageUsageAsync()
            guard !self.automated else { return }
            try? await Task.sleep(nanoseconds: 800_000_000)
            guard !Task.isCancelled else { return }
            AppleVisionOCRService().warmUpIfNeeded()
        }
    }

}
