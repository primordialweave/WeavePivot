import AppKit
import Observation
import QuartzCore
import QuickLookUI
import SwiftUI
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveFlowEngine
import WeaveDesignSystem
import WeaveMediaUI

/// Offscreen 1×1 invisible non-activating panel used as a key-window sink so visible non-activating

@MainActor
@Observable
public final class WeaveWeftHost {
    public private(set) var isRevealed = false
    public private(set) var isSearchActive = false
    public var searchQuery: String = "" {
        didSet {
            guard searchQuery != oldValue else { return }
            scrollOffset = 0
            refreshRetainedSearch(resetResults: true)
        }
    }
    public private(set) var weftSize: WeaveWeftSize = .medium
    public private(set) var layoutStyle: WeftLayoutStyle = .catenary
    public private(set) var cardStyle: WeftCardStyle = .artifact
    public private(set) var appearancePreferences: AppearancePreferences = .defaults
    public private(set) var resolvedColorScheme: ColorScheme = .light
    public private(set) var mistEnabled = false
    public internal(set) var reduceMotion = false {
        didSet {
            if reduceMotion && !oldValue {
                pendingWheelFrame?.clearImpulse()
                pendulumPhysics.resetMotion()
            }
        }
    }
    public private(set) var reduceTransparency = false
    public private(set) var hoverZoomEnabled = false
    public private(set) var hoverEnabled = true
    public private(set) var companionMode: IslandCompanionMode = .wukong
    public private(set) var companionLiveliness: IslandCompanionLiveliness = .lively
    var prefersPlainText = false
    var plainTextBundleIDs: Set<String> = []
    private(set) var accentMaterial: JadeMaterial = .amberHoney
    public private(set) var pinboards: [ClipboardPinboard] = []
    public var selectedBoardID: UUID? = nil {
        didSet {
            guard selectedBoardID != oldValue else { return }
            scrollOffset = 0
            recomputeDisplayedItems()
        }
    }

    public internal(set) var allAssets: [WeaveAsset] = []
    public internal(set) var displayedItems: [WeaveAsset] = []
    public internal(set) var fallingCards: [WeftFreeFallCardSnapshot] = []
    public internal(set) var itemsOrderGeneration: UInt64 = 0
    public internal(set) var pinnedCount: Int = 0
    public internal(set) var scrollOffset: CGFloat {
        get { scrollPosition.offset }
        set {
            pendingWheelFrame = nil
            pendulumPhysics.cancelScrollFrame()
            scrollPosition.set(newValue, spacing: WeaveWeftLayout.spacing(size: weftSize))
        }
    }
    public internal(set) var selectedIDs: Set<UUID> = []
    public internal(set) var copiedIDs: Set<UUID> = []
    public internal(set) var copiedFeedbackByID: [UUID: String] = [:]
    public internal(set) var heldAssetIDs: Set<UUID> = []
    public internal(set) var queueOrdinalByID: [UUID: Int] = [:]
    public internal(set) var hoveredAssetID: UUID?
    public internal(set) var gustToken: UInt64 = 0
    public internal(set) var searchFocusToken: UInt64 = 0
    public internal(set) var localizationGeneration: UInt64 = 0
    public internal(set) var thumbnailRevision: UInt64 = 0
    public internal(set) var hiddenFromWeftIDs: Set<UUID> = []
    public internal(set) var undoStack: [WeaveWeftUndoAction] = []
    public var editingAsset: WeaveAsset?
    public var editingDraftText: String = ""
    var isInlineEditorVisible: Bool { isRevealed && !mistEnabled && !isCheckingDraftSource && editingAsset != nil }
    var isCheckingDraftSource = false

