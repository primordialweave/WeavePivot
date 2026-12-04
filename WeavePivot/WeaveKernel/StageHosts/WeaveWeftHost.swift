import AppKit
import Observation
import QuickLookUI
import SwiftUI

/// Offscreen 1×1 invisible non-activating panel used as a key-window sink so visible non-activating
/// panels (`WeaveWeftPanel` / `IslandPanel`) can cleanly relinquish `NSApp.keyWindow` without ever
/// calling `orderOut(nil); orderFrontRegardless()` (which flashes the visible window and tears down
/// AppKit tracking areas) and without calling `resignKey()` directly.
@MainActor
final class NonActivatingKeyReleaseSink {
    static let shared = NonActivatingKeyReleaseSink()

    private final class SinkPanel: NSPanel {
        override var canBecomeKey: Bool { true }
        override var canBecomeMain: Bool { false }
        override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
            frameRect
        }
    }

    private var isReleasing = false

    private lazy var sink: SinkPanel = {
        let panel = SinkPanel(
            contentRect: NSRect(x: -10_000, y: -10_000, width: 1, height: 1),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.alphaValue = 0
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        return panel
    }()

    private init() {}

    func releaseKey(from panel: NSPanel) {
        guard !isReleasing, panel.isKeyWindow else { return }
        isReleasing = true
        defer { isReleasing = false }
        if NSApp.isActive,
           let mainWindow = NSApp.mainWindow,
           mainWindow !== panel,
           mainWindow.isVisible,
           mainWindow.isOnActiveSpace,
           !mainWindow.isMiniaturized,
           mainWindow.canBecomeKey {
            mainWindow.makeKey()
            return
        }
        // Transfer key momentarily to an offscreen 1×1 invisible non-activating panel and immediately
        // order it out: AppKit resets `NSApp.keyWindow = nil` cleanly while `panel` stays continuously
        // ordered on screen with zero visual flicker and zero tracking-area teardown.
        sink.orderFrontRegardless()
        sink.makeKey()
        sink.orderOut(nil)
    }
}

/// Transparent full-width top-edge panel hosting the Golden Weft (`金纬`, `ADR-021`, `CLP-13`..`CLP-16`).
/// Non-activating panel that receives key events only while the host requests keyboard ownership.
@MainActor
final class WeaveWeftPanel: NSPanel {
    var holdsKey = false
    var onScroll: ((NSEvent) -> Void)?
    var onKeyEvent: ((NSEvent) -> Bool)?
    var onRightClick: ((NSEvent) -> Bool)?
    var onEscape: (() -> Void)?
    var onKeyFocusLost: (() -> Void)?

    override var canBecomeKey: Bool { holdsKey }
    override var canBecomeMain: Bool { false }

    init(contentView: NSView) {
        super.init(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        isMovable = false
        isMovableByWindowBackground = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        acceptsMouseMovedEvents = true
        ignoresMouseEvents = true
        self.contentView = contentView
    }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .scrollWheel, let onScroll {
            onScroll(event)
            return
        }
        if event.type == .rightMouseDown || (event.type == .leftMouseDown && event.modifierFlags.contains(.control)) {
            if onRightClick?(event) == true {
                return
            }
        }
        super.sendEvent(event)
    }

    override func keyDown(with event: NSEvent) {
        if routeKeyEvent(event) { return }
        super.keyDown(with: event)
    }

    override func cancelOperation(_ sender: Any?) {
        guard shouldRouteKeyEvent(in: self, characters: nil, modifiers: []) else { return }
        onEscape?()
    }

    func routeKeyEvent(_ event: NSEvent) -> Bool {
        guard shouldRouteKeyEvent(
            in: event.window,
            characters: event.charactersIgnoringModifiers,
            modifiers: event.modifierFlags
        ) else { return false }
        return onKeyEvent?(event) == true
    }

    func shouldRouteKeyEvent(in window: NSWindow?, characters: String?, modifiers: NSEvent.ModifierFlags) -> Bool {
        guard window === self else { return false }
        if let textView = firstResponder as? NSTextView {
            if textView.hasMarkedText() { return false }
            if modifiers.contains(.command), let character = characters?.lowercased(),
               character == "z" || character == "c" {
                return false
            }
        }
        return true
    }

    override func resignKey() {
        super.resignKey()
        if holdsKey {
            onKeyFocusLost?()
        }
    }

    func releaseKeyboard() {
        holdsKey = false
        if isKeyWindow {
            NonActivatingKeyReleaseSink.shared.releaseKey(from: self)
        }
    }

    nonisolated override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool {
        MainActor.assumeIsolated {
            holdsKey || isVisible
        }
    }

    nonisolated override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        MainActor.assumeIsolated {
            guard let sharedPanel = QLPreviewPanel.shared() else { return }
            (ClipboardQuickLookController.activeController ?? .shared).beginControl(for: sharedPanel)
        }
    }

    nonisolated override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        MainActor.assumeIsolated {
            guard let sharedPanel = QLPreviewPanel.shared() else { return }
            (ClipboardQuickLookController.activeController ?? .shared).endControl(for: sharedPanel)
        }
    }
}

/// First-mouse hosting view so single/right clicks on Golden Weft cards work immediately without activating the app.
@MainActor
private final class WeaveWeftFirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Drop-accepting root NSView hosting `WeaveWeftView` so Finder files can be dropped onto the Golden Weft (`CLP-15`).
@MainActor
private final class WeaveWeftDropHostView: NSView {
    private let hostingView: WeaveWeftFirstMouseHostingView<AnyView>
    var onFilesDropped: (([URL]) -> Void)?
    var onDragHoverChanged: ((Bool) -> Void)?

    init(rootView: AnyView) {
        self.hostingView = WeaveWeftFirstMouseHostingView(rootView: rootView)
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor

        hostingView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(hostingView)
        NSLayoutConstraint.activate([
            hostingView.leadingAnchor.constraint(equalTo: leadingAnchor),
            hostingView.trailingAnchor.constraint(equalTo: trailingAnchor),
            hostingView.topAnchor.constraint(equalTo: topAnchor),
            hostingView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
        registerForDraggedTypes([.fileURL])
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        guard sender.draggingSource == nil,
              sender.draggingPasteboard.types?.contains(.fileURL) == true else {
            return []
        }
        onDragHoverChanged?(true)
        return .copy
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        guard sender.draggingSource == nil,
              sender.draggingPasteboard.types?.contains(.fileURL) == true else {
            return []
        }
        return .copy
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        onDragHoverChanged?(false)
    }

    override func draggingEnded(_ sender: any NSDraggingInfo) {
        onDragHoverChanged?(false)
    }

    override func prepareForDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        sender.draggingSource == nil
            && sender.draggingPasteboard.types?.contains(.fileURL) == true
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        defer { onDragHoverChanged?(false) }
        guard sender.draggingSource == nil else { return false }
        guard let urls = sender.draggingPasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL], !urls.isEmpty else {
            return false
        }
        onFilesDropped?(urls)
        return true
    }
}

