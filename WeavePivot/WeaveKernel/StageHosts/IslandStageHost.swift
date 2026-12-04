import AppKit
import Observation
import SwiftUI

/// Lightweight recent item rendered inside the expanded Weave Island Shelf compartment.
public struct IslandShelfItem: Identifiable, Equatable, Sendable {
    public let id: String
    public let kind: AssetKind
    public let title: String
    public let subtitle: String
    public let assetUUID: UUID?
    public let assetScope: RetentionScope?
    public let previewText: String?
    public let filePath: String?
    public let isPinned: Bool
    public let sourceBundleID: String?
    public let sourceAppName: String?

    public init(
        id: String,
        kind: AssetKind,
        title: String,
        subtitle: String,
        assetUUID: UUID? = nil,
        assetScope: RetentionScope? = nil,
        previewText: String? = nil,
        filePath: String? = nil,
        isPinned: Bool = false,
        sourceBundleID: String? = nil,
        sourceAppName: String? = nil
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.subtitle = subtitle
        self.assetUUID = assetUUID
        self.assetScope = assetScope
        self.previewText = previewText
        self.filePath = filePath
        self.isPinned = isPinned
        self.sourceBundleID = sourceBundleID
        self.sourceAppName = sourceAppName
    }
}

/// Lightweight payload powering the upgraded `result` feedback strip (thumbnail + Copy / Pin / Open).
public struct IslandResultPreview: Equatable, Sendable {
    public let assetUUID: UUID?
    public let kind: AssetKind
    public let summary: String
    public let isPinned: Bool
    public let destination: IslandDropZone

    public init(
        assetUUID: UUID? = nil,
        kind: AssetKind = .file,
        summary: String,
        isPinned: Bool = false,
        destination: IslandDropZone = .desk
    ) {
        self.assetUUID = assetUUID
        self.kind = kind
        self.summary = summary
        self.isPinned = isPinned
        self.destination = destination
    }
}

/// Real-time top-edge preview mode driven from Settings → Weave Island (`ADR-024`).
public enum IslandLivePreviewMode: String, CaseIterable, Sendable, Equatable, Identifiable {
    case off
    case dormantRim
    case compact
    case expanded
    case dropDock
    case sneakPeek

    public var id: String { rawValue }
}

/// Production coordinator for the Weave Island stage (ISL-01..03, SIG-01..05, SIG-07, CORE-02, ADR-024).
/// Owns `IslandPanel`, unified `PointerSampler`, `GlobalShortcutManager`, `DragActivationGuard`,
/// and accessibility/screen observers while staying strictly decoupled from feature plugins.
@MainActor
@Observable
final class IslandStageHost {
    let motion = IslandMotionTransientState()
    private(set) var context = IslandContext()
    private(set) var layout: IslandLayout
    private(set) var islandPreferences: IslandPreferences = .defaults
    private(set) var livePreviewMode: IslandLivePreviewMode = .off
    private(set) var surfaceStyle: IslandSurfaceStyle = .obsidianGlass
    private(set) var appearance: AppearancePreferences = .defaults
    private(set) var mistEnabled = false
    private(set) var reduceMotion = false
    private(set) var reduceTransparency = false
    private(set) var searchHits: [IslandSearchHit] = []
    private(set) var searchSelection = 0
    private(set) var wingResult = IslandWingArbitrationResult()
    private(set) var bloomAmount: CGFloat = 0
    private(set) var rippleProgress: Double = 0
    private(set) var focusToken: UInt64 = 0
    private(set) var localizationGeneration: UInt64 = 0
    private(set) var shortcutStatuses: [GlobalShortcutAction: ShortcutBindingStatus] = [:]
    private(set) var shortcutStatusesByActionID: [String: ShortcutBindingStatus] = [:]
    private(set) var activeShortcutDescriptors: [PluginShortcutDescriptor] = []
    private(set) var recentShelfItems: [IslandShelfItem] = []
    private(set) var shelfKindFilter: IslandShelfKindFilter = .all
    private(set) var registeredIslandWidgets: [IslandWidgetDescriptor] = []
    private(set) var islandWidgetSnapshots: [String: JadeDeclarativeViewSnapshot] = [:]
    private(set) var activeWidgetLiveWing: IslandWidgetLiveWingSnapshot?
    @ObservationIgnored private var liveWingRefreshGeneration: UInt64 = 0
    @ObservationIgnored private var liveWingRefreshTask: Task<Void, Never>?
    @ObservationIgnored private(set) var shelfThumbnails: [String: NSImage] = [:]
    private(set) var shelfThumbnailRevision: UInt64 = 0
    @ObservationIgnored private(set) var shelfSourceIcons: [String: NSImage] = [:]
    private(set) var clipboardTotalCount: Int = 0
    private(set) var deskTotalCount: Int = 0
    private(set) var accentMaterial: JadeMaterial = .imperialEmerald
    private(set) var activeTaskModels: [TaskProgressDisplayModel] = []
    private(set) var pasteQueueActive: Bool = false
    private(set) var pasteQueueCount: Int = 0
    private(set) var previewTaskBeamActive: Bool = false
    @ObservationIgnored private var previewTaskBeamTask: Task<Void, Never>?
    @ObservationIgnored private var previewTaskBeamGeneration: UInt64 = 0
    private(set) var pasteQueueMode: PasteQueueMode = .fifo
    private(set) var latestResultPreview: IslandResultPreview?
    @ObservationIgnored private(set) var latestResultThumbnail: NSImage?
    private(set) var goldRimStyle: DormantGoldRimStyle = .pulseOnEvent
    private(set) var detachedCapsulePosition: DetachedCapsulePosition = .center
    private(set) var goldRimAmbientActive = false
    private(set) var goldRimPulseToken: UInt64 = 0
    private(set) var isWeftVisible = false
    private(set) var weftHoverEnabled = true
    private(set) var isOutboundDragActive = false
    private(set) var pinnedDropFlows: [IslandDropFlowSlot] = []

    var usesGPUGoldRim: Bool { liveMonitoringEnabled }

    var queryText: String = "" {
        didSet {
            guard queryText != oldValue else { return }
            handleQueryChanged(queryText)
        }
    }

    @ObservationIgnored private var liveMonitoringEnabled = false
    @ObservationIgnored private var currentDisplayID: UInt32?
    @ObservationIgnored private var panel: IslandPanel?
    @ObservationIgnored private var containerView: IslandHostContainerView?
    @ObservationIgnored private let panelCallbacks = IslandPanelCallbacks()
    @ObservationIgnored private let pointerSampler = PointerSampler()
    @ObservationIgnored private let haptics: any WeaveHapticsPerforming
    @ObservationIgnored private let flightController = ReturnFlightController()
    @ObservationIgnored private var shortcutManager: GlobalShortcutManager?
    @ObservationIgnored private var dragDetector = DragApproachDetector()
    @ObservationIgnored private var dragGuard = DragActivationGuard()
    @ObservationIgnored private var shakeDetector = CursorShakeDetector()
    @ObservationIgnored private var searchSession = IslandSearchSession()
    @ObservationIgnored private var wingArbitrator = IslandWingArbitrator()
    @ObservationIgnored private var searchCatalog: [IslandSearchItem] = []
    @ObservationIgnored var onSearchRetainedAssets: (@MainActor (String, Bool) async -> [IslandSearchHit])?
    @ObservationIgnored private var retainedSearchTask: Task<Void, Never>?
    @ObservationIgnored private var pluginCommandItems: [IslandSearchItem] = []

    @ObservationIgnored private var hoverWakeTimer: Timer?
    @ObservationIgnored private var completionHoldTimer: Timer?
    @ObservationIgnored private var dropGraceTimer: Timer?
    @ObservationIgnored private var policyRestoreTimer: Timer?
    @ObservationIgnored private var pouchDismissTimer: Timer?
    @ObservationIgnored private var swallowResetTask: Task<Void, Never>?
    @ObservationIgnored private var handBackTimer: Timer?
    @ObservationIgnored private var isScreenAsleep = false
    @ObservationIgnored private var isSessionInactive = false
    @ObservationIgnored private var isPanelOccluded = false
    @ObservationIgnored private var isFrontmostFullScreen = false
    @ObservationIgnored private var lastFullScreenCheckUptime: TimeInterval = 0
    @ObservationIgnored private var wasNearTopForGoldRim = false
    @ObservationIgnored private var pendingGoldRimPulse = false
    @ObservationIgnored var onWeftRevealRequested: (@MainActor (NSScreen?, Bool) -> Void)?
    @ObservationIgnored var onWeftDismissRequested: (@MainActor () -> Void)?
    @ObservationIgnored var onPointerSampledForWeft: (@MainActor (CGPoint, Bool) -> Void)?
    @ObservationIgnored var onFilesHungToWeft: (@MainActor ([URL]) -> Void)?
    @ObservationIgnored var onFilesDroppedToFlow: (@MainActor (UUID, [URL]) -> Void)?
    @ObservationIgnored var onCancelTask: (@MainActor (UUID) async -> Void)?
    @ObservationIgnored var onTogglePasteQueueRequested: (@MainActor () -> Void)?
    @ObservationIgnored var onClearPasteQueueRequested: (@MainActor () -> Void)?
    @ObservationIgnored var onDynamicShortcutTriggered: (@MainActor (String) -> Void)?
    @ObservationIgnored var onShelfTogglePin: (@MainActor (UUID, RetentionScope?) async -> Void)?
    @ObservationIgnored var onShelfRemove: (@MainActor (UUID, RetentionScope?) async -> Void)?
    @ObservationIgnored var onShelfPromoteToDesk: (@MainActor (UUID, RetentionScope?) async -> Void)?
    @ObservationIgnored var onShelfQuickLook: (@MainActor (UUID, RetentionScope?) async -> Void)?
    @ObservationIgnored var onShelfCopy: (@MainActor (UUID, RetentionScope?) async -> Void)?
    @ObservationIgnored var makeShelfDragProvider: (@MainActor (UUID) -> NSItemProvider)?
    @ObservationIgnored var onOpenIslandSettings: (@MainActor () -> Void)?
    @ObservationIgnored var onOpenToolboxRequested: (@MainActor () -> Void)?
    @ObservationIgnored var onRunPrimaryFlowRequested: (@MainActor () -> Void)?
    @ObservationIgnored var onQuickUpdateIslandPreferences: (@MainActor ((inout IslandPreferences) -> Void) -> Void)?
    @ObservationIgnored var onRenderIslandWidget: (@MainActor (String, String, IslandWidgetSize, Bool) async -> JadeDeclarativeViewSnapshot?)?
    @ObservationIgnored var onHandleIslandWidgetAction: (@MainActor (JadeDeclarativeActionEvent, String, IslandWidgetSize, Bool) async -> JadeDeclarativeViewSnapshot?)?
    @ObservationIgnored var onFetchIslandLiveWingSnapshots: (@MainActor () async -> [IslandWidgetLiveWingSnapshot])?
    @ObservationIgnored var localizeForPlugin: ((String, String) -> String)?
    @ObservationIgnored private var latestPointerLocation: CGPoint?
    @ObservationIgnored private lazy var floatingPouch = FloatingPouchHost(
        localize: localize,
        onFilesDropped: { [weak self] urls, dropPoint, screenID in
            guard let self else { return }
            self.isFloatingPouchVisible = false
            self.pouchDismissTimer?.invalidate()
            self.pouchDismissTimer = nil
            self.shakeDetector.reset()
            self.droppedInCurrentPress = true
            self.triggerDeliberateCollect(
                summary: urls.first?.lastPathComponent ?? self.localize("island.drop.defaultTitle"),
                sourcePoint: dropPoint,
                sourceScreenID: screenID
            )
            self.onFilesCollected(urls)
        }
    )
    private(set) var isFloatingPouchVisible = false
    @ObservationIgnored private var pendingDropEnd = false
    @ObservationIgnored private var droppedInCurrentPress = false
    @ObservationIgnored private var enteredDropInCurrentPress = false
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var panelOcclusionObserver: NSObjectProtocol?
    @ObservationIgnored private var clickOutsideMonitor: Any?
    @ObservationIgnored private var dormantClickMonitor: Any?
    @ObservationIgnored private var dormantLocalClickMonitor: Any?
    @ObservationIgnored private var dormantScrollMonitor: Any?
    @ObservationIgnored private var dormantLocalScrollMonitor: Any?
    @ObservationIgnored private var verticalPullRecognizer = IslandVerticalPullRecognizer()
    @ObservationIgnored private(set) var isVerticalGestureActive = false

    @ObservationIgnored private let dragPasteboard = NSPasteboard(name: .drag)
    @ObservationIgnored private var cachedDragChangeCount: Int?
    @ObservationIgnored private var cachedDragHasFileURL = false

    private func dragPasteboardHasFileURL(changeCount: Int? = nil) -> Bool {
        let count = changeCount ?? dragPasteboard.changeCount
        if cachedDragChangeCount == count {
            return cachedDragHasFileURL
        }
        let hasFile = dragPasteboard.types?.contains(.fileURL) == true
        cachedDragChangeCount = count
        cachedDragHasFileURL = hasFile
        return hasFile
    }

    @ObservationIgnored private let localize: (String) -> String
    @ObservationIgnored private let onOpenHub: @MainActor () -> Void
    @ObservationIgnored private let onOpenSettings: @MainActor () -> Void
    @ObservationIgnored private let onShortcutAction: @MainActor (GlobalShortcutAction) -> Void
    @ObservationIgnored private let onFilesCollected: @MainActor ([URL]) -> Void
    @ObservationIgnored private let onSearchHitExecuted: @MainActor (IslandSearchHit) -> Void
    @ObservationIgnored private let onToggleMistRequested: @MainActor (Bool) -> Void
    @ObservationIgnored private let onPasteToDeskRequested: @MainActor () -> Void
    @ObservationIgnored private let onShelfItemClicked: @MainActor (IslandShelfItem) -> Void

    init(
        haptics: any WeaveHapticsPerforming = SystemHapticsPerformer(),
        localize: @escaping (String) -> String,
        onOpenHub: @escaping @MainActor () -> Void,
        onOpenSettings: @escaping @MainActor () -> Void,
        onShortcutAction: @escaping @MainActor (GlobalShortcutAction) -> Void = { _ in },
        onFilesCollected: @escaping @MainActor ([URL]) -> Void = { _ in },
        onSearchHitExecuted: @escaping @MainActor (IslandSearchHit) -> Void = { _ in },
        onToggleMistRequested: @escaping @MainActor (Bool) -> Void = { _ in },
        onPasteToDeskRequested: @escaping @MainActor () -> Void = {},
        onShelfItemClicked: @escaping @MainActor (IslandShelfItem) -> Void = { _ in }
    ) {
        self.haptics = haptics
        self.localize = localize
        self.onOpenHub = onOpenHub
        self.onOpenSettings = onOpenSettings
        self.onShortcutAction = onShortcutAction
        self.onFilesCollected = onFilesCollected
        self.onSearchHitExecuted = onSearchHitExecuted
        self.onToggleMistRequested = onToggleMistRequested
        self.onPasteToDeskRequested = onPasteToDeskRequested
        self.onShelfItemClicked = onShelfItemClicked
        self.layout = Self.resolveLayout(state: .dormant, screen: NSScreen.main ?? NSScreen.screens.first)
        refreshAccessibilityFlags()
        rebuildCommandSearchCatalog()
    }

    var isInstalled: Bool { panel != nil }
    var panelIgnoresMouseEvents: Bool { panel?.ignoresMouseEvents ?? true }
    var panelIsKey: Bool { panel?.isKeyWindow ?? false }
    var panelFrame: CGRect { panel?.frame ?? .zero }
    var panelSharingType: NSWindow.SharingType { panel?.sharingType ?? .readOnly }
    var activeShortcutStatuses: [GlobalShortcutAction: ShortcutBindingStatus] {
        shortcutManager?.statuses ?? [:]
    }

    private func performHaptic(_ kind: WeaveHapticKind) {
        guard islandPreferences.hapticsEnabled else { return }
        haptics.perform(kind, reduceMotion: reduceMotion)
    }

    func text(_ key: String) -> String {
        localize(key)
    }

    func text(_ key: String, pluginID: String?) -> String {
        if let pluginID, let localizeForPlugin {
            return localizeForPlugin(key, pluginID)
        }
        return localize(key)
    }

    func shortcutHint(for action: GlobalShortcutAction) -> String? {
        shortcutStatuses[action]?.registeredCombination?.displayString
    }

