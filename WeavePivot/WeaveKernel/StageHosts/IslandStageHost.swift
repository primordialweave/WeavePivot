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

/// Production coordinator for the Weave Island stage (ISL-01..03, SIG-01..05, SIG-07, CORE-02).
/// Owns `IslandPanel`, unified `PointerSampler`, `GlobalShortcutManager`, `DragActivationGuard`,
/// and accessibility/screen observers while staying strictly decoupled from feature plugins.
@MainActor
@Observable
final class IslandStageHost {
    private(set) var context = IslandContext()
    private(set) var layout: IslandLayout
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
    private(set) var recentShelfItems: [IslandShelfItem] = []
    @ObservationIgnored private(set) var shelfThumbnails: [String: NSImage] = [:]
    @ObservationIgnored private(set) var shelfSourceIcons: [String: NSImage] = [:]
    private(set) var clipboardTotalCount: Int = 0
    private(set) var deskTotalCount: Int = 0
    private(set) var accentMaterial: JadeMaterial = .imperialEmerald
    private(set) var activeTaskModels: [TaskProgressDisplayModel] = []
    private(set) var pasteQueueActive: Bool = false
    private(set) var pasteQueueCount: Int = 0
    private(set) var pasteQueueMode: PasteQueueMode = .fifo
    private(set) var latestResultPreview: IslandResultPreview?
    @ObservationIgnored private(set) var latestResultThumbnail: NSImage?
    private(set) var goldRimStyle: DormantGoldRimStyle = .pulseOnEvent
    private(set) var goldRimAmbientActive = false
    private(set) var goldRimPulseToken: UInt64 = 0
    private(set) var isWeftVisible = false
    private(set) var weftHoverEnabled = true
    private(set) var isOutboundDragActive = false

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
    @ObservationIgnored private var pluginCommandItems: [IslandSearchItem] = []

    @ObservationIgnored private var hoverWakeTimer: Timer?
    @ObservationIgnored private var completionHoldTimer: Timer?
    @ObservationIgnored private var dropGraceTimer: Timer?
    @ObservationIgnored private var policyRestoreTimer: Timer?
    @ObservationIgnored private var pouchDismissTimer: Timer?
    @ObservationIgnored private var animationTimer: Timer?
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
    @ObservationIgnored var onCancelTask: (@MainActor (UUID) async -> Void)?
    @ObservationIgnored var onTogglePasteQueueRequested: (@MainActor () -> Void)?
    @ObservationIgnored var onClearPasteQueueRequested: (@MainActor () -> Void)?
    @ObservationIgnored var onShelfTogglePin: (@MainActor (UUID, RetentionScope?) async -> Void)?
    @ObservationIgnored var onShelfRemove: (@MainActor (UUID, RetentionScope?) async -> Void)?
    @ObservationIgnored var onShelfPromoteToDesk: (@MainActor (UUID, RetentionScope?) async -> Void)?
    @ObservationIgnored var onShelfQuickLook: (@MainActor (UUID, RetentionScope?) async -> Void)?
    @ObservationIgnored var onShelfCopy: (@MainActor (UUID, RetentionScope?) async -> Void)?
    @ObservationIgnored var makeShelfDragProvider: (@MainActor (UUID) -> NSItemProvider)?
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
    @ObservationIgnored private var clickOutsideMonitor: Any?
    @ObservationIgnored private var dormantClickMonitor: Any?
    @ObservationIgnored private var dormantLocalClickMonitor: Any?

    @ObservationIgnored private let dragPasteboard = NSPasteboard(name: .drag)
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
    var activeShortcutStatuses: [GlobalShortcutAction: ShortcutBindingStatus] {
        shortcutManager?.statuses ?? [:]
    }