/// Optional centered hover-zoom floating preview panel (`CLP-15`).
@MainActor
private final class WeaveWeftZoomPanel: NSPanel {
    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 300),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 2)
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Stage coordinator for WeavePivot's Golden Weft (`金纬`, `ADR-021`, `CLP-13`..`CLP-17`).
/// Strictly decoupled from feature plugins through callback injection wired in `ApplicationController`.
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
    public private(set) var reduceMotion = false
    public private(set) var reduceTransparency = false
    public private(set) var hoverZoomEnabled = false
    public private(set) var hoverEnabled = true
    private var prefersPlainText = false
    private var plainTextBundleIDs: Set<String> = []
    private(set) var accentMaterial: JadeMaterial = .imperialEmerald
    public private(set) var pinboards: [ClipboardPinboard] = []
    public var selectedBoardID: UUID? = nil {
        didSet {
            guard selectedBoardID != oldValue else { return }
            scrollOffset = 0
            recomputeDisplayedItems()
        }
    }

    public private(set) var allAssets: [WeaveAsset] = []
    public private(set) var displayedItems: [WeaveAsset] = []
    public private(set) var pinnedCount: Int = 0
    public private(set) var scrollOffset: CGFloat = 0
    public private(set) var selectedIDs: Set<UUID> = []
    public private(set) var copiedIDs: Set<UUID> = []
    public private(set) var copiedFeedbackByID: [UUID: String] = [:]
    public private(set) var heldAssetIDs: Set<UUID> = []
    public private(set) var queueOrdinalByID: [UUID: Int] = [:]
    public private(set) var hoveredAssetID: UUID?
    public private(set) var gustToken: UInt64 = 0
    public private(set) var searchFocusToken: UInt64 = 0
    public private(set) var localizationGeneration: UInt64 = 0
    public private(set) var thumbnailRevision: UInt64 = 0
    public private(set) var hiddenFromWeftIDs: Set<UUID> = []
    public private(set) var undoStack: [WeaveWeftUndoAction] = []
    public var editingAsset: WeaveAsset?
    public var editingDraftText: String = ""
    var isInlineEditorVisible: Bool { isRevealed && !mistEnabled && !isCheckingDraftSource && editingAsset != nil }
    private var isCheckingDraftSource = false

    @ObservationIgnored private var liveMonitoring = false
    @ObservationIgnored private var panel: WeaveWeftPanel?
    @ObservationIgnored private var dropHostView: WeaveWeftDropHostView?
    @ObservationIgnored private var zoomPanel: WeaveWeftZoomPanel?
    @ObservationIgnored private var activeScreenFrame: CGRect = .zero
    @ObservationIgnored private var panelWidth: CGFloat = 1440
    @ObservationIgnored private var cardHitRectsInWindow: [UUID: CGRect] = [:]
    @ObservationIgnored private var searchHitRectInWindow: CGRect = .zero
    @ObservationIgnored private var hoverLeaveTimer: Timer?
    @ObservationIgnored private var hoverZoomTimer: Timer?
    @ObservationIgnored private var dismissOrderOutWorkItem: DispatchWorkItem?
    @ObservationIgnored private var dismissGeneration: UInt64 = 0
    @ObservationIgnored private var clickOutsideMonitor: Any?
    @ObservationIgnored private var localClickOutsideMonitor: Any?
    @ObservationIgnored private var keyMonitor: Any?
    @ObservationIgnored private var appHideObserver: NSObjectProtocol?
    @ObservationIgnored private var isContextMenuOpen = false
    @ObservationIgnored private var isDraggingCard = false
    @ObservationIgnored private var isExternalDropHovered = false
    @ObservationIgnored private var retainsKeyForPendingUndo = false
    @ObservationIgnored private var activeCopyCount = 0
    @ObservationIgnored private var draftSourceCheck: Task<Void, Never>?
    @ObservationIgnored private var copiedFlashTasks: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored var onSearchRetainedAssets: (@MainActor (String, Bool) async -> [WeaveAsset])?
    @ObservationIgnored private var retainedSearchTask: Task<Void, Never>?
    @ObservationIgnored private var retainedSearchResults: [WeaveAsset] = []
    @ObservationIgnored private var retainedSearchQuery: String?
    @MainActor
    private enum DragPasteboardProbeCache {
        private static let dragPasteboard = NSPasteboard(name: .drag)
        private static var lastChangeCount: Int?
        private static var lastHasFileURL = false

        static func hasFileURL() -> Bool {
            let count = dragPasteboard.changeCount
            if lastChangeCount == count {
                return lastHasFileURL
            }
            let hasFile = dragPasteboard.types?.contains(.fileURL) == true
            lastChangeCount = count
            lastHasFileURL = hasFile
            return hasFile
        }
    }

    @ObservationIgnored var externalFileDragProbe: @MainActor () -> Bool = {
        (NSEvent.pressedMouseButtons & 1) != 0 && DragPasteboardProbeCache.hasFileURL()
    }

    private var isExternalFileDragActive: Bool {
        !isDraggingCard && (isExternalDropHovered || externalFileDragProbe())
    }

    private var isQuickLookPanelVisible: Bool {
        QLPreviewPanel.sharedPreviewPanelExists() && QLPreviewPanel.shared()?.isVisible == true
    }

    @ObservationIgnored private let localize: (String) -> String
    @ObservationIgnored private let haptics: any WeaveHapticsPerforming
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
    @ObservationIgnored public var makeDragProvider: (@MainActor (WeaveAsset) -> NSItemProvider)?
    @ObservationIgnored public var thumbnailProvider: (@MainActor (UUID) -> NSImage?)?
    @ObservationIgnored public var requestThumbnail: (@MainActor (WeaveAsset) -> Void)?
    @ObservationIgnored public var onVisibilityChanged: (@MainActor (Bool) -> Void)?
    @ObservationIgnored public var onBeforeReveal: (@MainActor () -> Void)?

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
        let created = WeaveWeftPanel(contentView: hostView)
        created.onScroll = { [weak self] event in
            self?.handleScrollWheel(event)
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
                  !self.isInlineEditorVisible,
                  !self.isContextMenuOpen,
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

    public func shutDown() {
        cancelTimers()
        removeMonitors()
        if let appHideObserver {
            NotificationCenter.default.removeObserver(appHideObserver)
            self.appHideObserver = nil
        }
        dismissZoomPreview()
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
        panel?.releaseKeyboard()
        panel?.orderOut(nil)
        panel?.contentView = nil
        panel = nil
        dropHostView = nil
    }

    public func applySettings(_ settings: UserSettings) {
        hoverEnabled = settings.weftHoverEnabled
        hoverZoomEnabled = settings.weftHoverZoomEnabled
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
            dismissZoomPreview()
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
        dismissOrderOutWorkItem?.cancel()
        dismissOrderOutWorkItem = nil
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
            isRevealed = true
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
        cancelTimers()
        copiedIDs.removeAll()
        copiedFeedbackByID.removeAll()
        dismissZoomPreview()
        JadeTooltipPresenter.shared.hideImmediate()
        removeMonitors()
        isRevealed = false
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
        scrollOffset = 0
        searchHitRectInWindow = .zero
        dismissGeneration &+= 1
        let expectedGeneration = dismissGeneration

        if let panel {
            panel.releaseKeyboard()
            panel.ignoresMouseEvents = true
            let panelRef = panel
            let work = DispatchWorkItem { [weak self] in
                guard let self,
                      !self.isRevealed,
                      self.dismissGeneration == expectedGeneration else { return }
                panelRef.orderOut(nil)
            }
            dismissOrderOutWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + (reduceMotion ? 0.02 : 0.24), execute: work)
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

    // MARK: - Pointer & Hit-Test Pass-Through (`CLP-13`)

    public func handlePointerSample(location: CGPoint, insideIslandZone: Bool) {
        guard isRevealed, liveMonitoring, let panel else { return }
        if isQuickLookPanelVisible {
            hoverLeaveTimer?.invalidate()
            hoverLeaveTimer = nil
            let inWindow = CGPoint(x: location.x - panel.frame.minX, y: panel.frame.maxY - location.y)
            let overCard = resolvedCardHit(atWindowPoint: inWindow) != nil
            let overSearch = isSearchActive && !searchHitRectInWindow.isEmpty && searchHitRectInWindow.contains(inWindow)
            panel.ignoresMouseEvents = !(overCard || overSearch)
            return
        }
        if isInlineEditorVisible || isContextMenuOpen || JadeMenuPresenter.shared.isVisible || isDraggingCard {
            panel.ignoresMouseEvents = false
            hoverLeaveTimer?.invalidate()
            hoverLeaveTimer = nil
            return
        }

        let inWindow = CGPoint(x: location.x - panel.frame.minX, y: panel.frame.maxY - location.y)
        let hitCardEntry = resolvedCardHit(atWindowPoint: inWindow)
        let overCard = hitCardEntry != nil
        let overSearch = isSearchActive && !searchHitRectInWindow.isEmpty && searchHitRectInWindow.contains(inWindow)
        let externalFileDrag = isExternalFileDragActive
        let nearDropZone = externalFileDrag && panel.frame.insetBy(dx: -16, dy: -28).contains(location)
        let shouldAcceptMouse = overCard || overSearch || nearDropZone || isExternalDropHovered

        if panel.ignoresMouseEvents == shouldAcceptMouse {
            panel.ignoresMouseEvents = !shouldAcceptMouse
        }

        // Keep hoveredAssetID & non-activating key ownership synchronized even when pointer enters via polling
        // before SwiftUI's NSTrackingArea delivers `.onHover`, so passive hover `Space` / `⌫` works (`MT-17`).
        if let matchedID = hitCardEntry?.key {
            if retainsKeyForPendingUndo {
                retainsKeyForPendingUndo = false
            }
            if hoveredAssetID != matchedID {
                hoveredAssetID = matchedID
                dismissZoomPreview()
                if hoverZoomEnabled && !mistEnabled,
                   let asset = displayedItems.first(where: { $0.id == matchedID }) {
                    scheduleZoomPreview(for: asset)
                }
                syncPanelKeyboardOwnership()
            }
        } else if !overCard, hoveredAssetID != nil {
            hoveredAssetID = nil
            dismissZoomPreview()
            syncPanelKeyboardOwnership()
        }

        let keepAliveMinY = WeaveWeftHost.keepAliveMinScreenY(
            panelFrame: panel.frame,
            cardHitRectsInWindow: cardHitRectsInWindow,
            weftSize: weftSize,
            isEmpty: displayedItems.isEmpty
        )
        let topBandKeepAlive = location.y >= keepAliveMinY
            && location.y <= activeScreenFrame.maxY + 2
            && location.x >= panel.frame.minX - 8
            && location.x <= panel.frame.maxX + 8
        let keepOpen = insideIslandZone
            || overCard
            || overSearch
            || isSearchActive
            || !selectedIDs.isEmpty
            || topBandKeepAlive
            || externalFileDrag

        if !keepOpen && retainsKeyForPendingUndo {
            retainsKeyForPendingUndo = false
            syncPanelKeyboardOwnership()
        }

        if keepOpen {
            hoverLeaveTimer?.invalidate()
            hoverLeaveTimer = nil
        } else if hoverLeaveTimer == nil {
            hoverLeaveTimer = Timer(timeInterval: 0.16, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.dismiss()
                }
            }
            if let hoverLeaveTimer {
                RunLoop.main.add(hoverLeaveTimer, forMode: .common)
            }
        }
    }

    private func handleExternalDropHoverChanged(_ hovered: Bool) {
        isExternalDropHovered = hovered
        if hovered {
            hoverLeaveTimer?.invalidate()
            hoverLeaveTimer = nil
            panel?.ignoresMouseEvents = false
        }
    }

    /// Computes the minimum screen-Y keep-alive threshold tightly hugging the lowest visible card
    /// (+12 pt exit buffer) rather than the full 208+ pt panel bottom, ignoring transient off-top/collapsed
    /// hit rects (`<= 40 pt`) during the first frame of reveal.
    static func keepAliveMinScreenY(
        panelFrame: CGRect,
        cardHitRectsInWindow: [UUID: CGRect],
        weftSize: WeaveWeftSize,
        isEmpty: Bool = false
    ) -> CGFloat {
        let lowestCardBottomInWindow: CGFloat = {
            if isEmpty {
                return WeaveWeftLayout.ropeTop
                    + WeaveWeftLayout.sag(width: panelFrame.width)
                    + 58
            }
            if let maxCardY = cardHitRectsInWindow.values.map(\.maxY).filter({ $0 > 40 }).max() {
                return maxCardY
            }
            return WeaveWeftLayout.ropeTop
                + WeaveWeftLayout.sag(width: panelFrame.width)
                + WeaveWeftLayout.photoMaxHeight(size: weftSize)
                + WeaveWeftLayout.cardFrameInset * 2
                + 18
        }()
        return panelFrame.maxY - (lowestCardBottomInWindow + 12)
    }

    private func resolvedCardHit(atWindowPoint inWindow: CGPoint) -> (key: UUID, value: CGRect)? {
        // Apply asymmetric exit hysteresis matching `.scaleEffect(1.035, anchor: .top)` overhang
        // (top 0 pt, left/right 3 pt, bottom 4 pt) ONLY for the already-hovered card,
        // while keeping entry strict at 0 pt so transparent regions stay 100% click-through (`MT-15`).
        if let currentID = hoveredAssetID,
           let currentRect = cardHitRectsInWindow[currentID],
           expandedHoverExitRect(for: currentRect).contains(inWindow) {
            return (key: currentID, value: currentRect)
        }
        return cardHitRectsInWindow.first { $0.value.contains(inWindow) }
    }

    private func expandedHoverExitRect(for rect: CGRect) -> CGRect {
        CGRect(
            x: rect.minX - 3,
            y: rect.minY,
            width: rect.width + 6,
            height: rect.height + 4
        )
    }

    public func updateCardHitRects(_ rects: [UUID: CGRect]) {
        cardHitRectsInWindow = rects
    }

    public func updateSearchHitRect(_ rect: CGRect) {
        searchHitRectInWindow = rect
    }

    // MARK: - Card Gestures & Actions (`CLP-15`, `CLP-16`, `CLP-17`)

    public func handleCardClick(_ asset: WeaveAsset, shiftHeld: Bool) {
        if shiftHeld {
            if selectedIDs.contains(asset.id) {
                selectedIDs.remove(asset.id)
            } else {
                selectedIDs.insert(asset.id)
            }
            syncPanelKeyboardOwnership()
            return
        }
        if !selectedIDs.isEmpty {
            selectedIDs.removeAll()
            syncPanelKeyboardOwnership()
        }
        triggerCopy(for: asset, autoDismiss: isSearchActive)
    }

    public func handleCardPlainTextCopy(_ asset: WeaveAsset) {
        triggerCopy(for: asset, plainTextOnly: true, autoDismiss: isSearchActive)
    }

    public func handleCardDoubleClick(_ asset: WeaveAsset) {
        guard !mistEnabled else { return }
        switch asset.kind {
        case .link:
            if let raw = asset.readableText?.trimmingCharacters(in: .whitespacesAndNewlines),
               let url = URL(string: raw),
               let scheme = url.scheme?.lowercased(),
               scheme == "http" || scheme == "https" {
                NSWorkspace.shared.open(url)
                dismiss()
                return
            }
        case .file:
            if case .externalReference(let bookmark, let path) = asset.payloadLocation,
               let url = ClipboardDragProviderFactory.resolveExternalURL(bookmarkData: bookmark, lastKnownPath: path) {
                NSWorkspace.shared.activateFileViewerSelecting([url])
                dismiss()
                return
            }
        case .image:
            requestQuickLook(for: asset)
            return
        case .text:
            break
        }
        onOpenInHub?(asset)
        dismiss()
    }

    public func handleCardLongPress(_ asset: WeaveAsset) {
        haptics.perform(.alignment, reduceMotion: reduceMotion)
        if let text = asset.readableText, !mistEnabled {
            if editingAsset?.id != asset.id ||
                editingAsset?.scopes.contains(.deskResident) != asset.scopes.contains(.deskResident) {
                resetDraftSourceCheck()
                editingDraftText = text
                editingAsset = asset
            }
            panel?.ignoresMouseEvents = false
            panel?.holdsKey = true
            panel?.makeKeyAndOrderFront(nil)
        } else if asset.kind == .image, !mistEnabled {
            runOCR(for: asset)
        }
    }

    public func commitInlineEdit() {
        guard isInlineEditorVisible, let asset = editingAsset else { return }
        let next = editingDraftText
        resetDraftSourceCheck()
        editingAsset = nil
        editingDraftText = ""
        if !isSearchActive {
            panel?.releaseKeyboard()
        }
        guard !next.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        Task {
            await onUpdateText?(asset, next)
        }
    }

    public func cancelInlineEdit() {
        resetDraftSourceCheck()
        editingAsset = nil
        editingDraftText = ""
        if !isSearchActive {
            panel?.releaseKeyboard()
        }
    }

    private func verifyDraftSource() {
        guard let draft = editingAsset, let isInlineEditSourceAvailable, draftSourceCheck == nil else { return }
        // Overlay snapshots are bounded. Confirm with the source repository before discarding the draft.
        isCheckingDraftSource = true
        draftSourceCheck = Task { [weak self] in
            let available = try? await isInlineEditSourceAvailable(draft)
            guard let self, !Task.isCancelled, self.editingAsset == draft else { return }
            self.draftSourceCheck = nil
            switch available {
            case .some(true):
                self.isCheckingDraftSource = false
                self.syncPanelKeyboardOwnership()
            case .some(false):
                self.cancelInlineEdit()
            case nil:
                // A temporary lookup failure keeps the draft hidden until a later refresh can verify it.
                break
            }
        }
    }

    private func resetDraftSourceCheck() {
        draftSourceCheck?.cancel()
        draftSourceCheck = nil
        isCheckingDraftSource = false
    }

    public func triggerCopy(
        for asset: WeaveAsset,
        plainTextOnly: Bool? = nil,
        autoDismiss: Bool = false,
        allowDirectPaste: Bool = true
    ) {
        let targetAppWantsPlain: Bool = {
            guard plainTextOnly == nil, !plainTextBundleIDs.isEmpty,
                  let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
                  front != Bundle.main.bundleIdentifier else { return false }
            return plainTextBundleIDs.contains { $0.caseInsensitiveCompare(front) == .orderedSame }
        }()
        let asPlainText = asset.usesPlainTextForClipboardCopy(
            defaultPreference: prefersPlainText || targetAppWantsPlain,
            override: plainTextOnly
        )
        // Release non-activating panel keyboard focus before Auto-Paste posts ⌘V so the receiving app gets it cleanly,
        // and prevent `syncPanelKeyboardOwnership()` from re-acquiring key during the 90 ms Auto-Paste settle window.
        activeCopyCount += 1
        if !isSearchActive || autoDismiss {
            panel?.releaseKeyboard()
        }
        Task {
            var willDismiss = false
            defer {
                activeCopyCount = max(0, activeCopyCount - 1)
                if !willDismiss && isRevealed && activeCopyCount == 0 {
                    syncPanelKeyboardOwnership()
                }
            }
            let outcome: DirectPasteOutcome = if allowDirectPaste {
                await onCopyAsset?(asset, asPlainText, autoDismiss) ?? .copyFailed
            } else {
                await onCopyAssetWithoutPaste?(asset, asPlainText) ?? .copyFailed
            }
            if let failure = outcome.failureMessageKey {
                JadeToastPresenter.shared.show(text(failure), tone: .error, in: panel)
                return
            }
            guard let feedbackKey = outcome.successMessageKey(plainTextOnly: asPlainText) else { return }
            haptics.perform(.confirmation, reduceMotion: reduceMotion)
            flashCopied(assetID: asset.id, key: feedbackKey)
            if autoDismiss {
                willDismiss = true
                try? await Task.sleep(nanoseconds: 140_000_000)
                dismiss()
            }
        }
    }

    public func triggerCopyRawTemplate(for asset: WeaveAsset) {
        guard !mistEnabled else { return }
        Task {
            let outcome = await onCopyRawTemplate?(asset) ?? .copyFailed
            if let failure = outcome.failureMessageKey {
                JadeToastPresenter.shared.show(text(failure), tone: .error, in: panel)
                return
            }
            haptics.perform(.confirmation, reduceMotion: reduceMotion)
            flashCopied(assetID: asset.id, key: "clipboard.copied")
        }
    }

    public func cycleSelectedBoard(forward: Bool = true) {
        guard !mistEnabled, !pinboards.isEmpty else { return }
        let choices: [UUID?] = [nil] + pinboards.map { Optional($0.id) }
        let currentIndex = choices.firstIndex(where: { $0 == selectedBoardID }) ?? 0
        let nextIndex = (currentIndex + (forward ? 1 : choices.count - 1)) % choices.count
        selectedBoardID = choices[nextIndex]
    }

    public func copySelectedItemsMerged(separator: String = "\n") {
        let targets = displayedItems.filter { selectedIDs.contains($0.id) }
        guard !targets.isEmpty else { return }
        if targets.count == 1, let single = targets.first {
            triggerCopy(for: single, allowDirectPaste: false)
            return
        }
        if let joined = ClipboardBatchMerger.mergeText(from: targets, separator: separator) {
            if onCopyText?(joined) == true {
                haptics.perform(.confirmation, reduceMotion: reduceMotion)
                for item in targets {
                    flashCopied(assetID: item.id, key: "clipboard.copied")
                }
            }
        } else if let first = targets.first {
            triggerCopy(for: first, allowDirectPaste: false)
        }
    }

    public func togglePin(_ asset: WeaveAsset) {
        undoStack.append(.toggledPin(assetID: asset.id, previousPinned: asset.isPinned))
        retainsKeyForPendingUndo = true
        syncPanelKeyboardOwnership()
        Task {
            await onTogglePin?(asset)
        }
    }

    public func takeDown(_ asset: WeaveAsset) {
        if asset.isPinned {
            togglePin(asset)
            return
        }
        let targets: [WeaveAsset] = selectedIDs.contains(asset.id)
            ? displayedItems.filter { selectedIDs.contains($0.id) }
            : [asset]
        selectedIDs.removeAll()
        // Taking an item down changes only its visibility on the Golden Weft.
        let ids = targets.map(\.id).filter { !hiddenFromWeftIDs.contains($0) }
        if !ids.isEmpty {
            hiddenFromWeftIDs.formUnion(ids)
            undoStack.append(.hiddenFromWeft(assetIDs: ids))
            // Keep non-activating key ownership across last-card removal so an immediate `⌘Z`
            // restores the card instead of falling through to the background application (`MT-17`).
            retainsKeyForPendingUndo = true
            recomputeDisplayedItems()
        }
        syncPanelKeyboardOwnership()
    }

    @discardableResult
    public func undoLastAction() -> Bool {
        guard let last = undoStack.popLast() else { return false }
        if undoStack.isEmpty {
            retainsKeyForPendingUndo = false
        }
        switch last {
        case .toggledPin(let assetID, let previousPinned):
            if let item = allAssets.first(where: { $0.id == assetID }), item.isPinned != previousPinned {
                Task { await onTogglePin?(item) }
            }
        case .hiddenFromWeft(let ids):
            hiddenFromWeftIDs.subtract(ids)
            recomputeDisplayedItems()
        }
        syncPanelKeyboardOwnership()
        haptics.perform(.alignment, reduceMotion: reduceMotion)
        return true
    }

    public func holdOnScreen(_ asset: WeaveAsset) {
        Task {
            await onHoldOnScreen?(asset)
        }
    }

    public func runOCR(for asset: WeaveAsset) {
        Task {
            if await onExtractOCR?(asset) != nil {
                haptics.perform(.confirmation, reduceMotion: reduceMotion)
                flashCopied(assetID: asset.id, key: "capture.ocr.copied")
            }
        }
    }

    public func applyTransform(_ kind: TextTransformKind, to asset: WeaveAsset) {
        Task {
            if await onApplyTransform?(kind, asset) != nil {
                haptics.perform(.confirmation, reduceMotion: reduceMotion)
                flashCopied(assetID: asset.id, key: "clipboard.copied")
            }
        }
    }

    public func applyPluginTransform(_ descriptor: PluginAssetTransformDescriptor, to asset: WeaveAsset) {
        Task {
            if await onApplyPluginTransform?(descriptor.pluginID, descriptor.id, asset) != nil {
                haptics.perform(.confirmation, reduceMotion: reduceMotion)
                flashCopied(assetID: asset.id, key: "clipboard.copied")
            }
        }
    }

    public func copyPath(for asset: WeaveAsset) {
        guard !mistEnabled else { return }
        let paths: [String]
        if asset.isMultiFileBundle {
            paths = asset.allExternalFilePaths
        } else if case .externalReference(let bookmark, let lastPath) = asset.payloadLocation {
            let resolved = ClipboardDragProviderFactory.resolveExternalURL(bookmarkData: bookmark, lastKnownPath: lastPath)?.path ?? lastPath
            paths = [resolved]
        } else {
            return
        }
        guard !paths.isEmpty else { return }
        if onCopyText?(paths.joined(separator: "\n")) == true {
            flashCopied(assetID: asset.id, key: "clipboard.copied")
        }
    }

    public func shareAsset(_ asset: WeaveAsset) {
        guard !mistEnabled else { return }
        guard let panel, let contentView = panel.contentView else { return }
        var shareItems: [Any] = []
        if let text = asset.readableText {
            shareItems.append(text)
        } else if asset.isMultiFileBundle {
            let fm = FileManager.default
            shareItems.append(contentsOf: asset.allExternalFilePaths.compactMap { path in
                fm.fileExists(atPath: path) ? URL(fileURLWithPath: path) : nil
            })
        } else if let thumb = thumbnailProvider?(asset.id) {
            shareItems.append(thumb)
        } else if case .externalReference(let bookmark, let lastPath) = asset.payloadLocation,
                  let url = ClipboardDragProviderFactory.resolveExternalURL(bookmarkData: bookmark, lastKnownPath: lastPath) {
            shareItems.append(url)
        }
        guard !shareItems.isEmpty else { return }
        // Anchor near horizontal center lower edge so AirDrop sheet opens comfortably on screen.
        let anchorRect = NSRect(x: contentView.bounds.midX - 10, y: 12, width: 20, height: 20)
        let picker = NSSharingServicePicker(items: shareItems)
        picker.show(relativeTo: anchorRect, of: contentView, preferredEdge: .minY)
    }

    public func submitSearchMatch(plainTextOnly: Bool) {
        guard isSearchActive else { return }
        _ = performShortcut(rank: 1, plainTextOnly: plainTextOnly)
    }

    func itemForShortcut(rank: Int) -> WeaveAsset? {
        guard (1...9).contains(rank), rank <= displayedItems.count else { return nil }
        let index = displayedItems.count - rank
        if isSearchActive, !WeaveWeftLayout.isCardFullyVisible(
            centerX: searchItemX(at: index), in: 0...panelWidth, size: weftSize
        ) {
            return nil
        }
        return displayedItems[index]
    }

    @discardableResult
    func performShortcut(rank: Int, plainTextOnly: Bool) -> Bool {
        guard (1...9).contains(rank), rank <= displayedItems.count else { return false }
        if let item = itemForShortcut(rank: rank) {
            let formatOverride: Bool? = plainTextOnly ? !prefersPlainText : nil
            triggerCopy(for: item, plainTextOnly: formatOverride, autoDismiss: isSearchActive)
        } else if isSearchActive {
            // A hidden shortcut target is revealed before allowing a later keystroke to copy it.
            let x = searchItemX(at: displayedItems.count - rank)
            scrollOffset = min(maximumScrollOffset, max(0, scrollOffset + panelWidth / 2 - x))
        }
        return true
    }

    private func searchItemX(at index: Int) -> CGFloat {
        WeaveWeftLayout.itemX(
            index: index, count: displayedItems.count, width: panelWidth, size: weftSize,
            scrollOffset: scrollOffset, pinnedCount: 0
        )
    }

    public func setCardHovering(_ asset: WeaveAsset, hovering: Bool) {
        if hovering {
            if hoveredAssetID != asset.id {
                hoveredAssetID = asset.id
                syncPanelKeyboardOwnership()
            }
            if hoverZoomEnabled && !mistEnabled {
                scheduleZoomPreview(for: asset)
            }
        } else if hoveredAssetID == asset.id {
            // Avoid fighting the 60 Hz pointer hit-test when SwiftUI `.onHover` fires a transient
            // false during spring/scale/ignoresMouseEvents transitions while the cursor is still inside the card.
            if let panel, panel.isVisible, !panel.ignoresMouseEvents {
                let mouse = NSEvent.mouseLocation
                let inWindow = CGPoint(x: mouse.x - panel.frame.minX, y: panel.frame.maxY - mouse.y)
                if let rect = cardHitRectsInWindow[asset.id], expandedHoverExitRect(for: rect).contains(inWindow) {
                    return
                }
            }
            hoveredAssetID = nil
            dismissZoomPreview()
            syncPanelKeyboardOwnership()
        }
    }

    public func setDragging(_ dragging: Bool) {
        isDraggingCard = dragging
        if dragging { dismissZoomPreview() }
    }

    public func setContextMenuOpen(_ open: Bool) {
        isContextMenuOpen = open
        if !open {
            syncPanelKeyboardOwnership()
        }
    }

    /// Acquires non-activating key status while pointer hovers a hanging card or holds selection,
    /// enabling passive hover `Space` (Quick Look), `⌫` (Take down), `⌘C`, and `⌘Z` without activating the app (`MT-17`).
    /// Never re-acquires key while a copy/Auto-Paste settle window is in flight (`activeCopyCount > 0`).
    private func syncPanelKeyboardOwnership() {
        guard let panel else { return }
        if activeCopyCount > 0 || isQuickLookPanelVisible {
            return
        }
        let wantsKey = isRevealed && (
            isSearchActive
            || isInlineEditorVisible
            || hoveredAssetID != nil
            || !selectedIDs.isEmpty
            || (retainsKeyForPendingUndo && !undoStack.isEmpty)
        )
        if wantsKey {
            panel.holdsKey = true
            if panel.isVisible && !panel.isKeyWindow {
                panel.makeKey()
            }
        } else if !isContextMenuOpen && !JadeMenuPresenter.shared.isVisible {
            panel.releaseKeyboard()
        }
    }

    /// Fallback right-click handler on `WeaveWeftPanel` so right-clicking a card from an inactive external app
    /// always opens the sculpted `JadeMenu` even before SwiftUI `.onHover` registers (`MT-20`).
    private func handlePanelRightClick(_ event: NSEvent) -> Bool {
        guard isRevealed, let panel else { return false }
        let windowPt = event.locationInWindow
        let inWindow = CGPoint(x: windowPt.x, y: panel.frame.height - windowPt.y)
        let targetID = cardHitRectsInWindow.first(where: { $0.value.contains(inWindow) })?.key ?? hoveredAssetID
        guard let targetID, let asset = displayedItems.first(where: { $0.id == targetID }) else {
            return false
        }
        let entries = contextMenuEntries(for: asset)
        guard !entries.isEmpty else { return false }
        isContextMenuOpen = true
        JadeMenuPresenter.shared.presentContextMenu(
            at: NSEvent.mouseLocation,
            in: panel,
            entries: entries,
            accentMaterial: accentMaterial,
            onDismiss: { [weak self] in
                self?.setContextMenuOpen(false)
            }
        )
        return true
    }

    @JadeMenuBuilder
    func contextMenuEntries(for asset: WeaveAsset) -> [JadeMenuEntry] {
        JadeMenuEntry.item(text("capture.action.copy"), icon: .copy) { [weak self] in
            guard let self else { return }
            if self.selectedIDs.count > 1 && self.selectedIDs.contains(asset.id) {
                self.copySelectedItemsMerged()
            } else {
                self.triggerCopy(for: asset, allowDirectPaste: false)
            }
        }
        if !mistEnabled, prefersPlainText, asset.isRichText || asset.kind == .link {
            JadeMenuEntry.item(text("clipboard.action.copyOriginalFormat"), icon: .copyRichFormat) { [weak self] in
                self?.triggerCopy(for: asset, plainTextOnly: false, allowDirectPaste: false)
            }
        }
        if selectedIDs.count > 1 && selectedIDs.contains(asset.id) {
            JadeMenuEntry.submenu(text("clipboard.merge.menu"), icon: .merge) {
                JadeMenuEntry.item(text("clipboard.merge.newline"), icon: .merge) { [weak self] in
                    self?.copySelectedItemsMerged(separator: "\n")
                }
                JadeMenuEntry.item(text("clipboard.merge.comma"), icon: .mergeComma) { [weak self] in
                    self?.copySelectedItemsMerged(separator: ", ")
                }
                JadeMenuEntry.item(text("clipboard.merge.space"), icon: .mergeSpace) { [weak self] in
                    self?.copySelectedItemsMerged(separator: " ")
                }
            }
        }
        if let readable = asset.readableText, !mistEnabled {
            JadeMenuEntry.item(text("clipboard.action.copyPlainText"), icon: .text) { [weak self] in
                self?.triggerCopy(for: asset, plainTextOnly: true, allowDirectPaste: false)
            }
            if ClipboardSnippetTemplateEngine.hasTemplateVariables(in: readable) {
                JadeMenuEntry.item(text("clipboard.action.copyRawTemplate"), icon: .code) { [weak self] in
                    self?.triggerCopyRawTemplate(for: asset)
                }
            }
            JadeMenuEntry.item(text("clipboard.action.edit"), icon: .pencil) { [weak self] in
                self?.handleCardLongPress(asset)
            }
            let transforms = AssetContextDetector.applicableTransforms(for: readable)
            if !transforms.isEmpty {
                JadeMenuEntry.submenu(
                    text("clipboard.action.transform"),
                    icon: .textClean,
                    items: transforms.map { kind in
                        JadeMenuEntry.item(
                            text(kind.localizationKey),
                            id: "weft.transform.\(kind.id)",
                            icon: JadeIconName.resolve(kind.iconName, fallback: .textClean)
                        ) { [weak self] in
                            self?.applyTransform(kind, to: asset)
                        }
                    }
                )
            }
        }
        if asset.kind == .image, !mistEnabled {
            JadeMenuEntry.item(text("clipboard.action.extractOCR"), icon: .ocr) { [weak self] in
                self?.runOCR(for: asset)
            }
        }
        if !mistEnabled, !asset.detectedQRPayloads.isEmpty {
            if asset.detectedQRPayloads.count == 1, let payload = asset.detectedQRPayloads.first {
                if let url = Self.qrWebURL(for: payload) {
                    JadeMenuEntry.submenu(text("clipboard.qr.menu"), icon: .qrCode) {
                        JadeMenuEntry.item(text("clipboard.action.openQR"), icon: .openExternal) {
                            NSWorkspace.shared.open(url)
                        }
                        JadeMenuEntry.item(text("clipboard.action.copyQR"), icon: .copy) { [weak self] in
                            if self?.onCopyText?(payload) == true {
                                self?.flashCopied(assetID: asset.id, key: "clipboard.toast.qrCopied")
                            }
                        }
                    }
                } else {
                    JadeMenuEntry.item(text("clipboard.action.copyQR"), icon: .qrCode) { [weak self] in
                        if self?.onCopyText?(payload) == true {
                            self?.flashCopied(assetID: asset.id, key: "clipboard.toast.qrCopied")
                        }
                    }
                }
            } else {
                JadeMenuEntry.submenu(
                    text("clipboard.qr.menu"),
                    icon: .qrCode,
                    items: Array(asset.detectedQRPayloads.prefix(6).enumerated()).map { idx, payload in
                        let singleLine = payload.replacingOccurrences(of: "\n", with: " ")
                        let label = singleLine.count > 44 ? String(singleLine.prefix(43)) + "…" : singleLine
                        if let url = Self.qrWebURL(for: payload) {
                            return JadeMenuEntry.item(label, id: "weft.qr.\(asset.id).\(idx)", icon: .openExternal) {
                                NSWorkspace.shared.open(url)
                            }
                        }
                        return JadeMenuEntry.item(label, id: "weft.qr.\(asset.id).\(idx)", icon: .copy) { [weak self] in
                            if self?.onCopyText?(payload) == true {
                                self?.flashCopied(assetID: asset.id, key: "clipboard.toast.qrCopied")
                            }
                        }
                    }
                )
            }
        }
        if !mistEnabled, let pluginTransforms = pluginTransformsProvider?(asset), !pluginTransforms.isEmpty {
            JadeMenuEntry.submenu(
                text("weft.action.pluginTransforms"),
                icon: .plugins,
                items: pluginTransforms.map { desc in
                    let icon = JadeIconName.resolve(desc.iconName, fallback: .plugins)
                    return JadeMenuEntry.item(
                        text(desc.titleKey),
                        id: "weft.plugin.transform.\(desc.pluginID).\(desc.id)",
                        icon: icon
                    ) { [weak self] in
                        self?.applyPluginTransform(desc, to: asset)
                    }
                }
            )
        }
        if !mistEnabled, onRunFlowForAssets != nil || onOpenAssetsInFlowStudio != nil {
            let flowTargets: [WeaveAsset] = (selectedIDs.count > 1 && selectedIDs.contains(asset.id))
                ? displayedItems.filter { selectedIDs.contains($0.id) }
                : [asset]
            let flows = matchingFlowsProvider?(flowTargets) ?? []
            if !flows.isEmpty, let onRunFlowForAssets {
                JadeMenuEntry.submenu(
                    text("desk.batch.sendToFlow"),
                    icon: .flow,
                    items: flows.prefix(6).map { flow in
                        JadeMenuEntry.item(
                            flow.name,
                            id: "weft.flow.run.\(flow.id.uuidString)",
                            icon: JadeIconName.resolve(flow.iconName, fallback: .flow)
                        ) { [weak self] in
                            self?.dismiss()
                            onRunFlowForAssets(flow.id, flowTargets)
                        }
                    } + (onOpenAssetsInFlowStudio.map { openStudio in
                        [
                            JadeMenuEntry.divider(id: "weft.flow.div.\(asset.id)"),
                            JadeMenuEntry.item(
                                text("flow.action.openInStudio"),
                                id: "weft.flow.open.\(asset.id)",
                                icon: .openExternal
                            ) { [weak self] in
                                self?.dismiss()
                                openStudio(flowTargets)
                            }
                        ]
                    } ?? [])
                )
            } else if let openStudio = onOpenAssetsInFlowStudio {
                JadeMenuEntry.item(text("desk.batch.sendToFlow"), icon: .flow) { [weak self] in
                    self?.dismiss()
                    openStudio(flowTargets)
                }
            }
        }
        JadeMenuEntry.divider(id: "weft.ctx.1.\(asset.id)")
        JadeMenuEntry.item(
            text(asset.isPinned ? "component.asset.unpin" : "weft.action.pin"),
            icon: asset.isPinned ? .pinFilled : .pin
        ) { [weak self] in
            self?.togglePin(asset)
        }
        if !mistEnabled && !pinboards.isEmpty {
            JadeMenuEntry.submenu(
                text("clipboard.boards.assignMenu"),
                icon: .bookmark,
                items: pinboards.map { board in
                    let isMember = asset.boardIDs.contains(board.id)
                    let boardIcon = isMember ? JadeIconName.check : JadeIconName.resolve(board.iconName, fallback: .bookmark)
                    return JadeMenuEntry.item(board.name, id: "weft.board.\(board.id.uuidString)", icon: boardIcon) { [weak self] in
                        Task { await self?.onToggleBoardMembership?(asset, board.id) }
                    }
                }
            )
        }
        JadeMenuEntry.item(text("weft.action.hold"), icon: .pinOnScreen) { [weak self] in
            self?.holdOnScreen(asset)
        }
        if !mistEnabled {
            JadeMenuEntry.item(text("desk.action.preview"), icon: .eye) { [weak self] in
                self?.requestQuickLook(for: asset)
            }
        }
        JadeMenuEntry.item(text("capture.action.collect"), icon: .saveToDesk) { [weak self] in
            Task { await self?.onPromoteToDesk?(asset) }
        }
        if case .externalReference = asset.payloadLocation {
            JadeMenuEntry.item(text("weft.action.copyPath"), icon: .copyPath) { [weak self] in
                self?.copyPath(for: asset)
            }
        }
        JadeMenuEntry.item(text("weft.action.share"), icon: .export) { [weak self] in
            self?.shareAsset(asset)
        }
        JadeMenuEntry.divider(id: "weft.ctx.2.\(asset.id)")
        JadeMenuEntry.item(text("weft.action.takedown"), icon: .xmark, role: .destructive) { [weak self] in
            self?.takeDown(asset)
        }
    }

    // MARK: - Scroll & Keyboard Events

    private var maximumScrollOffset: CGFloat {
        WeaveWeftLayout.maxScrollOffset(
            count: displayedItems.count, width: panelWidth, size: weftSize,
            pinnedCount: isSearchActive ? 0 : pinnedCount
        )
    }

    private func handleScrollWheel(_ event: NSEvent) {
        let delta = abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY)
            ? event.scrollingDeltaX
            : event.scrollingDeltaY
        scrollOffset = min(maximumScrollOffset, max(0, scrollOffset + delta))
    }

    private func handleKeyEvent(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if event.keyCode == 53 { // Esc
            handleEscape()
            return true
        }
        if modifiers.contains(.command), event.charactersIgnoringModifiers?.lowercased() == "z" {
            return undoLastAction()
        }
        if modifiers.contains(.command), event.charactersIgnoringModifiers?.lowercased() == "c", !selectedIDs.isEmpty {
            copySelectedItemsMerged()
            return true
        }
        if modifiers.contains(.command),
           let ch = event.charactersIgnoringModifiers,
           let rank = Int(ch),
           (1...9).contains(rank), rank <= displayedItems.count {
            if event.isARepeat { return true }
            return performShortcut(rank: rank, plainTextOnly: modifiers.contains(.shift))
        }
        if !isInlineEditorVisible, !mistEnabled, !pinboards.isEmpty, event.keyCode == 48 { // Tab cycles Pinboards
            cycleSelectedBoard(forward: !modifiers.contains(.shift))
            return true
        }
        if !isSearchActive && !isInlineEditorVisible {
            if event.keyCode == 49, !mistEnabled, let hoveredID = hoveredAssetID,
               let asset = displayedItems.first(where: { $0.id == hoveredID }) { // Space -> QuickLook
                requestQuickLook(for: asset)
                return true
            }
            if event.keyCode == 51, let hoveredID = hoveredAssetID,
               let asset = displayedItems.first(where: { $0.id == hoveredID }) { // Backspace -> Take down
                takeDown(asset)
                return true
            }
            if event.charactersIgnoringModifiers == "/" {
                toggleSearchMode()
                return true
            }
        } else if isSearchActive && !isInlineEditorVisible && (event.keyCode == 36 || event.keyCode == 76) {
            if !event.isARepeat { submitSearchMatch(plainTextOnly: modifiers.contains(.shift)) }
            return true
        }
        return false
    }

    // MARK: - Private Helpers

    func requestQuickLook(for asset: WeaveAsset) {
        guard !mistEnabled else { return }
        dismissZoomPreview()
        if liveMonitoring, NSApp?.isActive == false {
            NSApp?.activate()
        }
        Task { [weak self] in
            guard let self, !self.mistEnabled else { return }
            await self.onQuickLook?(asset)
        }
    }

    func refreshRetainedSearch(resetResults: Bool = false) {
        retainedSearchTask?.cancel()
        retainedSearchTask = nil
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let masked = mistEnabled
        if resetResults || query.isEmpty {
            retainedSearchResults = []
            retainedSearchQuery = nil
        }
        recomputeDisplayedItems()
        guard isSearchActive, !query.isEmpty, let onSearchRetainedAssets else { return }
        retainedSearchTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            let results = await onSearchRetainedAssets(query, masked)
            guard let self, !Task.isCancelled, self.isSearchActive, self.mistEnabled == masked,
                  self.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines) == query else { return }
            self.retainedSearchResults = results
            self.retainedSearchQuery = query
            self.recomputeDisplayedItems()
            for item in self.displayedItems where ThumbnailService.supportsThumbnail(for: item) {
                self.requestThumbnail?(item)
            }
        }
    }

    private func recomputeDisplayedItems() {
        let trimmedQuery = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let useRetainedResults = isSearchActive
            && onSearchRetainedAssets != nil
            && !trimmedQuery.isEmpty
            && retainedSearchQuery == trimmedQuery
        let result = WeaveWeftCatalog.orderedItems(
            from: useRetainedResults ? retainedSearchResults : allAssets,
            hiddenIDs: hiddenFromWeftIDs,
            searchQuery: isSearchActive && !useRetainedResults ? searchQuery : "",
            mistEnabled: mistEnabled,
            isSearchActive: isSearchActive,
            selectedBoardID: mistEnabled ? nil : selectedBoardID
        )
        if displayedItems != result.items {
            displayedItems = result.items
        }
        let activeIDs = Set(displayedItems.map(\.id))
        if activeIDs.isEmpty {
            if !cardHitRectsInWindow.isEmpty {
                cardHitRectsInWindow.removeAll()
            }
        } else {
            cardHitRectsInWindow = cardHitRectsInWindow.filter { activeIDs.contains($0.key) }
        }
        if let hovered = hoveredAssetID, !activeIDs.contains(hovered) {
            hoveredAssetID = nil
            dismissZoomPreview()
        }
        if pinnedCount != result.pinnedCount {
            pinnedCount = result.pinnedCount
        }
        let clampedOffset = min(scrollOffset, maximumScrollOffset)
        if scrollOffset != clampedOffset {
            scrollOffset = clampedOffset
        }
    }

    private static func qrWebURL(for payload: String) -> URL? {
        guard let url = URL(string: payload),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host, !host.isEmpty else {
            return nil
        }
        return url
    }

    private func flashCopied(assetID: UUID, key: String) {
        copiedFlashTasks[assetID]?.cancel()
        copiedIDs.insert(assetID)
        copiedFeedbackByID[assetID] = key
        copiedFlashTasks[assetID] = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_150_000_000)
            guard !Task.isCancelled else { return }
            self?.copiedIDs.remove(assetID)
            self?.copiedFeedbackByID.removeValue(forKey: assetID)
            self?.copiedFlashTasks.removeValue(forKey: assetID)
        }
    }

    private func repositionPanel(on screen: NSScreen?) {
        guard let screen = screen ?? screenUnderPointer() else { return }
        activeScreenFrame = screen.frame
        let visible = screen.visibleFrame
        panelWidth = visible.width
        scrollOffset = min(scrollOffset, maximumScrollOffset)
        let height = WeaveWeftLayout.panelHeight(size: weftSize, searchVisible: isSearchActive)
        // Hang flush beneath the menu bar / notch bottom collar.
        let topY = screen.safeAreaInsets.top > 0
            ? (screen.frame.maxY - screen.safeAreaInsets.top)
            : visible.maxY
        let targetFrame = NSRect(x: visible.minX, y: topY - height, width: visible.width, height: height)
        if let panel, panel.frame != targetFrame {
            panel.setFrame(targetFrame, display: true)
        }
    }

    private func screenUnderPointer() -> NSScreen? {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) }
            ?? NSScreen.main
            ?? NSScreen.screens.first
    }

    private func scheduleZoomPreview(for asset: WeaveAsset) {
        hoverZoomTimer?.invalidate()
        hoverZoomTimer = Timer(timeInterval: 0.35, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.showZoomPreview(for: asset)
            }
        }
        if let hoverZoomTimer {
            RunLoop.main.add(hoverZoomTimer, forMode: .common)
        }
    }

    private func showZoomPreview(for asset: WeaveAsset) {
        guard liveMonitoring, isRevealed, hoveredAssetID == asset.id, !mistEnabled, !isQuickLookPanelVisible else { return }
        if ThumbnailService.supportsThumbnail(for: asset) {
            requestThumbnail?(asset)
        }
        let zoom = zoomPanel ?? WeaveWeftZoomPanel()
        zoomPanel = zoom
        let preview = WeaveWeftZoomPreviewView(
            asset: asset,
            host: self,
            accentMaterial: accentMaterial
        )
        zoom.contentView = NSHostingView(rootView: preview)
        if let screen = screenUnderPointer() {
            let size = NSSize(width: 440, height: 320)
            let origin = NSPoint(
                x: screen.visibleFrame.midX - size.width / 2,
                y: screen.visibleFrame.midY - size.height / 2
            )
            zoom.setFrame(NSRect(origin: origin, size: size), display: true)
        }
        zoom.orderFrontRegardless()
    }

    private func dismissZoomPreview() {
        hoverZoomTimer?.invalidate()
        hoverZoomTimer = nil
        zoomPanel?.orderOut(nil)
        zoomPanel?.contentView = nil
    }

    private func dismissIfClickedOutside(at screenPoint: CGPoint) {
        guard isRevealed,
              !isContextMenuOpen,
              !JadeMenuPresenter.shared.isVisible,
              !isInlineEditorVisible,
              !isExternalDropHovered,
              let panel else { return }
        if isQuickLookPanelVisible,
           let qlFrame = QLPreviewPanel.shared()?.frame,
           qlFrame.contains(screenPoint) {
            return
        }
        // Clicking the system menu bar or anywhere outside active cards dismisses cleanly.
        if screenPoint.y > panel.frame.maxY {
            dismiss()
            return
        }
        let inWindow = CGPoint(x: screenPoint.x - panel.frame.minX, y: panel.frame.maxY - screenPoint.y)
        let hitCard = cardHitRectsInWindow.values.contains { $0.contains(inWindow) }
        let hitSearch = isSearchActive && searchHitRectInWindow.contains(inWindow)
        if !hitCard && !hitSearch {
            dismiss()
        }
    }

    private func installMonitorsIfNeeded() {
        if clickOutsideMonitor == nil {
            clickOutsideMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.dismissIfClickedOutside(at: NSEvent.mouseLocation)
                }
            }
        }
        if localClickOutsideMonitor == nil {
            localClickOutsideMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
                guard let self else { return event }
                self.dismissIfClickedOutside(at: NSEvent.mouseLocation)
                return event
            }
        }
        if keyMonitor == nil {
            keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, self.isRevealed else { return event }
                return self.panel?.routeKeyEvent(event) == true ? nil : event
            }
        }
    }

    private func removeMonitors() {
        if let clickOutsideMonitor {
            NSEvent.removeMonitor(clickOutsideMonitor)
            self.clickOutsideMonitor = nil
        }
        if let localClickOutsideMonitor {
            NSEvent.removeMonitor(localClickOutsideMonitor)
            self.localClickOutsideMonitor = nil
        }
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
    }

    private func cancelTimers() {
        hoverLeaveTimer?.invalidate()
        hoverLeaveTimer = nil
        hoverZoomTimer?.invalidate()
        hoverZoomTimer = nil
        dismissOrderOutWorkItem?.cancel()
        dismissOrderOutWorkItem = nil
        for task in copiedFlashTasks.values {
            task.cancel()
        }
        copiedFlashTasks.removeAll()
        copiedIDs.removeAll()
        copiedFeedbackByID.removeAll()
    }
}