    @ObservationIgnored var liveMonitoring = false
    @ObservationIgnored var panel: WeaveWeftPanel?
    @ObservationIgnored var freeFallPanel: WeaveWeftFreeFallPanel?
    @ObservationIgnored var freeFallHostingView: NSHostingView<WeftFreeFallStageView>?
    @ObservationIgnored let stageActivity = JadeWarmTabSlotActivity(isActive: false)
    @ObservationIgnored var dropHostView: WeaveWeftDropHostView?
    @ObservationIgnored var hasPerformedInitialPanelLayout = false
    @ObservationIgnored var pendingAppearanceUpdate: (AppearancePreferences, ColorScheme)?
    @ObservationIgnored var zoomPanel: WeaveWeftZoomPanel?
    @ObservationIgnored var activeScreenFrame: CGRect = .zero
    @ObservationIgnored var panelWidth: CGFloat = 1440
    @ObservationIgnored var cardHitRectsInWindow: [UUID: CGRect] = [:]
    @ObservationIgnored let scrollPosition = WeftScrollPosition()
    @ObservationIgnored var pendingWheelFrame: WeftWheelFrame?
    @ObservationIgnored var arrivingCardIDs: Set<UUID> = []
    @ObservationIgnored var cachedBaseFormsByID: [UUID: WeftArtifactForm] = [:]
    @ObservationIgnored var searchHitRectInWindow: CGRect = .zero
    @ObservationIgnored var hoverLeaveTimer: Timer?
    @ObservationIgnored var hoverZoomTimer: Timer?
    @ObservationIgnored var gapScrollReleaseTimer: Timer?
    @ObservationIgnored var dismissGeneration: UInt64 = 0
    @ObservationIgnored let pendulumPhysics = WeftPendulumPhysics()
    @ObservationIgnored let zoomSurfaceMotion = JadeFloatingSurfaceMotion()
    @ObservationIgnored var clickOutsideMonitor: Any?
    @ObservationIgnored var localClickOutsideMonitor: Any?
    @ObservationIgnored var scrollMonitor: Any?
    @ObservationIgnored var localScrollMonitor: Any?
    @ObservationIgnored var keyMonitor: Any?
    @ObservationIgnored var appHideObserver: NSObjectProtocol?
    @ObservationIgnored var isContextMenuOpen = false
    @ObservationIgnored var sharingSession: WeaveWeftSharingSession?
    @ObservationIgnored var sharePreparationTask: Task<Void, Never>?
    @ObservationIgnored var isDraggingCard = false
    @ObservationIgnored var isExternalDropHovered = false
    @ObservationIgnored var isGapScrollCaptureActive = false
    @ObservationIgnored var isPointerInsideIslandZone = false
    @ObservationIgnored var retainsKeyForPendingUndo = false
    @ObservationIgnored var activeCopyCount = 0
    @ObservationIgnored var draftSourceCheck: Task<Void, Never>?
    @ObservationIgnored var copiedFlashTasks: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored var lastBrushPointerX: CGFloat?
    @ObservationIgnored var lastBrushPointerUptime: TimeInterval = 0
    @ObservationIgnored var lastCardBrushUptime: [UUID: TimeInterval] = [:]
    @ObservationIgnored var onSearchRetainedAssets: (@MainActor (String, Bool) async -> [WeaveAsset])?
    @ObservationIgnored var retainedSearchTask: Task<Void, Never>?
    @ObservationIgnored var retainedSearchResults: [WeaveAsset] = []
    @ObservationIgnored var retainedSearchQuery: String?
    @ObservationIgnored var externalFileDragProbe: @MainActor () -> Bool = { false }

    var isExternalFileDragActive: Bool {
        !isDraggingCard && (isExternalDropHovered || externalFileDragProbe())
    }

    var isQuickLookPanelVisible: Bool {
        QLPreviewPanel.sharedPreviewPanelExists() && QLPreviewPanel.shared()?.isVisible == true
    }

