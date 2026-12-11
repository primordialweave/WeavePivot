import AppKit
import Observation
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
    public private(set) var reduceMotion = false {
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
    @ObservationIgnored var dropHostView: WeaveWeftDropHostView?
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
    @ObservationIgnored var dismissGeneration: UInt64 = 0
    @ObservationIgnored let pendulumPhysics = WeftPendulumPhysics()
    @ObservationIgnored let zoomSurfaceMotion = JadeFloatingSurfaceMotion()
    @ObservationIgnored var clickOutsideMonitor: Any?
    @ObservationIgnored var localClickOutsideMonitor: Any?
    @ObservationIgnored var keyMonitor: Any?
    @ObservationIgnored var appHideObserver: NSObjectProtocol?
    @ObservationIgnored var isContextMenuOpen = false
    @ObservationIgnored var sharingSession: WeaveWeftSharingSession?
    @ObservationIgnored var sharePreparationTask: Task<Void, Never>?
    @ObservationIgnored var isDraggingCard = false
    @ObservationIgnored var isExternalDropHovered = false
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
        let created = WeaveWeftPanel(contentView: hostView)
        created.onScroll = { [weak self] event in
            guard let self, self.isRevealed, !self.isInlineEditorVisible else { return false }
            self.handleScrollWheel(event)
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

        if appHideObserver == nil {
            appHideObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didHideNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.dismiss()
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
        pendulumPhysics.reset()
        removeMonitors()
        if let appHideObserver {
            NotificationCenter.default.removeObserver(appHideObserver)
            self.appHideObserver = nil
        }
        dismissZoomPreview(immediate: true)
        JadeTooltipPresenter.shared.hideImmediate()
        isRevealed = false
        isSearchActive = false
        searchQuery = ""
        retainedSearchTask?.cancel()
        retainedSearchTask = nil
        retainedSearchResults = []
        retainedSearchQuery = nil
        isExternalDropHovered = false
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
        dropHostView = nil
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
        appearancePreferences = preferences
        layoutStyle = preferences.weftLayoutStyle
        cardStyle = preferences.weftCardStyle
        resolvedColorScheme = colorScheme
        reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            || preferences.motionRhythm == .reduced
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
                panel?.isVisible == true && (targetScreen == nil || targetScreen?.frame == activeScreenFrame)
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
                // Force a layout pass at the collapsed `isRevealed == false` state BEFORE ordering the
                // panel on screen and flipping `isRevealed = true`, so SwiftUI animates smoothly from
                // off-top (`y = -(geo.size.height + 16)`) to `0` once instead of jumping on first frame.
                if !wasRevealed {
                    panel.contentView?.layoutSubtreeIfNeeded()
                }
                if openSearch {
                    panel.ignoresMouseEvents = false
                    panel.holdsKey = true
                    panel.makeKeyAndOrderFront(nil)
                } else {
                    panel.ignoresMouseEvents = true
                    panel.holdsKey = false
                    panel.orderFrontRegardless()
                }
            }
            installMonitorsIfNeeded()
        }

        if openSearch {
            searchFocusToken &+= 1
        }
        if !wasRevealed {
            let revealAnimation = JadeMotion.resolve(
                JadeMotion.weftReveal,
                reduceMotion: reduceMotion,
                rhythm: appearancePreferences.motionRhythm
            )
            if let revealAnimation {
                withAnimation(revealAnimation) {
                    isRevealed = true
                }
            } else {
                isRevealed = true
            }
            // Do not fire `gustToken &+= 1` on initial passive reveal: the container slide-down
            // already carries the cards smoothly into place in ONE motion, and adding a delayed
            // `breeze()` swing right after reveal reads visually as a double jump.
            onVisibilityChanged?(true)
        } else {
            isRevealed = true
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
        pendingWheelFrame = nil
        arrivingCardIDs.removeAll()
        pendulumPhysics.reset()
        copiedIDs.removeAll()
        copiedFeedbackByID.removeAll()
        dismissZoomPreview()
        JadeTooltipPresenter.shared.hideImmediate()
        removeMonitors()
        isSearchActive = false
        isExternalDropHovered = false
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

        if let panel {
            panel.releaseKeyboard()
            panel.ignoresMouseEvents = true
            let panelRef = panel
            if let dismissAnimation = JadeMotion.resolve(
                JadeMotion.weftDismiss,
                reduceMotion: reduceMotion,
                rhythm: appearancePreferences.motionRhythm
            ) {
                withAnimation(dismissAnimation, completionCriteria: .logicallyComplete) {
                    isRevealed = false
                } completion: { [weak self] in
                    MainActor.assumeIsolated {
                        guard let self,
                              !self.isRevealed,
                              self.dismissGeneration == expectedGeneration else { return }
                        self.scrollOffset = 0
                        panelRef.orderOut(nil)
                    }
                }
            } else {
                isRevealed = false
                scrollOffset = 0
                panelRef.orderOut(nil)
            }
        } else {
            isRevealed = false
            scrollOffset = 0
        }
        onVisibilityChanged?(false)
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

}
