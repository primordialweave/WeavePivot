import AppKit
import Observation
import SwiftUI

/// Lightweight recent item rendered inside the expanded Weave Island quick shelf.
public struct IslandShelfItem: Identifiable, Equatable, Sendable {
    public let id: String
    public let kind: AssetKind
    public let title: String
    public let subtitle: String

    public init(id: String, kind: AssetKind, title: String, subtitle: String) {
        self.id = id
        self.kind = kind
        self.title = title
        self.subtitle = subtitle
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
    private(set) var clipboardTotalCount: Int = 0
    private(set) var deskTotalCount: Int = 0
    private(set) var goldRimStyle: DormantGoldRimStyle = .pulseOnEvent
    private(set) var goldShimmerPhase: Double = 0
    private(set) var goldShimmerIntensity: Double = 0
    private(set) var isWeftVisible = false
    private(set) var weftHoverEnabled = true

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
    @ObservationIgnored private var goldRimTimer: Timer?
    @ObservationIgnored private var wasNearTopForGoldRim = false
    @ObservationIgnored var onWeftRevealRequested: (@MainActor (NSScreen?, Bool) -> Void)?
    @ObservationIgnored var onPointerSampledForWeft: (@MainActor (CGPoint, Bool) -> Void)?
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
        pointerSampler.start { [weak self] snapshot in
            self?.handlePointerSnapshot(snapshot)
        }
        syncGoldRimAmbientState()
    }

    func shutDown() {
        cancelAllTimers()
        dismissFloatingPouch()
        pointerSampler.stop()
        removeClickOutsideMonitor()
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
        syncGoldRimAmbientState()
    }

    func setWeftVisible(_ visible: Bool) {
        guard isWeftVisible != visible else { return }
        isWeftVisible = visible
        if !visible && context.state == .awake && !context.isDragMagnetActive {
            dispatch(.pointerLeft)
        }
        syncGoldRimAmbientState()
    }