    @ObservationIgnored let localize: (String) -> String
    @ObservationIgnored let haptics: any WeaveHapticsPerforming
    @ObservationIgnored public var onCopyAsset: (@MainActor (WeaveAsset, Bool, Bool) async -> DirectPasteOutcome)?
    @ObservationIgnored var onCopyAssetWithoutPaste: (@MainActor (WeaveAsset, Bool) async -> DirectPasteOutcome)?
    @ObservationIgnored public var onCopyText: (@MainActor (String) -> Bool)?
    @ObservationIgnored public var onCopyRawTemplate: (@MainActor (WeaveAsset) async -> DirectPasteOutcome)?
    @ObservationIgnored public var onToggleBoardMembership: (@MainActor (WeaveAsset, UUID) async -> Void)?
    @ObservationIgnored public var onTogglePin: (@MainActor (WeaveAsset) async -> Void)?
    @ObservationIgnored public var onPromoteToDesk: (@MainActor (WeaveAsset) async -> Void)?
    @ObservationIgnored public var onExtractOCR: (@MainActor (WeaveAsset) async -> String?)?
    @ObservationIgnored public var onUpdateText: (@MainActor (WeaveAsset, String) async -> Void)?
    @ObservationIgnored var isInlineEditSourceAvailable: (@MainActor (WeaveAsset) async throws -> Bool)?
    @ObservationIgnored public var onApplyTransform: (@MainActor (TextTransformKind, WeaveAsset) async -> String?)?
    @ObservationIgnored public var pluginTransformsProvider: (@MainActor (WeaveAsset) -> [PluginAssetTransformDescriptor])?
    @ObservationIgnored public var onApplyPluginTransform: (@MainActor (String, String, WeaveAsset) async -> String?)?
    @ObservationIgnored public var matchingFlowsProvider: (@MainActor ([WeaveAsset]) -> [FlowQuickRunDescriptor])?
    @ObservationIgnored public var onRunFlowForAssets: (@MainActor (UUID, [WeaveAsset]) -> Void)?
    @ObservationIgnored public var onOpenAssetsInFlowStudio: (@MainActor ([WeaveAsset]) -> Void)?
    @ObservationIgnored public var onQuickLook: (@MainActor (WeaveAsset) async -> Void)?
    @ObservationIgnored public var onOpenInHub: (@MainActor (WeaveAsset) -> Void)?
    @ObservationIgnored public var onDropExternalFiles: (@MainActor ([URL]) async -> Void)?
    @ObservationIgnored public var onHoldOnScreen: (@MainActor (WeaveAsset) async -> Void)?
    @ObservationIgnored var prepareDragItems: (@MainActor (WeaveAsset) async -> [NSPasteboardItem])?
    @ObservationIgnored var resolveManagedShareItems: (@MainActor (WeaveAsset) async -> [Any])?
    @ObservationIgnored public var thumbnailProvider: (@MainActor (UUID) -> NSImage?)?
    @ObservationIgnored public var filePathThumbnailProvider: (@MainActor (String) -> NSImage?)?
    @ObservationIgnored public var requestThumbnail: (@MainActor (WeaveAsset) -> Void)?
    @ObservationIgnored public var onVisibilityChanged: (@MainActor (Bool) -> Void)?
    @ObservationIgnored public var onBeforeReveal: (@MainActor () -> Void)?
    @ObservationIgnored var openExternalURL: @MainActor (URL) -> Void = { NSWorkspace.shared.open($0) }

    public init(
        localize: @escaping (String) -> String = { $0 },
        haptics: any WeaveHapticsPerforming = SystemHapticsPerformer()
    ) {
        self.localize = localize
        self.haptics = haptics
        refreshAccessibilityFlags()
        self.pendulumPhysics.onFreeFallCompleted = { [weak self] completedIDs in
            guard let self else { return }
            let completed = Set(completedIDs)
            self.fallingCards.removeAll { completed.contains($0.id) }
            self.syncFreeFallOverlayPanel()
        }
    }

    public func text(_ key: String) -> String {
        localize(key)
    }

