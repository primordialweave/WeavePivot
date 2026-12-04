import AppKit
import EventKit
import Observation
import os
import SwiftUI
import UniformTypeIdentifiers

/// Composition/lifecycle root connecting Shell, `PluginRegistry`, `WeaveKernel/StageHosts`, and V0.1 plugins.
@MainActor
@Observable
final class ApplicationController: NSObject {
    /// The only property the SwiftUI shell views observe for shell lifecycle & language.
    private(set) var state = ShellState()
    var disabledPluginIDs: Set<String> = []
    private(set) var pluginSnapshots: [PluginSnapshot] = []
    private(set) var activePluginSettingsDescriptors: [PluginSettingsDescriptor] = []
    private(set) var permissionAuditEntries: [OSPermissionAuditEntry] = []
    private(set) var currentUserSettings: UserSettings = .defaults
    private(set) var pluginSettingsRevision: UInt64 = 0
    var pluginNetworkRevision: UInt64 = 0
    var pluginSecretRevision: UInt64 = 0
    private(set) var developerModeEnabled: Bool = false
    private(set) var systemIsDark: Bool = false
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

    private static let developerModeDefaultsKey = "WeavePivot.DeveloperMode"

    var showsDesignSystemSettings: Bool {
        #if DEBUG || WEAVE_DEV_UI
        return true
        #else
        return developerModeEnabled
        #endif
    }

