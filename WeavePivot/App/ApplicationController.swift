import AppKit
import EventKit
import ImageIO
import Observation
import os
import SwiftUI
import UniformTypeIdentifiers
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveFlowEngine
import WeaveDesignSystem
import WeaveMediaUI
import WeaveArchiveConvertPlugin
import WeaveCalendarPlugin
import WeaveCapturePlugin
import WeaveClipboardPlugin
import WeaveDeskPlugin
import WeaveFlowPlugin
import WeaveMediaControlPlugin
import WeaveMenuBarPlugin
import WeaveQuickNotePlugin
import WeaveTranslatePlugin
import WeaveZhiweiPlugin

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
    var settingsStore: SettingsStore?
    var pluginSettingsStore: PluginSettingsStore?

    init(
        persistentURLs: (database: URL, blobs: URL)? = nil,
        enablePersistentBootstrapInAutomatedMode: Bool = false,
        initialClipboardPersistenceOverride: Bool? = nil,
        openHooks: SQLiteAssetRepository.OpenHooks? = nil,
        pasteboard: NSPasteboard? = nil,
        settingsStore: SettingsStore? = nil,
        pluginSettingsStore: PluginSettingsStore? = nil
    ) {
        self.persistentURLs = persistentURLs
        self.enablePersistentBootstrapInAutomatedMode = enablePersistentBootstrapInAutomatedMode
        self.initialClipboardPersistenceOverride = initialClipboardPersistenceOverride
        self.openHooks = openHooks
        self.pasteboard = pasteboard
        self.settingsStore = settingsStore
        self.pluginSettingsStore = pluginSettingsStore
    }
}

/// Composition/lifecycle root connecting Shell, `PluginRegistry`, `WeaveKernel/StageHosts`, and V0.1 plugins.
@MainActor
@Observable
final class ApplicationController: NSObject {
    @ObservationIgnored let appearanceState = ShellAppearanceState()
    @ObservationIgnored let pluginState = PluginEcosystemState()
    @ObservationIgnored let runtimeState = ShellRuntimeState()

    /// Core shell lifecycle state; language updates mirror onto `appearanceState`.
    var state = ShellState() {
        didSet {
            appearanceState.syncLanguage(state.language)
        }
    }
    var currentUserSettings: UserSettings = .defaults {
        didSet {
            appearanceState.sync(from: currentUserSettings)
            runtimeState.sync(from: currentUserSettings)
        }
    }
    var flowWorkspaceMode: FlowWorkspaceMode = .studio

    // MARK: - Domain-Sliced Forwarding Accessors (`Stage 3 Wave 1B`)