    func text(_ key: String) -> String {
        localize(key)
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

        if dragGuard.policyProhibited {
            NSApp.setActivationPolicy(.accessory)
            _ = dragGuard.setPolicyProhibited(false)
        }

        context = IslandContext()
        queryText = ""
        searchHits = []
        bloomAmount = 0
        rippleProgress = 0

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
        dispatch(.clickedIsland)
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
        case .captureRegion:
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

    /// Applies persisted Golden Weft & dormant rim preferences (`ADR-021`, `CLP-12`/`CLP-13`).
    func applyGoldRimSettings(_ settings: UserSettings) {
        goldRimStyle = settings.islandGoldRimStyle
        weftHoverEnabled = settings.weftHoverEnabled
        if goldRimStyle == .hidden {
            pendingGoldRimPulse = false
        } else if liveMonitoringEnabled && goldRimStyle == .ambientFlow {
            refreshFullScreenStateIfStale(force: true)
        }
        syncGoldRimAmbientState()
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
        if !visible && context.state == .awake && !context.isDragMagnetActive {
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
        if isFrontmostFullScreen {
            return
        }
        goldRimPulseToken &+= 1
    }

    private func refreshFullScreenStateIfStale(force: Bool, screen: NSScreen? = nil) {
        let now = ProcessInfo.processInfo.systemUptime
        guard force || (now - lastFullScreenCheckUptime) >= 1.0 else { return }
        lastFullScreenCheckUptime = now
        isFrontmostFullScreen = WeaveWeftFullScreenDetector.isFrontmostAppFullScreen(on: screen ?? activeScreen())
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
        let shouldRunAmbient = liveMonitoringEnabled
            && goldRimStyle == .ambientFlow
            && context.state == .dormant
            && !isWeftVisible
            && !reduceMotion
            && !isScreenAsleep
            && !isSessionInactive
            && !isPanelOccluded
            && !isFrontmostFullScreen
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
        onOpenSettings()
    }

    var hasLiveDormantWings: Bool {
        (context.activeTasks > 0 || pasteQueueActive || mistEnabled) && !isWeftVisible
    }

    var availableCompartments: [IslandCompartment] {
        if context.activeTasks > 0 || pasteQueueActive || !activeTaskModels.isEmpty {
            return [.hub, .shelf, .activity]
        }
        return [.hub, .shelf, .activity]
    }

    var shouldShowActivityBadge: Bool {
        context.activeTasks > 0 || pasteQueueActive
    }

    func setAccentMaterial(_ material: JadeMaterial) {
        accentMaterial = material
    }

    func selectCompartment(_ compartment: IslandCompartment) {
        guard context.activeCompartment != compartment || context.state != .expanded else { return }
        if !queryText.isEmpty {
            queryText = ""
            searchHits = []
            searchSelection = 0
        }
        dispatch(.compartmentSelected(compartment))
    }

    func stepCompartment(delta: Int) {
        guard context.state == .expanded else { return }
        let list = IslandCompartment.allCases
        guard let currentIndex = list.firstIndex(of: context.activeCompartment) else { return }
        let nextIndex = min(max(currentIndex + delta, 0), list.count - 1)
        guard nextIndex != currentIndex else { return }
        haptics.perform(.alignment, reduceMotion: reduceMotion)
        selectCompartment(list[nextIndex])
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
        activeTaskModels = models
        context.activeTasks = models.filter { !$0.state.isTerminal }.count
        if previousLive != hasLiveDormantWings && context.state == .dormant {
            recomputeLayout(for: activeScreen(), animation: WeaveMotion.hoverWake.animation(reduceMotion: reduceMotion))
        }
    }

    func updatePasteQueue(active: Bool, count: Int, mode: PasteQueueMode) {
        let previousLive = hasLiveDormantWings
        pasteQueueActive = active
        pasteQueueCount = max(0, count)
        pasteQueueMode = mode
        if previousLive != hasLiveDormantWings && context.state == .dormant {
            recomputeLayout(for: activeScreen(), animation: WeaveMotion.hoverWake.animation(reduceMotion: reduceMotion))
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
        refreshSearchHits()
        if previousLive != hasLiveDormantWings && context.state == .dormant {
            recomputeLayout(for: activeScreen(), animation: WeaveMotion.hoverWake.animation(reduceMotion: reduceMotion))
        }
    }

    /// Synchronizes active task badge count orthogonally without forcing dormant/awake expansion (SIG-07).
    func setActiveTaskCount(_ count: Int) {
        let previousLive = hasLiveDormantWings
        context.activeTasks = max(0, count)
        if previousLive != hasLiveDormantWings && context.state == .dormant {
            recomputeLayout(for: activeScreen(), animation: WeaveMotion.hoverWake.animation(reduceMotion: reduceMotion))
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
        if let sourcePoint {
            let screenFrame = layout.screenFrame
            let targetPoint = CGPoint(x: layout.islandScreenRect.midX, y: layout.islandScreenRect.minY + 4)
            flightController.present(
                from: sourcePoint,
                to: targetPoint,
                screenFrame: screenFrame,
                sourceScreenID: sourceScreenID,
                islandScreenID: currentDisplayID,
                reduceMotion: reduceMotion
            )
        }
        dispatch(.deliberateCollect(summary: summary))
    }

    func submitWingClaim(_ claim: IslandWingClaim) {
        wingArbitrator.submit(claim)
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
        recentShelfItems = Array(items.prefix(8))
        shelfThumbnails = thumbnails
        shelfSourceIcons = sourceIcons
        clipboardTotalCount = max(0, clipboardCount)
        deskTotalCount = max(0, deskCount)
    }

    func requestPasteToDesk() {
        onPasteToDeskRequested()
    }

    func selectShelfItem(_ item: IslandShelfItem) {
        onShelfItemClicked(item)
    }

    func transitionAnimation(from previous: IslandDisplayState, to next: IslandDisplayState) -> Animation? {
        guard previous != next else { return nil }
        switch next {
        case .dormant:
            return WeaveMotion.collapse.animation(reduceMotion: reduceMotion)
        case .awake:
            return WeaveMotion.hoverWake.animation(reduceMotion: reduceMotion)
        case .compact, .result, .error:
            return WeaveMotion.compactExpand.animation(reduceMotion: reduceMotion)
        case .expanded:
            return WeaveMotion.fullExpand.animation(reduceMotion: reduceMotion)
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
        let previousState = context.state
        let previousHoldsKey = context.holdsKey
        let previousMagnet = context.isDragMagnetActive
        let effects = IslandStateMachine.reduce(&context, event: event)

        // Strict Island / Weft mutual exclusion:
        // (1) If hovering dormant with `weftHoverEnabled`, hand off seamlessly to Golden Weft
        //     without leaving an `awake` dark bar underneath WeftPanel.
        if case .hoverWakeExpired = event,
           previousState == .dormant,
           context.state == .awake,
           !context.isDragMagnetActive,
           weftHoverEnabled,
           liveMonitoringEnabled {
            context.state = .dormant
            context.holdsKey = false
            guard !isWeftVisible else { return }
            syncGoldRimAmbientState()
            onWeftRevealRequested?(activeScreen(), false)
            return
        }

        // (2) Whenever Island explicitly expands or opens its Drop Dock, dismiss Golden Weft first
        //     so both `.statusBar + 1` panels never overlap below `safeAreaTop`.
        if isWeftVisible && (
            context.state == .compact
            || context.state == .expanded
            || context.state == .error
            || context.isDragMagnetActive
        ) {
            onWeftDismissRequested?()
        }

        let isScreenChange: Bool = if case .screenConfigurationChanged = event { true } else { false }
        if isScreenChange || previousState != context.state || previousMagnet != context.isDragMagnetActive {
            let animation = isScreenChange ? nil : transitionAnimation(from: previousState, to: context.state)
            recomputeLayout(for: activeScreen(), animation: animation)
        }
        syncPanelWindowState(previousHoldsKey: previousHoldsKey)

        for effect in effects {
            applyEffect(effect)
        }

        if previousState == .result && context.state != .result && context.state != .dormant {
            // Abandon deferred screenshot pulse when the user explicitly enters another state.
            pendingGoldRimPulse = false
        }

        if isScreenChange {
            refreshFullScreenStateIfStale(force: true)
            syncGoldRimAmbientState()
        } else if previousState != context.state {
            syncGoldRimAmbientState()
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
            let delay = Double(WeaveMotion.hoverWake.milliseconds) / 1000.0
            hoverWakeTimer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.dispatch(.hoverWakeExpired(generation: generation))
                }
            }
            if let hoverWakeTimer {
                RunLoop.main.add(hoverWakeTimer, forMode: .common)
            }

        case .scheduleCompletionHold(let generation):
            let delay = Double(WeaveMotion.completionHold.milliseconds) / 1000.0
            completionHoldTimer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.dispatch(.completionHoldExpired(generation: generation))
                }
            }
            if let completionHoldTimer {
                RunLoop.main.add(completionHoldTimer, forMode: .common)
            }

        case .triggerInkBloom:
            // Skip heavy 60 Hz Canvas Gaussian blur on lightweight passive hover peek (`.awake` without drag magnet)
            // so moving across the notch edge stays silky smooth; reserve InkBloom for `.compact`/`.expanded`/Drop Dock.
            if context.state != .awake || context.isDragMagnetActive {
                startBloomAnimation()
            } else {
                bloomAmount = 0
            }

        case .triggerJadeRipple:
            startJadeRippleAnimation()
            haptics.perform(.confirmation, reduceMotion: reduceMotion)

        case .releaseKeyboard:
            panel?.releaseKeyboard()

        case .focusSearchInput:
            focusToken &+= 1
        }
    }

    private func syncPanelWindowState(previousHoldsKey: Bool) {
        guard let panel else { return }

        panel.activeHitCanvasRect = layout.islandRect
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
        } else if pendingDropEnd || isOutboundDragActive {
            shouldAcceptMouse = true
        } else if context.state == .dormant {
            // Accept direct clicks ONLY when the cursor is strictly inside the dormant notch / capsule silhouette:
            // - When `isWeftVisible` on `detachedCapsule`, yield 100% to Weft (same below-menu-bar vertical band).
            // - When `isWeftVisible` on `notchFused`, restrict strictly to the physical notch above `safeAreaTop`.
            // - Otherwise accept clicks across the dormant silhouette with `<= 1.5 pt` rim pad so flanking menu bar
            //   icons remain 100% click-through and right-clickable.
            if let pointer, dragDetector.phase != .draggingFiles {
                shouldAcceptMouse = layout.containsDormantClickPoint(pointer, isWeftVisible: isWeftVisible)
            } else {
                shouldAcceptMouse = false
            }
        } else if isWeftVisible {
            shouldAcceptMouse = false
        } else if let pointer {
            shouldAcceptMouse = layout.containsInteractivePoint(pointer)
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

        // Follow the cursor across connected displays in dormant state (O(1) fast path on current display).
        if context.state == .dormant,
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
            hasFileURL: { [dragPasteboard] in
                dragPasteboard.types?.contains(.fileURL) == true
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
            let dragHasFiles = dragPasteboard.types?.contains(.fileURL) == true
            if dragHasFiles,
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

        // Hover wake & leave (suppressed while holding primary button down so drag magnet governs cleanly).
        var insideHover = context.pointerInside
        if !snapshot.primaryButtonDown && !context.isDragMagnetActive {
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

    private func handleDragSignal(_ signal: DragMagnetSignal, now: TimeInterval) {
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
        searchHits = IslandSearchEngine.search(queryText, in: searchCatalog, mistEnabled: mistEnabled)
        moveSearchSelection(delta: 0)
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

    // MARK: - Animations

    private func startBloomAnimation() {
        guard !reduceMotion else {
            bloomAmount = 0
            return
        }
        let start = ProcessInfo.processInfo.systemUptime
        bloomAmount = 1
        startDisplayAnimationLoop { [weak self] now in
            guard let self else { return false }
            let progress = min(1, max(0, (now - start) / InkBloomSpec.duration))
            self.bloomAmount = max(0, 1 - CGFloat(progress))
            if progress >= 1 {
                self.bloomAmount = 0
                return false
            }
            return true
        }
    }

    private func startJadeRippleAnimation() {
        guard JadeRippleSpec.isEnabled(reduceMotion: reduceMotion) else {
            rippleProgress = 0
            return
        }
        let start = ProcessInfo.processInfo.systemUptime
        rippleProgress = 0.01
        startDisplayAnimationLoop { [weak self] now in
            guard let self else { return false }
            let next = JadeRippleSpec.normalizedProgress(elapsed: now - start, reduceMotion: self.reduceMotion)
            self.rippleProgress = Double(next)
            if next >= 1 {
                self.rippleProgress = 0
                return false
            }
            return true
        }
    }

    private func startDisplayAnimationLoop(_ step: @escaping @MainActor (TimeInterval) -> Bool) {
        animationTimer?.invalidate()
        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if !step(ProcessInfo.processInfo.systemUptime) {
                    self.animationTimer?.invalidate()
                    self.animationTimer = nil
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        animationTimer = timer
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
        panelCallbacks.onDragEntered = { [weak self] location in
            guard let self, self.context.state != .error else { return false }
            guard let zone = self.layout.dropZone(
                atWindowPoint: location,
                panelHeight: self.panel?.frame.height,
                previousZone: self.context.hoveredDropZone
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
                previousZone: self.context.hoveredDropZone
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
                previousZone: self.context.hoveredDropZone
            ) ?? self.context.hoveredDropZone ?? .desk
            self.droppedInCurrentPress = true
            let rawFileLabel = urls.count == 1
                ? urls[0].lastPathComponent
                : "\(urls.count) \(self.text(resolvedZone == .weft ? "island.result.hungToWeft" : "island.result.collected"))"
            let fileLabel = self.mistEnabled ? MistShieldMask.fixedPlaceholder : rawFileLabel
            self.latestResultPreview = IslandResultPreview(
                assetUUID: nil,
                kind: .file,
                summary: fileLabel,
                isPinned: false,
                destination: resolvedZone
            )
            self.latestResultThumbnail = nil
            if resolvedZone == .weft, let onFilesHungToWeft = self.onFilesHungToWeft {
                onFilesHungToWeft(urls)
            } else {
                self.onFilesCollected(urls)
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
            observers.append(
                nc.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: panel, queue: .main) { [weak self, weak panel] _ in
                    MainActor.assumeIsolated {
                        guard let self, let panel else { return }
                        let occluded = !panel.isVisible || !panel.occlusionState.contains(.visible)
                        if self.isPanelOccluded != occluded {
                            self.isPanelOccluded = occluded
                            self.syncGoldRimAmbientState()
                        }
                    }
                }
            )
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
        manager.applyDefaults()
        if case .conflicted = manager.status(for: .toggleIsland),
           let alt = GlobalShortcutAction.toggleIsland.suggestedAlternative {
            _ = manager.bind(alt, to: .toggleIsland)
        }
        self.shortcutManager = manager
        updateShortcutStatuses(manager.statuses)
    }

    func applyCustomShortcuts(_ custom: [GlobalShortcutAction: KeyCombination]) {
        guard let shortcutManager else { return }
        shortcutManager.resetToDefaults()
        if case .conflicted = shortcutManager.status(for: .toggleIsland),
           custom[.toggleIsland] == nil,
           let alt = GlobalShortcutAction.toggleIsland.suggestedAlternative {
            _ = shortcutManager.bind(alt, to: .toggleIsland)
        }
        for (action, combo) in custom {
            _ = shortcutManager.bind(combo, to: action)
        }
        updateShortcutStatuses(shortcutManager.statuses)
    }

    @discardableResult
    func rebindShortcut(_ combination: KeyCombination?, for action: GlobalShortcutAction) -> ShortcutBindingStatus {
        guard let shortcutManager else { return .unassigned }
        let status = shortcutManager.bind(combination, to: action)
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
        animationTimer?.invalidate()
        animationTimer = nil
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
        let pointer = NSEvent.mouseLocation
        return NSScreen.screens.first { $0.frame.contains(pointer) } ?? NSScreen.main ?? NSScreen.screens.first
    }

    private func recomputeLayout(for screen: NSScreen?, animation: Animation? = nil) {
        let nextLayout = Self.resolveLayout(
            state: context.state,
            screen: screen,
            isDragMagnetActive: context.isDragMagnetActive,
            hasLiveDormantWings: hasLiveDormantWings
        )
        if let animation {
            withAnimation(animation) {
                layout = nextLayout
            }
        } else {
            layout = nextLayout
        }
        if let screen, let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber {
            currentDisplayID = number.uint32Value
        }
        if let panel, panel.frame != nextLayout.panelFrame {
            panel.setFrame(nextLayout.panelFrame, display: false)
        }
        panel?.activeHitCanvasRect = nextLayout.islandRect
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
        hasLiveDormantWings: Bool = false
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
                hasLiveDormantWings: hasLiveDormantWings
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
            hasLiveDormantWings: hasLiveDormantWings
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