    func toggleDeveloperMode() {
        guard !automated else { return }
        developerModeEnabled.toggle()
        UserDefaults.standard.set(developerModeEnabled, forKey: Self.developerModeDefaultsKey)
    }
    private(set) var accentMaterial: JadeMaterial = .imperialEmerald
    private(set) var isStorageDegraded = false
    private(set) var storageDegradedReason: String?
    var selectedHubTab: ShellHubSidebarTab = .desk
    var requestedCaptureSelectionID: UUID?
    var requestedSettingsDestination: SettingsDestination?
    var flowWorkspaceMode: FlowWorkspaceMode = .studio
    let automated: Bool
    @ObservationIgnored var exitCode: Int32 = 0
    @ObservationIgnored lazy var pluginRegistry = PluginRegistry()
    @ObservationIgnored let kernelEventBus = KernelEventBus()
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
    @ObservationIgnored private var pluginIntentGeneration: UInt64 = 0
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
        do {
            let savedSettings = settingsStore.current.userSettings
            let localizer: @MainActor (String) -> String = { [weak self] key in self?.text(key) ?? key }
            if automated {
                let isolatedBoard = NSPasteboard(
                    name: NSPasteboard.Name("com.willxue.pw.weavepivot.smoke.\(ProcessInfo.processInfo.processIdentifier)")
                )
                return try ClipboardStore.makeDefault(
                    memoryOnly: true,
                    allowPersistentUpgrade: false,
                    board: isolatedBoard,
                    settings: savedSettings,
                    thumbnailService: thumbnailService,
                    autoOCRImages: false,
                    localize: localizer
                )
            }
            let directPaste = DirectPasteService(lastExternalPIDProvider: { [weak self] in
                guard let target = self?.lastExternalApplication, !target.isTerminated else { return nil }
                return target.processIdentifier
            })
            return try ClipboardStore.makeDefault(
                memoryOnly: !savedSettings.clipboardPersistenceEnabled,
                board: .general,
                settings: savedSettings,
                deskRepository: try ClipboardStore.makePersistentDeskRepository(),
                thumbnailService: thumbnailService,
                autoOCRImages: true,
                directPasteService: directPaste,
                localize: localizer
            )
        } catch {
            let redacted = LogRedactor.redact(String(describing: error))
            Logger(subsystem: "com.willxue.pw.weavepivot", category: "Storage")
                .error("Persistent storage initialization failed; falling back to memory-only mode: \(redacted, privacy: .public)")
            self.isStorageDegraded = true
            self.storageDegradedReason = redacted
            let fallbackBoard: NSPasteboard = automated
                ? NSPasteboard(
                    name: NSPasteboard.Name("com.willxue.pw.weavepivot.fallback.\(ProcessInfo.processInfo.processIdentifier)")
                )
                : .general
            let directPaste = DirectPasteService(lastExternalPIDProvider: { [weak self] in
                guard let target = self?.lastExternalApplication, !target.isTerminated else { return nil }
                return target.processIdentifier
            })
            return ClipboardStore.makeMemoryFallback(
                board: fallbackBoard,
                settings: settingsStore.current.userSettings,
                thumbnailService: thumbnailService,
                autoOCRImages: !automated,
                directPasteService: directPaste,
                degradedReason: redacted,
                localize: { [weak self] key in self?.text(key) ?? key }
            )
        }
    }()

    @ObservationIgnored lazy var deskStore = DeskStore(
        repository: clipboardStore.deskRepository,
        taskEngine: taskEngine,
        thumbnailService: thumbnailService,
        localize: { [weak self] key in self?.text(key) ?? key }
    )

    @ObservationIgnored lazy var captureCoordinator: CaptureCoordinator = {
        let imageWriter: @MainActor (Data, CGImage) -> Void = { [weak self] pngData, cgImage in
            guard let self else {
                CaptureCoordinator.defaultPasteboardWrite(pngData: pngData, cgImage: cgImage)
                return
            }
            self.writeSuppressedImageToPasteboard(pngData: pngData, cgImage: cgImage)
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
                pasteboardWriter: imageWriter,
                textPasteboardWriter: textWriter,
                localize: { [weak self] key in self?.text(key) ?? key }
            )
        }
        return CaptureCoordinator(
            repository: clipboardStore.deskRepository,
            taskEngine: taskEngine,
            permissionProvider: SystemScreenCapturePermissionProvider(),
            capturer: SystemScreenCaptureBroker(),
            pasteboardWriter: imageWriter,
            textPasteboardWriter: textWriter,
            localize: { [weak self] key in self?.text(key) ?? key }
        )
    }()

    /// Writes plain text to the active pasteboard while suppressing immediate self-recollection (`CR-09`).
    func writeSuppressedTextToPasteboard(_ text: String, currentHostOnly: Bool = true) {
        let broker = clipboardStore.broker
        let options: NSPasteboard.ContentsOptions = currentHostOnly ? [.currentHostOnly] : []
        broker.board.prepareForNewContents(with: options)
        _ = broker.board.setString(text, forType: .string)
        broker.suppressCurrent()
    }

    /// Writes a PNG/TIFF image to the active pasteboard while suppressing immediate self-recollection (`CR-09`).
    func writeSuppressedImageToPasteboard(pngData: Data, cgImage: CGImage, currentHostOnly: Bool = true) {
        let broker = clipboardStore.broker
        let options: NSPasteboard.ContentsOptions = currentHostOnly ? [.currentHostOnly] : []
        broker.board.prepareForNewContents(with: options)
        let item = NSPasteboardItem()
        let isPNG = pngData.count >= 8
            && pngData[0] == 0x89 && pngData[1] == 0x50 && pngData[2] == 0x4E && pngData[3] == 0x47
        if isPNG {
            item.setData(pngData, forType: .png)
        } else if let encodedPNG = try? SystemScreenCaptureBroker.encodePNG(from: cgImage) {
            item.setData(encodedPNG, forType: .png)
        } else {
            item.setData(pngData, forType: .png)
        }
        let rep = NSBitmapImageRep(cgImage: cgImage)
        if let tiff = rep.tiffRepresentation {
            item.setData(tiff, forType: .tiff)
        }
        _ = broker.board.writeObjects([item])
        broker.suppressCurrent()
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
    @ObservationIgnored private var taskStreamObserver: Task<Void, Never>?
    @ObservationIgnored private var lastWeftTopUpdatedAt: Date?
    @ObservationIgnored private var lastExternalApplication: NSRunningApplication?
    @ObservationIgnored private var activeAppObserver: NSObjectProtocol?
    @ObservationIgnored private var systemThemeObserver: NSObjectProtocol?
    @ObservationIgnored lazy var weftHost = WeaveWeftHost(
        localize: { [weak self] key in self?.text(key) ?? key }
    )
    @ObservationIgnored lazy var jadePinManager = JadePinOverlayManager(
        localize: { [weak self] key in self?.text(key) ?? key }
    )
    @ObservationIgnored lazy var screenshotWatcher = SystemScreenshotWatcher()

    @ObservationIgnored lazy var islandHost: IslandStageHost = makeIslandHost()

    private func makeIslandHost() -> IslandStageHost {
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

    init(automated: Bool) { self.automated = automated; super.init() }

    func text(_ key: String) -> String { ShellL10n.text(key, language: state.language) }

    func presentClipboardOutcome(_ outcome: DirectPasteOutcome) {
        let failureKey = outcome.failureMessageKey
        guard !automated, let key = failureKey ?? outcome.successMessageKey() else { return }
        let message = text(key)
        JadeToastPresenter.shared.show(message, tone: failureKey == nil ? .success : .error)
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
        if let backupURL = settingsStore.recoveredCorruptBackupURL {
            Logger(subsystem: "com.willxue.pw.weavepivot", category: "Storage")
                .warning("Settings file was corrupt and preserved at \(LogRedactor.redact(backupURL.path), privacy: .public)")
        }
        let savedPrefs = settingsStore.current
        pinnedMenuBarPluginIDs = savedPrefs.pinnedMenuBarPluginIDs
        let savedSettings = savedPrefs.userSettings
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
        syncAppearanceRuntime()
        syncScreenshotWatcher(enabled: savedSettings.watchSystemScreenshotsEnabled)
        let initialLanguage = settingsStore.current.language
        if initialLanguage != state.language {
            _ = state.apply(.chooseLanguage(initialLanguage))
        }
        pluginLanguageBox.set(state.language)
        menus.install()
        wirePluginCallbacks()
        startObservingExternalFrontmostApp()
        startObservingSystemTheme()
        startObservingTaskEngine()
        islandHost.install(liveMonitoring: !automated)
        weftHost.install(liveMonitoring: !automated)
        if !settingsStore.current.shortcutBindings.isEmpty {
            islandHost.applyCustomShortcutBindings(settingsStore.current.shortcutBindings)
        }
        Task { @MainActor [weak self] in
            guard let self else { return }
            if !self.automated {
                self.clipboardStore.quickLookController.cleanUpStagedFiles()
                try? await DeskDragProviderFactory.clearStagedFiles()
                try? await ClipboardDragProviderFactory.clearStagedFiles()
            }
            await self.activateCorePlugins()
            guard !self.automated else { return }
            try? await Task.sleep(nanoseconds: 800_000_000)
            guard !Task.isCancelled else { return }
            AppleVisionOCRService().warmUpIfNeeded()
        }
    }

    func isPluginEnabled(_ pluginID: String) -> Bool {
        if pluginID == DeskPlugin.pluginID { return true }
        return !disabledPluginIDs.contains(pluginID)
    }

    func setPluginEnabled(_ enabled: Bool, pluginID: String) async {
        guard pluginID != DeskPlugin.pluginID else { return }
        if enabled {
            disabledPluginIDs.remove(pluginID)
        } else {
            disabledPluginIDs.insert(pluginID)
            await pluginNetworkGateway.cancelAllRequests(for: pluginID)
        }
        activeWorkspaceProfile = nil
        activeCustomProfileID = nil
        let updatedDisabled = disabledPluginIDs
        _ = try? settingsStore.update { prefs in
            prefs.disabledPluginIDs = updatedDisabled
            prefs.activeProfile = nil
            prefs.activeCustomProfileID = nil
        }
        await reconcilePluginIntent(additionalID: pluginID)
    }

    func applyWorkspaceProfile(_ profile: WorkspaceProfile) async {
        activeWorkspaceProfile = profile
        activeCustomProfileID = nil
        disabledPluginIDs = profile.disabledPluginIDs
        _ = try? settingsStore.update { prefs in
            prefs.activeProfile = profile
            prefs.activeCustomProfileID = nil
            prefs.disabledPluginIDs = profile.disabledPluginIDs
        }
        applyIslandLinkageForProfile(
            scenario: profile.linkedIslandScenario,
            hidesInCapture: profile.hidesIslandInScreenCapture
        )
        setMistEnabled(profile.enablesMistShield)
        await reconcilePluginIntent()
        await kernelEventBus.publish(.workspaceProfileChanged(profileID: profile.rawValue))
    }

    /// Synchronizes Weave Island 2.0 persona & capture-stealth with the active Workspace Profile (`ADR-024` Phase 3).
    /// Snapshots the user's customized `IslandPreferences` before the first profile override and restores them
    /// losslessly when returning to `.allRound` or a custom profile without Island linkage.
    func applyIslandLinkageForProfile(
        scenario: IslandScenarioPreset?,
        hidesInCapture: Bool?
    ) {
        if scenario == nil && hidesInCapture == nil {
            guard let saved = settingsStore.current.islandPreferencesBeforeProfileOverride else { return }
            var next = currentUserSettings
            next.applyIslandPreferences(saved)
            _ = try? settingsStore.update { prefs in
                prefs.islandPreferencesBeforeProfileOverride = nil
            }
            updateClipboardSettings(next)
            return
        }

        let baseline = settingsStore.current.islandPreferencesBeforeProfileOverride ?? currentUserSettings.island
        if settingsStore.current.islandPreferencesBeforeProfileOverride == nil {
            _ = try? settingsStore.update { prefs in
                prefs.islandPreferencesBeforeProfileOverride = baseline
            }
        }
        var targetIsland = baseline
        if let scenario {
            scenario.apply(to: &targetIsland)
        }
        if let hidesInCapture {
            targetIsland.hideInScreenCaptureAndSharing = hidesInCapture
        }
        var next = currentUserSettings
        next.applyIslandPreferences(targetIsland)
        updateClipboardSettings(next)
    }

    private func reconcilePluginIntent(additionalID: String? = nil) async {
        menus.syncPinnedPluginStatusItems()
        pluginIntentGeneration &+= 1
        let generation = pluginIntentGeneration
        syncScreenshotWatcher(enabled: settingsStore.current.userSettings.watchSystemScreenshotsEnabled)
        var optionalIDs = [
            ClipboardPlugin.pluginID,
            CapturePlugin.pluginID,
            FlowPlugin.pluginID,
            ArchiveConvertPlugin.pluginID,
            QuickNotePlugin.pluginID,
            CalendarPlugin.pluginID
        ]
        let registeredSnapshots = await pluginRegistry.snapshots()
        for snap in registeredSnapshots where snap.manifest.canDisable && !optionalIDs.contains(snap.id) {
            optionalIDs.append(snap.id)
        }
        if let additionalID {
            optionalIDs.removeAll { $0 == additionalID }
            optionalIDs.insert(additionalID, at: 0)
        }
        for id in optionalIDs {
            // Any newer intent reconciles the full desired set, including unapplied changes from this run.
            guard pluginIntentGeneration == generation else { return }
            let shouldEnable = !disabledPluginIDs.contains(id)
            try? await pluginRegistry.setEnabled(shouldEnable, id: id)
        }
        guard pluginIntentGeneration == generation else { return }
        await refreshPluginRegistryState()
        syncScreenshotWatcher(enabled: settingsStore.current.userSettings.watchSystemScreenshotsEnabled)
        syncIslandWorkflowCommands()
        menus.relabel()
    }

    func refreshPluginRegistryState() async {
        let snapshots = await pluginRegistry.snapshots()
        let activeSettings = await pluginRegistry.activeSettingsDescriptors()
        let activeShortcuts = await pluginRegistry.activeShortcutDescriptors()
        let activeIslandWidgets = await pluginRegistry.activeIslandWidgetDescriptors()
        let auditEntries = await pluginRegistry.permissionAuditEntries()
        pluginSnapshots = snapshots
        activePluginSettingsDescriptors = activeSettings
        islandHost.updateRegisteredIslandWidgets(activeIslandWidgets)
        await islandHost.refreshIslandLiveWingsNow()
        permissionAuditEntries = auditEntries
        islandHost.syncPluginShortcuts(
            activeDescriptors: activeShortcuts,
            disabledOwnerIDs: disabledPluginIDs,
            persistedBindings: settingsStore.current.shortcutBindings
        )
        await syncDynamicPluginContributions()
    }

    func validateLocalPluginBundle(at url: URL) async -> PluginPackageValidationReport {
        let kernelVersion = pluginRegistry.kernelVersion
        let allowed = await pluginRegistry.allowedCapabilitiesByTier
        return await Task.detached(priority: .userInitiated) {
            PluginPackageValidator.validate(
                bundleURL: url,
                currentKernelVersion: kernelVersion,
                allowedCapabilitiesByTier: allowed
            )
        }.value
    }

    func declarativeSettingValue(for field: PluginSettingField, pluginID: String) -> PluginSettingValue {
        _ = pluginSettingsRevision
        let userSettings = currentUserSettings
        switch (pluginID, field.id) {
        case (CapturePlugin.pluginID, "captureAutoHangToWeft"):
            return .bool(userSettings.captureAutoHangToWeft)
        case (CapturePlugin.pluginID, "capturePostSelectionMode"):
            if let persisted = pluginSettingsStore.value(forKey: field.id, pluginID: pluginID) {
                return persisted
            }
            return .string(userSettings.captureAutoHangToWeft ? "autoHangWeft" : "inlineAnnotate")
        case (CapturePlugin.pluginID, "watchSystemScreenshotsEnabled"):
            return .bool(userSettings.watchSystemScreenshotsEnabled)
        case (FlowPlugin.pluginID, "deskAutoRuleSuggestionsEnabled"):
            return .bool(userSettings.deskAutoRuleSuggestionsEnabled)
        default:
            if let persisted = pluginSettingsStore.value(forKey: field.id, pluginID: pluginID) {
                return persisted
            }
            switch field.control {
            case .toggle(let defaultValue):
                return .bool(defaultValue)
            case .segmented(_, let defaultID), .dropdown(_, let defaultID):
                return .string(defaultID)
            case .text(_, let defaultValue, _):
                return .string(defaultValue)
            case .slider(_, _, _, _, let defaultValue):
                return .double(defaultValue)
            case .multiSelect(_, let defaultOptionIDs):
                return .stringList(defaultOptionIDs)
            case .folderPicker:
                return .string("")
            case .templateText(_, let defaultValue, _):
                return .string(defaultValue)
            case .permissionLink, .secret:
                return .bool(false)
            }
        }
    }

    func setDeclarativeSettingValue(_ value: PluginSettingValue, for field: PluginSettingField, pluginID: String) {
        if case .secret = field.control {
            // Secrets live strictly in Keychain (`PluginSecretStore`), never in JSON `PluginSettingsStore` (`ADR-026`).
            return
        }
        switch (pluginID, field.id) {
        case (CapturePlugin.pluginID, "captureAutoHangToWeft"):
            if let flag = value.boolValue {
                var updated = settingsStore.current.userSettings
                updated.captureAutoHangToWeft = flag
                updateClipboardSettings(updated)
            }
        case (CapturePlugin.pluginID, "capturePostSelectionMode"):
            try? pluginSettingsStore.setValue(value, forKey: field.id, pluginID: pluginID)
            pluginSettingsRevision &+= 1
            if let mode = value.stringValue {
                var updated = settingsStore.current.userSettings
                updated.captureAutoHangToWeft = (mode == "autoHangWeft")
                updateClipboardSettings(updated)
            }
            syncCaptureOutputOptions()
        case (CapturePlugin.pluginID, "watchSystemScreenshotsEnabled"):
            if let flag = value.boolValue {
                var updated = settingsStore.current.userSettings
                updated.watchSystemScreenshotsEnabled = flag
                updateClipboardSettings(updated)
            }
        case (FlowPlugin.pluginID, "deskAutoRuleSuggestionsEnabled"):
            if let flag = value.boolValue {
                var updated = settingsStore.current.userSettings
                updated.deskAutoRuleSuggestionsEnabled = flag
                updateClipboardSettings(updated)
                Task { [weak self] in
                    await self?.pluginRegistry.notifySettingChanged(
                        pluginID: FlowPlugin.pluginID,
                        key: field.id,
                        value: value
                    )
                }
            }
        default:
            try? pluginSettingsStore.setValue(value, forKey: field.id, pluginID: pluginID)
            pluginSettingsRevision &+= 1
            if pluginID == CapturePlugin.pluginID {
                syncCaptureOutputOptions()
            }
            Task { @MainActor [weak self] in
                guard let self else { return }
                await self.pluginRegistry.notifySettingChanged(
                    pluginID: pluginID,
                    key: field.id,
                    value: value
                )
                self.islandHost.refreshActiveIslandWidgetSnapshots()
            }
        }
    }

    /// Applies persisted declarative capture workflow & output preferences to `captureCoordinator` (`CAP-P0-05`, `CAP-P1-07`).
    func syncCaptureOutputOptions() {
        let pid = CapturePlugin.pluginID
        let formatRaw = pluginSettingsStore.value(forKey: "captureOutputFormat", pluginID: pid)?.stringValue ?? "png"
        let qualityRaw = pluginSettingsStore.value(forKey: "captureCompressionQuality", pluginID: pid)?.stringValue ?? "0.88"
        let downscale1x = pluginSettingsStore.value(forKey: "captureDownscale1x", pluginID: pid)?.boolValue ?? false
        let convertSRGB = pluginSettingsStore.value(forKey: "captureConvertToSRGB", pluginID: pid)?.boolValue ?? false
        let showsCursor = pluginSettingsStore.value(forKey: "captureShowsCursor", pluginID: pid)?.boolValue ?? false
        let hideDesktopIcons = pluginSettingsStore.value(forKey: "captureHideDesktopIcons", pluginID: pid)?.boolValue ?? false

        let modeRaw = pluginSettingsStore.value(forKey: "capturePostSelectionMode", pluginID: pid)?.stringValue
            ?? (currentUserSettings.captureAutoHangToWeft ? "autoHangWeft" : "inlineAnnotate")
        captureCoordinator.postSelectionMode = CapturePostSelectionMode(rawValue: modeRaw) ?? .inlineAnnotate
        captureCoordinator.visualSnapEnabled = pluginSettingsStore.value(forKey: "captureVisualSnapEnabled", pluginID: pid)?.boolValue ?? true
        captureCoordinator.magnifierEnabled = pluginSettingsStore.value(forKey: "captureMagnifierEnabled", pluginID: pid)?.boolValue ?? true
        captureCoordinator.delaySeconds = Int(pluginSettingsStore.value(forKey: "captureDelaySeconds", pluginID: pid)?.stringValue ?? "3") ?? 3
        captureCoordinator.quickAccessAutoDismissSeconds = Int(pluginSettingsStore.value(forKey: "captureQuickAccessAutoDismiss", pluginID: pid)?.stringValue ?? "0") ?? 0
        captureCoordinator.shutterSoundEnabled = pluginSettingsStore.value(forKey: "captureShutterSoundEnabled", pluginID: pid)?.boolValue ?? true
        captureCoordinator.filenameTemplate = pluginSettingsStore.value(forKey: "captureFilenameTemplate", pluginID: pid)?.stringValue
            ?? CaptureFilenameFormatter.defaultTemplate

        captureCoordinator.outputOptions = CaptureOutputOptions(
            format: ImageOutputFormat(rawValue: formatRaw) ?? .png,
            compressionQuality: Double(qualityRaw) ?? 0.88,
            downscaleRetinaTo1x: downscale1x,
            stripMetadata: false,
            convertToSRGB: convertSRGB,
            showsCursor: showsCursor,
            hideDesktopIcons: hideDesktopIcons
        )
        captureCoordinator.sensitiveRegexPatterns = currentUserSettings.customSensitiveRegexPatterns
    }

    /// Passive macOS screen recording status check (zero prompts).
    func isScreenRecordingGranted() -> Bool {
        guard !automated else { return false }
        return CGPreflightScreenCaptureAccess()
    }

    /// Passively refreshes live permission states when the app returns to the foreground.
    func refreshLivePermissionStates() {
        guard !automated else { return }
        captureCoordinator.refreshPermissionState()
    }

    /// Explicit user-triggered screen recording authorization request.
    @discardableResult
    func requestScreenRecordingPermission() -> Bool {
        guard !automated else { return false }
        return CGRequestScreenCaptureAccess()
    }

    /// Strictly passive Calendar TCC status check (`ADR-006`, `ADR-022`, `ADR-025`) — never triggers an OS prompt.
    func calendarPermissionState() -> PermissionState {
        guard !automated else { return .notDetermined }
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess:
            return .granted
        case .notDetermined:
            return .notDetermined
        case .denied, .restricted, .writeOnly:
            return .denied
        @unknown default:
            return .notDetermined
        }
    }

    /// Strictly passive Automation TCC status check across local music players (zero OS prompt).
    func automationPermissionState() -> PermissionState {
        guard !automated else { return .notDetermined }
        return LiveAppleEventsMediaProvider.passiveOverallPermissionState()
    }

    /// Explicit user-triggered local Calendar authorization request (zero unsolicited prompts).
    func requestCalendarPermission() async -> Bool {
        guard !automated else { return false }
        let store = EKEventStore()
        let granted = (try? await store.requestFullAccessToEvents()) ?? false
        await islandHost.refreshActiveIslandWidgetSnapshotsNow()
        await islandHost.refreshIslandLiveWingsNow()
        return granted
    }

    func openSystemPrivacySettings(for permission: OSPermissionKind) {
        guard !automated else { return }
        switch permission {
        case .pasteboardRead:
            clipboardStore.openSystemSettingsForClipboardAccess()
        case .accessibility:
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                NSWorkspace.shared.open(url)
            }
        case .screenRecording:
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
                NSWorkspace.shared.open(url)
            }
        case .folderBookmark:
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders") {
                NSWorkspace.shared.open(url)
            }
        case .calendars:
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
                NSWorkspace.shared.open(url)
            }
        case .automation:
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
                NSWorkspace.shared.open(url)
            }
        }
    }

    func sendSelectionToFlow(_ assetIDs: Set<UUID>, from scope: RetentionScope) {
        guard !assetIDs.isEmpty, isPluginEnabled(FlowPlugin.pluginID) else { return }
        flowRunner.stageAssets(assetIDs, from: scope)
        workflowOrchestrator.stageAssets(assetIDs, from: scope)
        selectedDynamicPluginTabID = nil
        selectedHubTab = .flow
        apply(.openHub)
    }

    func selectOrCloneFlowRecipe(_ recipe: FlowRecipeID) {
        if let existing = workflowOrchestrator.workflows.first(where: { $0.recipeID == recipe.rawValue }) {
            workflowOrchestrator.selectedWorkflowID = existing.id
        } else {
            let cloned = workflowOrchestrator.cloneRecipe(recipe, localizedTitle: text(recipe.titleKey))
            workflowOrchestrator.selectedWorkflowID = cloned.id
        }
    }

    func matchingFlows(for assets: [WeaveAsset]) -> [FlowQuickRunDescriptor] {
        guard isPluginEnabled(FlowPlugin.pluginID), !clipboardStore.mistEnabled else { return [] }
        let kinds = Set(assets.map(\.kind))
        return workflowOrchestrator.matchingWorkflows(for: kinds).map {
            FlowQuickRunDescriptor(id: $0.id, name: $0.name, iconName: $0.iconName, isPinned: $0.isPinned)
        }
    }

    func runFlowDirectly(workflowID: UUID, assetIDs: Set<UUID>, scope: RetentionScope) {
        guard !assetIDs.isEmpty, isPluginEnabled(FlowPlugin.pluginID), !clipboardStore.mistEnabled else { return }
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.workflowOrchestrator.stageAssets(assetIDs, from: scope)
            _ = await self.workflowOrchestrator.runWorkflow(id: workflowID)
            await self.deskStore.reload()
            self.syncIslandShelf()
            self.syncWeftAssets()
            if let record = self.workflowOrchestrator.runHistory.first(where: { $0.workflowID == workflowID }) {
                let message = record.state == .succeeded
                    ? "\(record.workflowName) · \(self.text("flow.run.status.succeeded"))"
                    : (record.errorSummary ?? self.text("flow.run.status.failed"))
                self.showFlowToast(message, isError: record.state != .succeeded)
            }
        }
    }

    func runFlowDirectly(workflowID: UUID, assets: [WeaveAsset]) {
        let ids = Set(assets.map(\.id))
        let scope: RetentionScope
        if assets.allSatisfy({ $0.scopes.contains(.clipboardHistory) && !$0.scopes.contains(.deskResident) && !$0.scopes.contains(.captureHistory) }) {
            scope = .clipboardHistory
        } else if assets.allSatisfy({ $0.scopes.contains(.captureHistory) && !$0.scopes.contains(.deskResident) }) {
            scope = .captureHistory
        } else {
            scope = .deskResident
        }
        runFlowDirectly(workflowID: workflowID, assetIDs: ids, scope: scope)
    }

    /// Promotes a screenshot from Recent Captures (`.captureHistory`) into Weave Desk (`.deskResident`)
    /// and updates the Island shelf & Weft ribbon (`CAP-P1-03`).
    @discardableResult
    func collectCaptureAssetToDesk(_ asset: WeaveAsset) async -> WeaveAsset? {
        guard let promoted = await deskStore.promoteCaptureToDesk(asset) else { return nil }
        islandHost.triggerGoldRimPulse()
        weftHost.triggerBreeze()
        syncIslandShelf()
        syncWeftAssets()
        return promoted
    }

    func runFlowForDroppedFiles(workflowID: UUID, urls: [URL]) {
        guard !urls.isEmpty, isPluginEnabled(FlowPlugin.pluginID), !clipboardStore.mistEnabled else { return }
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.workflowOrchestrator.stageFileURLs(urls)
            _ = await self.workflowOrchestrator.runWorkflow(id: workflowID)
            self.workflowOrchestrator.clearStagedInputs()
            await self.deskStore.reload()
            self.syncIslandShelf()
            self.syncWeftAssets()
            if let record = self.workflowOrchestrator.runHistory.first(where: { $0.workflowID == workflowID }) {
                let message = record.state == .succeeded
                    ? "\(record.workflowName) · \(self.text("flow.run.status.succeeded"))"
                    : (record.errorSummary ?? self.text("flow.run.status.failed"))
                self.showFlowToast(message, isError: record.state != .succeeded)
            }
        }
    }

    func syncIslandDropFlows() {
        guard isPluginEnabled(FlowPlugin.pluginID), !clipboardStore.mistEnabled else {
            islandHost.updatePinnedDropFlows([])
            return
        }
        let slots = workflowOrchestrator.pinnedIslandDropWorkflows.map {
            IslandDropFlowSlot(id: $0.id, name: $0.name, iconName: $0.iconName)
        }
        islandHost.updatePinnedDropFlows(slots)
    }

    func openShortcutSettings() {
        selectedDynamicPluginTabID = nil
        requestedSettingsDestination = .shortcuts
        selectedHubTab = .settings
        apply(.openHub)
    }

    func openIslandSettings() {
        selectedDynamicPluginTabID = nil
        requestedSettingsDestination = .island
        selectedHubTab = .settings
        apply(.openHub)
    }

    func shortcutDisplayString(forWorkflowID id: UUID) -> String? {
        let actionID = "\(FlowPlugin.pluginID).run.\(id.uuidString)"
        return islandHost.shortcutStatusesByActionID[actionID]?.registeredCombination?.displayString
    }

    func copyFlowOutputImageData(_ data: Data) {
        guard let image = NSImage(data: data),
              let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        writeSuppressedImageToPasteboard(pngData: data, cgImage: cgImage)
    }

    func pinFlowOutputImageData(_ data: Data) {
        guard let image = NSImage(data: data) else { return }
        jadePinManager.pin(assetID: UUID(), payload: .image(image), presentWindow: !automated)
    }

    func showFlowToast(_ message: String, isError: Bool) {
        guard !automated else { return }
        let visible = clipboardStore.mistEnabled ? MistShieldMask.fixedPlaceholder : message
        JadeToastPresenter.shared.show(visible, tone: isError ? .error : .success)
    }

    func acceptFlowRuleSuggestion(_ suggestion: FlowRuleSuggestion) {
        deskStore.dismissRuleSuggestion()
        let ids = Set(suggestion.assetIDs)
        flowRunner.stageAssets(ids, from: .deskResident)
        workflowOrchestrator.stageAssets(ids, from: .deskResident)
        flowRunner.selectedPreset = suggestion.targetPreset
        selectOrCloneFlowRecipe(suggestion.targetRecipe)
        guard isPluginEnabled(FlowPlugin.pluginID) else { return }
        selectedDynamicPluginTabID = nil
        selectedHubTab = .flow
        apply(.openHub)
    }

    func disableAutoRuleSuggestions() {
        var updated = settingsStore.current.userSettings
        updated.deskAutoRuleSuggestionsEnabled = false
        updateClipboardSettings(updated)
    }

    func updateClipboardSettings(_ next: UserSettings) {
        let updated = try? settingsStore.update { prefs in
            prefs.userSettings = next
        }
        let effective = updated?.userSettings ?? next
        currentUserSettings = effective
        deskStore.copyExternalFilesOnImport = effective.deskCopyExternalFilesOnImport
        deskStore.setAutoRuleSuggestionsEnabled(effective.deskAutoRuleSuggestionsEnabled)
        captureCoordinator.autoHangToWeft = effective.captureAutoHangToWeft
        captureCoordinator.sensitiveRegexPatterns = effective.customSensitiveRegexPatterns
        islandHost.applyGoldRimSettings(effective)
        weftHost.applySettings(effective)
        syncAppearanceRuntime()
        syncScreenshotWatcher(enabled: effective.watchSystemScreenshotsEnabled)
        var clipboardEffective = effective
        if automated {
            clipboardEffective.clipboardPersistenceEnabled = false
        }
        Task { @MainActor [weak self] in
            guard let self else { return }
            await self.clipboardStore.applySettings(clipboardEffective)
            self.syncClipboardPluginPolicies()
        }
    }

    func updateAppearance(_ transform: (inout AppearancePreferences) -> Void) {
        var next = currentUserSettings
        let previousDetached = next.appearance.detachedCapsulePosition
        transform(&next.appearance)
        if next.appearance.detachedCapsulePosition != previousDetached {
            next.island.detachedPosition = next.appearance.detachedCapsulePosition
        }
        updateClipboardSettings(next)
    }

    func updateIslandPreferences(_ transform: (inout IslandPreferences) -> Void) {
        if settingsStore.current.islandPreferencesBeforeProfileOverride != nil {
            _ = try? settingsStore.update { prefs in
                prefs.islandPreferencesBeforeProfileOverride = nil
            }
        }
        var next = currentUserSettings
        var updatedIsland = next.island
        transform(&updatedIsland)
        next.applyIslandPreferences(updatedIsland)
        updateClipboardSettings(next)
    }

    func applyIslandScenarioPreset(_ preset: IslandScenarioPreset) {
        updateIslandPreferences { prefs in
            preset.apply(to: &prefs)
        }
    }

    func resetIslandPreferencesToDefaults() {
        if settingsStore.current.islandPreferencesBeforeProfileOverride != nil {
            _ = try? settingsStore.update { prefs in
                prefs.islandPreferencesBeforeProfileOverride = nil
            }
        }
        var next = currentUserSettings
        next.applyIslandPreferences(.defaults)
        updateClipboardSettings(next)
    }

    func resetAppearanceToDefaults() {
        setAccentMaterial(.imperialEmerald)
        var next = currentUserSettings
        next.appearance = .defaults
        next.applyIslandPreferences(.defaults)
        next.weftHoverZoomEnabled = UserSettings.defaults.weftHoverZoomEnabled
        next.weftSize = UserSettings.defaults.weftSize
        updateClipboardSettings(next)
    }

    func syncAppearanceRuntime() {
        let prefs = currentUserSettings.appearance
        let scheme = prefs.themeMode.resolvedColorScheme(systemScheme: systemIsDark ? .dark : .light)
        JadeAppearanceRuntime.shared.sync(preferences: prefs, systemIsDark: systemIsDark)
        if !automated {
            NSApp?.appearance = prefs.themeMode.nsAppearance
            if let icon = JadeAppIconRenderer.image(for: prefs.appIconStyle, isDark: scheme == .dark) {
                NSApp?.applicationIconImage = icon
            }
        }
        islandHost.applyAppearanceSettings(prefs)
        weftHost.setAppearance(prefs, colorScheme: scheme)
        menus.updateStatusIcon()
    }

    private static func detectSystemDarkMode() -> Bool {
        if let style = UserDefaults.standard.string(forKey: "AppleInterfaceStyle") {
            return style.caseInsensitiveCompare("dark") == .orderedSame
        }
        if NSApp?.appearance == nil,
           let match = NSApp?.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) {
            return match == .darkAqua
        }
        return false
    }

    private func startObservingSystemTheme() {
        guard !automated, systemThemeObserver == nil else { return }
        systemThemeObserver = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("AppleInterfaceThemeChangedNotification"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let nextDark = Self.detectSystemDarkMode()
                if self.systemIsDark != nextDark {
                    self.systemIsDark = nextDark
                    self.syncAppearanceRuntime()
                }
            }
        }
    }

    private func syncScreenshotWatcher(enabled: Bool) {
        guard !automated, enabled, isPluginEnabled(CapturePlugin.pluginID),
              isPluginEnabled(ClipboardPlugin.pluginID),
              clipboardStore.broker.isRunning, clipboardStore.broker.allowsPassiveCapture else {
            clipboardStore.invalidateScreenshotCapture()
            screenshotWatcher.stop()
            return
        }
        guard !screenshotWatcher.isWatching else { return }
        _ = screenshotWatcher.start { [weak self] fileURL in
            guard let self, let ticket = self.clipboardStore.screenshotCaptureTicket() else { return }
            Task { @MainActor in
                if await self.clipboardStore.ingestScreenshotFile(fileURL, ticket: ticket) != nil {
                    await self.deskStore.reload()
                    self.syncWeftAssets()
                    self.islandHost.triggerGoldRimPulse()
                    self.weftHost.triggerBreeze()
                }
            }
        }
    }

    @discardableResult
    func rebindShortcut(_ combination: KeyCombination?, for action: GlobalShortcutAction) -> ShortcutBindingStatus {
        rebindShortcut(combination, forActionID: action.namespacedID)
    }

    @discardableResult
    func rebindShortcut(_ combination: KeyCombination?, forActionID actionID: String) -> ShortcutBindingStatus {
        let status = islandHost.rebindShortcut(combination, forActionID: actionID)
        if case .registered(let registeredCombo) = status {
            _ = try? settingsStore.update { prefs in
                prefs.setShortcutBinding(registeredCombo, forActionID: actionID)
            }
        } else if status == .unassigned {
            _ = try? settingsStore.update { prefs in
                prefs.setShortcutBinding(nil, forActionID: actionID)
            }
        }
        return status
    }

    func resetShortcuts() {
        islandHost.resetShortcutsToDefaults()
        _ = try? settingsStore.update { prefs in
            prefs.clearAllShortcutBindings()
        }
    }

    private var overlayAssets: [WeaveAsset] {
        // An asset may have separate clipboard and Desk records in memory-only mode.
        // Keep the complete Desk record so its metadata and payload resolve in the same repository.
        var seen: Set<UUID> = []
        return (clipboardStore.deskItems + clipboardStore.recentClipboard).filter { asset in
            seen.insert(asset.id).inserted
        }
    }

    private func requestThumbnailOnce(for asset: WeaveAsset) {
        guard ThumbnailService.supportsThumbnail(for: asset) else { return }
        guard deskStore.thumbnails[asset.id] == nil, clipboardStore.thumbnails[asset.id] == nil else { return }
        if asset.scopes.contains(.deskResident) {
            deskStore.ensureThumbnail(for: asset)
        } else {
            clipboardStore.ensureThumbnail(for: asset)
        }
    }

    /// Syncs Weave Island's Desk Shelf strictly with Weave Desk resident items (`.deskResident`, `ADR-025`).
    /// Transient clipboard history remains on Golden Weft (`金纬`) so Shelf and Weft stay strictly non-overlapping.
    func syncIslandShelf() {
        var seen: Set<UUID> = []
        let deskOnly = (deskStore.items + clipboardStore.deskItems).filter { asset in
            asset.scopes.contains(.deskResident) && seen.insert(asset.id).inserted
        }.sorted { lhs, rhs in
            if lhs.isPinned != rhs.isPinned { return lhs.isPinned && !rhs.isPinned }
            if lhs.updatedAt != rhs.updatedAt { return lhs.updatedAt > rhs.updatedAt }
            return lhs.id.uuidString < rhs.id.uuidString
        }

        var thumbs: [String: NSImage] = [:]
        var sourceIcons: [String: NSImage] = [:]
        let shelfItems = deskOnly.prefix(16).map { asset -> IslandShelfItem in
            let idString = asset.id.uuidString
            if let image = deskStore.thumbnails[asset.id] ?? clipboardStore.thumbnails[asset.id] {
                thumbs[idString] = image
            } else if ThumbnailService.supportsThumbnail(for: asset) {
                requestThumbnailOnce(for: asset)
            }
            let filePath: String? = {
                if case .externalReference(_, let lastKnownPath) = asset.payloadLocation {
                    return deskStore.resolveExternalFileURL(for: asset)?.path ?? lastKnownPath
                }
                return nil
            }()
            var resolvedAppName: String? = nil
            if let bundleID = asset.sourceBundleID, !bundleID.isEmpty {
                let info = SourceAppMetadataResolver.shared.resolve(bundleID: bundleID, fallbackName: bundleID)
                resolvedAppName = info.displayName
                if let icon = info.icon {
                    sourceIcons[idString] = icon
                }
            }
            return IslandShelfItem(
                id: idString,
                kind: asset.kind,
                title: asset.defaultDisplayTitle,
                subtitle: ClipboardStore.formattedByteCount(asset.byteCount),
                assetUUID: asset.id,
                assetScope: .deskResident,
                previewText: asset.readableText ?? asset.ocrText,
                filePath: filePath,
                isPinned: asset.isPinned,
                sourceBundleID: asset.sourceBundleID,
                sourceAppName: resolvedAppName
            )
        }
        islandHost.updateShelf(
            items: shelfItems,
            thumbnails: thumbs,
            sourceIcons: sourceIcons,
            clipboardCount: clipboardStore.totalClipboardCount,
            deskCount: deskStore.totalDeskCount
        )
    }

    /// Merges deduplicated clipboard & desk assets (including screenshots) onto the top-edge Golden Weft (`金纬`, `CLP-14`).
    func syncWeftAssets() {
        let combinedList = overlayAssets
        weftHost.updateAssets(combinedList)

        if let newestDate = combinedList.map(\.updatedAt).max() {
            if let previous = lastWeftTopUpdatedAt, newestDate > previous {
                islandHost.triggerGoldRimPulse()
                weftHost.triggerBreeze()
            }
            lastWeftTopUpdatedAt = newestDate
        }
    }

    /// Pins any hanging image or text artifact as a floating `青玉贴屏` window linked to the Golden Weft (`CLP-17`, ADR-018 #4).
    func holdAssetOnScreen(_ asset: WeaveAsset) async {
        if jadePinManager.isHeld(asset.id) {
            jadePinManager.unpin(assetID: asset.id)
            return
        }
        if asset.kind == .image {
            var resolvedImage: NSImage?
            if case .managedBlob(let blobID, let ext) = asset.payloadLocation,
               let data = try? await clipboardStore.repository(for: asset).readManagedBlob(id: blobID, fileExtension: ext) {
                resolvedImage = NSImage(data: data)
            }
            if resolvedImage == nil {
                resolvedImage = clipboardStore.thumbnails[asset.id] ?? deskStore.thumbnails[asset.id]
            }
            if let resolvedImage {
                jadePinManager.pin(assetID: asset.id, payload: .image(resolvedImage), presentWindow: !automated)
                return
            }
        }
        let body = asset.readableText ?? asset.defaultSearchableText
        jadePinManager.pin(
            assetID: asset.id,
            payload: .text(
                title: asset.defaultDisplayTitle,
                body: body.isEmpty ? asset.defaultDisplayTitle : body,
                onCopy: { [weak self] text in
                    _ = self?.clipboardStore.copyText(text)
                }
            ),
            presentWindow: !automated
        )
    }

    func activateCorePlugins() async {
        await pluginEcosystemConfiguration?.value
        for plugin in [
            deskPlugin as any WeavePlugin,
            flowPlugin,
            clipboardPlugin,
            capturePlugin,
            archiveConvertPlugin,
            quickNotePlugin,
            calendarPlugin,
            mediaControlPlugin
        ] {
            do {
                try await pluginRegistry.register(plugin)
                if plugin.manifest.canDisable && disabledPluginIDs.contains(plugin.manifest.id) {
                    try? await pluginRegistry.deactivate(id: plugin.manifest.id, markDisabled: true)
                }
            } catch PluginRegistryError.duplicatePluginID {
                // Already registered.
            } catch {
                // Single plugin registration failure never breaks shell startup.
            }
        }
        _ = await pluginRegistry.activateAllEnabled()
        if !automated && !isSafeModeActive {
            _ = await externalPluginManager.loadPersistedBundles(
                activateLaunchOnly: true,
                disabledPluginIDs: disabledPluginIDs
            )
        }
        await refreshPluginRegistryState()
        syncScreenshotWatcher(enabled: settingsStore.current.userSettings.watchSystemScreenshotsEnabled)
        syncIslandWorkflowCommands()
        if !automated {
            Task { @MainActor [weak self] in
                await self?.performStartupSelfHeal()
            }
        }
    }

    func performStartupSelfHeal() async {
        let clipRepo = clipboardStore.repository
        let deskRepo = clipboardStore.deskRepository
        _ = try? await deskRepo.verifyAndHealIndex()
        _ = try? await clipRepo.enforceRetention(settings: settingsStore.current.userSettings)
        _ = try? await deskRepo.reconcileOrphanedBlobs()
        if clipRepo !== deskRepo {
            _ = try? await clipRepo.reconcileOrphanedBlobs()
        }
        if let persistedAssets = try? await deskRepo.query(AssetQuery()) {
            _ = await thumbnailService.reconcileOrphanedThumbnails(keeping: persistedAssets)
        }
    }

    func buildDiagnosticJSON() async -> String {
        let repo = clipboardStore.repository
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
        let schema = (try? await repo.schemaVersion()) ?? SQLiteAssetRepository.currentSchemaVersion
        let clipSummary = try? await repo.summaryCounts(scope: .clipboardHistory)
        let deskSummary = try? await clipboardStore.deskRepository.summaryCounts(scope: .deskResident)
        let activeIDs = await pluginRegistry.snapshots()
            .filter(\.state.isActive)
            .map(\.id)
        let quarantinedIDs = await pluginRegistry.quarantinedPluginIDs()
        let pluginMetrics = await pluginRegistry.collectDiagnosticMetrics()
        let snapshot = DiagnosticSnapshot(
            appVersion: version,
            osVersion: ProcessInfo.processInfo.operatingSystemVersionString,
            storageMode: repo.mode == .memoryOnly ? "memoryOnly" : "persistent",
            isStorageDegraded: isStorageDegraded,
            storageDegradedReason: storageDegradedReason,
            schemaVersion: schema,
            activePluginIDs: activeIDs,
            quarantinedPluginIDs: quarantinedIDs,
            safeModeActive: isSafeModeActive,
            clipboardItemCount: clipSummary?.totalCount ?? 0,
            deskItemCount: deskSummary?.totalCount ?? 0,
            customWorkflowCount: workflowOrchestrator.workflows.count,
            mistShieldEnabled: clipboardStore.mistEnabled,
            pluginDiagnostics: pluginMetrics
        )
        return DiagnosticReportBuilder.buildJSON(snapshot)
    }

    func syncIslandWorkflowCommands() {
        Task { @MainActor [weak self] in
            await self?.syncIslandWorkflowAndPluginCommands()
        }
    }

    func deactivatePluginsForTeardown() async {
        await pluginRegistry.deactivateAll()
    }

    func setFlowWorkspaceMode(_ mode: FlowWorkspaceMode) {
        guard flowWorkspaceMode != mode else { return }
        flowWorkspaceMode = mode
        if !automated {
            _ = try? settingsStore.update { prefs in
                prefs.flowWorkspaceModeRawValue = mode.rawValue
            }
        }
    }

    func setAccentMaterial(_ material: JadeMaterial) {
        accentMaterial = material
        islandHost.setAccentMaterial(material)
        weftHost.setAccentMaterial(material)
        if !automated {
            _ = try? settingsStore.update { prefs in
                prefs.accentMaterialRawValue = material.rawValue
            }
        }
    }

    func setMistEnabled(_ enabled: Bool) {
        let changed = clipboardStore.mistEnabled != enabled
        pluginMistStateBox.set(enabled)
        clipboardStore.setMistEnabled(enabled)
        deskStore.setMistEnabled(enabled)
        islandHost.setMistEnabled(enabled)
        weftHost.setMistEnabled(enabled)
        if changed {
            if enabled {
                invalidateWorkspacePluginSearch()
            } else {
                updateWorkspacePluginSearch(query: workspacePluginSearchQuery)
            }
        }
        if enabled {
            workflowOrchestrator.clearSensitiveSessionPreviews()
        }
        syncIslandDropFlows()
        menus.updateStatusIcon()
        menus.syncPinnedPluginStatusItems()
        if changed {
            menus.relabel()
            _ = voiceOverAnnouncer.announce(text("island.action.mist"))
            Task { @MainActor [weak self] in
                guard let self else { return }
                await self.pluginNetworkGateway.setMistShieldActive(enabled)
                await self.kernelEventBus.publish(.mistShieldChanged(enabled: enabled))
                await self.refreshPinnedPluginMenus()
                await self.refreshContextSuggestions()
                await self.islandHost.refreshActiveIslandWidgetSnapshotsNow()
            }
        }
    }

    func apply(_ action: ShellAction) {
        for effect in state.apply(action) {
            switch effect {
            case .showHub: windows.showHub(activate: !automated)
            case .showSettings: windows.showSettings(activate: !automated)
            case .closeHub: windows.closeHub()
            case .closeSettings: windows.closeSettings()
            case .relabel:
                pluginLanguageBox.set(state.language)
                if !automated {
                    let chosen = state.language
                    _ = try? settingsStore.update { prefs in
                        prefs.language = chosen
                    }
                }
                menus.relabel()
                windows.relabel()
                islandHost.relabel()
                weftHost.relabel()
                clipboardStore.refreshLocalizedOutputs()
                syncIslandShelf()
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    let records = await self.taskEngine.currentSnapshots()
                    self.syncIslandTasks(records)
                }
            case .terminate:
                if automated {
                    cleanUp()
                } else {
                    NSApp.terminate(nil)
                }
            }
        }
    }

    @objc func toggleIsland(_ sender: Any?) { islandHost.toggleFromUserAction() }
    @objc func captureRegion(_ sender: Any?) {
        guard !automated, isPluginEnabled(CapturePlugin.pluginID) else { return }
        _ = captureCoordinator.beginInteractiveCapture()
    }
    @objc func captureRepeatLast(_ sender: Any?) {
        guard !automated, isPluginEnabled(CapturePlugin.pluginID) else { return }
        _ = captureCoordinator.repeatLastRegionCapture()
    }
    @objc func captureFullscreen(_ sender: Any?) {
        guard !automated, isPluginEnabled(CapturePlugin.pluginID) else { return }
        _ = captureCoordinator.beginFullscreenCapture()
    }
    @objc func captureDelayed(_ sender: Any?) {
        guard !automated, isPluginEnabled(CapturePlugin.pluginID) else { return }
        captureCoordinator.beginDelayedCapture()
    }
    @objc func captureScrolling(_ sender: Any?) {
        guard !automated, isPluginEnabled(CapturePlugin.pluginID) else { return }
        _ = captureCoordinator.beginScrollingCapture(direction: .vertical)
    }
    @objc func captureQuickRecord(_ sender: Any?) {
        guard !automated, isPluginEnabled(CapturePlugin.pluginID) else { return }
        _ = captureCoordinator.beginQuickRecording()
    }
    /// Deep-links any historical capture from WeaveWeft, Island, or Desk directly into Capture Studio with live non-destructive layers (`CAP-P3-02`).
    func openCaptureForLiveEditing(_ assetID: UUID) {
        guard isPluginEnabled(CapturePlugin.pluginID) else {
            selectedHubTab = .desk
            apply(.openHub)
            return
        }
        requestedCaptureSelectionID = assetID
        selectedHubTab = .captures
        apply(.openHub)
    }

    @objc func openHub(_ sender: Any?) { apply(.openHub) }
    @objc func openClipboardHistory(_ sender: Any?) {
        guard isPluginEnabled(ClipboardPlugin.pluginID) else { return }
        clipboardStore.refreshCaptureState()
        selectedHubTab = .clipboard
        apply(.openHub)
    }

    func excludeClipboardSource(_ bundleID: String) -> Bool {
        guard isPluginEnabled(ClipboardPlugin.pluginID), !bundleID.isEmpty,
              bundleID != Bundle.main.bundleIdentifier else { return false }
        do {
            let updated = try settingsStore.update { preferences in
                preferences.userSettings.excludedClipboardBundleIDs.insert(bundleID)
            }
            clipboardStore.applyExcludedClipboardApplications(updated.userSettings.excludedClipboardBundleIDs)
            return true
        } catch {
            return false
        }
    }

    @objc func pauseClipboardFromMenu(_ sender: NSMenuItem) {
        guard !automated, isPluginEnabled(ClipboardPlugin.pluginID) else { return }
        clipboardStore.pause(duration: sender.representedObject as? TimeInterval)
        menus.updateStatusIcon()
    }

    @objc func resumeClipboardFromMenu(_ sender: Any?) {
        guard !automated, isPluginEnabled(ClipboardPlugin.pluginID) else { return }
        clipboardStore.resume()
        menus.updateStatusIcon()
    }

    @objc func skipNextClipboardCopy(_ sender: Any?) {
        guard !automated, isPluginEnabled(ClipboardPlugin.pluginID) else { return }
        clipboardStore.skipNextCopy()
    }

    @objc func cancelSkippingClipboardCopy(_ sender: Any?) {
        guard !automated, isPluginEnabled(ClipboardPlugin.pluginID) else { return }
        clipboardStore.cancelSkippingNextCopy()
    }

    @objc func startClipboardFromMenu(_ sender: Any?) {
        guard !automated, isPluginEnabled(ClipboardPlugin.pluginID) else { return }
        openClipboardHistory(sender)
        let state = clipboardStore.requestInitialSystemAccess()
        if state == .systemAccessRestricted(.notDetermined) {
            JadeToastPresenter.shared.show(text("clipboard.access.copyFirstHint"), tone: .info, duration: 3.2)
        }
    }

    @objc func openClipboardAccessSettings(_ sender: Any?) {
        guard !automated, isPluginEnabled(ClipboardPlugin.pluginID) else { return }
        openClipboardHistory(sender)
        clipboardStore.openSystemSettingsForClipboardAccess()
    }

    @objc func openSettings(_ sender: Any?) { apply(.openSettings) }
    @objc func quit(_ sender: Any?) { apply(.quit) }

    private var hasCleanedUpSync = false
    private var asyncCleanupTask: Task<Void, Never>?

    func cleanUp() {
        performSynchronousCleanup()
        if asyncCleanupTask == nil {
            asyncCleanupTask = makeAsyncCleanupTask()
        }
    }

    /// Awaits asynchronous teardown (temp staging cleanup + plugin deactivation) before terminating the process.
    func cleanUpAsync() async {
        performSynchronousCleanup()
        if let existing = asyncCleanupTask {
            await existing.value
            return
        }
        let task = makeAsyncCleanupTask()
        asyncCleanupTask = task
        await task.value
    }

    private func performSynchronousCleanup() {
        guard !hasCleanedUpSync else { return }
        hasCleanedUpSync = true
        taskStreamObserver?.cancel()
        taskStreamObserver = nil
        if let activeAppObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(activeAppObserver)
            self.activeAppObserver = nil
        }
        if let systemThemeObserver {
            DistributedNotificationCenter.default().removeObserver(systemThemeObserver)
            self.systemThemeObserver = nil
        }
        captureCoordinator.shutDown()
        clipboardStore.stopMonitoring()
        clipboardStore.quickLookController.cleanUpStagedFiles()
        deskStore.stopObservingTasks()
        flowRunner.stopObservingTasks()
        archiveConvertStore.stopObservingTasks()
        screenshotWatcher.stop()
        weftHost.shutDown()
        jadePinManager.dismissAll()
        islandHost.shutDown()
        windows.shutDown()
        menus.uninstall()
    }

    private func makeAsyncCleanupTask() -> Task<Void, Never> {
        let isAutomated = automated
        let registry = pluginRegistry
        return Task {
            if !isAutomated {
                try? await DeskDragProviderFactory.clearStagedFiles()
                try? await ClipboardDragProviderFactory.clearStagedFiles()
            }
            await registry.deactivateAll()
        }
    }

    func finishAutomation() { if automated { stopRunLoop() } }

    private func startObservingExternalFrontmostApp() {
        guard !automated, activeAppObserver == nil else { return }
        let selfPID = ProcessInfo.processInfo.processIdentifier
        if let current = NSWorkspace.shared.frontmostApplication, current.processIdentifier != selfPID {
            lastExternalApplication = current
        }
        activeAppObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self,
                      let app = NSWorkspace.shared.frontmostApplication else {
                    return
                }
                if self.clipboardStore.captureState.isAccessRestricted {
                    self.clipboardStore.refreshCaptureState()
                }
                if app.processIdentifier != selfPID {
                    self.lastExternalApplication = app
                    let bundleID = app.bundleIdentifier
                    Task { [weak self] in
                        await self?.kernelEventBus.publish(.frontmostAppChanged(bundleID: bundleID))
                    }
                    if self.weftHost.isRevealed, !self.weftHost.isSearchActive,
                       WeaveWeftFullScreenDetector.isFrontmostAppFullScreen() {
                        self.weftHost.dismiss()
                    }
                }
            }
        }
    }

    private func startObservingTaskEngine() {
        guard taskStreamObserver == nil else { return }
        let stream = taskEngine.snapshots()
        taskStreamObserver = Task { @MainActor [weak self] in
            for await records in stream {
                guard !Task.isCancelled, let self else { break }
                self.syncIslandTasks(records)
            }
        }
    }

    private func syncIslandTasks(_ records: [TaskRecord]) {
        deliverPluginTaskFeedbackIfNeeded(for: records)
        let visibleRecords = records.filter { !$0.state.isTerminal || $0.state == .failed }
        let models = visibleRecords.prefix(5).map { record in
            TaskProgressDisplayModel(record: record, title: resolveTaskDisplayTitle(for: record))
        }
        islandHost.updateTasks(models)
    }

    func taskDisplayTitleFallback(for kind: String) -> String {
        switch kind {
        case "desk.export":
            return text("desk.task.export")
        case "capture.ocr":
            return text("island.task.ocr")
        case "archive.extractToDesk", "archive.extractToFolder":
            return text("island.task.extractArchive")
        case "archive.convertImages":
            return text("island.task.convertImages")
        default:
            if let preset = FlowPresetID(rawValue: kind) {
                switch preset {
                case .captureExtractClean:
                    return text("flow.preset.captureOCR.title")
                case .batchConvertImages:
                    return text("flow.preset.batchConvert.title")
                case .bundleArchiveZip:
                    return text("flow.preset.bundleZip.title")
                }
            }
            if kind.hasPrefix("flow.studio."),
               let uuid = UUID(uuidString: String(kind.dropFirst("flow.studio.".count))),
               let workflow = workflowOrchestrator.workflows.first(where: { $0.id == uuid }) {
                return workflow.name
            }
            return text("island.task.workflow")
        }
    }

    private func lookupAsset(id: UUID) -> WeaveAsset? {
        overlayAssets.first { $0.id == id }
    }

    private func wirePluginCallbacks() {
        clipboardStore.onViewPreferencesChanged = { [weak self] mode, reversed in
            guard let self, !self.automated else { return }
            _ = try? self.settingsStore.update { prefs in
                prefs.clipboardViewModeRawValue = mode.rawValue
                prefs.clipboardSortReversed = reversed
            }
        }
        deskStore.onViewPreferencesChanged = { [weak self] mode, reversed in
            guard let self, !self.automated else { return }
            _ = try? self.settingsStore.update { prefs in
                prefs.deskViewModeRawValue = mode.rawValue
                prefs.deskSortReversed = reversed
            }
        }
        clipboardStore.onPassiveCaptureChanged = { [weak self] in
            guard let self else { return }
            // Restarting snapshots existing files before accepting a new delivery.
            self.screenshotWatcher.stop()
            self.syncScreenshotWatcher(enabled: self.settingsStore.current.userSettings.watchSystemScreenshotsEnabled)
            self.menus.updateStatusIcon()
        }
        islandHost.onWeftRevealRequested = { [weak self] screen, openSearch in
            guard let self else { return }
            self.syncWeftAssets()
            self.weftHost.reveal(on: screen, openSearch: openSearch, ignoreFullScreenCheck: openSearch)
        }
        islandHost.onWeftDismissRequested = { [weak self] in
            self?.weftHost.dismiss()
        }
        islandHost.onPointerSampledForWeft = { [weak self] location, insideIsland in
            self?.weftHost.handlePointerSample(location: location, insideIslandZone: insideIsland)
        }
        islandHost.onFilesHungToWeft = { [weak self] urls in
            guard let self else { return }
            Task { @MainActor in
                _ = await self.deskStore.ingestDroppedURLs(urls)
                await self.clipboardStore.reload()
                self.syncIslandShelf()
                self.syncWeftAssets()
                self.weftHost.triggerBreeze()
                self.islandHost.triggerGoldRimPulse()
            }
        }
        islandHost.onFilesDroppedToFlow = { [weak self] workflowID, urls in
            self?.runFlowForDroppedFiles(workflowID: workflowID, urls: urls)
        }
        islandHost.onCancelTask = { [weak self] id in
            await self?.taskEngine.cancel(id: id)
        }
        islandHost.onTogglePasteQueueRequested = { [weak self] in
            self?.clipboardStore.togglePasteQueue()
        }
        islandHost.onClearPasteQueueRequested = { [weak self] in
            self?.clipboardStore.clearPasteQueue()
        }
        islandHost.onDynamicShortcutTriggered = { [weak self] actionID in
            Task { @MainActor [weak self] in
                _ = try? await self?.pluginRegistry.executeShortcut(actionID: actionID)
            }
        }
        islandHost.onShelfCopy = { [weak self] id, scope in
            guard let self else { return }
            guard let asset = await self.clipboardStore.lookupAsset(id: id, preferredScope: scope) else {
                self.presentClipboardOutcome(.copyFailed)
                return
            }
            let outcome = await self.clipboardStore.pasteOrCopy(asset, allowDirectPaste: false)
            self.presentClipboardOutcome(outcome)
        }
        islandHost.onShelfTogglePin = { [weak self] id, scope in
            guard let self, let asset = await self.clipboardStore.lookupAsset(id: id, preferredScope: scope) else { return }
            await self.clipboardStore.togglePin(asset)
            await self.deskStore.reload()
            self.syncIslandShelf()
            self.syncWeftAssets()
        }
        islandHost.onShelfRemove = { [weak self] id, scope in
            guard let self, let asset = await self.clipboardStore.lookupAsset(id: id, preferredScope: scope) else { return }
            if asset.scopes.contains(.deskResident) {
                // `deskStore.removeAssets` triggers `deskStore.reload()` -> `onInventoryChanged` -> `clipboardStore.reload()`.
                await self.deskStore.removeAssets(ids: [id])
            } else {
                await self.clipboardStore.remove(asset)
                await self.deskStore.reload()
            }
            self.syncIslandShelf()
            self.syncWeftAssets()
        }
        islandHost.onShelfPromoteToDesk = { [weak self] id, scope in
            guard let self, let asset = await self.clipboardStore.lookupAsset(id: id, preferredScope: scope) else { return }
            await self.clipboardStore.promoteToDesk(asset)
            await self.deskStore.reload()
            self.syncIslandShelf()
            self.syncWeftAssets()
        }
        islandHost.onShelfQuickLook = { [weak self] id, scope in
            guard let self, let asset = await self.clipboardStore.lookupAsset(id: id, preferredScope: scope) else { return }
            _ = await self.clipboardStore.previewWithQuickLook(asset)
        }
        islandHost.makeShelfDragProvider = { [weak self] id in
            guard let self, let asset = self.lookupAsset(id: id) else {
                return NSItemProvider()
            }
            return self.clipboardStore.makeDragItemProvider(for: asset)
        }
        islandHost.onOpenIslandSettings = { [weak self] in
            self?.openIslandSettings()
        }
        islandHost.onOpenToolboxRequested = { [weak self] in
            guard let self else { return }
            self.selectedDynamicPluginTabID = nil
            if self.isPluginEnabled(ArchiveConvertPlugin.pluginID) {
                self.selectedHubTab = .toolbox
            }
            self.apply(.openHub)
        }
        islandHost.onRunPrimaryFlowRequested = { [weak self] in
            guard let self else { return }
            self.selectedDynamicPluginTabID = nil
            if self.isPluginEnabled(FlowPlugin.pluginID) {
                self.selectedHubTab = .flow
            }
            self.apply(.openHub)
        }
        islandHost.onQuickUpdateIslandPreferences = { [weak self] transform in
            self?.updateIslandPreferences(transform)
        }
        islandHost.onRenderIslandWidget = { [weak self] pluginID, widgetID, size, isCompartment in
            guard let self else { return nil }
            return await self.pluginRegistry.renderIslandWidget(
                pluginID: pluginID,
                widgetID: widgetID,
                size: size,
                isCompartment: isCompartment
            )
        }
        islandHost.onHandleIslandWidgetAction = { [weak self] event, widgetID, size, isCompartment in
            guard let self else { return nil }
            return await self.pluginRegistry.handleIslandWidgetAction(
                event,
                widgetID: widgetID,
                size: size,
                isCompartment: isCompartment
            )
        }
        islandHost.onFetchIslandLiveWingSnapshots = { [weak self] in
            guard let self else { return [] }
            let entries = await self.pluginRegistry.activeIslandLiveWingSnapshots()
            return entries.map(\.snapshot)
        }
        islandHost.localizeForPlugin = { [weak self] key, pluginID in
            guard let self else { return key }
            return self.localizedPluginText(key, pluginID: pluginID)
        }
        jadePinManager.onHeldAssetIDsChanged = { [weak self] ids in
            self?.weftHost.setHeldAssetIDs(ids)
        }

        weftHost.onBeforeReveal = { [weak self] in
            self?.islandHost.collapseForExternalStage()
        }
        weftHost.onVisibilityChanged = { [weak self] visible in
            self?.islandHost.setWeftVisible(visible)
        }
        weftHost.onCopyAsset = { [weak self] asset, plainTextOnly, yieldFocus in
            guard let self else { return .copyFailed }
            return await self.clipboardStore.pasteOrCopy(asset, plainTextOnly: plainTextOnly, yieldFocus: yieldFocus)
        }
        weftHost.onCopyAssetWithoutPaste = { [weak self] asset, plainTextOnly in
            guard let self else { return .copyFailed }
            return await self.clipboardStore.pasteOrCopy(asset, plainTextOnly: plainTextOnly, allowDirectPaste: false)
        }
        weftHost.onCopyText = { [weak self] text in
            self?.clipboardStore.copyText(text) ?? false
        }
        weftHost.onCopyRawTemplate = { [weak self] asset in
            guard let self else { return .copyFailed }
            return await self.clipboardStore.pasteOrCopy(
                asset,
                plainTextOnly: true,
                yieldFocus: false,
                allowDirectPaste: false,
                expandTemplate: false
            )
        }
        weftHost.onToggleBoardMembership = { [weak self] asset, boardID in
            guard let self else { return }
            _ = await self.clipboardStore.toggleBoardMembership(asset, boardID: boardID)
            await self.deskStore.reload()
            self.syncWeftAssets()
        }
        weftHost.onTogglePin = { [weak self] asset in
            guard let self else { return }
            await self.clipboardStore.togglePin(asset)
            await self.deskStore.reload()
            self.syncWeftAssets()
        }
        weftHost.onPromoteToDesk = { [weak self] asset in
            guard let self else { return }
            await self.clipboardStore.promoteToDesk(asset)
            await self.deskStore.reload()
            self.syncWeftAssets()
        }
        weftHost.onExtractOCR = { [weak self] asset in
            guard let self else { return nil }
            let result = await self.clipboardStore.extractTextFromImage(asset, copyToPasteboard: true)
            self.syncWeftAssets()
            return result
        }
        weftHost.onUpdateText = { [weak self] asset, nextText in
            guard let self else { return }
            _ = await self.clipboardStore.updateTextAsset(asset, newText: nextText, saveAsNew: false)
            self.syncWeftAssets()
        }
        weftHost.isInlineEditSourceAvailable = { [weak self] asset in
            guard let self else { return false }
            let repository = self.clipboardStore.repository(for: asset)
            let scope: RetentionScope = asset.scopes.contains(.deskResident) ? .deskResident : .clipboardHistory
            return try await repository.asset(id: asset.id, in: scope) != nil
        }
        weftHost.onApplyTransform = { [weak self] kind, asset in
            guard let self else { return nil }
            return await self.clipboardStore.applyTransform(kind, to: asset, replaceInPlace: false)
        }
        weftHost.pluginTransformsProvider = { [weak self] asset in
            self?.pluginTransforms(for: asset) ?? []
        }
        weftHost.onApplyPluginTransform = { [weak self] pluginID, transformID, asset in
            await self?.applyPluginTransform(pluginID: pluginID, transformID: transformID, asset: asset)
        }
        weftHost.matchingFlowsProvider = { [weak self] assets in
            self?.matchingFlows(for: assets) ?? []
        }
        weftHost.onRunFlowForAssets = { [weak self] workflowID, assets in
            self?.runFlowDirectly(workflowID: workflowID, assets: assets)
        }
        weftHost.onOpenAssetsInFlowStudio = { [weak self] assets in
            guard let self, !assets.isEmpty else { return }
            let scope: RetentionScope = assets.allSatisfy { $0.scopes.contains(.clipboardHistory) && !$0.scopes.contains(.deskResident) }
                ? .clipboardHistory
                : .deskResident
            self.sendSelectionToFlow(Set(assets.map(\.id)), from: scope)
        }
        weftHost.onQuickLook = { [weak self] asset in
            guard let self else { return }
            if asset.scopes.contains(.deskResident) {
                _ = await self.deskStore.previewWithQuickLook(asset)
            } else {
                _ = await self.clipboardStore.previewWithQuickLook(asset)
            }
        }
        weftHost.onOpenInHub = { [weak self] asset in
            guard let self else { return }
            if asset.contentFingerprint.hasPrefix("capture-png:"),
               self.isPluginEnabled(CapturePlugin.pluginID) {
                self.openCaptureForLiveEditing(asset.id)
                return
            }
            self.selectedHubTab = asset.scopes.contains(.clipboardHistory) ? .clipboard : .desk
            self.apply(.openHub)
        }
        weftHost.onDropExternalFiles = { [weak self] urls in
            guard let self else { return }
            _ = await self.deskStore.ingestDroppedURLs(urls)
            await self.clipboardStore.reload()
            self.syncWeftAssets()
            self.weftHost.triggerBreeze()
        }
        weftHost.onHoldOnScreen = { [weak self] asset in
            guard let self else { return }
            await self.holdAssetOnScreen(asset)
        }
        weftHost.makeDragProvider = { [weak self] asset in
            guard let self else { return NSItemProvider(object: asset.defaultDisplayTitle as NSString) }
            return self.clipboardStore.makeDragItemProvider(for: asset)
        }
        weftHost.thumbnailProvider = { [weak self] id in
            guard let self else { return nil }
            return self.clipboardStore.thumbnails[id] ?? self.deskStore.thumbnails[id]
        }
        weftHost.requestThumbnail = { [weak self] asset in
            guard let self else { return }
            self.requestThumbnailOnce(for: asset)
        }
        islandHost.onSearchRetainedAssets = { [weak self] query, masked in
            guard let self else { return [] }
            return await self.clipboardStore.searchIslandAssets(
                query, masked: masked, includesClipboard: self.isPluginEnabled(ClipboardPlugin.pluginID)
            )
        }
        weftHost.onSearchRetainedAssets = { [weak self] query, masked in
            guard let self else { return [] }
            async let desk = self.clipboardStore.searchRetainedAssets(in: .deskResident, query: query, masked: masked)
            async let clipboard = self.isPluginEnabled(ClipboardPlugin.pluginID)
                ? self.clipboardStore.searchRetainedAssets(in: .clipboardHistory, query: query, masked: masked) : []
            let (deskMatches, clipboardMatches) = await (desk, clipboard)
            var seen: Set<UUID> = []
            return (deskMatches + clipboardMatches).filter { seen.insert($0.id).inserted }
        }

        clipboardStore.onPinboardsChanged = { [weak self] boards in
            guard let self else { return }
            var updated = self.settingsStore.current.userSettings
            updated.clipboardPinboards = boards
            self.updateClipboardSettings(updated)
        }
        clipboardStore.onTriggerAutomationWorkflow = { [weak self] workflowID, assetID in
            guard let self,
                  self.isPluginEnabled(FlowPlugin.pluginID),
                  !self.clipboardStore.mistEnabled else { return }
            self.runFlowDirectly(workflowID: workflowID, assetIDs: [assetID], scope: .clipboardHistory)
        }
        clipboardStore.onSearchCatalogUpdated = { [weak self] items in
            self?.islandHost.registerSearchItems(items)
            self?.syncIslandShelf()
            self?.syncWeftAssets()
            self?.weftHost.refreshRetainedSearch()
        }
        deskStore.onItemsChanged = { [weak self] in
            self?.syncIslandShelf()
            self?.syncWeftAssets()
        }
        deskStore.onThumbnailLoaded = { [weak self] assetID in
            self?.weftHost.notifyThumbnailLoaded(assetID)
            self?.syncIslandShelf()
        }
        clipboardStore.onThumbnailLoaded = { [weak self] assetID in
            self?.weftHost.notifyThumbnailLoaded(assetID)
            self?.syncIslandShelf()
        }
        deskStore.onInventoryChanged = { [weak self] in
            Task { @MainActor in
                await self?.clipboardStore.reload()
            }
        }
        deskStore.pasteboardWriter = { [weak self] asset, blobData in
            guard let self else { return false }
            return self.clipboardStore.broker.writeBack(asset: asset, blobData: blobData, currentHostOnly: true)
        }
        clipboardStore.onWingClaimChanged = { [weak self] claim in
            guard let self else { return }
            if let claim {
                self.islandHost.submitWingClaim(claim)
            } else {
                self.islandHost.withdrawWingClaims(forPluginID: ClipboardPlugin.pluginID)
            }
        }
        clipboardStore.onQueueChanged = { [weak self] queue in
            self?.weftHost.setQueueOrdinals(queue.ordinalByAssetID)
            self?.islandHost.updatePasteQueue(active: queue.isActive, count: queue.count, mode: queue.mode)
        }
        clipboardStore.onQueueWingClaimChanged = { [weak self] claim in
            guard let self else { return }
            if let claim {
                self.islandHost.submitWingClaim(claim)
            } else {
                self.islandHost.withdrawWingClaims(forPluginID: "builtin.clipboard.queue")
            }
        }
        clipboardStore.onDeliberateCollect = { [weak self] summary in
            guard let self else { return }
            Task { @MainActor in
                await self.deskStore.reload()
            }
            self.islandHost.triggerDeliberateCollect(summary: summary, sourcePoint: nil, sourceScreenID: nil)
        }
        flowRunner.clipboardInputRepository = { [weak self] in self?.clipboardStore.repository }
        workflowOrchestrator.clipboardInputRepository = { [weak self] in self?.clipboardStore.repository }
        workflowOrchestrator.isMistShieldActive = { [weak self] in self?.clipboardStore.mistEnabled ?? false }
        workflowOrchestrator.captureOperatorProvider = capturePlugin.flowOperatorProvider
        flowRunner.onWritePasteboardText = { [weak self] text in
            if let self {
                self.writeSuppressedTextToPasteboard(text)
            } else {
                CaptureCoordinator.defaultTextPasteboardWrite(text)
            }
        }
        flowRunner.onAssetsProduced = { [weak self] produced in
            guard let self else { return }
            Task { @MainActor in
                await self.deskStore.reload()
            }
            if let first = produced.first {
                self.islandHost.triggerDeliberateCollect(
                    summary: first.defaultDisplayTitle,
                    sourcePoint: nil,
                    sourceScreenID: nil,
                    assetUUID: first.id,
                    kind: first.kind,
                    thumbnail: self.deskStore.thumbnails[first.id] ?? self.clipboardStore.thumbnails[first.id],
                    isPinned: first.isPinned
                )
                _ = self.voiceOverAnnouncer.announce(
                    self.clipboardStore.mistEnabled ? MistShieldMask.fixedPlaceholder : first.defaultDisplayTitle
                )
            }
        }
        workflowOrchestrator.onWritePasteboardText = { [weak self] text in
            if let self {
                self.writeSuppressedTextToPasteboard(text)
            } else {
                CaptureCoordinator.defaultTextPasteboardWrite(text)
            }
        }
        workflowOrchestrator.onAssetsProduced = { [weak self] produced in
            guard let self else { return }
            Task { @MainActor in
                await self.deskStore.reload()
            }
            if let first = produced.first {
                self.islandHost.triggerDeliberateCollect(
                    summary: first.defaultDisplayTitle,
                    sourcePoint: nil,
                    sourceScreenID: nil,
                    assetUUID: first.id,
                    kind: first.kind,
                    thumbnail: self.deskStore.thumbnails[first.id] ?? self.clipboardStore.thumbnails[first.id],
                    isPinned: first.isPinned
                )
                _ = self.voiceOverAnnouncer.announce(
                    self.clipboardStore.mistEnabled ? MistShieldMask.fixedPlaceholder : first.defaultDisplayTitle
                )
            }
        }
        workflowOrchestrator.onWorkflowsChanged = { [weak self] _ in
            guard let self else { return }
            self.syncIslandDropFlows()
            Task { @MainActor [weak self] in
                guard let self else { return }
                await self.flowPlugin.refreshMenuBarSnapshot()
                let activeShortcuts = await self.pluginRegistry.activeShortcutDescriptors()
                self.islandHost.syncPluginShortcuts(
                    activeDescriptors: activeShortcuts,
                    disabledOwnerIDs: self.disabledPluginIDs,
                    persistedBindings: self.settingsStore.current.shortcutBindings
                )
                await self.syncDynamicPluginContributions()
            }
        }
        archiveConvertStore.onAssetsProduced = { [weak self] produced in
            guard let self else { return }
            Task { @MainActor in
                await self.deskStore.reload()
            }
            if let first = produced.first {
                self.islandHost.triggerDeliberateCollect(
                    summary: first.defaultDisplayTitle,
                    sourcePoint: nil,
                    sourceScreenID: nil,
                    assetUUID: first.id,
                    kind: first.kind,
                    thumbnail: self.deskStore.thumbnails[first.id] ?? self.clipboardStore.thumbnails[first.id],
                    isPinned: first.isPinned
                )
                _ = self.voiceOverAnnouncer.announce(
                    self.clipboardStore.mistEnabled ? MistShieldMask.fixedPlaceholder : first.defaultDisplayTitle
                )
            }
        }
        captureCoordinator.shouldIncludeClipboardScopeOnCopy = { [weak self] in
            guard let self else { return false }
            return self.isPluginEnabled(ClipboardPlugin.pluginID) && !self.clipboardStore.isMemoryOnly
        }
        captureCoordinator.onCaptureHistoryRecorded = { [weak self] asset, output in
            guard let self else { return }
            let encodedData = output.pngData
            let fallbackCG = output.cgImage
            Task { @MainActor in
                let downsampledCG: CGImage? = await Task.detached(priority: .userInitiated) {
                    ThumbnailService.downsample(data: encodedData, maxPixelSize: 320)
                }.value
                let resolvedCG = downsampledCG ?? fallbackCG
                let previewThumb = NSImage(
                    cgImage: resolvedCG,
                    size: NSSize(width: resolvedCG.width, height: resolvedCG.height)
                )

                var clipboardAssetID = asset.id
                if self.isPluginEnabled(ClipboardPlugin.pluginID),
                   self.clipboardStore.isMemoryOnly {
                    if let memAsset = await self.clipboardStore.recordCapturedImageInClipboardHistory(
                        imageData: output.pngData,
                        fileExtension: output.format.fileExtension,
                        pixelWidth: output.region.pixelWidth,
                        pixelHeight: output.region.pixelHeight,
                        sourceBundleID: output.sourceBundleID
                    ) {
                        clipboardAssetID = memAsset.id
                    }
                }
                self.deskStore.seedThumbnail(for: asset.id, image: previewThumb)
                if self.isPluginEnabled(ClipboardPlugin.pluginID) {
                    self.clipboardStore.seedThumbnail(for: clipboardAssetID, image: previewThumb)
                }
                await self.deskStore.reload()
                await self.clipboardStore.reload()
                if self.deskStore.thumbnails[asset.id] == nil {
                    self.deskStore.seedThumbnail(for: asset.id, image: previewThumb)
                }
                if self.isPluginEnabled(ClipboardPlugin.pluginID),
                   self.clipboardStore.thumbnails[clipboardAssetID] == nil {
                    self.clipboardStore.seedThumbnail(for: clipboardAssetID, image: previewThumb)
                }
                if self.selectedHubTab == .captures,
                   asset.contentFingerprint.hasPrefix("capture-png:") {
                    self.requestedCaptureSelectionID = asset.id
                }
            }
        }
        captureCoordinator.onAssetCollected = { [weak self] asset, region in
            guard let self else { return }
            let centerPoint = CGPoint(x: region.globalPointsRect.midX, y: region.globalPointsRect.midY)
            Task { @MainActor in
                var previewThumb = self.deskStore.thumbnails[asset.id] ?? self.clipboardStore.thumbnails[asset.id]
                if previewThumb == nil,
                   case .managedBlob(let blobID, let ext) = asset.payloadLocation,
                   let data = try? await self.deskStore.repository.readManagedBlob(id: blobID, fileExtension: ext) {
                    if let cg = await Task.detached(priority: .userInitiated, operation: {
                        ThumbnailService.downsample(data: data, maxPixelSize: 320)
                    }).value {
                        previewThumb = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
                    } else {
                        previewThumb = NSImage(data: data)
                    }
                }
                if let previewThumb {
                    self.deskStore.seedThumbnail(for: asset.id, image: previewThumb)
                    if asset.scopes.contains(.clipboardHistory) {
                        self.clipboardStore.seedThumbnail(for: asset.id, image: previewThumb)
                    }
                }
                self.islandHost.triggerDeliberateCollect(
                    summary: asset.defaultDisplayTitle,
                    sourcePoint: centerPoint,
                    sourceScreenID: region.displayID,
                    assetUUID: asset.id,
                    kind: asset.kind,
                    thumbnail: previewThumb,
                    isPinned: asset.isPinned
                )
                self.islandHost.triggerGoldRimPulse()
                self.weftHost.triggerBreeze()
                await self.deskStore.reload()
                if let previewThumb, self.deskStore.thumbnails[asset.id] == nil {
                    self.deskStore.seedThumbnail(for: asset.id, image: previewThumb)
                }
                if self.selectedHubTab == .captures,
                   asset.contentFingerprint.hasPrefix("capture-png:") {
                    self.requestedCaptureSelectionID = asset.id
                }
                self.syncIslandShelf()
                self.syncWeftAssets()
            }
        }
        captureCoordinator.onAssetMetadataIndexed = { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in
                await self.deskStore.reload()
                await self.clipboardStore.reload()
            }
        }
        captureCoordinator.onAssetUpdated = { [weak self] updated in
            guard let self else { return }
            self.deskStore.invalidateThumbnail(for: updated.id)
            self.clipboardStore.invalidateThumbnail(for: updated.id)
            Task { @MainActor in
                await self.deskStore.reload()
                await self.clipboardStore.reload()
                self.deskStore.ensureThumbnail(for: updated)
                if updated.scopes.contains(.clipboardHistory) {
                    self.clipboardStore.ensureThumbnail(for: updated)
                }
                self.syncIslandShelf()
                self.syncWeftAssets()
            }
        }
        captureCoordinator.onTextExtracted = { [weak self] _ in
            guard let self else { return }
            self.islandHost.triggerDeliberateCollect(
                summary: self.text("capture.ocr.copied"),
                sourcePoint: nil,
                sourceScreenID: nil
            )
        }
        captureCoordinator.onSendCapturedAssetToFlow = { [weak self] asset in
            let scope: RetentionScope = asset.scopes.contains(.deskResident) ? .deskResident : .captureHistory
            self?.sendSelectionToFlow([asset.id], from: scope)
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