    var disabledPluginIDs: Set<String> {
        get { pluginState.disabledPluginIDs }
        set { pluginState.disabledPluginIDs = newValue }
    }
    var pluginSnapshots: [PluginSnapshot] {
        get { pluginState.pluginSnapshots }
        set { pluginState.pluginSnapshots = newValue }
    }
    var activePluginSettingsDescriptors: [PluginSettingsDescriptor] {
        get { pluginState.activePluginSettingsDescriptors }
        set { pluginState.activePluginSettingsDescriptors = newValue }
    }
    var permissionAuditEntries: [OSPermissionAuditEntry] {
        get { pluginState.permissionAuditEntries }
        set { pluginState.permissionAuditEntries = newValue }
    }
    var pluginSettingsRevision: UInt64 {
        get { pluginState.pluginSettingsRevision }
        set { pluginState.pluginSettingsRevision = newValue }
    }
    var pluginNetworkRevision: UInt64 {
        get { pluginState.pluginNetworkRevision }
        set { pluginState.pluginNetworkRevision = newValue }
    }
    var pluginSecretRevision: UInt64 {
        get { pluginState.pluginSecretRevision }
        set { pluginState.pluginSecretRevision = newValue }
    }
    var pluginAutoRefreshRevision: UInt64 {
        get { pluginState.pluginAutoRefreshRevision }
        set { pluginState.pluginAutoRefreshRevision = newValue }
    }
    var activeWorkspaceProfile: WorkspaceProfile? {
        get { pluginState.activeWorkspaceProfile }
        set { pluginState.activeWorkspaceProfile = newValue }
    }
    var isSafeModeActive: Bool {
        get { pluginState.isSafeModeActive }
        set { pluginState.isSafeModeActive = newValue }
    }
    var customWorkspaceProfiles: [CustomWorkspaceProfile] {
        get { pluginState.customWorkspaceProfiles }
        set { pluginState.customWorkspaceProfiles = newValue }
    }
    var activeCustomProfileID: UUID? {
        get { pluginState.activeCustomProfileID }
        set { pluginState.activeCustomProfileID = newValue }
    }
    var installedExternalPlugins: [InstalledExternalPluginRecord] {
        get { pluginState.installedExternalPlugins }
        set { pluginState.installedExternalPlugins = newValue }
    }
    var verifiedPluginCatalogs: [VerifiedPluginCatalog] {
        get { pluginState.verifiedPluginCatalogs }
        set { pluginState.verifiedPluginCatalogs = newValue }
    }
    var trustedCatalogKeys: [PluginCatalogTrustedKey] {
        get { pluginState.trustedCatalogKeys }
        set { pluginState.trustedCatalogKeys = newValue }
    }
    var activeDeclarativeHubTabs: [(pluginID: String, descriptor: HubSidebarDescriptor)] {
        get { pluginState.activeDeclarativeHubTabs }
        set { pluginState.activeDeclarativeHubTabs = newValue }
    }
    var activeToolboxTools: [PluginToolboxToolDescriptor] {
        get { pluginState.activeToolboxTools }
        set { pluginState.activeToolboxTools = newValue }
    }
    var activeMenuBarItems: [PluginMenuBarItemDescriptor] {
        get { pluginState.activeMenuBarItems }
        set { pluginState.activeMenuBarItems = newValue }
    }
    var pinnedMenuBarPluginIDs: Set<String> {
        get { pluginState.pinnedMenuBarPluginIDs }
        set { pluginState.pinnedMenuBarPluginIDs = newValue }
    }
    var pinnedPluginMenus: [PinnedPluginMenu] {
        get { pluginState.pinnedPluginMenus }
        set { pluginState.pinnedPluginMenus = newValue }
    }
    var uninstallingPluginIDs: Set<String> {
        get { pluginState.uninstallingPluginIDs }
        set { pluginState.uninstallingPluginIDs = newValue }
    }
    var activeClipboardPolicies: [PluginClipboardPolicyContribution] {
        get { pluginState.activeClipboardPolicies }
        set { pluginState.activeClipboardPolicies = newValue }
    }
    var deskPluginSuggestions: [PluginContextSuggestion] {
        get { pluginState.deskPluginSuggestions }
        set { pluginState.deskPluginSuggestions = newValue }
    }
    var toolboxPluginSuggestions: [PluginContextSuggestion] {
        get { pluginState.toolboxPluginSuggestions }
        set { pluginState.toolboxPluginSuggestions = newValue }
    }
    var workspacePluginSearchResults: [PluginSearchResult] {
        get { pluginState.workspacePluginSearchResults }
        set { pluginState.workspacePluginSearchResults = newValue }
    }
    var activeDeskContextCache: [(pluginID: String, descriptor: DeskContextActionDescriptor)] {
        get { pluginState.activeDeskContextCache }
        set { pluginState.activeDeskContextCache = newValue }
    }
    var activeAssetTransformCache: [PluginAssetTransformDescriptor] {
        get { pluginState.activeAssetTransformCache }
        set { pluginState.activeAssetTransformCache = newValue }
    }