    public func install(liveMonitoring: Bool) {
        self.liveMonitoring = liveMonitoring
        refreshAccessibilityFlags()
        guard liveMonitoring, panel == nil else { return }

        let rootView = AnyView(WeaveWeftView(host: self))
        let hostView = WeaveWeftDropHostView(rootView: rootView)
        hostView.onDragHoverChanged = { [weak self] hovered in
            self?.handleExternalDropHoverChanged(hovered)
        }
        hostView.onFilesDropped = { [weak self] urls in
            guard let self else { return }
            Task { @MainActor in
                await self.onDropExternalFiles?(urls)
            }
        }
        hostView.outboundDragAt = { [weak self] point in
            self?.outboundDrag(at: point)
        }
        hostView.prepareDragItems = { [weak self] assets in
            guard let self, let prepareDragItems = self.prepareDragItems else { return [] }
            var items: [NSPasteboardItem] = []
            for asset in assets {
                guard !Task.isCancelled, self.isRevealed, !self.mistEnabled else { return [] }
                let representations = await prepareDragItems(asset)
                guard !representations.isEmpty else { continue }
                items.append(contentsOf: representations)
            }
            return items
        }
        hostView.onOutboundDragChanged = { [weak self] dragging in
            self?.setDragging(dragging)
        }
        let stageView = WeaveWeftStageView(frame: .zero)
        hostView.wantsLayer = true
        hostView.autoresizingMask = [.width, .height]
        hostView.frame = stageView.bounds
        hostView.layer?.opacity = 0
        stageView.addSubview(hostView)

        let created = WeaveWeftPanel(contentView: stageView)
        created.dropHostView = hostView
        created.alphaValue = 0
        created.onScroll = { [weak self] event in
            guard let self, self.isRevealed, !self.isInlineEditorVisible else { return false }
            self.handlePanelScrollWheel(event)
            return true
        }
        created.onKeyEvent = { [weak self] event in
            self?.handleKeyEvent(event) ?? false
        }
        created.onRightClick = { [weak self] event in
            self?.handlePanelRightClick(event) ?? false
        }
        created.onEscape = { [weak self] in
            self?.handleEscape()
        }
        created.onKeyFocusLost = { [weak self] in
            guard let self,
                  self.isSearchActive,
                  !self.isDraggingCard,
                  !self.isInlineEditorVisible,
                  !self.isContextMenuOpen,
                  self.sharingSession == nil,
                  !self.isQuickLookPanelVisible,
                  !JadeMenuPresenter.shared.isVisible,
                  !self.isExternalFileDragActive else { return }
            self.dismiss()
        }

        self.dropHostView = hostView
        self.panel = created
        repositionPanel(on: screenUnderPointer())
        created.contentView?.layoutSubtreeIfNeeded()
        self.hasPerformedInitialPanelLayout = true

        if appHideObserver == nil {
            appHideObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didHideNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.clearFreeFalls()
                    self?.stageActivity.setActive(false)
                    self?.dismiss()
                    self?.panel?.orderOut(nil)
                }
            }
        }
    }

    isolated deinit {
        shutDown()
    }

    public func shutDown() {
        closeSharingPicker()
        dropHostView?.cancelDragPreparation()
        isDraggingCard = false
        cancelTimers()
        pendingWheelFrame = nil
        arrivingCardIDs.removeAll()
        clearFreeFalls()
        pendulumPhysics.reset()
        removeMonitors()
        if let appHideObserver {
            NotificationCenter.default.removeObserver(appHideObserver)
            self.appHideObserver = nil
        }
        dismissZoomPreview(immediate: true)
        JadeTooltipPresenter.shared.hideImmediate()
        stageActivity.setActive(false)
        isRevealed = false
        isSearchActive = false
        searchQuery = ""
        retainedSearchTask?.cancel()
        retainedSearchTask = nil
        retainedSearchResults = []
        retainedSearchQuery = nil
        isExternalDropHovered = false
        isGapScrollCaptureActive = false
        isPointerInsideIslandZone = false
        retainsKeyForPendingUndo = false
        resetDraftSourceCheck()
        editingAsset = nil
        editingDraftText = ""
        hoveredAssetID = nil
        selectedIDs.removeAll()
        clearWindBrushState()
        panel?.releaseKeyboard()
        panel?.orderOut(nil)
        panel?.contentView = nil
        panel = nil
        freeFallHostingView = nil
        freeFallPanel?.orderOut(nil)
        freeFallPanel?.contentView = nil
        freeFallPanel = nil
        dropHostView = nil
        hasPerformedInitialPanelLayout = false
    }

    public func applySettings(_ settings: UserSettings) {
        hoverEnabled = settings.weftHoverEnabled
        hoverZoomEnabled = settings.weftHoverZoomEnabled
        companionMode = settings.island.companionMode
        companionLiveliness = settings.island.companionLiveliness
        prefersPlainText = settings.clipboardPrefersPlainText
        plainTextBundleIDs = settings.clipboardPlainTextBundleIDs
        pinboards = settings.clipboardPinboards.sorted { lhs, rhs in
            if lhs.sortOrder != rhs.sortOrder { return lhs.sortOrder < rhs.sortOrder }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
        if let active = selectedBoardID, !pinboards.contains(where: { $0.id == active }) {
            selectedBoardID = nil
        }
        layoutStyle = settings.appearance.weftLayoutStyle
        cardStyle = settings.appearance.weftCardStyle
        appearancePreferences = settings.appearance
        reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            || settings.appearance.motionRhythm == .reduced
        if weftSize != settings.weftSize {
            weftSize = settings.weftSize
            scrollOffset = 0
            cardHitRectsInWindow.removeAll()
            if isRevealed {
                repositionPanel(on: screenUnderPointer())
            }
        }
    }

    func setAppearance(_ preferences: AppearancePreferences, colorScheme: ColorScheme) {
        if liveMonitoring && panel != nil && !isRevealed {
            pendingAppearanceUpdate = (preferences, colorScheme)
            return
        }
        pendingAppearanceUpdate = nil
        applyAppearanceNow(preferences, colorScheme: colorScheme)
    }

    private func flushPendingAppearanceIfNeeded() {
        guard let (preferences, colorScheme) = pendingAppearanceUpdate else { return }
        pendingAppearanceUpdate = nil
        applyAppearanceNow(preferences, colorScheme: colorScheme)
    }

    private func applyAppearanceNow(_ preferences: AppearancePreferences, colorScheme: ColorScheme) {
        if appearancePreferences != preferences {
            appearancePreferences = preferences
        }
        if layoutStyle != preferences.weftLayoutStyle {
            layoutStyle = preferences.weftLayoutStyle
        }
        if cardStyle != preferences.weftCardStyle {
            cardStyle = preferences.weftCardStyle
        }
        if resolvedColorScheme != colorScheme {
            resolvedColorScheme = colorScheme
        }
        let nextReduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            || preferences.motionRhythm == .reduced
        if reduceMotion != nextReduceMotion {
            reduceMotion = nextReduceMotion
        }
    }

    public func setMistEnabled(_ enabled: Bool) {
        guard mistEnabled != enabled else { return }
        let willHideEditor = enabled && isInlineEditorVisible
        if enabled {
            closeSharingPicker()
            dropHostView?.cancelDragPreparation()
            dismissZoomPreview(immediate: true)
        } else {
            verifyDraftSource()
        }
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            mistEnabled = enabled
            if enabled {
                if !searchQuery.isEmpty { searchQuery = "" }
                selectedBoardID = nil
            }
            recomputeDisplayedItems()
        }
        if willHideEditor {
            _ = panel?.makeFirstResponder(nil)
            if isSearchActive { searchFocusToken &+= 1 }
        }
        syncPanelKeyboardOwnership()
    }

    public func setHeldAssetIDs(_ ids: Set<UUID>) {
        heldAssetIDs = ids
    }

    public func setQueueOrdinals(_ ordinals: [UUID: Int]) {
        queueOrdinalByID = ordinals
    }

    public func relabel() {
        localizationGeneration &+= 1
    }

    func setAccentMaterial(_ material: JadeMaterial) {
        accentMaterial = material
    }

    public func refreshAccessibilityFlags() {
        reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            || appearancePreferences.motionRhythm == .reduced
        reduceTransparency = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
    }

    public func notifyThumbnailLoaded(_ assetID: UUID) {
        guard displayedItems.contains(where: { $0.id == assetID })
                || allAssets.contains(where: { $0.id == assetID }) else {
            return
        }
        thumbnailRevision &+= 1
    }

    public func updateAssets(_ assets: [WeaveAsset]) {
        allAssets = assets
        if let draft = editingAsset, isCheckingDraftSource || !assets.contains(where: {
            $0.id == draft.id && $0.scopes.contains(.deskResident) == draft.scopes.contains(.deskResident)
        }) {
            verifyDraftSource()
        }
        recomputeDisplayedItems()
        var requested = Set<UUID>()
        let leadingPrewarm = displayedItems.prefix(max(pinnedCount, 6))
        let trailingPrewarm = displayedItems.suffix(12)
        for item in leadingPrewarm where ThumbnailService.supportsThumbnail(for: item) && requested.insert(item.id).inserted {
            requestThumbnail?(item)
        }
        for item in trailingPrewarm where ThumbnailService.supportsThumbnail(for: item) && requested.insert(item.id).inserted {
            requestThumbnail?(item)
        }
    }

    public func triggerBreeze() {
        guard isRevealed, !reduceMotion else { return }
        gustToken &+= 1
        pendulumPhysics.applyBreeze(
            cardIDs: nearbyCards(),
            window: panel
        )
    }

    // MARK: - Reveal & Dismiss

    public func reveal(
        on screen: NSScreen? = nil,
        openSearch: Bool = false,
        ignoreFullScreenCheck: Bool = false
    ) {
        refreshAccessibilityFlags()
        flushPendingAppearanceIfNeeded()
        let targetScreen = screen ?? screenUnderPointer()
        if !ignoreFullScreenCheck && !openSearch && WeaveWeftFullScreenDetector.isFrontmostAppFullScreen(on: targetScreen) {
            return
        }

        hoverLeaveTimer?.invalidate()
        hoverLeaveTimer = nil
        dismissGeneration &+= 1

        let wasRevealed = isRevealed
        // If already revealed in passive hover mode on the same visible screen and asked to reveal passively again,
        // keep current cards, mouse acceptance, and keyboard state intact instead of resetting the panel.
        if wasRevealed && !openSearch {
            let panelReady = !liveMonitoring || (
                panel?.isVisible == true && (panel?.alphaValue ?? 0) > 0.5 && (targetScreen == nil || targetScreen?.frame == activeScreenFrame)
            )
            if panelReady {
                return
            }
        }

        onBeforeReveal?()

        if isSearchActive != openSearch { scrollOffset = 0 }
        isSearchActive = openSearch
        if !openSearch {
            searchQuery = ""
        }
        recomputeDisplayedItems()

        if liveMonitoring {
            if panel == nil { install(liveMonitoring: true) }
            repositionPanel(on: targetScreen)
            if let panel {
                let wasHiddenOnScreen = !panel.isVisible || panel.alphaValue < 0.01
                if !hasPerformedInitialPanelLayout {
                    panel.contentView?.layoutSubtreeIfNeeded()
                    hasPerformedInitialPanelLayout = true
                }
                if openSearch {
                    panel.ignoresMouseEvents = false
                    panel.holdsKey = true
                    panel.alphaValue = 1
                    panel.makeKeyAndOrderFront(nil)
                } else {
                    panel.ignoresMouseEvents = true
                    panel.holdsKey = false
                    panel.alphaValue = 1
                    if !panel.isVisible {
                        panel.orderFrontRegardless()
                    }
                }
                if !wasRevealed {
                    animateStagePresentation(revealed: true, wasHiddenOnScreen: wasHiddenOnScreen, panel: panel)
                }
            }
            installMonitorsIfNeeded()
        }

        if openSearch {
            searchFocusToken &+= 1
        }
        if !wasRevealed {
            isRevealed = true
            stageActivity.setActive(true)
            // Do not fire `gustToken &+= 1` on initial passive reveal: the container slide-down
            // already carries the cards smoothly into place in ONE motion, and adding a delayed
            // `breeze()` swing right after reveal reads visually as a double jump.
            onVisibilityChanged?(true)
        } else {
            isRevealed = true
            stageActivity.setActive(true)
        }
        if isInlineEditorVisible {
            panel?.ignoresMouseEvents = false
            syncPanelKeyboardOwnership()
        }
    }

    public func dismiss() {
        guard isRevealed else { return }
        closeSharingPicker()
        dropHostView?.cancelDragPreparation()
        guard !isDraggingCard else { return }
        cancelTimers()
        removeMonitors()
        pendingWheelFrame = nil
        arrivingCardIDs.removeAll()
        pendulumPhysics.cancelScrollFrame()
        pendulumPhysics.resetMotion()
        copiedIDs.removeAll()
        copiedFeedbackByID.removeAll()
        dismissZoomPreview()
        JadeTooltipPresenter.shared.hideImmediate()
        isSearchActive = false
        isExternalDropHovered = false
        isGapScrollCaptureActive = false
        isPointerInsideIslandZone = false
        retainsKeyForPendingUndo = false
        retainedSearchTask?.cancel()
        retainedSearchTask = nil
        retainedSearchResults = []
        retainedSearchQuery = nil
        searchQuery = ""
        if !mistEnabled {
            resetDraftSourceCheck()
            editingAsset = nil
            editingDraftText = ""
        }
        selectedIDs.removeAll()
        hoveredAssetID = nil
        searchHitRectInWindow = .zero
        dismissGeneration &+= 1
        let expectedGeneration = dismissGeneration
        isRevealed = false
        stageActivity.setActive(false)

        if let panel {
            panel.releaseKeyboard()
            panel.ignoresMouseEvents = true
            animateStagePresentation(
                revealed: false,
                wasHiddenOnScreen: false,
                panel: panel
            ) { [weak self] in
                MainActor.assumeIsolated {
                    guard let self,
                          !self.isRevealed,
                          self.dismissGeneration == expectedGeneration else { return }
                    self.scrollOffset = 0
                    // Keep the panel warm at `alphaValue = 0` (`ignoresMouseEvents = true`) instead of
                    // `orderOut(nil)` so its Metal backing store and `.drawingGroup()` card textures stay
                    // resident across hover reveals (zero 8.5 MB re-rasterization stall on re-entry).
                    panel.alphaValue = 0
                }
            }
        } else {
            scrollOffset = 0
        }
        onVisibilityChanged?(false)
    }

    /// Pure CoreAnimation GPU slide + fade on `dropHostView.layer` with C¹ `presentation()` retargeting.
    /// Zero SwiftUI body evaluations and zero Canvas redraws during reveal/dismiss.
    private func animateStagePresentation(
        revealed: Bool,
        wasHiddenOnScreen: Bool,
        panel: WeaveWeftPanel,
        completion: (@Sendable () -> Void)? = nil
    ) {
        guard let layer = dropHostView?.layer else {
            completion?()
            return
        }
        let hiddenY: CGFloat = -(max(220, panel.frame.height) + 16)
        let rhythm = appearancePreferences.motionRhythm
        let durationScale = rhythm.durationScale
        let isAnimated = !reduceMotion && durationScale > 0
        let targetY: CGFloat = (revealed || reduceMotion) ? 0 : hiddenY
        let targetOpacity: Float = revealed ? 1 : 0

        let fromY: CGFloat
        let fromOpacity: Float
        if revealed && wasHiddenOnScreen {
            fromY = reduceMotion ? 0 : hiddenY
            fromOpacity = 0
        } else {
            fromY = (layer.presentation()?.value(forKeyPath: "transform.translation.y") as? CGFloat)
                ?? (layer.value(forKeyPath: "transform.translation.y") as? CGFloat)
                ?? (revealed ? hiddenY : 0)
            fromOpacity = layer.presentation()?.opacity ?? layer.opacity
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.removeAnimation(forKey: "weft.stage.translateY")
        layer.removeAnimation(forKey: "weft.stage.opacity")
        layer.setValue(targetY, forKeyPath: "transform.translation.y")
        layer.opacity = targetOpacity
        CATransaction.commit()

        guard isAnimated || reduceMotion else {
            completion?()
            return
        }

        CATransaction.begin()
        if let completion {
            CATransaction.setCompletionBlock {
                completion()
            }
        }

        if isAnimated {
            let slide = CASpringAnimation(
                perceptualDuration: (revealed ? 0.34 : 0.24) * durationScale,
                bounce: revealed ? 0.08 : 0.0
            )
            slide.keyPath = "transform.translation.y"
            slide.fromValue = fromY
            slide.toValue = targetY
            slide.duration = slide.settlingDuration
            layer.add(slide, forKey: "weft.stage.translateY")

            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = fromOpacity
            fade.toValue = targetOpacity
            fade.duration = (revealed ? 0.14 : 0.18) * durationScale
            fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
            layer.add(fade, forKey: "weft.stage.opacity")
        } else {
            // Reduce Motion: opacity-only linear dissolve, zero vertical motion.
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = fromOpacity
            fade.toValue = targetOpacity
            fade.duration = revealed ? 0.12 : 0.10
            fade.timingFunction = CAMediaTimingFunction(name: .linear)
            layer.add(fade, forKey: "weft.stage.opacity")
        }

        CATransaction.commit()
    }

    public func toggleSearchMode() {
        if !isRevealed {
            reveal(openSearch: true, ignoreFullScreenCheck: true)
            return
        }
        isSearchActive.toggle()
        scrollOffset = 0
        recomputeDisplayedItems()
        repositionPanel(on: screenUnderPointer())
        if isSearchActive {
            panel?.ignoresMouseEvents = false
            panel?.holdsKey = true
            panel?.makeKeyAndOrderFront(nil)
            searchFocusToken &+= 1
        } else {
            searchQuery = ""
            panel?.releaseKeyboard()
        }
    }

    public func handleEscape() {
        if sharingSession != nil || sharePreparationTask != nil {
            closeSharingPicker()
            syncPanelKeyboardOwnership()
            return
        }
        if dropHostView?.cancelDragPreparation() == true { return }
        guard !isDraggingCard else { return }
        if isInlineEditorVisible {
            cancelInlineEdit()
            return
        }
        if !selectedIDs.isEmpty {
            selectedIDs.removeAll()
            syncPanelKeyboardOwnership()
            return
        }
        if isSearchActive && !searchQuery.isEmpty {
            searchQuery = ""
            return
        }
        dismiss()
    }

    /// Computes the full-height click-through overlay frame spanning from the Golden Weft panel's
    /// top edge down to the bottom edge of the active display so detached cards fall cleanly all the
    /// way to the bottom of the screen.
    func resolveFreeFallStageFrame() -> CGRect {
        let screenFrame: CGRect
        if !activeScreenFrame.isEmpty {
            screenFrame = activeScreenFrame
        } else if let panel, let screen = panel.screen ?? screenUnderPointer() {
            screenFrame = screen.frame
        } else {
            screenFrame = CGRect(x: 0, y: 0, width: max(1, panelWidth), height: 900)
        }
        if let panel, !panel.frame.isEmpty {
            let topY = panel.frame.maxY
            let height = max(panel.frame.height, topY - screenFrame.minY)
            return CGRect(x: panel.frame.minX, y: topY - height, width: panel.frame.width, height: height)
        }
        return screenFrame
    }

    @discardableResult
    func ensureFreeFallPanel(frame: CGRect? = nil) -> WeaveWeftFreeFallPanel? {
        guard liveMonitoring, panel != nil else { return nil }
        let targetFrame = frame ?? resolveFreeFallStageFrame()
        let overlay: WeaveWeftFreeFallPanel
        if let existing = freeFallPanel {
            overlay = existing
        } else {
            let created = WeaveWeftFreeFallPanel()
            freeFallPanel = created
            overlay = created
        }
        if overlay.frame != targetFrame {
            overlay.setFrame(targetFrame, display: false)
        }
        if freeFallHostingView == nil {
            let hosting = NSHostingView(rootView: WeftFreeFallStageView(host: self))
            hosting.autoresizingMask = [.width, .height]
            hosting.frame = NSRect(origin: .zero, size: targetFrame.size)
            overlay.contentView = hosting
            freeFallHostingView = hosting
        }
        return overlay
    }

    func syncFreeFallOverlayPanel() {
        if fallingCards.isEmpty {
            freeFallHostingView = nil
            if let overlay = freeFallPanel {
                overlay.orderOut(nil)
                overlay.contentView = NSView(frame: .zero)
            }
            return
        }
        guard let overlay = ensureFreeFallPanel() else { return }
        overlay.contentView?.layoutSubtreeIfNeeded()
        overlay.orderFrontRegardless()
        overlay.displayIfNeeded()
    }

    func clearFreeFalls() {
        let ids = Set(fallingCards.map(\.id))
        fallingCards.removeAll()
        if !ids.isEmpty {
            pendulumPhysics.cancelFreeFalls(ids: ids)
        }
        syncFreeFallOverlayPanel()
    }

}