private struct WeaveWeftZoomPreviewView: View {
    let asset: WeaveAsset
    @Bindable var host: WeaveWeftHost
    let accentMaterial: JadeMaterial

    var body: some View {
        let _ = host.thumbnailRevision
        let thumbnail = host.thumbnailProvider?(asset.id)
        let isVideo = JadeIconName.forAsset(asset) == .video

        VStack(alignment: .leading, spacing: 8) {
            if let thumbnail {
                ZStack {
                    Image(nsImage: thumbnail)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    if isVideo {
                        JadeVideoPlayBadge(diameter: 44)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                .jadeSurface(.inset, radius: 12)
            } else {
                Text(asset.preferredDisplayTitle)
                    .font(JadeTypography.cardTitleProminent)
                    .foregroundStyle(JadePalette.ink)
                    .lineLimit(1)
                ScrollView {
                    Text(asset.readableText ?? asset.defaultSearchableText)
                        .font(JadeTypography.code)
                        .foregroundStyle(JadePalette.ink)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                }
                .jadeSurface(.inset, radius: 12)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .jadeSurface(.card, radius: 18, selected: true)
        .environment(\.jadeAccentMaterial, accentMaterial)
        .environment(\.jadeAppearance, JadeAppearanceRuntime.shared.preferences)
        .environment(\.colorScheme, JadeAppearanceRuntime.shared.resolvedColorScheme)
        .fontDesign(JadeAppearanceRuntime.shared.preferences.fontStyle.swiftUIDesign)
        .onAppear {
            if ThumbnailService.supportsThumbnail(for: asset) {
                host.requestThumbnail?(asset)
            }
        }
    }
}