    var systemIsDark: Bool {
        get { appearanceState.systemIsDark }
        set { appearanceState.systemIsDark = newValue }
    }
    var accentMaterial: JadeMaterial {
        get { appearanceState.accentMaterial }
        set { appearanceState.accentMaterial = newValue }
    }
    var selectedHubTab: ShellHubSidebarTab {
        get { appearanceState.selectedHubTab }
        set { appearanceState.selectedHubTab = newValue }
    }
    var selectedDynamicPluginTabID: String? {
        get { appearanceState.selectedDynamicPluginTabID }
        set { appearanceState.selectedDynamicPluginTabID = newValue }
    }
    var requestedCaptureSelectionID: UUID? {
        get { appearanceState.requestedCaptureSelectionID }
        set { appearanceState.requestedCaptureSelectionID = newValue }
    }
    var requestedSettingsDestination: SettingsDestination? {
        get { appearanceState.requestedSettingsDestination }
        set { appearanceState.requestedSettingsDestination = newValue }
    }

    var developerModeEnabled: Bool {
        get { runtimeState.developerModeEnabled }
        set { runtimeState.developerModeEnabled = newValue }
    }
    var isStorageDegraded: Bool {
        get { runtimeState.isStorageDegraded }
        set { runtimeState.isStorageDegraded = newValue }
    }
    var storageDegradedReason: String? {
        get { runtimeState.storageDegradedReason }
        set { runtimeState.storageDegradedReason = newValue }
    }
    var launchAtLoginState: LaunchAtLoginState {
        get { runtimeState.launchAtLoginState }
        set { runtimeState.launchAtLoginState = newValue }
    }
    var managedStorageBytes: Int64 {
        get { runtimeState.managedStorageBytes }
        set { runtimeState.managedStorageBytes = newValue }
    }
    private(set) var isCopyingDiagnostics: Bool {
        get { runtimeState.isCopyingDiagnostics }
        set { runtimeState.isCopyingDiagnostics = newValue }
    }

    @ObservationIgnored var pinnedMenuRefreshGeneration: UInt64 = 0
    @ObservationIgnored var pluginEcosystemConfiguration: Task<Void, Never>?
    @ObservationIgnored var pluginAutoRefreshTasks: [String: (intervalMinutes: Int, task: Task<Void, Never>)] = [:]
    @ObservationIgnored var workspacePluginSearchQuery = ""
    @ObservationIgnored var workspacePluginSearchGeneration: UInt64 = 0
    @ObservationIgnored var deferredAppearanceRuntimeGeneration: UInt64 = 0
    @ObservationIgnored var deferredAppearanceRuntimeTask: Task<Void, Never>?
    @ObservationIgnored private var bypassQuitConfirmationOnce = false
    @ObservationIgnored var terminationRequestPending = false

    func quitSkippingConfirmation() {
        bypassQuitConfirmationOnce = true
        quit(nil)
    }

    func consumeBypassQuitConfirmation() -> Bool {
        defer { bypassQuitConfirmationOnce = false }
        return bypassQuitConfirmationOnce
    }

    var appearancePreferences: AppearancePreferences {
        appearanceState.appearancePreferences
    }

    var resolvedColorScheme: ColorScheme {
        appearanceState.resolvedColorScheme
    }

    static let developerModeDefaultsKey = SettingsStore.legacyDeveloperModeDefaultsKey

    var showsDesignSystemSettings: Bool {
        #if DEBUG || WEAVE_DEV_UI
        return runtimeState.developerModeEnabled
        #else
        return false
        #endif
    }

    func toggleDeveloperMode() {
        guard !automated || storageConfiguration?.settingsStore != nil else { return }
        let next = !runtimeState.developerModeEnabled
        runtimeState.developerModeEnabled = next
        WeaveBoundaryDiagnostics.run(domain: .settings, operation: "settings.toggleDeveloperMode") {
            _ = try settingsStore.setDeveloperModeEnabled(next)
        }
    }
    let appBuildInfo: AppBuildInfo
    let automated: Bool
    let suppressesMotion: Bool
    let storageConfiguration: ApplicationStorageConfiguration?

    var allowsPersistentStorage: Bool {
        !automated || storageConfiguration?.enablePersistentBootstrapInAutomatedMode == true
    }