    /// Creates and mounts the top-edge `IslandPanel` in `dormant` state (`ignoresMouseEvents = true`).
    /// Pass `liveMonitoring = false` in automated smoke runs so zero global monitors/timers/hotkeys start.
    func install(liveMonitoring: Bool) {
        guard panel == nil else { return }
        liveMonitoringEnabled = liveMonitoring
        refreshAccessibilityFlags()
        recomputeLayout(for: activeScreen())

        configurePanelCallbacks()
        let createdPanel = IslandPanel(frame: layout.panelFrame)
        let rootView = AnyView(IslandStageView(host: self))
        let container = IslandHostContainerView(rootView: rootView, callbacks: panelCallbacks)
        createdPanel.contentView = container
        createdPanel.setFrame(layout.panelFrame, display: false)
        createdPanel.ignoresMouseEvents = true
        createdPanel.holdsKey = false
        createdPanel.sharingType = islandPreferences.hideInScreenCaptureAndSharing ? .none : .readOnly
        createdPanel.orderFrontRegardless()

        self.panel = createdPanel
        self.containerView = container

        installShortcuts(useSystemRegistrar: liveMonitoring)
        guard liveMonitoring else { return }

        installWorkspaceAndAppObservers()
        installDormantClickMonitorIfNeeded()
        pointerSampler.start { [weak self] snapshot in
            self?.handlePointerSnapshot(snapshot)
        }
        refreshFullScreenStateIfStale(force: true)
        syncGoldRimAmbientState()
    }

    func shutDown() {
        cancelAllTimers()
        dismissFloatingPouch()
        pointerSampler.stop()
        removeClickOutsideMonitor()
        removeDormantClickMonitor()
        shortcutManager?.unregisterAll()
        shortcutManager = nil
        flightController.dismissAll()

        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
        observers.removeAll()
        if let panelOcclusionObserver {
            NotificationCenter.default.removeObserver(panelOcclusionObserver)
            self.panelOcclusionObserver = nil
        }

        if dragGuard.policyProhibited {
            NSApp.setActivationPolicy(.accessory)
            _ = dragGuard.setPolicyProhibited(false)
        }

        context = IslandContext()
        livePreviewMode = .off
        previewTaskBeamTask?.cancel()
        previewTaskBeamTask = nil
        previewTaskBeamActive = false
        queryText = ""
        searchHits = []
        bloomAmount = 0
        rippleProgress = 0
        isVerticalGestureActive = false
        verticalPullRecognizer.reset()
        motion.resetInteractiveTransients()
        motion.swallowHeightDelta = 0

        panel?.releaseKeyboard()
        panel?.orderOut(nil)
        panel?.contentView = nil
        panel = nil
        containerView = nil
    }

    func relabel() {
        localizationGeneration &+= 1
        rebuildCommandSearchCatalog()
        refreshSearchHits()
    }

    func toggleFromUserAction() {
        dispatch(.toggleInvoked)
    }

    func handleIslandTap() {
        if livePreviewMode != .off { return }
        if (context.state == .dormant || context.state == .awake) && !context.isDragMagnetActive {
            if islandPreferences.clickAction == .openExpanded {
                selectCompartment(islandPreferences.defaultCompartment)
                return
            }
        }
        dispatch(.clickedIsland)
    }

    func executeQuickAction(_ action: IslandQuickActionID) {
        switch action {
        case .clipboard:
            triggerShortcut(.showClipboard)
        case .captureRegion:
            triggerShortcut(.captureRegion)
        case .captureScroll:
            triggerShortcut(.captureScrolling)
        case .captureQuickRecord:
            triggerShortcut(.captureQuickRecord)
        case .pasteToDesk:
            requestPasteToDesk()
        case .openHub:
            triggerShortcut(.openHub)
        case .toggleMist:
            triggerShortcut(.toggleMist)
        case .openToolbox:
            dispatch(.outsideClicked)
            if let onOpenToolboxRequested {
                onOpenToolboxRequested()
            } else {
                onOpenHub()
            }
        case .pinnedFlow:
            dispatch(.outsideClicked)
            if let onRunPrimaryFlowRequested {
                onRunPrimaryFlowRequested()
            } else {
                onOpenHub()
            }
        }
    }

    /// Context menu entries shown when right-clicking non-card Weave Island chrome (`ADR-024`).
    @JadeMenuBuilder
    func islandShellContextMenuEntries() -> [JadeMenuEntry] {
        JadeMenuEntry.item(
            text("settings.island.surface.obsidianGlass"),
            icon: .overlayLayers,
            selected: surfaceStyle == .obsidianGlass
        ) { [weak self] in
            self?.mutateIslandPreferences { $0.surfaceStyle = .obsidianGlass }
        }
        JadeMenuEntry.item(
            text("settings.island.surface.pureObsidian"),
            icon: .weaveIsland,
            selected: surfaceStyle == .pureObsidian
        ) { [weak self] in
            self?.mutateIslandPreferences { $0.surfaceStyle = .pureObsidian }
        }
        JadeMenuEntry.item(
            text("settings.island.surface.celadonLustre"),
            icon: .jadeMaterial,
            selected: surfaceStyle == .celadonLustre
        ) { [weak self] in
            self?.mutateIslandPreferences { $0.surfaceStyle = .celadonLustre }
        }
        JadeMenuEntry.divider(id: "island.shell.ctx.1")
        JadeMenuEntry.item(
            text("island.action.mist"),
            icon: .mistVeil,
            selected: mistEnabled
        ) { [weak self] in
            self?.triggerShortcut(.toggleMist)
        }
        JadeMenuEntry.item(
            text("settings.island.hideInCapture"),
            icon: .eyeSlash,
            selected: islandPreferences.hideInScreenCaptureAndSharing
        ) { [weak self] in
            self?.mutateIslandPreferences { $0.hideInScreenCaptureAndSharing.toggle() }
        }
        JadeMenuEntry.divider(id: "island.shell.ctx.2")
        JadeMenuEntry.item(
            text("settings.island.openSettings"),
            icon: .settings
        ) { [weak self] in
            guard let self else { return }
            self.dispatch(.outsideClicked)
            if let onOpenIslandSettings = self.onOpenIslandSettings {
                onOpenIslandSettings()
            } else {
                self.onOpenSettings()
            }
        }
    }

    private func mutateIslandPreferences(_ transform: @escaping (inout IslandPreferences) -> Void) {
        if let onQuickUpdateIslandPreferences {
            onQuickUpdateIslandPreferences(transform)
        } else {
            var next = islandPreferences
            transform(&next)
            applyIslandPreferences(next)
        }
    }

    @discardableResult
    func handleEscape() -> Bool {
        if isFloatingPouchVisible {
            dismissFloatingPouch()
            return true
        }
        if context.state == .expanded && !queryText.isEmpty {
            _ = searchSession.handleEscape()
            queryText = ""
            searchHits = []
            searchSelection = 0
            return true
        }
        let wasDormant = context.state == .dormant
        dispatch(.escapePressed)
        return !wasDormant
    }

    func triggerShortcut(_ action: GlobalShortcutAction) {
        onShortcutAction(action)
        switch action {
        case .toggleIsland:
            toggleFromUserAction()
        case .openHub:
            dispatch(.outsideClicked)
            onOpenHub()
        case .showClipboard:
            showClipboardPanel()
        case .pasteQueueNext:
            break
        case .captureRegion, .captureRepeatLast, .captureFullscreen, .captureDelayed, .captureScrolling, .captureQuickRecord:
            dispatch(.outsideClicked)
        case .toggleMist:
            let next = !mistEnabled
            setMistEnabled(next)
            onToggleMistRequested(next)
        }
    }

    func showClipboardPanel() {
        if liveMonitoringEnabled, let onWeftRevealRequested {
            onWeftRevealRequested(activeScreen(), true)
            return
        }
        dispatch(.expandRequested)
        focusToken &+= 1
    }

    /// Applies persisted Weave Island 2.0, Golden Weft & dormant rim preferences (`ADR-021`, `ADR-024`, `CLP-12`/`CLP-13`).
    func applyGoldRimSettings(_ settings: UserSettings) {
        applyAppearanceSettings(settings.appearance)
        applyIslandPreferences(settings.island)
    }

    func applyIslandPreferences(_ preferences: IslandPreferences) {
        let next = preferences.sanitized()
        let previous = islandPreferences
        let previousLive = hasLiveDormantWings
        islandPreferences = next
        surfaceStyle = next.surfaceStyle
        goldRimStyle = next.rimStyle
        weftHoverEnabled = next.hoverAction == .revealWeft
        detachedCapsulePosition = next.detachedPosition

        syncPanelSharingType(hidden: next.hideInScreenCaptureAndSharing)

        if !next.cursorSpecularEnabled && motion.cursorSpecularX != nil {
            motion.cursorSpecularX = nil
        }

        if !next.enabledCompartments.contains(context.activeCompartment) {
            context.activeCompartment = next.defaultCompartment
        }

        if goldRimStyle == .hidden {
            pendingGoldRimPulse = false
        } else if liveMonitoringEnabled && goldRimStyle == .ambientFlow {
            refreshFullScreenStateIfStale(force: true)
        }

        let layoutChanged = previous.sizePreset != next.sizePreset
            || previous.detachedStyle != next.detachedStyle
            || previous.detachedPosition != next.detachedPosition
            || previous.displayPolicy != next.displayPolicy
            || previous.sneakPeekStyle != next.sneakPeekStyle
            || previous.widgetPlacements != next.widgetPlacements
            || previousLive != hasLiveDormantWings

        if let activePluginID = context.activePluginCompartmentID,
           !activePluginCompartmentDescriptors.contains(where: { $0.id == activePluginID }) {
            context.activePluginCompartmentID = nil
        }

        if previous.widgetPlacements != next.widgetPlacements || previous.showsDormantLiveWings != next.showsDormantLiveWings {
            // Invalidate cached snapshots whose Bento size or placement changed so collapsed edits never show stale node trees on next expand.
            let prevByID = Dictionary(uniqueKeysWithValues: previous.widgetPlacements.map { ($0.widgetID, $0) })
            for item in next.widgetPlacements {
                if prevByID[item.widgetID]?.size != item.size || prevByID[item.widgetID]?.enabled != item.enabled {
                    islandWidgetSnapshots.removeValue(forKey: snapshotKey(widgetID: item.widgetID, isCompartment: false))
                }
            }
            if context.state == .expanded || livePreviewMode == .expanded {
                refreshActiveIslandWidgetSnapshots()
            }
            refreshIslandLiveWings()
        }

        if livePreviewMode != .off {
            applyLivePreviewPresentation(livePreviewMode, animate: true)
        } else if layoutChanged {
            recomputeLayout(for: activeScreen(), animation: IslandMotion.compartmentSwitch(
                reduceMotion: reduceMotion,
                rhythm: appearance.motionRhythm,
                style: next.motionStyle
            ))
        }

        syncFullScreenVisibility()
        syncGoldRimAmbientState()
    }

    func applyAppearanceSettings(_ preferences: AppearancePreferences) {
        let layoutAffectingChange = detachedCapsulePosition != preferences.detachedCapsulePosition
            || appearance.cornerSoftness != preferences.cornerSoftness
        appearance = preferences
        detachedCapsulePosition = preferences.detachedCapsulePosition
        if islandPreferences.detachedPosition != preferences.detachedCapsulePosition {
            islandPreferences.detachedPosition = preferences.detachedCapsulePosition
        }
        if layoutAffectingChange {
            recomputeLayout(for: activeScreen(), animation: nil)
        }
    }

    func setSurfaceStyle(_ style: IslandSurfaceStyle) {
        guard surfaceStyle != style else { return }
        surfaceStyle = style
        islandPreferences.surfaceStyle = style
    }

    /// Locks or releases the real top-edge `IslandPanel` for WYSIWYG live preview in Settings → Weave Island (`ADR-024`).
    /// Never takes keyboard focus away from the Settings window (`holdsKey = false`).
    func setLivePreviewMode(_ mode: IslandLivePreviewMode) {
        guard livePreviewMode != mode else { return }
        livePreviewMode = mode
        if mode == .off {
            previewTaskBeamTask?.cancel()
            previewTaskBeamTask = nil
            previewTaskBeamActive = false
            if latestResultPreview?.assetUUID == nil && latestResultPreview?.summary == text("settings.island.preview.sampleResult") {
                latestResultPreview = nil
            }
            if context.state != .dormant {
                dispatch(.escapePressed)
            } else {
                recomputeLayout(for: activeScreen(), animation: IslandMotion.collapse(
                    reduceMotion: reduceMotion,
                    rhythm: appearance.motionRhythm,
                    style: islandPreferences.motionStyle
                ))
            }
            syncFullScreenVisibility()
            syncGoldRimAmbientState()
            return
        }

        if isWeftVisible {
            onWeftDismissRequested?()
        }
        applyLivePreviewPresentation(mode, animate: true)
    }

    /// Triggers a live 120 Hz Metal jade ripple directly on the top-edge island from Settings preview controls.
    func previewTriggerRipple() {
        if livePreviewMode == .off {
            setLivePreviewMode(.compact)
        }
        if JadeRippleSpec.isEnabled(reduceMotion: reduceMotion) {
            motion.rippleToken &+= 1
        }
        performHaptic(.confirmation)
    }

    /// Triggers a live return-flight thumbnail & Liquid Swallow impulse into the top-edge island from Settings.
    func previewTriggerReturnFlight() {
        if livePreviewMode != .off && livePreviewMode != .sneakPeek {
            setLivePreviewMode(.sneakPeek)
        }
        let screenFrame = layout.screenFrame
        let source = CGPoint(x: screenFrame.midX, y: screenFrame.midY + 40)
        let target = CGPoint(x: layout.islandScreenRect.midX, y: layout.islandScreenRect.minY + 4)
        let optics = IslandAccentOptics.resolve(for: accentMaterial)
        if liveMonitoringEnabled {
            flightController.present(
                from: source,
                to: target,
                screenFrame: screenFrame,
                sourceScreenID: currentDisplayID,
                islandScreenID: currentDisplayID,
                reduceMotion: reduceMotion,
                thumbnail: nil,
                kind: .image,
                accentColor: optics.body,
                accentHighlight: optics.crown,
                onNearArrival: { [weak self] in
                    self?.triggerSwallowReceptiveDip()
                },
                onArrived: { [weak self] in
                    self?.triggerSwallowSettle()
                    if let self, JadeRippleSpec.isEnabled(reduceMotion: self.reduceMotion) {
                        self.motion.rippleToken &+= 1
                    }
                }
            )
        }
        performHaptic(.confirmation)
    }

