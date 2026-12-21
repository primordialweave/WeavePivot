import AppKit
import Observation
import SwiftUI
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveDesignSystem
import WeaveMediaUI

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
    @ObservationIgnored var lastCompartmentReleaseVelocity: CGFloat = 0
    var context = IslandContext()
    var layout: IslandLayout
    var islandPreferences: IslandPreferences = .defaults
    var livePreviewMode: IslandLivePreviewMode = .off
    var surfaceStyle: IslandSurfaceStyle = .obsidianGlass
    var appearance: AppearancePreferences = .defaults
    var mistEnabled = false
    var reduceMotion = false
    var reduceTransparency = false
    var searchHits: [IslandSearchHit] = []
    var searchSelection = 0
    var wingResult = IslandWingArbitrationResult()
    var bloomAmount: CGFloat = 0
    var rippleProgress: Double = 0
    var focusToken: UInt64 = 0
    var searchResetToken: UInt64 = 0
    @ObservationIgnored var measuredPluginCompartment: (widgetID: String, height: CGFloat)?
    @ObservationIgnored var measuredPluginCompartmentWidths: [String: CGFloat] = [:]
    @ObservationIgnored var measuredPluginCompartmentHeights: [String: CGFloat] = [:]
    var localizationGeneration: UInt64 = 0
    var shortcutStatuses: [GlobalShortcutAction: ShortcutBindingStatus] = [:]
    var shortcutStatusesByActionID: [String: ShortcutBindingStatus] = [:]
    var activeShortcutDescriptors: [PluginShortcutDescriptor] = []
    var recentShelfItems: [IslandShelfItem] = []
    /// Recent clipboard history items powering the built-in V4.2 `剪贴灵匣` Bento widget (`ADR-030`),
    /// kept strictly separate from `recentShelfItems` (`.deskResident` only).
    var recentClipboardItems: [IslandShelfItem] = []
    var shelfKindFilter: IslandShelfKindFilter = .all
    var registeredIslandWidgets: [IslandWidgetDescriptor] = []
    var islandWidgetSnapshots: [String: JadeDeclarativeViewSnapshot] = [:]
    var activeWidgetLiveWing: IslandWidgetLiveWingSnapshot?
    /// Non-focus-stealing transient Live Activity pulse shown briefly on Island wings (`ADR-034`).
    var activeTransientPulse: IslandTransientPulse?
    @ObservationIgnored var transientPulseGeneration: UInt64 = 0
    @ObservationIgnored var transientPulseTask: Task<Void, Never>?
    @ObservationIgnored var transientPulseDeferredDismiss = false
    /// Optional synthetic display geometry override for deterministic cross-resolution layout tests.
    @ObservationIgnored var screenTopOverride: IslandScreenTop?
    /// True whenever any active live-wing snapshot represents audio playback (independent of which
    /// wing won dormant priority or whether dormant live wings are visible).
    var hasMediaPlaybackLiveWing: Bool = false
    /// V4.2 inline Bento customization & below-Island two-tier plugin widget gallery state (`ADR-030`).
    var isBentoEditing: Bool = false
    /// Active plugin group selected in the top row of the below-Island widget gallery.
    var selectedGalleryPluginID: String = "builtin.system"
    /// Currently previewed size family per widget inside the below-Island widget gallery.
    var gallerySelectedSizeByWidgetID: [String: IslandWidgetSize] = [:]
    /// Active single-card showcase page index per plugin group in Row 2 of the below-Island widget gallery.
    var galleryShowcaseIndexByPluginID: [String: Int] = [:]
    /// Shows the Island search bar in `.compact` quick search and in `.expanded` only for the three
    /// built-in compartments (`.hub`, `.shelf`, `.activity`), never in standalone plugin compartments.
    var showsSearchField: Bool {
        context.state == .compact
            || (context.state == .expanded && context.activePluginCompartmentID == nil)
    }
    /// Active Smart Stack flip transition direction (`+1` next, `-1` previous) per slot ID.
    var bentoStackFlipDirection: [String: Int] = [:]
    /// Monotonic revision per slot ID driving 3D depth-flip animation when stepping a Smart Stack.
    var bentoStackFlipRevision: [String: UInt64] = [:]
    /// True while a screen recording session is active (`sentinel` cinnabar-gold Wukong guard).
    var isScreenRecordingActive: Bool = false
    @ObservationIgnored var liveWingRefreshGeneration: UInt64 = 0
    @ObservationIgnored var liveWingRefreshTask: Task<Void, Never>?
    @ObservationIgnored var widgetSnapshotGeneration: UInt64 = 0
    @ObservationIgnored var shelfThumbnails: [String: NSImage] = [:]
    var shelfThumbnailRevision: UInt64 = 0
    @ObservationIgnored var shelfSourceIcons: [String: NSImage] = [:]
    var clipboardTotalCount: Int = 0
    var deskTotalCount: Int = 0
    var accentMaterial: JadeMaterial = .amberHoney
    var language: ShellLanguage = .system
    var activeTaskModels: [TaskProgressDisplayModel] = []
    var pasteQueueActive: Bool = false
    var pasteQueueCount: Int = 0
    var previewTaskBeamActive: Bool = false
    @ObservationIgnored var previewTaskBeamTask: Task<Void, Never>?
    @ObservationIgnored var previewTaskBeamGeneration: UInt64 = 0
    var pasteQueueMode: PasteQueueMode = .fifo
    var latestResultPreview: IslandResultPreview?
    @ObservationIgnored var latestResultThumbnail: NSImage?
    var goldRimStyle: DormantGoldRimStyle = .pulseOnEvent
    var detachedCapsulePosition: DetachedCapsulePosition = .center
    var goldRimAmbientActive = false
    var goldRimPulseToken: UInt64 = 0
    var isWeftVisible = false
    var weftHoverEnabled = true
    var isOutboundDragActive = false
    var pinnedDropFlows: [IslandDropFlowSlot] = []
    var isActiveExternalFileDrag: Bool { dragDetector.phase == .draggingFiles }
    var hasActiveDormantScrollMonitors: Bool {
        dormantScrollMonitor != nil || dormantLocalScrollMonitor != nil
    }

    /// Keeps `IslandObsidianSurface` on its 120 Hz fixed-frame GPU pipeline (CALayer shadowPath,
    /// clipped GlassEffectContainer, CAGradientLayer glaze, CAShapeLayer collar/rim) whenever a live
    /// panel is mounted and motion is not explicitly suppressed (e.g. `--smoke`), while ambient gold-rim
    /// shimmer remains separately gated on `liveMonitoringEnabled` via `goldRimAmbientActive`.
    var usesGPUGoldRim: Bool { liveMonitoringEnabled || (panel != nil && !suppressesMotion) }

    var queryText: String = "" {
        didSet {
            guard queryText != oldValue else { return }
            handleQueryChanged(queryText, previousQuery: oldValue)
        }
    }

    @ObservationIgnored var liveMonitoringEnabled = false
    @ObservationIgnored var suppressesMotion = false
    @ObservationIgnored var currentDisplayID: UInt32?
    @ObservationIgnored var panel: IslandPanel?
    @ObservationIgnored var containerView: IslandHostContainerView?
    @ObservationIgnored let panelCallbacks = IslandPanelCallbacks()
    @ObservationIgnored let pointerSampler = PointerSampler()
    @ObservationIgnored let haptics: any WeaveHapticsPerforming
    @ObservationIgnored let flightController = ReturnFlightController()
    @ObservationIgnored var shortcutManager: GlobalShortcutManager?
    @ObservationIgnored var dragDetector = DragApproachDetector()
    @ObservationIgnored var dragGuard = DragActivationGuard()
    @ObservationIgnored var shakeDetector = CursorShakeDetector()
    @ObservationIgnored var wukongShakeDetector = WukongTurningPointShakeDetector()
    @ObservationIgnored var wukongPokeTracker = WukongPokeTracker()
    @ObservationIgnored var wukongTemperamentResetTask: Task<Void, Never>?
    @ObservationIgnored var wukongMicroIdleTask: Task<Void, Never>?
    @ObservationIgnored var wukongMicroIdleGeneration: UInt64 = 0
    @ObservationIgnored var lastWukongHoverGreetingAt: TimeInterval = -Double.greatestFiniteMagnitude
    @ObservationIgnored var searchSession = IslandSearchSession()
    @ObservationIgnored var wingArbitrator = IslandWingArbitrator()
    @ObservationIgnored var searchCatalog: [IslandSearchItem] = []
    @ObservationIgnored var onSearchRetainedAssets: (@MainActor (String, Bool) async -> [IslandSearchHit])?
    @ObservationIgnored var retainedSearchTask: Task<Void, Never>?
    @ObservationIgnored var pluginCommandItems: [IslandSearchItem] = []

    @ObservationIgnored var hoverWakeTimer: Timer?
    @ObservationIgnored var completionHoldTimer: Timer?
    @ObservationIgnored var pointerExitCollapseTimer: Timer?
    @ObservationIgnored var dropGraceTimer: Timer?
    @ObservationIgnored var policyRestoreTimer: Timer?
    @ObservationIgnored var pouchDismissTimer: Timer?
    @ObservationIgnored var swallowResetTask: Task<Void, Never>?
    @ObservationIgnored var handBackTimer: Timer?
    var isScreenAsleep = false
    var isSessionInactive = false
    var isPanelOccluded = false
    @ObservationIgnored var isFrontmostFullScreen = false
    @ObservationIgnored var lastFullScreenCheckUptime: TimeInterval = 0
    @ObservationIgnored var wasNearTopForGoldRim = false
    @ObservationIgnored var pendingGoldRimPulse = false
    @ObservationIgnored var onWeftRevealRequested: (@MainActor (NSScreen?, Bool) -> Void)?
    @ObservationIgnored var onWeftDismissRequested: (@MainActor () -> Void)?
    @ObservationIgnored var onPointerSampledForWeft: (@MainActor (CGPoint, Bool) -> Void)?
    @ObservationIgnored var isWeftOutboundDragActive: (@MainActor () -> Bool)?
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
    @ObservationIgnored var onOpenIslandSettings: (@MainActor () -> Void)?
    @ObservationIgnored var onOpenToolboxRequested: (@MainActor () -> Void)?
    @ObservationIgnored var onRunPrimaryFlowRequested: (@MainActor () -> Void)?
    @ObservationIgnored var onQuickUpdateIslandPreferences: (@MainActor ((inout IslandPreferences) -> Void) -> Void)?
    @ObservationIgnored var onRenderIslandWidget: (@MainActor (String, String, IslandWidgetSize, IslandWidgetRenderMode, Bool) async -> JadeDeclarativeViewSnapshot?)?
    @ObservationIgnored var onHandleIslandWidgetAction: (@MainActor (JadeDeclarativeActionEvent, String, IslandWidgetSize, Bool) async -> JadeDeclarativeViewSnapshot?)?
    @ObservationIgnored var onPluginWidgetMutated: (@MainActor (String) -> Void)?
    @ObservationIgnored var deferredWidgetActionTasks: [String: Task<Void, Never>] = [:]
    @ObservationIgnored var onHandleTransientPulseAction: (@MainActor (IslandTransientPulse, IslandTransientPulseAction) async -> Void)?
    @ObservationIgnored var onFetchIslandLiveWingSnapshots: (@MainActor () async -> [IslandWidgetLiveWingSnapshot])?
    @ObservationIgnored var localizeForPlugin: ((String, String) -> String)?
    @ObservationIgnored var resolvePluginDisplayName: (@MainActor (String) -> String?)?
    @ObservationIgnored var latestPointerLocation: CGPoint?
    @ObservationIgnored lazy var floatingPouch = FloatingPouchHost(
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
    var isFloatingPouchVisible = false
    @ObservationIgnored var pendingDropEnd = false
    @ObservationIgnored var droppedInCurrentPress = false
    @ObservationIgnored var enteredDropInCurrentPress = false
    @ObservationIgnored var observers: [NSObjectProtocol] = []
    @ObservationIgnored var panelOcclusionObserver: NSObjectProtocol?
    @ObservationIgnored var dormantClickMonitor: Any?
    @ObservationIgnored var dormantLocalClickMonitor: Any?
    @ObservationIgnored var dormantScrollMonitor: Any?
    @ObservationIgnored var dormantLocalScrollMonitor: Any?
    @ObservationIgnored var verticalPullRecognizer = IslandVerticalPullRecognizer()
    @ObservationIgnored var isVerticalGestureActive = false
    /// Physical vertical release velocity (`pt/s`) captured on pull/push commit for C¹ height spring handoff (`MOTION_STANDARD V2.0`).
    @ObservationIgnored var pendingReleaseVelocityPtPerSec: CGFloat = 0
    /// Physical horizontal swipe release velocity (`pt/s`) strictly isolated to compartment X-axis transition (never injected into vertical shell height).
    @ObservationIgnored var pendingCompartmentReleaseVelocityPtPerSec: CGFloat = 0
    @ObservationIgnored var restingActivationPolicy: NSApplication.ActivationPolicy = .accessory
    @ObservationIgnored var globalHapticStyle: GeneralHapticStyle = .gentle
    @ObservationIgnored var globalSoundEffectsEnabled = true

    @ObservationIgnored let dragPasteboard: NSPasteboard
    @ObservationIgnored var cachedDragChangeCount: Int?
    @ObservationIgnored var cachedDragHasFileURL = false

    func dragPasteboardHasFileURL(changeCount: Int? = nil) -> Bool {
        let count = changeCount ?? dragPasteboard.changeCount
        if cachedDragChangeCount == count {
            return cachedDragHasFileURL
        }
        let hasFile = dragPasteboard.types?.contains(.fileURL) == true
        cachedDragChangeCount = count
        cachedDragHasFileURL = hasFile
        return hasFile
    }

    @ObservationIgnored let localize: (String) -> String
    @ObservationIgnored let onOpenHub: @MainActor () -> Void
    @ObservationIgnored let onOpenSettings: @MainActor () -> Void
    @ObservationIgnored let onShortcutAction: @MainActor (GlobalShortcutAction) -> Void
    @ObservationIgnored let onFilesCollected: @MainActor ([URL]) -> Void
    @ObservationIgnored let onSearchHitExecuted: @MainActor (IslandSearchHit) -> Void
    @ObservationIgnored let onToggleMistRequested: @MainActor (Bool) -> Void
    @ObservationIgnored let onPasteToDeskRequested: @MainActor () -> Void
    @ObservationIgnored let onShelfItemClicked: @MainActor (IslandShelfItem) -> Void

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
        onShelfItemClicked: @escaping @MainActor (IslandShelfItem) -> Void = { _ in },
        dragPasteboard: NSPasteboard = NSPasteboard(name: .drag)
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
        self.dragPasteboard = dragPasteboard
        self.layout = Self.resolveLayout(
            state: .dormant,
            screen: NSScreen.main ?? NSScreen.screens.first,
            hasResidentCompanion: IslandPreferences.defaults.companionMode.showsWukongCharacter,
            usesWukongSymmetricWings: IslandPreferences.defaults.companionMode.usesRuyiStaffProps
        )
        refreshAccessibilityFlags()
        rebuildCommandSearchCatalog()
    }

    isolated deinit {
        shutDown()
    }

    var isInstalled: Bool { panel != nil }
    var panelIgnoresMouseEvents: Bool { panel?.ignoresMouseEvents ?? true }
    var panelIsKey: Bool { panel?.isKeyWindow ?? false }
    var panelFrame: CGRect { panel?.frame ?? .zero }
    var panelSharingType: NSWindow.SharingType { panel?.sharingType ?? .readOnly }

    /// Live visible AppKit screen rect of the Weave Island silhouette (`layout.islandScreenRect`, e.g. `185 × 32`
    /// at the top notch or detached pill, NEVER the `900 × 760` full-stage transparent canvas `panel.frame`)
    /// for Cross-Window Portal Spatial Consistency and Dynamic Anchor Re-Query.
    var portalAnchorScreenRect: CGRect? {
        guard let panel, panel.isVisible, panel.alphaValue > 0.05 else { return nil }
        let rect = layout.islandScreenRect
        guard rect.width >= 8, rect.height >= 8 else { return nil }
        return rect
    }
    var activeShortcutStatuses: [GlobalShortcutAction: ShortcutBindingStatus] {
        shortcutManager?.statuses ?? [:]
    }

    func performHaptic(_ kind: WeaveHapticKind) {
        guard globalHapticStyle != .off, islandPreferences.hapticsEnabled else { return }
        haptics.perform(kind, style: globalHapticStyle, reduceMotion: reduceMotion)
    }

    func playAcousticCue(_ cue: JadeAcousticCue) {
        guard liveMonitoringEnabled else { return }
        JadeAcousticService.shared.play(
            cue,
            enabled: globalSoundEffectsEnabled,
            reduceMotion: reduceMotion,
            automated: !liveMonitoringEnabled
        )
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
        retainedSearchTask?.cancel()
        retainedSearchTask = nil
        liveWingRefreshGeneration &+= 1
        liveWingRefreshTask?.cancel()
        liveWingRefreshTask = nil
        transientPulseGeneration &+= 1
        transientPulseTask?.cancel()
        transientPulseTask = nil
        activeTransientPulse = nil
        transientPulseDeferredDismiss = false
        dismissFloatingPouch()
        pointerSampler.stop()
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
            _ = NSApp?.setActivationPolicy(restingActivationPolicy)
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

        panel?.releaseKeyboard(immediate: true)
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

    func islandCompartmentMenuEntries(enabled: Bool = true) -> [JadeMenuEntry] {
        availableCompartments.map { compartment in
            JadeMenuEntry.item(
                text(compartment.menuTitleKey),
                id: "island.compartment.\(compartment.rawValue)",
                icon: compartment.menuIcon,
                selected: context.state == .expanded && context.activePluginCompartmentID == nil
                    && context.activeCompartment == compartment,
                enabled: enabled
            ) { [weak self] in
                self?.selectCompartment(compartment)
            }
        }
    }

    /// Shared by the Island collar trigger and background right-click.
    @JadeMenuBuilder
    func islandShellContextMenuEntries() -> [JadeMenuEntry] {
        JadeMenuEntry.submenu(
            text("menu.island.compartments"),
            id: "island-compartments",
            icon: .columns,
            items: islandCompartmentMenuEntries()
        )
        JadeMenuEntry.item(text("shell.open"), id: "open-hub", icon: .desk) { [weak self] in
            self?.openHubFromIsland()
        }
        if onWeftRevealRequested != nil {
            JadeMenuEntry.item(text("menu.island.openWeft"), id: "show-weft", icon: .goldenWeft) { [weak self] in
                self?.triggerShortcut(.showClipboard)
            }
        }
        JadeMenuEntry.divider(id: "island.shell.actions")
        JadeMenuEntry.item(
            text("settings.island.surface.obsidianGlass"),
            id: "settings.island.surface.obsidianGlass",
            icon: .overlayLayers,
            selected: surfaceStyle == .obsidianGlass
        ) { [weak self] in
            self?.mutateIslandPreferences { $0.surfaceStyle = .obsidianGlass }
        }
        JadeMenuEntry.item(
            text("settings.island.surface.pureObsidian"),
            id: "settings.island.surface.pureObsidian",
            icon: .weaveIsland,
            selected: surfaceStyle == .pureObsidian
        ) { [weak self] in
            self?.mutateIslandPreferences { $0.surfaceStyle = .pureObsidian }
        }
        JadeMenuEntry.item(
            text("settings.island.surface.celadonLustre"),
            id: "settings.island.surface.celadonLustre",
            icon: .jadeMaterial,
            selected: surfaceStyle == .celadonLustre
        ) { [weak self] in
            self?.mutateIslandPreferences { $0.surfaceStyle = .celadonLustre }
        }
        JadeMenuEntry.divider(id: "island.shell.ctx.1")
        JadeMenuEntry.item(
            text("island.action.mist"),
            id: "island.action.mist",
            icon: .mistVeil,
            selected: mistEnabled
        ) { [weak self] in
            self?.triggerShortcut(.toggleMist)
        }
        JadeMenuEntry.item(
            text("settings.island.hideInCapture"),
            id: "settings.island.hideInCapture",
            icon: .eyeSlash,
            selected: islandPreferences.hideInScreenCaptureAndSharing
        ) { [weak self] in
            self?.mutateIslandPreferences { $0.hideInScreenCaptureAndSharing.toggle() }
        }
        JadeMenuEntry.divider(id: "island.shell.ctx.2")
        JadeMenuEntry.item(
            text("settings.island.openSettings"),
            id: "settings.island.openSettings",
            icon: .settings
        ) { [weak self] in
            self?.openSettingsFromIsland()
        }
    }

    func mutateIslandPreferences(_ transform: @escaping (inout IslandPreferences) -> Void) {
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
        if context.state == .expanded && isBentoEditing {
            setBentoEditing(false)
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
        case .clipboardQuickMenu, .pasteQueueNext:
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

    /// Applies persisted Weave Island 2.0, Golden Weft & dormant rim preferences (`ADR-021`, `ADR-024`, `ADR-027`).
    func applyGoldRimSettings(_ settings: UserSettings) {
        globalHapticStyle = settings.general.hapticFeedbackStyle
        globalSoundEffectsEnabled = settings.general.soundEffectsEnabled
        restingActivationPolicy = settings.general.appPresenceMode == .dockAndMenuBar ? .regular : .accessory
        applyAppearanceSettings(settings.appearance)
        applyIslandPreferences(settings.island)
    }

    func applyIslandPreferences(_ preferences: IslandPreferences) {
        let next = preferences.sanitized()
        let previous = islandPreferences
        let previousLive = hasLiveDormantWings
        let previousResident = showsResidentWukong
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

        if !next.showsDormantLiveWings && activeTransientPulse != nil {
            transientPulseTask?.cancel()
            transientPulseTask = nil
            transientPulseGeneration &+= 1
            transientPulseDeferredDismiss = false
            activeTransientPulse = nil
        }

        let layoutChanged = previous.sizePreset != next.sizePreset
            || previous.detachedStyle != next.detachedStyle
            || previous.detachedPosition != next.detachedPosition
            || previous.displayPolicy != next.displayPolicy
            || previous.sneakPeekStyle != next.sneakPeekStyle
            || previous.widgetPlacements != next.widgetPlacements
            || previous.bentoSlots != next.bentoSlots
            || previous.companionMode != next.companionMode
            || previousLive != hasLiveDormantWings
            || previousResident != showsResidentWukong
            || (context.state == .dormant && !dormantLayoutMatchesExpected())

        if let activePluginID = context.activePluginCompartmentID,
           !activePluginCompartmentDescriptors.contains(where: { $0.id == activePluginID }) {
            context.activePluginCompartmentID = nil
        }

        if previous.widgetPlacements != next.widgetPlacements
            || previous.bentoSlots != next.bentoSlots
            || previous.showsDormantLiveWings != next.showsDormantLiveWings {
            // Invalidate cached snapshots whose Bento size or placement changed so collapsed edits never show stale node trees on next expand.
            let prevByID = Dictionary(uniqueKeysWithValues: previous.widgetPlacements.map { ($0.widgetID, $0) })
            for item in next.widgetPlacements {
                if let prev = prevByID[item.widgetID], prev.size != item.size || prev.enabled != item.enabled {
                    islandWidgetSnapshots.removeValue(forKey: snapshotKey(widgetID: item.widgetID, size: prev.size, mode: .live, isCompartment: false))
                    islandWidgetSnapshots.removeValue(forKey: snapshotKey(widgetID: item.widgetID, size: item.size, mode: .live, isCompartment: false))
                }
            }
            let prevSlotSizeByWidget: [String: IslandWidgetSize] = Dictionary(
                previous.bentoSlots.flatMap { slot in slot.stackWidgetIDs.map { ($0, slot.size) } },
                uniquingKeysWith: { first, _ in first }
            )
            for slot in next.bentoSlots {
                for widgetID in slot.stackWidgetIDs where prevSlotSizeByWidget[widgetID] != slot.size {
                    if let prevSize = prevSlotSizeByWidget[widgetID] {
                        islandWidgetSnapshots.removeValue(forKey: snapshotKey(widgetID: widgetID, size: prevSize, mode: .live, isCompartment: false))
                    }
                    islandWidgetSnapshots.removeValue(forKey: snapshotKey(widgetID: widgetID, size: slot.size, mode: .live, isCompartment: false))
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

        if previous.companionMode != next.companionMode || previous.companionLiveliness != next.companionLiveliness {
            if !next.companionMode.usesRuyiStaffProps {
                wukongTemperamentResetTask?.cancel()
                wukongPokeTracker.reset()
                wukongShakeDetector.reset()
                motion.snapWukongToDormantRest()
            }
            syncWukongWakeMicroIdleLoop()
        }

        if previous.showsTrailingHairClone != next.showsTrailingHairClone
            || previous.showsDormantLiveWings != next.showsDormantLiveWings {
            syncSatelliteHitRect()
        }

        syncFullScreenVisibility()
        syncGoldRimAmbientState()
    }

    func applyAppearanceSettings(_ preferences: AppearancePreferences) {
        let layoutAffectingChange = detachedCapsulePosition != preferences.detachedCapsulePosition
            || appearance.cornerSoftness != preferences.cornerSoftness
        // Weave Island renders on an obsidian optical surface independent of Hub Light/Dark mode,
        // wallpaper backdrop, dock icon style, and Weft card/layout style. Skip `@Observable` churn
        // when none of the Island-relevant fields changed (keeps Hub Light <-> Dark flips zero-cost).
        let islandVisibleChange = layoutAffectingChange
            || appearance.density != preferences.density
            || appearance.motionRhythm != preferences.motionRhythm
            || appearance.fontStyle != preferences.fontStyle
            || appearance.fontScale != preferences.fontScale
            || appearance.codeFontScale != preferences.codeFontScale
            || appearance.surfaceTranslucency != preferences.surfaceTranslucency
            || appearance.showsFiligree != preferences.showsFiligree
        guard islandVisibleChange else { return }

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

}