    /// Plays a one-shot 1.2s shimmering silk sweep along the dormant gold rim (`ADR-021`, `CLP-12`).
    /// Leaves 0% idle CPU after completion when `goldRimStyle == .pulseOnEvent`.
    func triggerGoldRimPulse() {
        guard liveMonitoringEnabled,
              goldRimStyle != .hidden,
              !reduceMotion,
              context.state == .dormant,
              !isWeftVisible else {
            return
        }
        if WeaveWeftFullScreenDetector.isFrontmostAppFullScreen(on: activeScreen()) {
            return
        }
        goldRimTimer?.invalidate()
        let start = ProcessInfo.processInfo.systemUptime
        let duration: TimeInterval = 1.2
        goldShimmerPhase = 0
        goldShimmerIntensity = 0.1
        let timer = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let elapsed = ProcessInfo.processInfo.systemUptime - start
                let progress = min(1.0, max(0.0, elapsed / duration))
                self.goldShimmerPhase = progress
                self.goldShimmerIntensity = sin(progress * .pi)
                if progress >= 1.0 || self.context.state != .dormant || self.isWeftVisible {
                    self.goldRimTimer?.invalidate()
                    self.goldRimTimer = nil
                    self.goldShimmerIntensity = 0
                    self.goldShimmerPhase = 0
                    self.syncGoldRimAmbientState()
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        goldRimTimer = timer
    }

    private func syncGoldRimAmbientState() {
        let shouldRunAmbient = liveMonitoringEnabled
            && goldRimStyle == .ambientFlow
            && context.state == .dormant
            && !isWeftVisible
            && !reduceMotion
            && !ProcessInfo.processInfo.isLowPowerModeEnabled
            && !WeaveWeftFullScreenDetector.isFrontmostAppFullScreen(on: activeScreen())

        guard shouldRunAmbient else {
            goldRimTimer?.invalidate()
            goldRimTimer = nil
            goldShimmerIntensity = 0
            return
        }
        guard goldRimTimer == nil else { return }
        let start = ProcessInfo.processInfo.systemUptime
        let period: TimeInterval = 5.4
        let timer = Timer(timeInterval: 1.0 / 18.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.goldRimStyle != .ambientFlow
                    || self.context.state != .dormant
                    || self.isWeftVisible
                    || self.reduceMotion
                    || ProcessInfo.processInfo.isLowPowerModeEnabled
                    || WeaveWeftFullScreenDetector.isFrontmostAppFullScreen(on: self.activeScreen()) {
                    self.goldRimTimer?.invalidate()
                    self.goldRimTimer = nil
                    self.goldShimmerIntensity = 0
                    return
                }
                let elapsed = ProcessInfo.processInfo.systemUptime - start
                let phase = (elapsed.truncatingRemainder(dividingBy: period)) / period
                self.goldShimmerPhase = phase
                self.goldShimmerIntensity = 0.55 * sin(phase * .pi)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        goldRimTimer = timer
    }

    func openHubFromIsland() {
        dispatch(.outsideClicked)
        onOpenHub()
    }

    func openSettingsFromIsland() {
        dispatch(.outsideClicked)
        onOpenSettings()
    }

    func setMistEnabled(_ enabled: Bool) {
        guard mistEnabled != enabled else { return }
        mistEnabled = enabled
        refreshSearchHits()
    }

    /// Synchronizes active task badge count orthogonally without forcing dormant/awake expansion (SIG-07).
    func setActiveTaskCount(_ count: Int) {
        context.activeTasks = max(0, count)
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
        sourceScreenID: UInt32?
    ) {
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
        clipboardCount: Int,
        deskCount: Int
    ) {
        recentShelfItems = Array(items.prefix(3))
        shelfThumbnails = thumbnails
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
            onSearchHitExecuted(hit)
            triggerDeliberateCollect(summary: hit.displayTitle, sourcePoint: nil, sourceScreenID: nil)
        }
    }

    // MARK: - State Dispatch & Effects

    private func dispatch(_ event: IslandEvent) {
        let previousState = context.state
        let previousHoldsKey = context.holdsKey
        let previousMagnet = context.isDragMagnetActive
        let effects = IslandStateMachine.reduce(&context, event: event)

        if previousState != context.state || previousMagnet != context.isDragMagnetActive {
            let animation = transitionAnimation(from: previousState, to: context.state)
            recomputeLayout(for: activeScreen(), animation: animation)
        }
        syncPanelWindowState(previousHoldsKey: previousHoldsKey)

        for effect in effects {
            applyEffect(effect)
        }

        if previousState != context.state {
            syncGoldRimAmbientState()
        }

        if case .hoverWakeExpired = event,
           previousState == .dormant,
           context.state == .awake,
           !context.isDragMagnetActive,
           weftHoverEnabled,
           liveMonitoringEnabled {
            onWeftRevealRequested?(activeScreen(), false)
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
            startBloomAnimation()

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

        let shouldAcceptMouse = context.state != .dormant
        if panel.ignoresMouseEvents == shouldAcceptMouse {
            panel.ignoresMouseEvents = !shouldAcceptMouse
        }

        if context.holdsKey && !previousHoldsKey {
            panel.holdsKey = true
            panel.makeKeyAndOrderFront(nil)
            focusToken &+= 1
        } else if !context.holdsKey && (previousHoldsKey || panel.isKeyWindow) {
            panel.releaseKeyboard()
        }

        if liveMonitoringEnabled && context.state.isInteractive && (context.state == .compact || context.state == .expanded) {
            installClickOutsideMonitorIfNeeded()
        } else {
            removeClickOutsideMonitor()
        }

        if context.state == .dormant {
            queryText = ""
            searchSession = IslandSearchSession()
            searchHits = []
            searchSelection = 0
        }
    }

    // MARK: - Pointer & Drag Magnet Pipeline (ADR-016 / ADR-018)

    private func handlePointerSnapshot(_ snapshot: PointerSnapshot) {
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
            if insideHover != context.pointerInside {
                dispatch(insideHover ? .pointerEntered : .pointerLeft)
            }
        }

        if isWeftVisible {
            onPointerSampledForWeft?(snapshot.location, insideHover)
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
            if dragGuard.beginApproachedDrag(frontmostPID: frontPID, selfPID: selfPID) {
                setPolicyProhibited(true)
            }
            droppedInCurrentPress = false
            enteredDropInCurrentPress = false
            dispatch(.dragApproached)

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

        if let handBackPID = dragGuard.finishDrag(at: time, touchedTarget: touched) {
            scheduleHandBack(to: handBackPID)
        }
        schedulePolicyRestore()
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
        Timer.scheduledTimer(withTimeInterval: 0.05, repeats: false) { _ in
            MainActor.assumeIsolated {
                guard NSApp.isActive, let target = NSRunningApplication(processIdentifier: pid) else { return }
                NSApp.yieldActivation(to: target)
                _ = target.activate(from: NSRunningApplication.current, options: [])
            }
        }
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

    private func configurePanelCallbacks() {
        panelCallbacks.onDragEntered = { [weak self] in
            guard let self else { return false }
            self.enteredDropInCurrentPress = true
            self.dispatch(.dragHoverChanged(true))
            return true
        }
        panelCallbacks.onDragExited = { [weak self] in
            self?.dispatch(.dragHoverChanged(false))
        }
        panelCallbacks.onDragDropped = { [weak self] urls in
            guard let self, !urls.isEmpty else { return false }
            self.droppedInCurrentPress = true
            self.onFilesCollected(urls)
            let summary = "\(urls.count) \(self.text("island.result.collected"))"
            self.dispatch(.dragDropped(fileCount: urls.count, summary: summary))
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
            nc.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    let inDrag = self.dragDetector.phase == .draggingFiles || self.pendingDropEnd
                    if let target = self.dragGuard.becameActive(at: ProcessInfo.processInfo.systemUptime, dragInProgress: inDrag) {
                        self.scheduleHandBack(to: target)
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

    private func installClickOutsideMonitorIfNeeded() {
        guard clickOutsideMonitor == nil else { return }
        clickOutsideMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let point = NSEvent.mouseLocation
                if !self.layout.islandScreenRect.contains(point) {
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
        goldRimTimer?.invalidate()
        goldRimTimer = nil
        goldShimmerIntensity = 0
        goldShimmerPhase = 0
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
        let nextLayout = Self.resolveLayout(state: context.state, screen: screen)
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
    }

    private static func resolveLayout(state: IslandDisplayState, screen: NSScreen?) -> IslandLayout {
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
            if let computed = IslandLayoutEngine.layout(state: state, on: model) {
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
        return IslandLayoutEngine.layout(state: state, on: fallbackScreen)!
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