    var resolvedPersistentStorageURLs: (database: URL, blobs: URL) {
        storageConfiguration?.persistentURLs ?? ClipboardStore.defaultStorageURLs()
    }
    @ObservationIgnored lazy var launchAtLoginController: any LaunchAtLoginControlling =
        automated ? InMemoryLaunchAtLoginController() : SystemLaunchAtLoginController()
    @ObservationIgnored lazy var appUpdater = makeAppUpdater()
    @ObservationIgnored var exitCode: Int32 = 0
    @ObservationIgnored lazy var pluginRegistry = PluginRegistry()
    @ObservationIgnored let kernelEventBus = KernelEventBus()
    @ObservationIgnored let assetWindows = AssetWindowController()
    @ObservationIgnored var onboardingControllerStorage: OnboardingWindowController?
    var onboardingController: OnboardingWindowController {
        if let existing = onboardingControllerStorage {
            return existing
        }
        let created = OnboardingWindowController(controller: self)
        onboardingControllerStorage = created
        return created
    }
    var visibleOnboardingWindow: NSWindow? {
        onboardingControllerStorage?.window
    }
    @ObservationIgnored let themeTransitionCoordinator = JadeWindowThemeTransitionCoordinator()
    @ObservationIgnored let windowPortalCoordinator = JadeWindowPortalCoordinator()
    @ObservationIgnored var pendingHubLaunchSource: WindowLaunchSource?
    @ObservationIgnored var pendingSettingsLaunchSource: WindowLaunchSource?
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
    @ObservationIgnored var lastFrameZeroDeliberateCollectUptime: TimeInterval = 0
    @ObservationIgnored var pluginIntentGeneration: UInt64 = 0
    @ObservationIgnored var pendingPluginNetworkAuthSyncTask: Task<Void, Never>?
    @ObservationIgnored var hasCleanedUpSync = false
    @ObservationIgnored var asyncCleanupTask: Task<Void, Never>?
    @ObservationIgnored var mistDragCleanupTask: Task<Void, Never>?
    @ObservationIgnored var mistSideEffectsTask: Task<Void, Never>?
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
    @ObservationIgnored lazy var settingsStore: SettingsStore = {
        if let injected = storageConfiguration?.settingsStore {
            return injected
        }
        return automated
            ? SettingsStore(mode: .ephemeral)
            : SettingsStore.makeProductionPersistent()
    }()
    @ObservationIgnored lazy var pluginSettingsStore: PluginSettingsStore = {
        if let injected = storageConfiguration?.pluginSettingsStore {
            return injected
        }
        return automated
            ? PluginSettingsStore(mode: .ephemeral)
            : PluginSettingsStore.makeProductionPersistent()
    }()
    @ObservationIgnored lazy var windows = ShellWindowController(controller: self)
    @ObservationIgnored lazy var permissionCenter = PermissionCenterWindowController(controller: self)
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