    /// Triggers a 3.6 s live preview of the GPU `JadeBorderBeam` contour light and macOS 26
    /// `GlassEffectContainer` satellite pearl directly on the top-edge island (`ADR-024` Phase 3).
    /// Uses a cancellable Swift `Task` with generation token (`MOT-03` compliant, zero `Timer`).
    func previewTriggerTaskBeam() {
        if livePreviewMode == .off || livePreviewMode == .expanded || livePreviewMode == .dropDock {
            setLivePreviewMode(.compact)
        }
        previewTaskBeamTask?.cancel()
        previewTaskBeamGeneration &+= 1
        let token = previewTaskBeamGeneration
        previewTaskBeamActive = true
        syncSatelliteHitRect()
        performHaptic(.confirmation)
        previewTaskBeamTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(3.6))
            guard let self, self.previewTaskBeamGeneration == token else { return }
            self.previewTaskBeamActive = false
            self.previewTaskBeamTask = nil
            self.syncSatelliteHitRect()
        }
    }

    /// Active status badge shown inside the macOS 26 Liquid Glass satellite orb (`ADR-024` Phase 3).
    /// Priority: running tasks > active paste queue > Mist Shield (gated by `showsDormantLiveWings` when dormant).
    var activeSatelliteBadge: IslandSatelliteBadgeModel? {
        if isWeftVisible || context.isDragMagnetActive || context.state == .expanded || context.state == .error {
            return nil
        }
        if context.state == .dormant && !islandPreferences.showsDormantLiveWings && !previewTaskBeamActive {
            return nil
        }
        if context.activeTasks > 0 {
            return .activeTask(count: context.activeTasks)
        }
        if previewTaskBeamActive {
            return .activeTask(count: 1)
        }
        if pasteQueueActive && pasteQueueCount > 0 {
            return .pasteQueue(count: pasteQueueCount)
        }
        if mistEnabled && context.state != .dormant {
            return .mistActive
        }
        if !mistEnabled, let wing = activeWidgetLiveWing {
            let badgeText = wing.badgeCount.flatMap { $0 > 0 ? "\($0)" : nil }
            return .widget(
                widgetID: wing.widgetID,
                iconName: wing.iconName,
                badgeText: badgeText,
                isUrgent: wing.priority >= 20
            )
        }
        return nil
    }

    /// Canvas-local bounds of the trailing satellite pearl when visible, else `nil`.
    var activeSatelliteCanvasRect: CGRect? {
        layout.satelliteOrbRect(
            hasBadge: activeSatelliteBadge != nil,
            isDragMagnetActive: context.isDragMagnetActive
        )
    }

    /// Whether the GPU CoreAnimation `JadeBorderBeam` contour light should actively orbit the island rim.
    var showsJadeBorderBeam: Bool {
        guard (context.activeTasks > 0 || previewTaskBeamActive),
              !isWeftVisible,
              !isScreenAsleep,
              !isSessionInactive,
              !isPanelOccluded else {
            return false
        }
        return true
    }

    /// Handles a tap on the trailing Liquid Glass satellite pearl by expanding straight into the matching compartment.
    func handleSatelliteTap() {
        guard let badge = activeSatelliteBadge else { return }
        performHaptic(.confirmation)
        switch badge {
        case .activeTask:
            dispatch(.compartmentSelected(.activity))
        case .pasteQueue:
            dispatch(.compartmentSelected(.shelf))
        case .mistActive:
            dispatch(.compartmentSelected(.hub))
        case .widget(let widgetID, _, _, _):
            if activePluginCompartmentDescriptors.contains(where: { $0.id == widgetID }) {
                selectPluginCompartment(widgetID)
            } else {
                dispatch(.compartmentSelected(.hub))
                refreshActiveIslandWidgetSnapshots()
            }
        }
    }

    private func syncSatelliteHitRect() {
        panel?.satelliteHitCanvasRect = activeSatelliteCanvasRect ?? .zero
        updatePanelMousePassthrough(pointer: latestPointerLocation)
    }

    private func applyLivePreviewPresentation(_ mode: IslandLivePreviewMode, animate: Bool) {
        hoverWakeTimer?.invalidate()
        hoverWakeTimer = nil
        completionHoldTimer?.invalidate()
        completionHoldTimer = nil

        var nextContext = context
        nextContext.holdsKey = false
        nextContext.isDragMagnetActive = false
        nextContext.isDropHovered = false
        nextContext.hoveredDropZone = nil
        nextContext.errorMessage = nil

        switch mode {
        case .off:
            return
        case .dormantRim:
            nextContext.state = .dormant
        case .compact:
            nextContext.state = .compact
        case .expanded:
            nextContext.state = .expanded
            nextContext.activeCompartment = islandPreferences.defaultCompartment
        case .dropDock:
            nextContext.state = .awake
            nextContext.isDragMagnetActive = true
        case .sneakPeek:
            nextContext.state = .result
            nextContext.resultPresentation = islandPreferences.sneakPeekStyle == .inlineWings
                ? .inlineWings
                : .sneakPeekSlim
            if latestResultPreview == nil {
                latestResultPreview = IslandResultPreview(
                    assetUUID: nil,
                    kind: .image,
                    summary: text("settings.island.preview.sampleResult"),
                    isPinned: false,
                    destination: .desk
                )
            }
        }

        let screen = activeScreen()
        let nextLayout = Self.resolveLayout(
            state: nextContext.state,
            screen: screen,
            isDragMagnetActive: nextContext.isDragMagnetActive,
            hasLiveDormantWings: liveDormantWingsActive(for: nextContext),
            hasFlowDropSlots: !pinnedDropFlows.isEmpty,
            detachedPosition: islandPreferences.detachedPosition,
            expandedContent: expandedContentMetrics(for: nextContext),
            resultPresentation: nextContext.resultPresentation,
            cornerSoftness: appearance.cornerSoftness,
            sizePreset: islandPreferences.sizePreset,
            detachedStyle: islandPreferences.detachedStyle
        )
        let anim = animate ? transitionAnimation(from: context.state, to: nextContext.state, isSameStateResize: true) : nil
        if let anim {
            withAnimation(anim) {
                context = nextContext
                layout = nextLayout
                motion.pullDeltaY = 0
                motion.pullWidthDelta = 0
            }
        } else {
            context = nextContext
            layout = nextLayout
            motion.pullDeltaY = 0
            motion.pullWidthDelta = 0
        }
        applyResolvedLayoutToPanel(nextLayout, screen: screen)
        panel?.alphaValue = 1
        panel?.releaseKeyboard()
        if liveMonitoringEnabled {
            panel?.orderFrontRegardless()
        }
        syncGoldRimAmbientState()
        if mode == .expanded {
            refreshActiveIslandWidgetSnapshots()
        }
        if mode == .dormantRim {
            goldRimPulseToken &+= 1
        }
    }

    private func syncFullScreenVisibility() {
        guard let panel else { return }
        let shouldHide = liveMonitoringEnabled
            && livePreviewMode == .off
            && isFrontmostFullScreen
            && islandPreferences.fullScreenPolicy == .hideCompletely
            && context.state == .dormant
        let targetAlpha: CGFloat = shouldHide ? 0 : 1
        if abs(panel.alphaValue - targetAlpha) > 0.01 {
            panel.alphaValue = targetAlpha
        }
    }

    /// Synchronizes `NSWindow.sharingType` for screen-capture stealth (`ADR-024`).
    /// On macOS 26/27 AppKit treats `sharingType = .none` as a one-way latch on an existing `NSWindow`
    /// (writing `.readOnly` back is silently ignored). When restoring capture visibility, transparently
    /// rebuild the `IslandPanel` host and replace the old panel without flicker.
    private func syncPanelSharingType(hidden: Bool) {
        guard let existingPanel = panel else { return }
        let targetSharing: NSWindow.SharingType = hidden ? .none : .readOnly
        guard existingPanel.sharingType != targetSharing else { return }
        existingPanel.sharingType = targetSharing
        guard existingPanel.sharingType != targetSharing, !hidden else { return }

        let rebuilt = IslandPanel(frame: layout.panelFrame)
        let freshContainer = IslandHostContainerView(
            rootView: AnyView(IslandStageView(host: self)),
            callbacks: panelCallbacks
        )
        rebuilt.contentView = freshContainer
        rebuilt.setFrame(layout.panelFrame, display: false)
        rebuilt.ignoresMouseEvents = existingPanel.ignoresMouseEvents
        rebuilt.holdsKey = existingPanel.holdsKey
        rebuilt.alphaValue = existingPanel.alphaValue
        rebuilt.activeHitCanvasRect = existingPanel.activeHitCanvasRect
        rebuilt.satelliteHitCanvasRect = existingPanel.satelliteHitCanvasRect
        rebuilt.activeHitEarRadius = existingPanel.activeHitEarRadius
        rebuilt.activeHitBottomPadding = existingPanel.activeHitBottomPadding
        rebuilt.horizontalScrollExclusionCanvasRect = existingPanel.horizontalScrollExclusionCanvasRect
        rebuilt.sharingType = .readOnly
        let shouldRestoreKey = existingPanel.isKeyWindow && rebuilt.holdsKey
        rebuilt.orderFrontRegardless()

        existingPanel.holdsKey = false
        self.panel = rebuilt
        self.containerView = freshContainer
        if shouldRestoreKey {
            rebuilt.makeKeyAndOrderFront(nil)
        } else {
            existingPanel.releaseKeyboard()
        }
        existingPanel.orderOut(nil)
        existingPanel.contentView = nil
        if liveMonitoringEnabled {
            installPanelOcclusionObserver(for: rebuilt)
        }
    }

    private func installPanelOcclusionObserver(for panel: IslandPanel) {
        if let panelOcclusionObserver {
            NotificationCenter.default.removeObserver(panelOcclusionObserver)
            self.panelOcclusionObserver = nil
        }
        panelOcclusionObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeOcclusionStateNotification,
            object: panel,
            queue: .main
        ) { [weak self, weak panel] _ in
            MainActor.assumeIsolated {
                guard let self, let panel else { return }
                let occluded = !panel.isVisible || !panel.occlusionState.contains(.visible)
                if self.isPanelOccluded != occluded {
                    self.isPanelOccluded = occluded
                    self.syncGoldRimAmbientState()
                }
            }
        }
    }

    func setWeftVisible(_ visible: Bool) {
        guard isWeftVisible != visible else { return }
        let previousLive = hasLiveDormantWings
        isWeftVisible = visible
        if visible {
            pendingGoldRimPulse = false
            // Cancel any pending dormant hover wake so re-entering the notch while Weft is open never retriggers reveal.
            hoverWakeTimer?.invalidate()
            hoverWakeTimer = nil
        }
        if !visible && context.state == .awake && !context.isDragMagnetActive && !isVerticalGestureActive {
            dispatch(.pointerLeft)
        }
        if previousLive != hasLiveDormantWings && context.state == .dormant {
            recomputeLayout(for: activeScreen(), animation: nil)
            if !visible, let pointer = latestPointerLocation {
                // Prevent a stationary cursor resting in a newly re-expanded dormant wing from immediately
                // firing `.pointerEntered` and re-revealing Weft right after intentional dismissal.
                context.pointerInside = layout.containsInHoverZone(pointer, currentlyInside: false)
            }
        } else {
            updatePanelMousePassthrough(pointer: latestPointerLocation)
        }
        syncGoldRimAmbientState()
    }

    /// Plays a one-shot 1.2s GPU-composited shimmering silk sweep along the dormant gold rim (`ADR-021`, `CLP-12`).
    /// Uses `DormantGoldRimNSView` CoreAnimation layers (`ISL-MT-23`): 0 timers and ~0% idle CPU.
    /// If the island is currently showing a transient `.result` strip (e.g., right after screenshot capture),
    /// defers the pulse until it returns to `.dormant` so the golden sweep is never silently dropped.
    func triggerGoldRimPulse() {
        guard liveMonitoringEnabled,
              goldRimStyle != .hidden,
              !reduceMotion,
              !isScreenAsleep,
              !isSessionInactive,
              !isPanelOccluded,
              !ProcessInfo.processInfo.isLowPowerModeEnabled else {
            pendingGoldRimPulse = false
            return
        }
        guard context.state == .dormant, !isWeftVisible else {
            if context.state == .result {
                pendingGoldRimPulse = true
            }
            return
        }
        pendingGoldRimPulse = false
        let previousFullScreen = isFrontmostFullScreen
        refreshFullScreenStateIfStale(force: false)
        if previousFullScreen != isFrontmostFullScreen {
            syncGoldRimAmbientState()
        }
        if isFrontmostFullScreen && islandPreferences.fullScreenPolicy != .keepActive {
            return
        }
        goldRimPulseToken &+= 1
    }

    private func refreshFullScreenStateIfStale(force: Bool, screen: NSScreen? = nil) {
        let now = ProcessInfo.processInfo.systemUptime
        guard force || (now - lastFullScreenCheckUptime) >= 1.0 else { return }
        lastFullScreenCheckUptime = now
        isFrontmostFullScreen = WeaveWeftFullScreenDetector.isFrontmostAppFullScreen(on: screen ?? activeScreen())
        syncFullScreenVisibility()
    }

    private func syncGoldRimAmbientState() {
        if isScreenAsleep || isSessionInactive || isPanelOccluded || reduceMotion || goldRimStyle == .hidden || ProcessInfo.processInfo.isLowPowerModeEnabled {
            pendingGoldRimPulse = false
        }
        if pendingGoldRimPulse && context.state == .dormant && !isWeftVisible {
            pendingGoldRimPulse = false
            // Defer token bump onto the next main runloop turn so SwiftUI mounts `DormantGoldRimNSView`
            // for `.dormant` first, ensuring the deferred pulse plays cleanly on the fresh view.
            DispatchQueue.main.async { [weak self] in
                self?.triggerGoldRimPulse()
            }
        }
        let allowInFullScreen = islandPreferences.fullScreenPolicy == .keepActive || livePreviewMode == .dormantRim
        let shouldRunAmbient = liveMonitoringEnabled
            && goldRimStyle == .ambientFlow
            && context.state == .dormant
            && !isWeftVisible
            && !reduceMotion
            && !isScreenAsleep
            && !isSessionInactive
            && !isPanelOccluded
            && (!isFrontmostFullScreen || allowInFullScreen)
            && !ProcessInfo.processInfo.isLowPowerModeEnabled

        if goldRimAmbientActive != shouldRunAmbient {
            goldRimAmbientActive = shouldRunAmbient
        }
    }

    func openHubFromIsland() {
        dispatch(.outsideClicked)
        onOpenHub()
    }

    func openSettingsFromIsland() {
        dispatch(.outsideClicked)
        if let onOpenIslandSettings {
            onOpenIslandSettings()
        } else {
            onOpenSettings()
        }
    }

    var hasLiveDormantWings: Bool {
        liveDormantWingsActive(for: context)
    }

    private func liveDormantWingsActive(for targetContext: IslandContext) -> Bool {
        islandPreferences.showsDormantLiveWings
            && (targetContext.activeTasks > 0 || pasteQueueActive || mistEnabled || activeWidgetLiveWing != nil)
            && !isWeftVisible
    }

    var availableCompartments: [IslandCompartment] {
        islandPreferences.enabledCompartments
    }

    var shouldShowActivityBadge: Bool {
        context.activeTasks > 0 || pasteQueueActive
    }

    func setAccentMaterial(_ material: JadeMaterial) {
        accentMaterial = material
    }

    /// Pure Weave Desk items filtered by the active Shelf kind pill (`ADR-025`).
    var filteredDeskShelfItems: [IslandShelfItem] {
        recentShelfItems.filter { shelfKindFilter.matches($0.kind) }
    }

    /// Enabled Hub Bento widget placements whose contributing plugins are currently active (`ADR-025`).
    var activeHubWidgets: [IslandWidgetPlacementConfig] {
        let descriptorByID = Dictionary(uniqueKeysWithValues: registeredIslandWidgets.map { ($0.id, $0) })
        return islandPreferences.widgetPlacements.compactMap { placement -> IslandWidgetPlacementConfig? in
            guard placement.enabled, placement.showInHub,
                  let desc = descriptorByID[placement.widgetID],
                  desc.placement.allowsHubGrid else {
                return nil
            }
            var clamped = placement
            if !desc.supportedSizes.contains(clamped.size) {
                clamped.size = desc.defaultSize
            }
            return clamped
        }
    }

    /// Active dedicated top-wing plugin compartment descriptors (capped at 4 to keep top notch wings airy).
    var activePluginCompartmentDescriptors: [IslandWidgetDescriptor] {
        let descriptorByID = Dictionary(uniqueKeysWithValues: registeredIslandWidgets.map { ($0.id, $0) })
        var ordered: [IslandWidgetDescriptor] = []
        for placement in islandPreferences.widgetPlacements where placement.enabled && placement.showAsCompartment {
            guard let desc = descriptorByID[placement.widgetID],
                  desc.placement.allowsDedicatedCompartment else { continue }
            ordered.append(desc)
            if ordered.count >= 4 { break }
        }
        return ordered
    }

    /// Deterministic Bento grid layout for currently enabled Hub widgets, bounded to the active screen's elastic ceiling.
    var hubBentoSolution: IslandBentoGridSolution {
        let screenMaxWidth: Double = {
            if let screen = activeScreen() {
                return Double(min(IslandLayoutEngine.maxElasticBodyWidth, floor(screen.frame.width * 0.56)))
            }
            return Double(IslandLayoutEngine.maxElasticBodyWidth)
        }()
        return IslandBentoGridSolver.solve(widgets: activeHubWidgets, maxCanvasWidth: screenMaxWidth)
    }

    func descriptor(forWidgetID id: String) -> IslandWidgetDescriptor? {
        registeredIslandWidgets.first { $0.id == id }
    }

    func setShelfKindFilter(_ filter: IslandShelfKindFilter) {
        guard shelfKindFilter != filter else { return }
        shelfKindFilter = filter
        if context.state == .expanded && context.activePluginCompartmentID == nil && context.activeCompartment == .shelf && queryText.isEmpty {
            recomputeLayout(
                for: activeScreen(),
                animation: IslandMotion.compartmentSwitch(
                    reduceMotion: reduceMotion,
                    rhythm: appearance.motionRhythm,
                    style: islandPreferences.motionStyle
                )
            )
        }
    }

    func updateRegisteredIslandWidgets(_ descriptors: [IslandWidgetDescriptor]) {
        guard registeredIslandWidgets != descriptors else { return }
        registeredIslandWidgets = descriptors
        let validIDs = Set(descriptors.map(\.id))
        islandWidgetSnapshots = islandWidgetSnapshots.filter { key, _ in
            validIDs.contains(where: { key.hasPrefix($0 + "::") })
        }
        if let activeID = context.activePluginCompartmentID,
           !activePluginCompartmentDescriptors.contains(where: { $0.id == activeID }) {
            context.activePluginCompartmentID = nil
        }
        if context.state == .expanded {
            recomputeLayout(
                for: activeScreen(),
                animation: IslandMotion.compartmentSwitch(
                    reduceMotion: reduceMotion,
                    rhythm: appearance.motionRhythm,
                    style: islandPreferences.motionStyle
                )
            )
            refreshActiveIslandWidgetSnapshots()
        }
    }

    func snapshotKey(widgetID: String, isCompartment: Bool) -> String {
        "\(widgetID)::\(isCompartment ? "compartment" : "hub")"
    }

    func widgetSnapshot(widgetID: String, isCompartment: Bool) -> JadeDeclarativeViewSnapshot? {
        islandWidgetSnapshots[snapshotKey(widgetID: widgetID, isCompartment: isCompartment)]
    }

    func refreshActiveIslandWidgetSnapshots() {
        Task { @MainActor [weak self] in
            await self?.refreshActiveIslandWidgetSnapshotsNow()
        }
    }

    func refreshActiveIslandWidgetSnapshotsNow() async {
        guard let renderer = onRenderIslandWidget else { return }
        if let activePluginID = context.activePluginCompartmentID,
           let desc = descriptor(forWidgetID: activePluginID) {
            let key = snapshotKey(widgetID: desc.id, isCompartment: true)
            let size = islandPreferences.widgetPlacements.first(where: { $0.widgetID == desc.id })?.size ?? desc.defaultSize
            if let snapshot = await renderer(desc.pluginID, desc.id, size, true) {
                islandWidgetSnapshots[key] = snapshot
            }
            return
        }
        if context.activeCompartment == .hub {
            for placement in activeHubWidgets {
                let key = snapshotKey(widgetID: placement.widgetID, isCompartment: false)
                if let snapshot = await renderer(placement.pluginID, placement.widgetID, placement.size, false) {
                    islandWidgetSnapshots[key] = snapshot
                }
            }
        }
    }

    func refreshIslandLiveWings() {
        liveWingRefreshTask?.cancel()
        liveWingRefreshTask = Task { @MainActor [weak self] in
            await self?.refreshIslandLiveWingsNow()
        }
    }

    /// Event-driven dormant live-wing & satellite status refresh (`ADR-025` Step 3, zero background timers).
    func refreshIslandLiveWingsNow() async {
        liveWingRefreshGeneration &+= 1
        let generation = liveWingRefreshGeneration
        let previousLive = hasLiveDormantWings
        let previousWing = activeWidgetLiveWing
        guard !mistEnabled,
              islandPreferences.showsDormantLiveWings,
              let fetcher = onFetchIslandLiveWingSnapshots else {
            activeWidgetLiveWing = nil
            if (previousLive != hasLiveDormantWings || previousWing != nil) && context.state == .dormant {
                recomputeLayout(for: activeScreen(), animation: WeaveMotion.hoverWake.animation(reduceMotion: reduceMotion))
            } else {
                syncSatelliteHitRect()
            }
            return
        }

        let enabledWidgetIDs = Set(
            islandPreferences.widgetPlacements
                .filter { $0.enabled && ($0.showInHub || $0.showAsCompartment) }
                .map(\.widgetID)
        )
        let snapshots = await fetcher()
        // Drop stale or Mist-superseded results if another refresh or Mist Shield activation happened during await (`P1-10`).
        guard !Task.isCancelled,
              generation == liveWingRefreshGeneration,
              !mistEnabled,
              islandPreferences.showsDormantLiveWings else {
            return
        }
        let winner = snapshots
            .filter { enabledWidgetIDs.contains($0.widgetID) }
            .sorted { lhs, rhs in
                if lhs.priority != rhs.priority { return lhs.priority > rhs.priority }
                return lhs.widgetID < rhs.widgetID
            }
            .first

        activeWidgetLiveWing = winner
        if (previousLive != hasLiveDormantWings || previousWing != winner) && context.state == .dormant {
            recomputeLayout(for: activeScreen(), animation: WeaveMotion.hoverWake.animation(reduceMotion: reduceMotion))
        } else {
            syncSatelliteHitRect()
        }
    }

    func dispatchIslandWidgetAction(
        _ event: JadeDeclarativeActionEvent,
        widgetID: String,
        size: IslandWidgetSize,
        isCompartment: Bool
    ) {
        guard let handler = onHandleIslandWidgetAction else { return }
        let key = snapshotKey(widgetID: widgetID, isCompartment: isCompartment)
        Task { @MainActor [weak self] in
            guard let self else { return }
            if let updated = await handler(event, widgetID, size, isCompartment) {
                self.islandWidgetSnapshots[key] = updated
            }
            await self.refreshIslandLiveWingsNow()
        }
    }

    func selectCompartment(_ compartment: IslandCompartment) {
        let target = availableCompartments.contains(compartment) ? compartment : islandPreferences.defaultCompartment
        guard context.activePluginCompartmentID != nil || context.activeCompartment != target || context.state != .expanded else { return }
        if !queryText.isEmpty {
            queryText = ""
            searchHits = []
            searchSelection = 0
        }
        dispatch(.compartmentSelected(target))
        if target == .hub {
            refreshActiveIslandWidgetSnapshots()
        }
    }

    func selectPluginCompartment(_ widgetID: String) {
        let plugins = activePluginCompartmentDescriptors
        guard let targetIdx = plugins.firstIndex(where: { $0.id == widgetID }) else { return }
        guard context.activePluginCompartmentID != widgetID || context.state != .expanded else { return }
        let direction: Int = {
            if let currentID = context.activePluginCompartmentID,
               let currentIdx = plugins.firstIndex(where: { $0.id == currentID }) {
                return targetIdx >= currentIdx ? 1 : -1
            }
            return 1
        }()
        if !queryText.isEmpty {
            queryText = ""
            searchHits = []
            searchSelection = 0
        }
        dispatch(.pluginCompartmentSelected(widgetID: widgetID, direction: direction))
        refreshActiveIslandWidgetSnapshots()
    }

    func stepCompartment(delta: Int) {
        guard context.state == .expanded else { return }
        enum TabSlot: Equatable {
            case builtIn(IslandCompartment)
            case plugin(String)
        }
        let allTabs: [TabSlot] = availableCompartments.map { .builtIn($0) }
            + activePluginCompartmentDescriptors.map { .plugin($0.id) }
        let current: TabSlot = if let activePluginID = context.activePluginCompartmentID {
            .plugin(activePluginID)
        } else {
            .builtIn(context.activeCompartment)
        }
        guard let currentIndex = allTabs.firstIndex(of: current) else { return }
        let nextIndex = min(max(currentIndex + delta, 0), allTabs.count - 1)
        guard nextIndex != currentIndex else { return }
        performHaptic(.alignment)
        switch allTabs[nextIndex] {
        case .builtIn(let compartment):
            selectCompartment(compartment)
        case .plugin(let widgetID):
            selectPluginCompartment(widgetID)
        }
    }

    func collapseForExternalStage() {
        guard context.state != .dormant else { return }
        dispatch(.escapePressed)
    }

    func beginOutboundShelfDrag() {
        isOutboundDragActive = true
        shakeDetector.reset()
        dismissFloatingPouch()
        removeClickOutsideMonitor()
        // Release keyboard focus without ordering out the panel so the drag session stays alive.
        panel?.holdsKey = false
    }

    func endOutboundShelfDrag() {
        isOutboundDragActive = false
        _ = dragDetector.sessionEnded()
        let pointer = NSEvent.mouseLocation
        latestPointerLocation = pointer
        if context.state == .expanded && !layout.containsInteractivePoint(pointer) {
            dispatch(.outsideClicked)
        } else {
            syncPanelWindowState(previousHoldsKey: context.holdsKey)
        }
    }

    func makeDraggingItem(for item: IslandShelfItem, in sourceView: NSView) -> NSDraggingItem? {
        let pasteboardItem = NSPasteboardItem()
        if let filePath = item.filePath, !filePath.isEmpty, FileManager.default.fileExists(atPath: filePath) {
            let fileURL = URL(fileURLWithPath: filePath)
            pasteboardItem.setString(fileURL.absoluteString, forType: .fileURL)
        } else if item.kind == .image, let thumb = shelfThumbnails[item.id] {
            if let tiff = thumb.tiffRepresentation {
                pasteboardItem.setData(tiff, forType: .tiff)
                if let rep = NSBitmapImageRep(data: tiff),
                   let png = rep.representation(using: .png, properties: [:]) {
                    pasteboardItem.setData(png, forType: .png)
                }
            } else {
                pasteboardItem.setString(item.title, forType: .string)
            }
        } else if let preview = item.previewText, !preview.isEmpty {
            pasteboardItem.setString(preview, forType: .string)
            if item.kind == .link, let url = URL(string: preview.trimmingCharacters(in: .whitespacesAndNewlines)) {
                pasteboardItem.setString(url.absoluteString, forType: .URL)
            }
        } else {
            pasteboardItem.setString(item.title, forType: .string)
        }

        let draggingItem = NSDraggingItem(pasteboardWriter: pasteboardItem)
        let image: NSImage
        if let thumb = shelfThumbnails[item.id], !mistEnabled {
            image = thumb
        } else {
            let snapshot = NSImage(size: NSSize(width: 96, height: 48))
            snapshot.lockFocus()
            NSColor(calibratedRed: 0.05, green: 0.14, blue: 0.11, alpha: 0.92).setFill()
            NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: 96, height: 48), xRadius: 10, yRadius: 10).fill()
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 11, weight: .semibold),
                .foregroundColor: NSColor.white
            ]
            let label = mistEnabled ? MistShieldMask.fixedPlaceholder : item.title
            (label as NSString).draw(in: NSRect(x: 8, y: 15, width: 80, height: 18), withAttributes: attrs)
            snapshot.unlockFocus()
            image = snapshot
        }
        let frame = NSRect(x: 0, y: 0, width: min(sourceView.bounds.width, 120), height: min(sourceView.bounds.height, 64))
        draggingItem.setDraggingFrame(frame, contents: image)
        return draggingItem
    }

    func updateTasks(_ models: [TaskProgressDisplayModel]) {
        let previousLive = hasLiveDormantWings
        let previousCount = activeTaskModels.count
        activeTaskModels = models
        context.activeTasks = models.filter { !$0.state.isTerminal }.count
        if previousLive != hasLiveDormantWings && context.state == .dormant {
            recomputeLayout(for: activeScreen(), animation: IslandMotion.peek(reduceMotion: reduceMotion, rhythm: appearance.motionRhythm))
        } else if previousCount != models.count && context.state == .expanded && context.activeCompartment == .activity && queryText.isEmpty {
            recomputeLayout(for: activeScreen(), animation: IslandMotion.compartmentSwitch(reduceMotion: reduceMotion, rhythm: appearance.motionRhythm))
        } else {
            syncSatelliteHitRect()
        }
    }

    func updatePasteQueue(active: Bool, count: Int, mode: PasteQueueMode) {
        let previousLive = hasLiveDormantWings
        pasteQueueActive = active
        pasteQueueCount = max(0, count)
        pasteQueueMode = mode
        if previousLive != hasLiveDormantWings && context.state == .dormant {
            recomputeLayout(for: activeScreen(), animation: WeaveMotion.hoverWake.animation(reduceMotion: reduceMotion))
        } else {
            syncSatelliteHitRect()
        }
    }

    func cancelTask(id: UUID) {
        Task { @MainActor [weak self] in
            await self?.onCancelTask?(id)
        }
    }

    func togglePasteQueue() {
        onTogglePasteQueueRequested?()
    }

    func clearPasteQueue() {
        onClearPasteQueueRequested?()
    }

    func popPasteQueueNext() {
        triggerShortcut(.pasteQueueNext)
    }

    func togglePinShelfItem(_ item: IslandShelfItem) {
        guard let uuid = item.assetUUID else { return }
        Task { @MainActor [weak self] in
            await self?.onShelfTogglePin?(uuid, item.assetScope)
        }
    }

    func removeShelfItem(_ item: IslandShelfItem) {
        guard let uuid = item.assetUUID else { return }
        Task { @MainActor [weak self] in
            await self?.onShelfRemove?(uuid, item.assetScope)
        }
    }

    func promoteShelfItemToDesk(_ item: IslandShelfItem) {
        guard let uuid = item.assetUUID else { return }
        Task { @MainActor [weak self] in
            await self?.onShelfPromoteToDesk?(uuid, item.assetScope)
        }
    }

    func quickLookShelfItem(_ item: IslandShelfItem) {
        guard let uuid = item.assetUUID else { return }
        Task { @MainActor [weak self] in
            await self?.onShelfQuickLook?(uuid, item.assetScope)
        }
    }

    func copyLatestResult() {
        guard let uuid = latestResultPreview?.assetUUID else { return }
        Task { @MainActor [weak self] in
            await self?.onShelfCopy?(uuid, .deskResident)
        }
    }

    func togglePinLatestResult() {
        guard let preview = latestResultPreview, let uuid = preview.assetUUID else { return }
        latestResultPreview = IslandResultPreview(
            assetUUID: preview.assetUUID,
            kind: preview.kind,
            summary: preview.summary,
            isPinned: !preview.isPinned,
            destination: preview.destination
        )
        Task { @MainActor [weak self] in
            await self?.onShelfTogglePin?(uuid, .deskResident)
        }
    }

    func setMistEnabled(_ enabled: Bool) {
        guard mistEnabled != enabled else { return }
        let previousLive = hasLiveDormantWings
        mistEnabled = enabled
        if enabled && !queryText.isEmpty {
            queryText = ""
            searchHits = []
            searchSelection = 0
        }
        refreshSearchHits()
        if enabled {
            liveWingRefreshGeneration &+= 1
            liveWingRefreshTask?.cancel()
            liveWingRefreshTask = nil
            activeWidgetLiveWing = nil
        }
        if previousLive != hasLiveDormantWings && context.state == .dormant {
            recomputeLayout(for: activeScreen(), animation: WeaveMotion.hoverWake.animation(reduceMotion: reduceMotion))
        } else {
            syncSatelliteHitRect()
        }
        if !enabled {
            refreshIslandLiveWings()
        }
    }

    /// Synchronizes active task badge count orthogonally without forcing dormant/awake expansion (SIG-07).
    func setActiveTaskCount(_ count: Int) {
        let previousLive = hasLiveDormantWings
        context.activeTasks = max(0, count)
        if previousLive != hasLiveDormantWings && context.state == .dormant {
            recomputeLayout(for: activeScreen(), animation: WeaveMotion.hoverWake.animation(reduceMotion: reduceMotion))
        } else {
            syncSatelliteHitRect()
        }
    }

    func moveSearchSelection(delta: Int) {
        searchSession.moveSelection(delta: delta, hitCount: searchHits.count)
        searchSelection = searchSession.selectedIndex
    }

    func submitCurrentSearchSelection() {
        guard !searchHits.isEmpty else { return }
        let hit = searchHits[min(searchSelection, searchHits.count - 1)]
        executeSearchHit(hit)
    }

    /// Deliberate user collect / screenshot arrival (`SIG-02`). Never called for passive clipboard writes.
    func triggerDeliberateCollect(
        summary: String,
        sourcePoint: CGPoint?,
        sourceScreenID: UInt32?,
        assetUUID: UUID? = nil,
        kind: AssetKind = .file,
        thumbnail: NSImage? = nil,
        isPinned: Bool = false,
        destination: IslandDropZone = .desk
    ) {
        latestResultPreview = IslandResultPreview(
            assetUUID: assetUUID,
            kind: kind,
            summary: summary,
            isPinned: isPinned,
            destination: destination
        )
        latestResultThumbnail = thumbnail
        if let sourcePoint, islandPreferences.returnFlightEnabled {
            let screenFrame = layout.screenFrame
            let targetPoint = CGPoint(x: layout.islandScreenRect.midX, y: layout.islandScreenRect.minY + 4)
            let optics = IslandAccentOptics.resolve(for: accentMaterial)
            flightController.present(
                from: sourcePoint,
                to: targetPoint,
                screenFrame: screenFrame,
                sourceScreenID: sourceScreenID,
                islandScreenID: currentDisplayID,
                reduceMotion: reduceMotion,
                thumbnail: mistEnabled ? nil : thumbnail,
                kind: kind,
                accentColor: optics.body,
                accentHighlight: optics.crown,
                onNearArrival: { [weak self] in
                    self?.triggerSwallowReceptiveDip()
                },
                onArrived: { [weak self] in
                    self?.triggerSwallowSettle()
                }
            )
        }
        if islandPreferences.sneakPeekStyle == .off {
            triggerGoldRimPulse()
            if islandPreferences.jadeRippleEnabled && JadeRippleSpec.isEnabled(reduceMotion: reduceMotion) {
                motion.rippleToken &+= 1
            }
            performHaptic(.confirmation)
            return
        }
        dispatch(.deliberateCollect(summary: summary))
        if islandPreferences.sneakPeekStyle == .inlineWings && context.state == .result {
            context.resultPresentation = .inlineWings
            recomputeLayout(for: activeScreen(), animation: IslandMotion.peek(
                reduceMotion: reduceMotion,
                rhythm: appearance.motionRhythm,
                style: islandPreferences.motionStyle
            ))
        }
    }

    func submitWingClaim(_ claim: IslandWingClaim) {
        wingArbitrator.submit(claim)
        wingResult = wingArbitrator.resolve(at: ProcessInfo.processInfo.systemUptime)
    }

    func withdrawWingClaim(id: String) {
        wingArbitrator.withdraw(id: id)
        wingResult = wingArbitrator.resolve(at: ProcessInfo.processInfo.systemUptime)
    }

    func withdrawWingClaims(forPluginID pluginID: String) {
        wingArbitrator.withdrawAll(forPluginID: pluginID)
        wingResult = wingArbitrator.resolve(at: ProcessInfo.processInfo.systemUptime)
    }

    func registerSearchItems(_ pluginItems: [IslandSearchItem]) {
        let baseCommands = searchCatalog.filter { $0.group == .command }
        searchCatalog = baseCommands + pluginItems
        refreshSearchHits()
    }

    /// Registers dynamic plugin commands (e.g. V0.3 custom workflows) into `SIG-03` search catalog.
    func registerPluginCommands(_ commands: [IslandSearchItem]) {
        pluginCommandItems = commands
        rebuildCommandSearchCatalog()
        refreshSearchHits()
    }

    func updateShelf(
        items: [IslandShelfItem],
        thumbnails: [String: NSImage],
        sourceIcons: [String: NSImage] = [:],
        clipboardCount: Int,
        deskCount: Int
    ) {
        let wasEmpty = recentShelfItems.isEmpty
        let previousThumbKeys = Set(shelfThumbnails.keys)
        recentShelfItems = Array(items.prefix(16))
        shelfThumbnails = thumbnails
        if Set(thumbnails.keys) != previousThumbKeys || !thumbnails.isEmpty {
            shelfThumbnailRevision &+= 1
        }
        shelfSourceIcons = sourceIcons
        clipboardTotalCount = max(0, clipboardCount)
        deskTotalCount = max(0, deskCount)
        if wasEmpty != recentShelfItems.isEmpty && context.state == .expanded && queryText.isEmpty
            && context.activePluginCompartmentID == nil && context.activeCompartment == .shelf {
            recomputeLayout(for: activeScreen(), animation: IslandMotion.compartmentSwitch(reduceMotion: reduceMotion, rhythm: appearance.motionRhythm))
        }
    }

    func updatePinnedDropFlows(_ slots: [IslandDropFlowSlot]) {
        let capped = Array(slots.prefix(3))
        guard pinnedDropFlows != capped else { return }
        pinnedDropFlows = capped
        if context.state == .awake && context.isDragMagnetActive {
            recomputeLayout(for: activeScreen(), animation: nil)
        }
    }

    func requestPasteToDesk() {
        onPasteToDeskRequested()
    }

    func selectShelfItem(_ item: IslandShelfItem) {
        onShelfItemClicked(item)
    }

    func transitionAnimation(
        from previous: IslandDisplayState,
        to next: IslandDisplayState,
        isSameStateResize: Bool = false
    ) -> Animation? {
        let style = islandPreferences.motionStyle
        if previous == next {
            return isSameStateResize
                ? IslandMotion.compartmentSwitch(reduceMotion: reduceMotion, rhythm: appearance.motionRhythm, style: style)
                : nil
        }
        switch next {
        case .dormant:
            return IslandMotion.collapse(reduceMotion: reduceMotion, rhythm: appearance.motionRhythm, style: style)
        case .awake, .result:
            return IslandMotion.peek(reduceMotion: reduceMotion, rhythm: appearance.motionRhythm, style: style)
        case .compact, .error:
            return IslandMotion.expand(isFullExpand: false, reduceMotion: reduceMotion, rhythm: appearance.motionRhythm, style: style)
        case .expanded:
            return IslandMotion.expand(isFullExpand: true, reduceMotion: reduceMotion, rhythm: appearance.motionRhythm, style: style)
        }
    }

    private func expandedContentMetrics(for targetContext: IslandContext) -> IslandExpandedContentMetrics {
        if !queryText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .search(hitCount: searchHits.count)
        }
        if let activePluginID = targetContext.activePluginCompartmentID,
           let desc = descriptor(forWidgetID: activePluginID) {
            return .plugin(
                preferredWidth: CGFloat(desc.preferredCompartmentWidth),
                preferredHeight: CGFloat(desc.preferredCompartmentHeight)
            )
        }
        switch targetContext.activeCompartment {
        case .hub:
            return .hubBento(hubBentoSolution)
        case .shelf:
            return .shelf(itemCount: filteredDeskShelfItems.count, hasFilterBar: !recentShelfItems.isEmpty)
        case .activity:
            return .activity(taskCount: activeTaskModels.count, hasActiveQueue: pasteQueueActive)
        }
    }

    func executeSearchHit(_ hit: IslandSearchHit) {
        switch hit.id {
        case "cmd.openHub":
            openHubFromIsland()
        case "cmd.openSettings":
            openSettingsFromIsland()
        case "cmd.toggleMist":
            let next = !mistEnabled
            setMistEnabled(next)
            onToggleMistRequested(next)
        default:
            // Hand keyboard focus back before the selected action can copy or paste.
            dispatch(.outsideClicked)
            onSearchHitExecuted(hit)
        }
    }

    // MARK: - State Dispatch & Effects

    #if DEBUG
    func debugDispatchForProof(_ event: IslandEvent) {
        dispatch(event)
    }
    #endif

    private func dispatch(_ event: IslandEvent) {
        if livePreviewMode != .off {
            switch event {
            case .outsideClicked, .keyFocusLost, .pointerEntered, .pointerLeft, .hoverWakeExpired, .completionHoldExpired:
                return
            default:
                break
            }
        }

        let previousState = context.state
        let previousHoldsKey = context.holdsKey
        let previousMagnet = context.isDragMagnetActive
        let previousCompartment = context.activeCompartment
        let previousPluginCompartment = context.activePluginCompartmentID
        let previousResultPresentation = context.resultPresentation

        var nextContext = context
        let effects = IslandStateMachine.reduce(&nextContext, event: event)

        // When entering `.expanded` from a non-expanded state (unless explicitly selecting a compartment),
        // open the user's configured default compartment (`ADR-024`).
        if previousState != .expanded && nextContext.state == .expanded {
            switch event {
            case .compartmentSelected, .pluginCompartmentSelected:
                break
            default:
                nextContext.activePluginCompartmentID = nil
                nextContext.activeCompartment = islandPreferences.defaultCompartment
            }
        }

        // Strict Island / Weft mutual exclusion + configurable hover behavior (`ADR-021`, `ADR-024`):
        if case .hoverWakeExpired = event,
           previousState == .dormant,
           nextContext.state == .awake,
           !nextContext.isDragMagnetActive,
           liveMonitoringEnabled {
            if isFrontmostFullScreen && islandPreferences.fullScreenPolicy != .keepActive {
                nextContext.state = .dormant
                nextContext.holdsKey = false
                context = nextContext
                return
            }
            switch islandPreferences.hoverAction {
            case .revealWeft:
                nextContext.state = .dormant
                nextContext.holdsKey = false
                context = nextContext
                guard !isWeftVisible, !isVerticalGestureActive else { return }
                syncGoldRimAmbientState()
                onWeftRevealRequested?(activeScreen(), false)
                return
            case .rimShimmerOnly:
                nextContext.state = .dormant
                nextContext.holdsKey = false
                context = nextContext
                guard !isWeftVisible, !isVerticalGestureActive else { return }
                triggerGoldRimPulse()
                return
            case .peekIsland:
                // Fall through and present slim `.awake` wing peek.
                break
            }
        }

        // (2) Whenever Island explicitly expands or opens its Drop Dock, dismiss Golden Weft first
        //     so both `.statusBar + 1` panels never overlap below `safeAreaTop`.
        if isWeftVisible && (
            nextContext.state == .compact
            || nextContext.state == .expanded
            || nextContext.state == .error
            || nextContext.isDragMagnetActive
        ) {
            onWeftDismissRequested?()
        }

        let isScreenChange: Bool = if case .screenConfigurationChanged = event { true } else { false }
        let compartmentChanged = previousCompartment != nextContext.activeCompartment
            || previousPluginCompartment != nextContext.activePluginCompartmentID
        let resultPresChanged = previousResultPresentation != nextContext.resultPresentation
        let needsLayout = isScreenChange
            || previousState != nextContext.state
            || previousMagnet != nextContext.isDragMagnetActive
            || compartmentChanged
            || resultPresChanged

        // Commit state + layout + gesture stretch reset inside ONE SwiftUI animation transaction
        // so the outer superellipse morph and inner blur-reveal stay 100% phase-locked (`ADR-024`).
        if needsLayout {
            let screen = activeScreen()
            let nextLayout = Self.resolveLayout(
                state: nextContext.state,
                screen: screen,
                isDragMagnetActive: nextContext.isDragMagnetActive,
                hasLiveDormantWings: liveDormantWingsActive(for: nextContext),
                hasFlowDropSlots: !pinnedDropFlows.isEmpty,
                detachedPosition: islandPreferences.detachedPosition,
                expandedContent: expandedContentMetrics(for: nextContext),
                resultPresentation: nextContext.resultPresentation,
                cornerSoftness: appearance.cornerSoftness,
                sizePreset: islandPreferences.sizePreset,
                detachedStyle: islandPreferences.detachedStyle
            )
            let animation = isScreenChange
                ? nil
                : transitionAnimation(
                    from: previousState,
                    to: nextContext.state,
                    isSameStateResize: compartmentChanged || resultPresChanged || previousMagnet != nextContext.isDragMagnetActive
                )
            if let animation {
                withAnimation(animation) {
                    context = nextContext
                    layout = nextLayout
                    motion.pullDeltaY = 0
                    motion.pullWidthDelta = 0
                }
            } else {
                context = nextContext
                layout = nextLayout
                motion.pullDeltaY = 0
                motion.pullWidthDelta = 0
            }
            applyResolvedLayoutToPanel(nextLayout, screen: screen)
        } else {
            context = nextContext
        }

        if context.state == .dormant {
            if previousState != .dormant || !isVerticalGestureActive {
                isVerticalGestureActive = false
                verticalPullRecognizer.reset()
                motion.resetInteractiveTransients()
            }
        } else if context.isDragMagnetActive {
            isVerticalGestureActive = false
            verticalPullRecognizer.reset()
        }

        syncPanelWindowState(previousHoldsKey: previousHoldsKey)

        for effect in effects {
            applyEffect(effect)
        }

        if previousState == .result && context.state != .result && context.state != .dormant {
            pendingGoldRimPulse = false
        }

        if isScreenChange {
            refreshFullScreenStateIfStale(force: true)
            syncGoldRimAmbientState()
        } else if previousState != context.state {
            syncFullScreenVisibility()
            syncGoldRimAmbientState()
        }
        if previousState != .expanded && context.state == .expanded {
            refreshActiveIslandWidgetSnapshots()
        }
    }

    private func applyEffect(_ effect: IslandEffect) {
        switch effect {
        case .cancelPendingTimers:
            hoverWakeTimer?.invalidate()
            hoverWakeTimer = nil
            completionHoldTimer?.invalidate()
            completionHoldTimer = nil

        case .scheduleHoverWake(let generation):
            let delay = Double(islandPreferences.hoverDelayMilliseconds) / 1000.0
            hoverWakeTimer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.dispatch(.hoverWakeExpired(generation: generation))
                }
            }
            if let hoverWakeTimer {
                RunLoop.main.add(hoverWakeTimer, forMode: .common)
            }

        case .scheduleCompletionHold(let generation):
            // Calm Sneak Peek tag rests slightly longer (1.15 s) so users can glance or move up to act;
            // after hovering off the expanded strip it retracts briskly in 600 ms.
            let delay: TimeInterval = (context.resultPresentation == .sneakPeekSlim || context.resultPresentation == .inlineWings)
                ? 1.15
                : Double(WeaveMotion.completionHold.milliseconds) / 1000.0
            completionHoldTimer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.dispatch(.completionHoldExpired(generation: generation))
                }
            }
            if let completionHoldTimer {
                RunLoop.main.add(completionHoldTimer, forMode: .common)
            }

        case .triggerInkBloom:
            // Replaced legacy 60 Hz blurred Canvas mask (which fought Liquid Glass) with native
            // fluid spring morph + `.blurReplace` focus reveal (`ADR-024`).
            bloomAmount = 0

        case .triggerJadeRipple:
            if islandPreferences.jadeRippleEnabled && JadeRippleSpec.isEnabled(reduceMotion: reduceMotion) {
                motion.rippleToken &+= 1
            }
            performHaptic(.confirmation)

        case .releaseKeyboard:
            panel?.releaseKeyboard()

        case .focusSearchInput:
            focusToken &+= 1
        }
    }

    private func syncPanelWindowState(previousHoldsKey: Bool) {
        guard let panel else { return }

        panel.activeHitCanvasRect = layout.islandRect
        panel.satelliteHitCanvasRect = activeSatelliteCanvasRect ?? .zero
        panel.activeHitEarRadius = context.state == .dormant
            ? (layout.mode == .notchFused ? 1.5 : 2)
            : layout.earRadius
        panel.activeHitBottomPadding = context.state == .dormant
            ? (isWeftVisible ? 0 : (layout.mode == .notchFused ? 1.5 : 2))
            : 2
        panel.horizontalScrollExclusionCanvasRect = (context.state == .expanded && context.activeCompartment == .shelf && queryText.isEmpty)
            ? CGRect(
                x: layout.islandRect.minX,
                y: layout.bodyRect.minY + 46,
                width: layout.islandRect.width,
                height: max(0, layout.bodyRect.height - 46)
            )
            : .zero

        updatePanelMousePassthrough(pointer: latestPointerLocation)

        if context.holdsKey && !previousHoldsKey {
            panel.holdsKey = true
            panel.makeKeyAndOrderFront(nil)
            focusToken &+= 1
        } else if !context.holdsKey && (previousHoldsKey || panel.isKeyWindow) {
            panel.releaseKeyboard()
        } else if context.state != .dormant && !isWeftVisible {
            // Ensure IslandPanel stays ordered above a dismissing WeftPanel (same `.statusBar + 1` level).
            panel.orderFrontRegardless()
        }

        if liveMonitoringEnabled && !isOutboundDragActive && context.state.isInteractive && (context.state == .compact || context.state == .expanded) {
            installClickOutsideMonitorIfNeeded()
        } else {
            removeClickOutsideMonitor()
        }

        if context.state == .dormant {
            JadeTooltipPresenter.shared.hideImmediate()
            queryText = ""
            searchSession = IslandSearchSession()
            searchHits = []
            searchSelection = 0
            latestResultPreview = nil
            latestResultThumbnail = nil
        }
    }

    private func updatePanelMousePassthrough(pointer: CGPoint?) {
        guard let panel else { return }
        let shouldAcceptMouse: Bool
        if !liveMonitoringEnabled {
            // In automated smoke/unit mode there is no live pointer sampler:
            // dormant stays mouse-transparent while any open state accepts mouse events.
            shouldAcceptMouse = context.state != .dormant && !isWeftVisible
        } else if context.isDragMagnetActive {
            // While the Dual-Zone Drop Dock is open, keep mouse/drag delivery constrained to the exact
            // Drop Dock hit rect (`dropHitScreenRect`) rather than the entire 310 pt transparent panel tail,
            // so retreating downward past `leaveDistance` never traps `draggingExited` (`ISL-MT-14`).
            if let pointer, !pendingDropEnd {
                shouldAcceptMouse = layout.dropHitScreenRect.contains(pointer)
            } else {
                shouldAcceptMouse = true
            }
        } else if pendingDropEnd || isOutboundDragActive || isVerticalGestureActive {
            shouldAcceptMouse = true
        } else if context.state == .dormant {
            // Accept direct clicks ONLY when the cursor is strictly inside the dormant notch / capsule silhouette:
            // - When `isWeftVisible` on `detachedCapsule`, yield 100% to Weft (same below-menu-bar vertical band).
            // - When `isWeftVisible` on `notchFused`, restrict strictly to the physical notch above `safeAreaTop`.
            // - Otherwise accept clicks across the dormant silhouette with `<= 1.5 pt` rim pad so flanking menu bar
            //   icons remain 100% click-through and right-clickable.
            if let pointer, dragDetector.phase != .draggingFiles {
                let inSatellite = layout.satelliteOrbScreenRect(
                    hasBadge: activeSatelliteBadge != nil,
                    isDragMagnetActive: false
                )?.insetBy(dx: -3, dy: -3).contains(pointer) == true
                shouldAcceptMouse = inSatellite || layout.containsDormantClickPoint(pointer, isWeftVisible: isWeftVisible)
            } else {
                shouldAcceptMouse = false
            }
        } else if isWeftVisible {
            shouldAcceptMouse = false
        } else if let pointer {
            let inSatellite = layout.satelliteOrbScreenRect(
                hasBadge: activeSatelliteBadge != nil,
                isDragMagnetActive: context.isDragMagnetActive
            )?.insetBy(dx: -3, dy: -3).contains(pointer) == true
            shouldAcceptMouse = inSatellite || layout.containsInteractivePoint(pointer)
        } else {
            shouldAcceptMouse = true
        }
        if panel.ignoresMouseEvents == shouldAcceptMouse {
            panel.ignoresMouseEvents = !shouldAcceptMouse
            if !shouldAcceptMouse {
                JadeTooltipPresenter.shared.hideImmediate()
            }
        }
    }

    // MARK: - Pointer & Drag Magnet Pipeline (ADR-016 / ADR-018)

    private func handlePointerSnapshot(_ snapshot: PointerSnapshot) {
        latestPointerLocation = snapshot.location

        if isOutboundDragActive {
            updatePanelMousePassthrough(pointer: snapshot.location)
            return
        }

        // Follow the cursor across connected displays in dormant state when displayPolicy == .followActivePointer.
        if islandPreferences.displayPolicy == .followActivePointer,
           livePreviewMode == .off,
           context.state == .dormant,
           !isWeftVisible,
           !context.isDragMagnetActive,
           !pendingDropEnd,
           !layout.screenFrame.contains(snapshot.location),
           let pointerScreen = NSScreen.screens.first(where: { $0.frame.contains(snapshot.location) }) {
            let screenID = (pointerScreen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
            if screenID != currentDisplayID {
                wasNearTopForGoldRim = false
                recomputeLayout(for: pointerScreen, animation: nil)
                refreshFullScreenStateIfStale(force: true, screen: pointerScreen)
                syncGoldRimAmbientState()
            }
        }

        let dragSignals = dragDetector.process(
            DragSample(
                time: snapshot.time,
                primaryButtonDown: snapshot.primaryButtonDown,
                pointer: snapshot.location,
                pasteboardChangeCount: snapshot.dragPasteboardChangeCount
            ),
            screenFrame: layout.screenFrame,
            horizontalRange: layout.magnetHorizontalRange,
            hasFileURL: { [weak self] in
                self?.dragPasteboardHasFileURL(changeCount: snapshot.dragPasteboardChangeCount) ?? false
            }
        )

        if snapshot.primaryButtonDown && pendingDropEnd {
            finalizeDragEnd(at: snapshot.time)
        }

        for signal in dragSignals {
            handleDragSignal(signal, now: snapshot.time)
        }

        if !snapshot.primaryButtonDown && !pendingDropEnd {
            droppedInCurrentPress = false
            enteredDropInCurrentPress = false
        }

        if snapshot.primaryButtonDown {
            pouchDismissTimer?.invalidate()
            pouchDismissTimer = nil
            let dragHasFiles = dragPasteboardHasFileURL(changeCount: snapshot.dragPasteboardChangeCount)
            if islandPreferences.cursorShakePouchEnabled,
               dragHasFiles,
               !isWeftVisible,
               !context.isDragMagnetActive,
               shakeDetector.ingest(CursorShakeDetector.Sample(point: snapshot.location, timestamp: snapshot.time)) {
                let targetScreen = NSScreen.screens.first(where: { $0.frame.contains(snapshot.location) }) ?? activeScreen()
                floatingPouch.present(near: snapshot.location, on: targetScreen, presentsWindow: liveMonitoringEnabled)
                isFloatingPouchVisible = floatingPouch.isVisible
            }
        } else {
            shakeDetector.reset()
            if isFloatingPouchVisible && pouchDismissTimer == nil {
                scheduleFloatingPouchDismiss()
            }
        }

        // Dormant golden silk approach shimmer (`ADR-021`, `CLP-12`).
        let nearGoldBand = (layout.screenFrame.maxY - snapshot.location.y) <= 80
            && abs(snapshot.location.x - layout.islandScreenRect.midX) <= 180
        if nearGoldBand && !wasNearTopForGoldRim && context.state == .dormant && !isWeftVisible {
            triggerGoldRimPulse()
        }
        wasNearTopForGoldRim = nearGoldBand

        // Hover wake & leave (suppressed while holding primary button down or actively stretching vertically).
        var insideHover = context.pointerInside
        if !snapshot.primaryButtonDown && !context.isDragMagnetActive && !isVerticalGestureActive {
            insideHover = layout.containsInHoverZone(snapshot.location, currentlyInside: context.pointerInside)
            if isWeftVisible && context.state == .dormant {
                // While Golden Weft is already revealed, never re-arm `hoverWakeTimer` when brushing the notch rim;
                // still forward `insideHover` to Weft so hovering the notch keeps Weft alive.
                if context.pointerInside != insideHover {
                    context.pointerInside = insideHover
                }
            } else if insideHover != context.pointerInside {
                dispatch(insideHover ? .pointerEntered : .pointerLeft)
            }
        }

        // If the cursor retreated out of both the magnet band and the Drop Dock hit rect while dragging,
        // collapse directly before turning `ignoresMouseEvents = true` so fast downward retreats can never
        // strand `isDropHovered == true` waiting for an AppKit `draggingExited` that won't arrive (`ISL-MT-14`).
        if context.isDragMagnetActive,
           !dragDetector.isNear,
           !pendingDropEnd,
           !layout.dropHitScreenRect.contains(snapshot.location) {
            dispatch(.dragRetreated)
        }

        // Exact per-point mouse passthrough outside the visible island silhouette.
        updatePanelMousePassthrough(pointer: snapshot.location)

        // Interactive jade specular rim highlight (`青玉拂光`) strictly while open & hovered (0 idle cost).
        if islandPreferences.cursorSpecularEnabled, !reduceMotion, context.state != .dormant, !isWeftVisible, layout.containsInteractivePoint(snapshot.location) {
            let rect = layout.islandScreenRect
            if rect.width > 1 {
                let normalized = min(1, max(0, (snapshot.location.x - rect.minX) / rect.width))
                if let current = motion.cursorSpecularX {
                    if abs(current - normalized) > 0.008 {
                        motion.cursorSpecularX = normalized
                    }
                } else {
                    motion.cursorSpecularX = normalized
                }
            }
        } else if motion.cursorSpecularX != nil {
            motion.cursorSpecularX = nil
        }

        if isWeftVisible {
            let forwardInside = (layout.mode == .detachedCapsule && context.state == .dormant) ? false : insideHover
            onPointerSampledForWeft?(snapshot.location, forwardInside)
        }

        let nearTop = (layout.screenFrame.maxY - snapshot.location.y) <= 100
        pointerSampler.updateActivity(
            nearTopEdge: nearTop,
            islandVisible: context.state != .dormant || isWeftVisible,
            primaryButtonDown: snapshot.primaryButtonDown
        )
    }

    func handleDragSignal(_ signal: DragMagnetSignal, now: TimeInterval) {
        if case .approached = signal, !islandPreferences.dragMagnetEnabled {
            return
        }
        if isWeftVisible && !context.isDragMagnetActive && !pendingDropEnd {
            // While Golden Weft is already open, yield top-edge external file drops to Weft
            // instead of activating Island's Dual-Zone Drop Dock and dismissing Weft mid-drag (`MT-18`, `CLP-15`).
            return
        }
        switch signal {
        case .approached:
            dismissFloatingPouch()
            let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
            let selfPID = getpid()
            // Avoid switching the process to `.prohibited` while WeavePivot already has a visible
            // regular/activating window (Hub, Settings, Annotation, Permission) open in the background (`ISL-MT-13`):
            // WindowServer drag routing for our process's panels breaks under `.prohibited` when
            // a regular window is visible; immediate Remedy B (`orderBack` + `yieldActivation`)
            // handles focus restoration cleanly instead.
            let hasVisibleStandardWindow = visibleStandardBackgroundWindows().isEmpty == false
            if dragGuard.beginApproachedDrag(frontmostPID: frontPID, selfPID: selfPID),
               !hasVisibleStandardWindow {
                setPolicyProhibited(true)
            }
            droppedInCurrentPress = false
            enteredDropInCurrentPress = false
            dispatch(.dragApproached)
            if liveMonitoringEnabled {
                panel?.orderFrontRegardless()
            }

        case .retreated:
            if !context.isDropHovered {
                dispatch(.dragRetreated)
            }

        case .ended(let wasFileDrag):
            guard wasFileDrag else { return }
            if context.isDropHovered && !droppedInCurrentPress {
                pendingDropEnd = true
                dropGraceTimer?.invalidate()
                dropGraceTimer = Timer(timeInterval: DragActivationGuard.dropGraceWindow, repeats: false) { [weak self] _ in
                    MainActor.assumeIsolated {
                        self?.finalizeDragEnd(at: ProcessInfo.processInfo.systemUptime)
                    }
                }
                if let dropGraceTimer {
                    RunLoop.main.add(dropGraceTimer, forMode: .common)
                }
            } else {
                finalizeDragEnd(at: now)
            }
        }
    }

    private func finalizeDragEnd(at time: TimeInterval) {
        pendingDropEnd = false
        dropGraceTimer?.invalidate()
        dropGraceTimer = nil

        let touched = enteredDropInCurrentPress || droppedInCurrentPress
        if !droppedInCurrentPress {
            dispatch(.dragEnded)
        }
        droppedInCurrentPress = false
        enteredDropInCurrentPress = false

        if let handBackPID = dragGuard.finishDrag(at: time, touchedTarget: touched), NSApp.isActive {
            scheduleHandBack(to: handBackPID)
        }
        schedulePolicyRestore()
    }

    private func visibleStandardBackgroundWindows() -> [NSWindow] {
        NSApp.windows.filter { window in
            window.isVisible
                && window !== panel
                && !(window is IslandPanel)
                && !(window is WeaveWeftPanel)
                && !window.styleMask.contains(.nonactivatingPanel)
        }
    }

    private func immediateHandBack(to pid: pid_t) {
        for window in visibleStandardBackgroundWindows() {
            window.orderBack(nil)
        }
        if let target = NSRunningApplication(processIdentifier: pid) {
            NSApp.yieldActivation(to: target)
            _ = target.activate(from: NSRunningApplication.current, options: [])
        }
        // Keep a short fallback confirmation in case WindowServer re-activates on the next turn.
        scheduleHandBack(to: pid)
    }

    private func setPolicyProhibited(_ prohibited: Bool) {
        guard dragGuard.policyProhibited != prohibited else { return }
        _ = dragGuard.setPolicyProhibited(prohibited)
        if !NSApp.setActivationPolicy(prohibited ? .prohibited : .accessory) {
            _ = dragGuard.setPolicyProhibited(!prohibited)
        }
    }

    private func schedulePolicyRestore() {
        guard dragGuard.policyProhibited else { return }
        let generation = dragGuard.policyGeneration
        policyRestoreTimer?.invalidate()
        policyRestoreTimer = Timer(timeInterval: DragActivationGuard.policyRestoreDelay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.dragGuard.policyGeneration == generation else { return }
                self.setPolicyProhibited(false)
            }
        }
        if let policyRestoreTimer {
            RunLoop.main.add(policyRestoreTimer, forMode: .common)
        }
    }

    private func scheduleHandBack(to pid: pid_t) {
        handBackTimer?.invalidate()
        let timer = Timer(timeInterval: 0.05, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.handBackTimer = nil
                guard NSApp.isActive, let target = NSRunningApplication(processIdentifier: pid) else { return }
                NSApp.yieldActivation(to: target)
                _ = target.activate(from: NSRunningApplication.current, options: [])
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        handBackTimer = timer
    }

    // MARK: - Search

    private func handleQueryChanged(_ next: String) {
        searchSession.setQuery(next)
        if context.state == .compact && context.holdsKey && !next.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            dispatch(.firstCharacterTyped)
        }
        refreshSearchHits()
    }

    private func refreshSearchHits() {
        retainedSearchTask?.cancel()
        retainedSearchTask = nil
        let query = queryText.trimmingCharacters(in: .whitespacesAndNewlines)
        let masked = mistEnabled
        // Synchronously filter the fast in-memory catalog so recent clipboard/desk hits stay
        // immediately visible and selectable without flickering to command-only hits during debounce.
        let previousHitCount = searchHits.count
        searchHits = IslandSearchEngine.search(query, in: searchCatalog, mistEnabled: masked)
        moveSearchSelection(delta: 0)
        if context.state == .expanded && (previousHitCount != searchHits.count || query.isEmpty) {
            recomputeLayout(for: activeScreen(), animation: IslandMotion.compartmentSwitch(reduceMotion: reduceMotion, rhythm: appearance.motionRhythm))
        }
        guard !query.isEmpty, let onSearchRetainedAssets else { return }
        let commands = searchCatalog.filter { $0.group == .command }
        retainedSearchTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            let hits = await onSearchRetainedAssets(query, masked)
            guard let self, !Task.isCancelled, self.mistEnabled == masked,
                  self.queryText.trimmingCharacters(in: .whitespacesAndNewlines) == query else { return }
            let commandHits = IslandSearchEngine.search(query, in: commands, mistEnabled: masked)
            let beforeAsyncCount = self.searchHits.count
            self.searchHits = hits + commandHits
            self.moveSearchSelection(delta: 0)
            if self.context.state == .expanded && beforeAsyncCount != self.searchHits.count {
                self.recomputeLayout(
                    for: self.activeScreen(),
                    animation: IslandMotion.compartmentSwitch(reduceMotion: self.reduceMotion, rhythm: self.appearance.motionRhythm)
                )
            }
        }
    }

    private func rebuildCommandSearchCatalog() {
        searchCatalog = [
            IslandSearchItem(
                id: "cmd.openHub",
                group: .command,
                title: text("island.command.openHub"),
                body: "weave desk hub",
                kindLabel: shortcutHint(for: .openHub) ?? ""
            ),
            IslandSearchItem(
                id: "cmd.openSettings",
                group: .command,
                title: text("island.command.openSettings"),
                body: "settings preferences",
                kindLabel: "⌘,"
            ),
            IslandSearchItem(
                id: "cmd.toggleMist",
                group: .command,
                title: text("island.command.toggleMist"),
                body: "mist shield privacy",
                kindLabel: shortcutHint(for: .toggleMist) ?? ""
            )
        ] + pluginCommandItems + searchCatalog.filter { $0.group != .command }
    }

    // MARK: - 120 Hz Fluid Impulse & Interactive Gesture Physics (Zero Polling Timers)

    func triggerSwallowReceptiveDip() {
        guard !reduceMotion else { return }
        swallowResetTask?.cancel()
        withAnimation(IslandMotion.interactiveFollow(reduceMotion: reduceMotion)) {
            motion.swallowHeightDelta = 3.5
        }
    }

    func triggerSwallowSettle() {
        guard !reduceMotion else {
            motion.swallowHeightDelta = 0
            return
        }
        swallowResetTask?.cancel()
        withAnimation(IslandMotion.interactiveFollow(reduceMotion: reduceMotion)) {
            motion.swallowHeightDelta = -3.0
        }
        swallowResetTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(75))
            guard let self, !Task.isCancelled else { return }
            withAnimation(IslandMotion.swallowSettle(reduceMotion: self.reduceMotion)) {
                self.motion.swallowHeightDelta = 0
            }
        }
    }

    @discardableResult
    func handleVerticalScrollSample(_ sample: IslandVerticalPullRecognizer.EventSample) -> Bool {
        guard islandPreferences.verticalSwipeEnabled,
              livePreviewMode == .off,
              !context.isDragMagnetActive,
              context.state != .error else {
            if isVerticalGestureActive {
                verticalPullRecognizer.reset()
                isVerticalGestureActive = false
                cancelVerticalGestureStretch()
                updatePanelMousePassthrough(pointer: latestPointerLocation)
            }
            return false
        }

        let isCollapsed = context.state == .dormant || context.state == .awake
        let allowsExpandFurther = context.state == .compact
        let effectiveSample = isCollapsed
            ? IslandVerticalPullRecognizer.EventSample(
                isBeganOrMayBegin: sample.isBeganOrMayBegin,
                isEndedOrCancelled: sample.isEndedOrCancelled,
                isMomentum: sample.isMomentum,
                hasPreciseDeltas: sample.hasPreciseDeltas,
                deltaX: sample.deltaX,
                deltaY: sample.deltaY,
                isDirectionInverted: sample.isDirectionInverted,
                isInsideVerticalScrollable: false
            )
            : sample

        switch verticalPullRecognizer.process(
            effectiveSample,
            isCollapsed: isCollapsed,
            allowsExpandFurther: allowsExpandFurther
        ) {
        case .passThrough:
            if isVerticalGestureActive {
                isVerticalGestureActive = false
                cancelVerticalGestureStretch()
                updatePanelMousePassthrough(pointer: latestPointerLocation)
            }
            return false
        case .pulling(_, let rawDistance, let crossed):
            handleVerticalGestureStretch(rawSignedDistance: rawDistance, crossedThreshold: crossed)
            return true
        case .pushing(_, let rawDistance, let crossed):
            handleVerticalGestureStretch(rawSignedDistance: -rawDistance, crossedThreshold: crossed)
            return true
        case .commitOpen(let expanded):
            isVerticalGestureActive = false
            performHaptic(.alignment)
            dispatch(.verticalPullCommitted(expanded: expanded))
            return true
        case .commitDismiss:
            isVerticalGestureActive = false
            performHaptic(.alignment)
            dispatch(.verticalPushDismissed)
            return true
        case .cancel:
            isVerticalGestureActive = false
            cancelVerticalGestureStretch()
            updatePanelMousePassthrough(pointer: latestPointerLocation)
            return true
        }
    }

    func handleVerticalGestureStretch(rawSignedDistance: CGFloat, crossedThreshold: Bool) {
        let beganGesture = !isVerticalGestureActive
        isVerticalGestureActive = true

        // Cancel any pending hover-wake timer so Golden Weft never pops open mid-pull.
        if hoverWakeTimer != nil {
            hoverWakeTimer?.invalidate()
            hoverWakeTimer = nil
        }

        // Strict ADR-021 mutual exclusion: when pulling downward from the notch while Golden Weft
        // is revealed, dismiss Weft immediately and bring IslandPanel above the dismissing WeftPanel.
        if rawSignedDistance > 0 && isWeftVisible {
            onWeftDismissRequested?()
            if liveMonitoringEnabled {
                panel?.orderFrontRegardless()
            }
        } else if beganGesture && rawSignedDistance > 0 && liveMonitoringEnabled {
            panel?.orderFrontRegardless()
        }

        if beganGesture {
            updatePanelMousePassthrough(pointer: latestPointerLocation)
        }

        if crossedThreshold {
            performHaptic(.alignment)
        }
        guard !reduceMotion else { return }
        let signedStretch: CGFloat
        if rawSignedDistance >= 0 {
            signedStretch = IslandRubberBandPhysics.stretch(distance: rawSignedDistance, coefficient: 48, maxOutput: 42)
        } else {
            signedStretch = -IslandRubberBandPhysics.stretch(distance: -rawSignedDistance, coefficient: 42, maxOutput: 24)
        }
        let widthDelta: CGFloat
        if (context.state == .dormant || context.state == .awake) && signedStretch > 0 {
            // Gently bloom outward from the physical notch rather than pinching inside the camera cutout.
            widthDelta = min(32, signedStretch * 0.85)
        } else {
            widthDelta = IslandRubberBandPhysics.widthDelta(forPullDeltaY: signedStretch)
        }
        withAnimation(IslandMotion.interactiveFollow(reduceMotion: reduceMotion)) {
            motion.pullDeltaY = signedStretch
            motion.pullWidthDelta = widthDelta
        }
    }

    func cancelVerticalGestureStretch() {
        guard motion.pullDeltaY != 0 || motion.pullWidthDelta != 0 else { return }
        withAnimation(IslandMotion.collapse(reduceMotion: reduceMotion, rhythm: appearance.motionRhythm)) {
            motion.pullDeltaY = 0
            motion.pullWidthDelta = 0
        }
    }

    // MARK: - Panel Callbacks & System Observers

    private var isDormantOrAwakeClickEligible: Bool {
        context.state == .dormant
            || (context.state == .awake && !context.isDragMagnetActive && !isWeftVisible)
    }

    private func containsDormantOrAwakeClickPoint(_ screenPoint: CGPoint) -> Bool {
        if context.state == .awake && !context.isDragMagnetActive {
            return layout.containsInteractivePoint(screenPoint)
        }
        return layout.containsDormantClickPoint(screenPoint, isWeftVisible: isWeftVisible)
    }

    private func configurePanelCallbacks() {
        panelCallbacks.isOutboundDragActive = { [weak self] in
            self?.isOutboundDragActive == true
        }
        panelCallbacks.isDormantForClick = { [weak self] in
            self?.isDormantOrAwakeClickEligible == true
        }
        panelCallbacks.isDormantClickHit = { [weak self] screenPoint in
            self?.containsDormantOrAwakeClickPoint(screenPoint) == true
        }
        panelCallbacks.onDormantClick = { [weak self] in
            self?.handleIslandTap()
        }
        panelCallbacks.isExpandedForSwipe = { [weak self] in
            guard let self else { return false }
            return self.context.state == .expanded && self.queryText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        panelCallbacks.onSwipeCompartment = { [weak self] delta in
            self?.stepCompartment(delta: delta)
        }
        panelCallbacks.onVerticalScrollSample = { [weak self] sample in
            self?.handleVerticalScrollSample(sample) == true
        }
        panelCallbacks.onDragEntered = { [weak self] location in
            guard let self, self.context.state != .error else { return false }
            guard let zone = self.layout.dropZone(
                atWindowPoint: location,
                panelHeight: self.panel?.frame.height,
                previousZone: self.context.hoveredDropZone,
                flowSlotIDs: self.pinnedDropFlows.map(\.id)
            ) else {
                return false
            }
            self.enteredDropInCurrentPress = true
            self.dispatch(.dragHoverChanged(true))
            self.dispatch(.dropZoneChanged(zone))
            return true
        }
        panelCallbacks.onDragLocationChanged = { [weak self] location in
            guard let self else { return false }
            let zone = self.layout.dropZone(
                atWindowPoint: location,
                panelHeight: self.panel?.frame.height,
                previousZone: self.context.hoveredDropZone,
                flowSlotIDs: self.pinnedDropFlows.map(\.id)
            )
            if let zone {
                self.enteredDropInCurrentPress = true
                if !self.context.isDropHovered {
                    self.dispatch(.dragHoverChanged(true))
                }
                if zone != self.context.hoveredDropZone {
                    self.dispatch(.dropZoneChanged(zone))
                    self.haptics.perform(.alignment, reduceMotion: self.reduceMotion)
                }
                return true
            }
            if self.context.isDropHovered || self.context.hoveredDropZone != nil {
                self.dispatch(.dragHoverChanged(false))
            }
            if !self.dragDetector.isNear && !self.pendingDropEnd && self.context.isDragMagnetActive {
                self.dispatch(.dragRetreated)
            }
            return false
        }
        panelCallbacks.onDragExited = { [weak self] in
            guard let self else { return }
            self.dispatch(.dragHoverChanged(false))
            if !self.dragDetector.isNear && !self.pendingDropEnd && self.context.isDragMagnetActive {
                self.dispatch(.dragRetreated)
            }
        }
        panelCallbacks.onDragDropped = { [weak self] urls, location in
            guard let self, !urls.isEmpty else { return false }
            let resolvedZone = self.layout.dropZone(
                atWindowPoint: location,
                panelHeight: self.panel?.frame.height,
                previousZone: self.context.hoveredDropZone,
                flowSlotIDs: self.pinnedDropFlows.map(\.id)
            ) ?? self.context.hoveredDropZone ?? .desk
            self.droppedInCurrentPress = true
            let rawFileLabel: String
            switch resolvedZone {
            case .flow(let workflowID):
                let flowName = self.pinnedDropFlows.first(where: { $0.id == workflowID })?.name
                    ?? self.text("flow.sidebar.title")
                rawFileLabel = "\(flowName) · \(urls.count)"
            case .weft:
                rawFileLabel = urls.count == 1
                    ? urls[0].lastPathComponent
                    : "\(urls.count) \(self.text("island.result.hungToWeft"))"
            case .desk:
                rawFileLabel = urls.count == 1
                    ? urls[0].lastPathComponent
                    : "\(urls.count) \(self.text("island.result.collected"))"
            }
            let fileLabel = self.mistEnabled ? MistShieldMask.fixedPlaceholder : rawFileLabel
            self.latestResultPreview = IslandResultPreview(
                assetUUID: nil,
                kind: .file,
                summary: fileLabel,
                isPinned: false,
                destination: resolvedZone
            )
            self.latestResultThumbnail = nil
            switch resolvedZone {
            case .weft:
                if let onFilesHungToWeft = self.onFilesHungToWeft {
                    onFilesHungToWeft(urls)
                } else {
                    self.onFilesCollected(urls)
                }
            case .desk:
                self.onFilesCollected(urls)
            case .flow(let workflowID):
                if let onFilesDroppedToFlow = self.onFilesDroppedToFlow {
                    onFilesDroppedToFlow(workflowID, urls)
                } else {
                    self.onFilesCollected(urls)
                }
            }
            self.dispatch(.dragDropped(fileCount: urls.count, summary: fileLabel))
            if self.pendingDropEnd {
                self.finalizeDragEnd(at: ProcessInfo.processInfo.systemUptime)
            }
            return true
        }
        panelCallbacks.onDragSessionEnded = { [weak self] in
            guard let self else { return }
            let now = ProcessInfo.processInfo.systemUptime
            let signals = self.dragDetector.sessionEnded()
            for signal in signals {
                self.handleDragSignal(signal, now: now)
            }
            if self.pendingDropEnd {
                self.finalizeDragEnd(at: now)
            }
        }
        panelCallbacks.onEscapePressed = { [weak self] in
            _ = self?.handleEscape()
        }
        panelCallbacks.onMoveSelection = { [weak self] delta in
            self?.moveSearchSelection(delta: delta)
        }
        panelCallbacks.onSubmitSelection = { [weak self] in
            self?.submitCurrentSearchSelection()
        }
        panelCallbacks.onKeyFocusLost = { [weak self] in
            self?.dispatch(.keyFocusLost)
        }
    }

    private func installWorkspaceAndAppObservers() {
        let nc = NotificationCenter.default
        let wnc = NSWorkspace.shared.notificationCenter

        observers.append(
            nc.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.dispatch(.screenConfigurationChanged)
                }
            }
        )
        observers.append(
            wnc.addObserver(forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.refreshAccessibilityFlags()
                }
            }
        )
        observers.append(
            wnc.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.isScreenAsleep = true
                    self?.syncGoldRimAmbientState()
                }
            }
        )
        observers.append(
            wnc.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.isScreenAsleep = false
                    self.refreshFullScreenStateIfStale(force: true)
                    self.syncGoldRimAmbientState()
                }
            }
        )
        observers.append(
            wnc.addObserver(forName: NSWorkspace.sessionDidResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.isSessionInactive = true
                    self?.syncGoldRimAmbientState()
                }
            }
        )
        observers.append(
            wnc.addObserver(forName: NSWorkspace.sessionDidBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.isSessionInactive = false
                    self.refreshFullScreenStateIfStale(force: true)
                    self.syncGoldRimAmbientState()
                }
            }
        )
        if let panel {
            installPanelOcclusionObserver(for: panel)
        }
        observers.append(
            wnc.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.refreshFullScreenStateIfStale(force: true)
                    self.syncGoldRimAmbientState()
                }
            }
        )
        observers.append(
            wnc.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.refreshFullScreenStateIfStale(force: true)
                    self.syncGoldRimAmbientState()
                }
            }
        )
        observers.append(
            nc.addObserver(forName: Notification.Name.NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.syncGoldRimAmbientState()
                }
            }
        )
        observers.append(
            nc.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    let inDrag = self.dragDetector.phase == .draggingFiles || self.pendingDropEnd
                    if let target = self.dragGuard.becameActive(at: ProcessInfo.processInfo.systemUptime, dragInProgress: inDrag) {
                        self.immediateHandBack(to: target)
                    }
                }
            }
        )
    }

    private func installShortcuts(useSystemRegistrar: Bool) {
        let registrar: any GlobalShortcutRegistrar = useSystemRegistrar
            ? CarbonGlobalShortcutRegistrar()
            : NoOpShortcutRegistrar()
        let manager = GlobalShortcutManager(registrar: registrar)
        manager.onTrigger = { [weak self] action in
            self?.triggerShortcut(action)
        }
        manager.onDynamicTrigger = { [weak self] actionID in
            self?.onDynamicShortcutTriggered?(actionID)
        }
        manager.applyDefaults()
        if case .conflicted = manager.status(for: .toggleIsland),
           let alt = GlobalShortcutAction.toggleIsland.suggestedAlternative {
            _ = manager.bind(alt, to: .toggleIsland)
        }
        self.shortcutManager = manager
        updateShortcutStatuses(manager.statuses)
    }

    func applyCustomShortcuts(_ custom: [GlobalShortcutAction: KeyCombination]) {
        var mapped: [String: KeyCombination] = [:]
        for (action, combo) in custom {
            mapped[action.namespacedID] = combo
        }
        applyCustomShortcutBindings(mapped)
    }

    func applyCustomShortcutBindings(_ bindings: [String: KeyCombination]) {
        guard let shortcutManager else { return }
        shortcutManager.resetToDefaults()
        if case .conflicted = shortcutManager.status(for: .toggleIsland),
           bindings[GlobalShortcutAction.toggleIsland.namespacedID] == nil,
           let alt = GlobalShortcutAction.toggleIsland.suggestedAlternative {
            _ = shortcutManager.bind(alt, to: .toggleIsland)
        }
        for (actionID, combo) in bindings {
            _ = shortcutManager.bindDynamic(combo, to: actionID)
        }
        updateShortcutStatuses(shortcutManager.statuses)
    }

    func syncPluginShortcuts(
        activeDescriptors: [PluginShortcutDescriptor],
        disabledOwnerIDs: Set<String>,
        persistedBindings: [String: KeyCombination]
    ) {
        guard let shortcutManager else { return }
        for ownerID in disabledOwnerIDs {
            shortcutManager.unregisterPluginShortcuts(ownerID: ownerID)
        }
        let activeByOwner = Dictionary(grouping: activeDescriptors, by: \.ownerPluginID)
        let existingDynamicOwners = Set(shortcutManager.dynamicDescriptors.values.map(\.ownerPluginID))
        for ownerID in existingDynamicOwners where !disabledOwnerIDs.contains(ownerID) {
            let keepIDs = Set((activeByOwner[ownerID] ?? []).map(\.id))
            shortcutManager.pruneDynamicShortcuts(ownerID: ownerID, keeping: keepIDs)
        }
        for (ownerID, descriptors) in activeByOwner where !disabledOwnerIDs.contains(ownerID) {
            shortcutManager.registerPluginShortcuts(
                descriptors,
                persistedBindings: persistedBindings,
                allowDefaults: ownerID.hasPrefix("builtin.") || ownerID == GlobalShortcutAction.kernelOwnerID
            )
        }
        updateShortcutStatuses(shortcutManager.statuses)
    }

    @discardableResult
    func rebindShortcut(_ combination: KeyCombination?, for action: GlobalShortcutAction) -> ShortcutBindingStatus {
        rebindShortcut(combination, forActionID: action.namespacedID)
    }

    @discardableResult
    func rebindShortcut(_ combination: KeyCombination?, forActionID actionID: String) -> ShortcutBindingStatus {
        guard let shortcutManager else { return .unassigned }
        let status = shortcutManager.bindDynamic(combination, to: actionID)
        updateShortcutStatuses(shortcutManager.statuses)
        return status
    }

    func resetShortcutsToDefaults() {
        guard let shortcutManager else { return }
        shortcutManager.resetToDefaults()
        if case .conflicted = shortcutManager.status(for: .toggleIsland),
           let alt = GlobalShortcutAction.toggleIsland.suggestedAlternative {
            _ = shortcutManager.bind(alt, to: .toggleIsland)
        }
        updateShortcutStatuses(shortcutManager.statuses)
    }

    private func updateShortcutStatuses(_ statuses: [GlobalShortcutAction: ShortcutBindingStatus]) {
        shortcutStatuses = statuses
        shortcutStatusesByActionID = shortcutManager?.allStatusesByActionID ?? [:]
        activeShortcutDescriptors = shortcutManager?.activeDescriptors() ?? GlobalShortcutAction.allCases.map(\.descriptor)
        rebuildCommandSearchCatalog()
        refreshSearchHits()
    }

    private func installDormantClickMonitorIfNeeded() {
        if dormantClickMonitor == nil {
            // Zero-TCC global observer serving two purposes:
            // 1. Latches `dragPasteboard.changeCount` synchronously on every external `.leftMouseDown`
            //    so the 8 Hz idle poll never misses a Finder drag's pre-drag baseline (`ISL-MT-13`).
            // 2. Fallback click handler when a click on the dormant notch/live wing routes to a foreign
            //    menu bar process before WindowServer commits `panel.ignoresMouseEvents = false` (`ISL-MT-03`).
            //    (Do NOT guard on `panel.ignoresMouseEvents == true`: global monitors never see events
            //    delivered to our own `IslandPanel`, and `context.state == .dormant` prevents double triggers.)
            dormantClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown]) { [weak self] event in
                MainActor.assumeIsolated {
                    guard let self, self.liveMonitoringEnabled else { return }
                    self.dragDetector.noteMouseDown(pasteboardChangeCount: self.dragPasteboard.changeCount)
                    guard self.isDormantOrAwakeClickEligible,
                          !JadeMenuPresenter.shared.isVisible,
                          !JadePopoverPresenter.shared.isVisible,
                          self.dragDetector.phase != .draggingFiles,
                          !self.context.isDragMagnetActive,
                          !self.pendingDropEnd else { return }
                    let relevantMods = event.modifierFlags.intersection([.command, .control, .option])
                    guard relevantMods.isEmpty else { return }
                    let point = NSEvent.mouseLocation
                    self.latestPointerLocation = point
                    if !self.layout.screenFrame.contains(point),
                       let pointerScreen = NSScreen.screens.first(where: { $0.frame.contains(point) }) {
                        self.recomputeLayout(for: pointerScreen, animation: nil)
                    }
                    if self.containsDormantOrAwakeClickPoint(point) {
                        self.handleIslandTap()
                    }
                }
            }
        }
        if dormantLocalClickMonitor == nil {
            // Complementary local observer for when WeavePivot itself owns the left menu bar (e.g., right
            // after interacting with Settings or Hub) and a fast left-wing click lands before WindowServer
            // commits `ignoresMouseEvents = false` (`ISL-MT-03`).
            // Never swallows clicks targeting higher-level overlays (`JadeMenu`/`JadePopover`) or
            // WeavePivot's own regular windows (`ShellWindow`) below the menu bar.
            dormantLocalClickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown]) { [weak self] event in
                guard let self, self.liveMonitoringEnabled else { return event }
                self.dragDetector.noteMouseDown(pasteboardChangeCount: self.dragPasteboard.changeCount)
                guard event.window !== self.panel,
                      self.isDormantOrAwakeClickEligible,
                      !JadeMenuPresenter.shared.isVisible,
                      !JadePopoverPresenter.shared.isVisible,
                      self.dragDetector.phase != .draggingFiles,
                      !self.context.isDragMagnetActive,
                      !self.pendingDropEnd else {
                    return event
                }
                let relevantMods = event.modifierFlags.intersection([.command, .control, .option])
                guard relevantMods.isEmpty else { return event }
                // Only intercept menu-bar clicks (`event.window == nil`) — never steal clicks addressed
                // to our own windows (ShellWindow, JadeMenu, JadePopover, WeaveWeftPanel).
                guard event.window == nil else { return event }
                let point = NSEvent.mouseLocation
                self.latestPointerLocation = point
                if !self.layout.screenFrame.contains(point),
                   let pointerScreen = NSScreen.screens.first(where: { $0.frame.contains(point) }) {
                    self.recomputeLayout(for: pointerScreen, animation: nil)
                }
                if self.containsDormantOrAwakeClickPoint(point) {
                    self.handleIslandTap()
                    return nil
                }
                return event
            }
        }
        if dormantScrollMonitor == nil {
            // Zero-TCC fallback scroll observer for dormant notch / bottom-rim / detached-capsule two-finger
            // pull-down when WindowServer delivers `.scrollWheel` outside `IslandPanel` (for example, when the
            // user parks the visible cursor tip on the notch bottom rim after hover-revealing Golden Weft, or
            // before WindowServer commits `ignoresMouseEvents = false`). Never sees events delivered to our own
            // `IslandPanel` or `WeaveWeftPanel`.
            dormantScrollMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.scrollWheel]) { [weak self] event in
                MainActor.assumeIsolated {
                    _ = self?.handleFallbackDormantScroll(event)
                }
            }
        }
        if dormantLocalScrollMonitor == nil {
            // Complementary local observer when WeavePivot is active and a dormant notch pull lands on the menu
            // bar (`event.window == nil`) or top edge outside `IslandPanel`. Never intercepts `WeaveWeftPanel`
            // card scrolling or `IslandPanel` itself (handled directly in `IslandPanel.sendEvent`).
            dormantLocalScrollMonitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel]) { [weak self] event in
                guard let self else { return event }
                guard event.window !== self.panel, !(event.window is WeaveWeftPanel) else {
                    return event
                }
                return self.handleFallbackDormantScroll(event) ? nil : event
            }
        }
    }

    private func handleFallbackDormantScroll(_ event: NSEvent) -> Bool {
        guard liveMonitoringEnabled,
              !JadeMenuPresenter.shared.isVisible,
              !JadePopoverPresenter.shared.isVisible,
              dragDetector.phase != .draggingFiles,
              !context.isDragMagnetActive,
              !pendingDropEnd,
              context.state != .error else {
            return false
        }

        let isCollapsed = context.state == .dormant || context.state == .awake
        if !isVerticalGestureActive {
            guard isCollapsed else { return false }
            let point = NSEvent.mouseLocation
            latestPointerLocation = point
            if !layout.screenFrame.contains(point),
               let pointerScreen = NSScreen.screens.first(where: { $0.frame.contains(point) }) {
                recomputeLayout(for: pointerScreen, animation: nil)
            }
            guard layout.containsDormantVerticalPullPoint(
                point,
                currentlyInsideHover: context.pointerInside,
                isWeftVisible: isWeftVisible
            ) else {
                if event.phase == .ended || event.phase == .cancelled {
                    verticalPullRecognizer.reset()
                }
                return false
            }
        }

        let sample = IslandVerticalPullRecognizer.EventSample(
            isBeganOrMayBegin: event.phase == .began || event.phase == .mayBegin,
            isEndedOrCancelled: event.phase == .ended || event.phase == .cancelled,
            isMomentum: !event.momentumPhase.isEmpty,
            hasPreciseDeltas: event.hasPreciseScrollingDeltas,
            deltaX: event.scrollingDeltaX,
            deltaY: event.scrollingDeltaY,
            isDirectionInverted: event.isDirectionInvertedFromDevice,
            isInsideVerticalScrollable: false
        )
        return handleVerticalScrollSample(sample)
    }

    private func removeDormantClickMonitor() {
        if let dormantClickMonitor {
            NSEvent.removeMonitor(dormantClickMonitor)
            self.dormantClickMonitor = nil
        }
        if let dormantLocalClickMonitor {
            NSEvent.removeMonitor(dormantLocalClickMonitor)
            self.dormantLocalClickMonitor = nil
        }
        if let dormantScrollMonitor {
            NSEvent.removeMonitor(dormantScrollMonitor)
            self.dormantScrollMonitor = nil
        }
        if let dormantLocalScrollMonitor {
            NSEvent.removeMonitor(dormantLocalScrollMonitor)
            self.dormantLocalScrollMonitor = nil
        }
    }

    private func installClickOutsideMonitorIfNeeded() {
        guard clickOutsideMonitor == nil else { return }
        clickOutsideMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if JadeMenuPresenter.shared.isVisible { return }
                let point = NSEvent.mouseLocation
                if !self.layout.containsInteractivePoint(point) {
                    self.dispatch(.outsideClicked)
                }
            }
        }
    }

    private func removeClickOutsideMonitor() {
        if let clickOutsideMonitor {
            NSEvent.removeMonitor(clickOutsideMonitor)
            self.clickOutsideMonitor = nil
        }
    }

    private func cancelAllTimers() {
        hoverWakeTimer?.invalidate()
        hoverWakeTimer = nil
        completionHoldTimer?.invalidate()
        completionHoldTimer = nil
        dropGraceTimer?.invalidate()
        dropGraceTimer = nil
        policyRestoreTimer?.invalidate()
        policyRestoreTimer = nil
        pouchDismissTimer?.invalidate()
        pouchDismissTimer = nil
        swallowResetTask?.cancel()
        swallowResetTask = nil
        handBackTimer?.invalidate()
        handBackTimer = nil
        goldRimAmbientActive = false
        pendingGoldRimPulse = false
    }

    private func scheduleFloatingPouchDismiss() {
        pouchDismissTimer?.invalidate()
        pouchDismissTimer = Timer(timeInterval: 0.22, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.dismissFloatingPouch()
            }
        }
        if let pouchDismissTimer {
            RunLoop.main.add(pouchDismissTimer, forMode: .common)
        }
    }

    private func dismissFloatingPouch() {
        pouchDismissTimer?.invalidate()
        pouchDismissTimer = nil
        shakeDetector.reset()
        floatingPouch.dismiss()
        isFloatingPouchVisible = false
    }

    private func refreshAccessibilityFlags() {
        reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        reduceTransparency = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        syncGoldRimAmbientState()
    }

    private func activeScreen() -> NSScreen? {
        switch islandPreferences.displayPolicy {
        case .followActivePointer:
            let pointer = NSEvent.mouseLocation
            return NSScreen.screens.first { $0.frame.contains(pointer) } ?? NSScreen.main ?? NSScreen.screens.first
        case .builtInNotchOnly:
            return NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main ?? NSScreen.screens.first
        case .primaryDisplayOnly:
            return NSScreen.screens.first ?? NSScreen.main
        }
    }

    private func recomputeLayout(for screen: NSScreen?, animation: Animation? = nil) {
        let nextLayout = Self.resolveLayout(
            state: context.state,
            screen: screen,
            isDragMagnetActive: context.isDragMagnetActive,
            hasLiveDormantWings: hasLiveDormantWings,
            hasFlowDropSlots: !pinnedDropFlows.isEmpty,
            detachedPosition: islandPreferences.detachedPosition,
            expandedContent: expandedContentMetrics(for: context),
            resultPresentation: context.resultPresentation,
            cornerSoftness: appearance.cornerSoftness,
            sizePreset: islandPreferences.sizePreset,
            detachedStyle: islandPreferences.detachedStyle
        )
        if let animation {
            withAnimation(animation) {
                layout = nextLayout
            }
        } else {
            layout = nextLayout
        }
        applyResolvedLayoutToPanel(nextLayout, screen: screen)
    }

    private func applyResolvedLayoutToPanel(_ nextLayout: IslandLayout, screen: NSScreen?) {
        if let screen, let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber {
            currentDisplayID = number.uint32Value
        }
        if let panel, panel.frame != nextLayout.panelFrame {
            panel.setFrame(nextLayout.panelFrame, display: false)
        }
        panel?.activeHitCanvasRect = nextLayout.islandRect
        panel?.satelliteHitCanvasRect = nextLayout.satelliteOrbRect(
            hasBadge: activeSatelliteBadge != nil,
            isDragMagnetActive: context.isDragMagnetActive
        ) ?? .zero
        panel?.activeHitEarRadius = context.state == .dormant
            ? (nextLayout.mode == .notchFused ? 1.5 : 2)
            : nextLayout.earRadius
        panel?.activeHitBottomPadding = context.state == .dormant
            ? (isWeftVisible ? 0 : (nextLayout.mode == .notchFused ? 1.5 : 2))
            : 2
        if liveMonitoringEnabled {
            latestPointerLocation = NSEvent.mouseLocation
        }
        updatePanelMousePassthrough(pointer: latestPointerLocation)
    }

    private static func resolveLayout(
        state: IslandDisplayState,
        screen: NSScreen?,
        isDragMagnetActive: Bool = false,
        hasLiveDormantWings: Bool = false,
        hasFlowDropSlots: Bool = false,
        detachedPosition: DetachedCapsulePosition = .center,
        expandedContent: IslandExpandedContentMetrics = .standard,
        resultPresentation: IslandResultPresentation = .expandedActionStrip,
        cornerSoftness: CornerSoftness = .warm,
        sizePreset: IslandSizePreset = .standard,
        detachedStyle: DetachedIslandStyle = .floatingPill
    ) -> IslandLayout {
        if let screen {
            let screenID = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
            let model = IslandScreenTop(
                displayID: screenID,
                screenFrame: screen.frame,
                visibleFrame: screen.visibleFrame,
                safeAreaTop: screen.safeAreaInsets.top,
                auxLeft: screen.auxiliaryTopLeftArea,
                auxRight: screen.auxiliaryTopRightArea,
                backingScale: screen.backingScaleFactor
            )
            if let computed = IslandLayoutEngine.layout(
                state: state,
                on: model,
                isDragMagnetActive: isDragMagnetActive,
                hasLiveDormantWings: hasLiveDormantWings,
                hasFlowDropSlots: hasFlowDropSlots,
                detachedPosition: detachedPosition,
                expandedContent: expandedContent,
                resultPresentation: resultPresentation,
                cornerSoftness: cornerSoftness,
                sizePreset: sizePreset,
                detachedStyle: detachedStyle
            ) {
                return computed
            }
        }

        let fallbackScreen = IslandScreenTop(
            displayID: 0,
            screenFrame: CGRect(x: 0, y: 0, width: 1440, height: 900),
            visibleFrame: CGRect(x: 0, y: 0, width: 1440, height: 875),
            safeAreaTop: 0,
            auxLeft: nil,
            auxRight: nil,
            backingScale: 2.0
        )
        return IslandLayoutEngine.layout(
            state: state,
            on: fallbackScreen,
            isDragMagnetActive: isDragMagnetActive,
            hasLiveDormantWings: hasLiveDormantWings,
            hasFlowDropSlots: hasFlowDropSlots,
            detachedPosition: detachedPosition,
            expandedContent: expandedContent,
            resultPresentation: resultPresentation,
            cornerSoftness: cornerSoftness,
            sizePreset: sizePreset,
            detachedStyle: detachedStyle
        )!
    }
}

@MainActor
private final class NoOpShortcutRegistrar: GlobalShortcutRegistrar {
    private var nextID: UInt32 = 1

    func register(
        combination: KeyCombination,
        handler: @escaping @MainActor () -> Void
    ) -> GlobalShortcutRegistrationResult {
        _ = combination
        _ = handler
        let token = GlobalShortcutRegistrationToken(id: nextID)
        nextID &+= 1
        return .registered(token)
    }

    func unregister(token: GlobalShortcutRegistrationToken) {
        _ = token
    }

    func unregisterAll() {}
}