    let deskRunResults = DeskRunResultsPresentation()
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
    @ObservationIgnored let pluginSensitiveFilterBox = PluginSensitiveFilterBox()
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
        persistsFavorites: !automated || storageConfiguration?.pluginSettingsStore != nil,
        pluginSettingsStore: pluginSettingsStore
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
    @ObservationIgnored lazy var translationRouter: TranslationRouter = makeTranslationRouter()
    @ObservationIgnored lazy var translatePlugin = WeaveTranslatePlugin(
        hostActions: makeTranslateHostActions()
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
    @ObservationIgnored lazy var smokeMockMenuBarScanner: MockMenuBarScanner? = automated
        ? MockMenuBarScanner(trusted: true)
        : nil
    @ObservationIgnored lazy var smokeMockMenuBarAssessment: MockMenuBarAssessmentController? = automated
        ? MockMenuBarAssessmentController(loaded: false, compatible: false, detail: "automated-mock")
        : nil
    @ObservationIgnored lazy var smokeMockMenuBarSpacer: MockMenuBarSpacerController? = automated
        ? MockMenuBarSpacerController()
        : nil
    @ObservationIgnored lazy var menuBarPlugin: WeaveMenuBarPlugin = makeMenuBarPlugin()
    @ObservationIgnored lazy var smokeMockZhiweiPowerProvider: MockZhiweiPowerProvider? = automated
        ? MockZhiweiPowerProvider()
        : nil
    @ObservationIgnored lazy var smokeMockZhiweiAudioProvider: MockZhiweiAudioProvider? = automated
        ? MockZhiweiAudioProvider()
        : nil
    @ObservationIgnored lazy var smokeMockZhiweiCameraProvider: MockZhiweiCameraProvider? = automated
        ? MockZhiweiCameraProvider()
        : nil
    @ObservationIgnored lazy var smokeMockZhiweiDownloadProvider: MockZhiweiDownloadProvider? = automated
        ? MockZhiweiDownloadProvider()
        : nil
    @ObservationIgnored lazy var smokeMockZhiweiPeripheralBatteryProvider: MockZhiweiPeripheralBatteryProvider? = automated
        ? MockZhiweiPeripheralBatteryProvider()
        : nil
    @ObservationIgnored lazy var smokeMockZhiweiHeadsetProvider: MockZhiweiBluetoothHeadsetProvider? = automated
        ? MockZhiweiBluetoothHeadsetProvider()
        : nil
    @ObservationIgnored lazy var smokeMockZhiweiNetworkProvider: MockZhiweiNetworkProvider? = automated
        ? MockZhiweiNetworkProvider()
        : nil
    @ObservationIgnored lazy var smokeMockZhiweiDisplayProvider: MockZhiweiDisplayProvider? = automated
        ? MockZhiweiDisplayProvider()
        : nil
    @ObservationIgnored lazy var smokeMockZhiweiInputProvider: MockZhiweiInputProvider? = automated
        ? MockZhiweiInputProvider()
        : nil
    @ObservationIgnored lazy var smokeMockZhiweiExternalVolumeProvider: MockZhiweiExternalVolumeProvider? = automated
        ? MockZhiweiExternalVolumeProvider()
        : nil
    @ObservationIgnored lazy var smokeMockZhiweiAgentHookProvider: MockZhiweiAgentHookProvider? = automated
        ? MockZhiweiAgentHookProvider()
        : nil
    @ObservationIgnored lazy var smokeMockZhiweiScreenShareProvider: MockZhiweiScreenShareProvider? = automated
        ? MockZhiweiScreenShareProvider()
        : nil
    @ObservationIgnored lazy var smokeMockZhiweiFinderCopyProvider: MockZhiweiFinderCopyProvider? = automated
        ? MockZhiweiFinderCopyProvider()
        : nil
    @ObservationIgnored lazy var smokeMockZhiweiBrightnessProvider: MockZhiweiBrightnessProvider? = automated
        ? MockZhiweiBrightnessProvider()
        : nil
    @ObservationIgnored lazy var smokeMockZhiweiVolumeKeyInterceptor: MockZhiweiHardwareVolumeKeyInterceptor? = automated
        ? MockZhiweiHardwareVolumeKeyInterceptor()
        : nil
    @ObservationIgnored lazy var zhiweiPlugin: WeaveZhiweiPlugin = makeZhiweiPlugin()

    func applySystemFocusFilter(isActive: Bool, quietPulses: Bool, enableMistShield: Bool) {
        zhiweiPlugin.applySystemFocusFilter(
            ZhiweiSystemFocusFilterState(
                isActive: isActive,
                quietPulses: quietPulses,
                enableMistShield: enableMistShield
            )
        )
    }

    private func makeZhiweiPlugin() -> WeaveZhiweiPlugin {
        WeaveZhiweiPlugin(
            powerProvider: smokeMockZhiweiPowerProvider ?? LiveIOKitPowerProvider(),
            audioProvider: smokeMockZhiweiAudioProvider ?? LiveCoreAudioProvider(),
            cameraProvider: smokeMockZhiweiCameraProvider ?? LiveCoreMediaIOCameraProvider(),
            downloadProvider: smokeMockZhiweiDownloadProvider ?? LiveDownloadsMonitorProvider(),
            peripheralBatteryProvider: smokeMockZhiweiPeripheralBatteryProvider ?? LiveIOKitPeripheralBatteryProvider(),
            headsetProvider: smokeMockZhiweiHeadsetProvider ?? LiveBluetoothHeadsetProvider(),
            networkProvider: smokeMockZhiweiNetworkProvider ?? LiveNetworkPathProvider(),
            displayProvider: smokeMockZhiweiDisplayProvider ?? LiveDisplayConfigProvider(),
            inputProvider: smokeMockZhiweiInputProvider ?? LiveInputAndCapsLockProvider(),
            externalVolumeProvider: smokeMockZhiweiExternalVolumeProvider ?? LiveDiskArbitrationVolumeProvider(),
            agentHookProvider: smokeMockZhiweiAgentHookProvider ?? LiveAgentHookProvider(),
            screenShareProvider: smokeMockZhiweiScreenShareProvider ?? LiveScreenShareProvider(),
            finderCopyProvider: smokeMockZhiweiFinderCopyProvider ?? LiveFinderCopyProgressProvider(),
            brightnessProvider: smokeMockZhiweiBrightnessProvider ?? LiveDisplayBrightnessProvider(),
            volumeKeyInterceptor: smokeMockZhiweiVolumeKeyInterceptor ?? LiveHardwareVolumeKeyInterceptor(),
            hostActions: makeZhiweiHostActions()
        )
    }

    private func makeMenuBarPlugin() -> WeaveMenuBarPlugin {
        let scanner: any MenuBarScanning = if let mock = smokeMockMenuBarScanner {
            mock
        } else {
            LiveAXMenuBarScanner()
        }
        let assessment: any MenuBarAssessmentControlling = if let mock = smokeMockMenuBarAssessment {
            mock
        } else {
            LiveMenuBarAssessmentController()
        }
        let spacer: any MenuBarSpacerControlling = if let mock = smokeMockMenuBarSpacer {
            mock
        } else {
            LiveStatusItemSpacerController()
        }
        let isAutomated = automated
        let nativeSwitches: any MenuBarNativeSwitchControlling = isAutomated
            ? MockMenuBarNativeSwitchController(isAuthorized: false)
            : LiveMenuBarNativeSwitchController()
        let eligibilityProvider: @Sendable () -> MenuBarInstallEligibility = {
            isAutomated ? .outsideApplications : MenuBarInstallLocation.currentProcessEligibility()
        }
        return WeaveMenuBarPlugin(
            hostActions: makeMenuBarHostActions(),
            scanner: scanner,
            nativeSwitchController: nativeSwitches,
            assessmentController: assessment,
            spacerController: spacer,
            eligibilityProvider: eligibilityProvider,
            observeWorkspaceNotifications: !isAutomated
        )
    }
    @ObservationIgnored lazy var voiceOverAnnouncer = VoiceOverAnnouncer(
        isVoiceOverEnabled: { [weak self] in
            !(self?.automated ?? true) && NSWorkspace.shared.isVoiceOverEnabled
        }
    )
    @ObservationIgnored var taskStreamObserver: Task<Void, Never>?
    @ObservationIgnored var lastWeftTopUpdatedAt: Date?
    @ObservationIgnored var lastExternalApplication: NSRunningApplication?
    @ObservationIgnored var foregroundYieldGeneration: UInt64 = 0
    @ObservationIgnored var foregroundYieldConfirmTask: Task<Void, Never>?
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
    @ObservationIgnored lazy var flowFolderWatchService = FlowFolderWatchService()

    @ObservationIgnored lazy var islandHost: IslandStageHost = makeIslandHost()

    func makeIslandHost() -> IslandStageHost {
        IslandStageHost(
            haptics: SystemHapticsPerformer(),
            localize: { [weak self] key in self?.text(key) ?? key },
            onOpenHub: { [weak self] in
                guard let self else { return }
                self.pendingHubLaunchSource = self.makeIslandLaunchSource()
                self.apply(.openHub)
            },
            onOpenSettings: { [weak self] in
                guard let self else { return }
                self.pendingSettingsLaunchSource = self.makeIslandLaunchSource()
                self.apply(.openSettings)
            },
            onShortcutAction: { [weak self] action in
                guard let self else { return }
                switch action {
                case .openHub:
                    self.pendingHubLaunchSource = self.makeIslandLaunchSource()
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
        suppressesMotion: Bool? = nil,
        appBuildInfo: AppBuildInfo = AppBuildInfo(),
        storageConfiguration: ApplicationStorageConfiguration? = nil
    ) {
        self.automated = automated
        self.suppressesMotion = suppressesMotion ?? automated
        self.appBuildInfo = appBuildInfo
        self.storageConfiguration = storageConfiguration
        super.init()
        appearanceState.onHubTabChanged = { [weak self] tab in
            guard let self, tab != .settings else { return }
            let raw = tab.rawValue
            if self.settingsStore.current.lastActiveHubTabRawValue != raw {
                _ = self.settingsStore.updateAsyncPersist { prefs in
                    prefs.lastActiveHubTabRawValue = raw
                }
            }
        }
    }

    isolated deinit {
        themeTransitionCoordinator.cancelAllImmediately()
        windowPortalCoordinator.cancelAllImmediately()
        storageBootstrapTask?.cancel()
        settingsApplyTask?.cancel()
        deferredAppearanceRuntimeTask?.cancel()
        startupTask?.cancel()
        taskStreamObserver?.cancel()
        mistDragCleanupTask?.cancel()
        mistSideEffectsTask?.cancel()
        foregroundYieldConfirmTask?.cancel()
        pluginEcosystemConfiguration?.cancel()
        pendingPluginNetworkAuthSyncTask?.cancel()
        for entry in pluginAutoRefreshTasks.values {
            entry.task.cancel()
        }
        pluginAutoRefreshTasks.removeAll()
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

    func text(_ key: String) -> String { appearanceState.text(key) }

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
        developerModeEnabled = (automated && storageConfiguration?.settingsStore == nil)
            ? false
            : settingsStore.current.developerModeEnabled
        disabledPluginIDs = settingsStore.current.disabledPluginIDs
        activeWorkspaceProfile = settingsStore.current.activeProfile
        let initialProfileID = settingsStore.current.activeCustomProfileID?.uuidString
            ?? settingsStore.current.activeProfile?.rawValue
        workflowOrchestrator.setActiveWorkspaceProfile(initialProfileID)
        accentMaterial = JadeMaterial(rawValue: settingsStore.current.accentMaterialRawValue) ?? .imperialEmerald
        islandHost.setAccentMaterial(accentMaterial)
        weftHost.setAccentMaterial(accentMaterial)
        quickMenuHost.setAccentMaterial(accentMaterial)
        if settingsStore.recoveredCorruptBackupURL != nil {
            Logger(subsystem: "com.willxue.pw.weavepivot", category: "Storage")
                .warning("Settings file was corrupt and preserved as a managed backup")
        }
        let savedPrefs = settingsStore.current
        pinnedMenuBarPluginIDs = savedPrefs.pinnedMenuBarPluginIDs
        pluginState.controlCenterPreferences = savedPrefs.controlCenter.sanitized()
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
        deskStore.doubleClickAction = savedSettings.deskDoubleClickAction
        deskStore.removeUnpinnedAfterDragOut = savedSettings.deskRemoveUnpinnedAfterDragOut
        deskStore.setUnpinnedCleanupReminderDays(savedSettings.deskUnpinnedCleanupReminderDays)
        // Keep plugin settings mirror aligned with authoritative `settingsStore` before plugin activation.
        WeaveBoundaryDiagnostics.run(domain: .settings, operation: "launch.syncDeskPluginSettings") {
            let viewModeValue = PluginSettingValue.string(deskStore.viewMode.rawValue)
            if pluginSettingsStore.value(forKey: "deskDefaultViewMode", pluginID: DeskPlugin.pluginID) != viewModeValue {
                try pluginSettingsStore.setValue(viewModeValue, forKey: "deskDefaultViewMode", pluginID: DeskPlugin.pluginID)
            }
            let doubleClickValue = PluginSettingValue.string(savedSettings.deskDoubleClickAction.rawValue)
            if pluginSettingsStore.value(forKey: "deskDoubleClickAction", pluginID: DeskPlugin.pluginID) != doubleClickValue {
                try pluginSettingsStore.setValue(doubleClickValue, forKey: "deskDoubleClickAction", pluginID: DeskPlugin.pluginID)
            }
            let copyValue = PluginSettingValue.bool(savedSettings.deskCopyExternalFilesOnImport)
            if pluginSettingsStore.value(forKey: "deskCopyExternalFilesOnImport", pluginID: DeskPlugin.pluginID) != copyValue {
                try pluginSettingsStore.setValue(copyValue, forKey: "deskCopyExternalFilesOnImport", pluginID: DeskPlugin.pluginID)
            }
            let removeAfterDragValue = PluginSettingValue.bool(savedSettings.deskRemoveUnpinnedAfterDragOut)
            if pluginSettingsStore.value(forKey: "deskRemoveUnpinnedAfterDragOut", pluginID: DeskPlugin.pluginID) != removeAfterDragValue {
                try pluginSettingsStore.setValue(removeAfterDragValue, forKey: "deskRemoveUnpinnedAfterDragOut", pluginID: DeskPlugin.pluginID)
            }
            let reminderValue = PluginSettingValue.string(savedSettings.deskUnpinnedCleanupReminderDays.map(String.init) ?? "off")
            if pluginSettingsStore.value(forKey: "deskUnpinnedCleanupReminderDays", pluginID: DeskPlugin.pluginID) != reminderValue {
                try pluginSettingsStore.setValue(reminderValue, forKey: "deskUnpinnedCleanupReminderDays", pluginID: DeskPlugin.pluginID)
            }
            let autoRuleValue = PluginSettingValue.bool(savedSettings.deskAutoRuleSuggestionsEnabled)
            if pluginSettingsStore.value(forKey: "deskAutoRuleSuggestionsEnabled", pluginID: FlowPlugin.pluginID) != autoRuleValue {
                try pluginSettingsStore.setValue(autoRuleValue, forKey: "deskAutoRuleSuggestionsEnabled", pluginID: FlowPlugin.pluginID)
            }
        }
        deskStore.prepareWorksetStorage = { [weak self] in
            guard let self else { return false }
            if let bootstrap = self.storageBootstrapTask { await bootstrap.value }
            if !self.allowsPersistentStorage { return true }
            if case .persistent = self.deskStore.repository.mode { return true }
            return false
        }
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
        syncFlowFolderWatch()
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
        islandHost.suppressesMotion = suppressesMotion
        islandHost.install(liveMonitoring: !automated)
        weftHost.install(liveMonitoring: !automated)
        quickMenuHost.install(liveMonitoring: !automated)
        if !settingsStore.current.shortcutBindings.isEmpty || !settingsStore.current.clearedShortcutActionIDs.isEmpty {
            islandHost.applyCustomShortcutBindings(
                settingsStore.current.shortcutBindings,
                clearedActionIDs: settingsStore.current.clearedShortcutActionIDs
            )
        }
        if !automated && settingsStore.current.needsOnboarding {
            presentOnboarding(isReplay: false)
        } else if !automated && savedSettings.general.openHubWindowOnLaunch {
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
            guard !self.suppressesMotion else { return }
            try? await Task.sleep(nanoseconds: 220_000_000)
            guard !Task.isCancelled else { return }
            self.windows.prewarmHubIfNeeded()
            try? await Task.sleep(nanoseconds: 120_000_000)
            guard !Task.isCancelled else { return }
            self.windows.prewarmSettingsIfNeeded()
            guard !self.automated else { return }
            try? await Task.sleep(nanoseconds: 450_000_000)
            guard !Task.isCancelled else { return }
            AppleVisionOCRService().warmUpIfNeeded()
        }
    }

}
