import AppKit
import Observation
import SwiftUI

/// Transparent full-width top-edge panel hosting the Golden Weft (`金纬`, `ADR-021`, `CLP-13`..`CLP-16`).
/// Non-activating by default so passive hover never steals focus; takes key ONLY while inline search (`⇧⌘V`) is active.
@MainActor
final class WeaveWeftPanel: NSPanel {
    var holdsKey = false
    var onScroll: ((NSEvent) -> Void)?
    var onKeyEvent: ((NSEvent) -> Bool)?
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
        super.sendEvent(event)
    }

    override func keyDown(with event: NSEvent) {
        if onKeyEvent?(event) == true { return }
        super.keyDown(with: event)
    }

    override func cancelOperation(_ sender: Any?) {
        onEscape?()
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
            orderOut(nil)
            orderFrontRegardless()
        }
    }
}

/// Drop-accepting root NSView hosting `WeaveWeftView` so Finder files can be dropped onto the Golden Weft (`CLP-15`).
@MainActor
private final class WeaveWeftDropHostView: NSView {
    private let hostingView: NSHostingView<AnyView>
    var onFilesDropped: (([URL]) -> Void)?

    init(rootView: AnyView) {
        self.hostingView = NSHostingView(rootView: rootView)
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

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        guard sender.draggingSource == nil,
              sender.draggingPasteboard.types?.contains(.fileURL) == true else {
            return []
        }
        return .copy
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        guard sender.draggingSource == nil,
              sender.draggingPasteboard.types?.contains(.fileURL) == true else {
            return []
        }
        return .copy
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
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
            recomputeDisplayedItems()
        }
    }
    public private(set) var weftSize: WeaveWeftSize = .medium
    public private(set) var mistEnabled = false
    public private(set) var reduceMotion = false
    public private(set) var reduceTransparency = false
    public private(set) var hoverZoomEnabled = false
    public private(set) var hoverEnabled = true
    private(set) var accentMaterial: JadeMaterial = .imperialEmerald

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
    public private(set) var hiddenFromWeftIDs: Set<UUID> = []
    public private(set) var undoStack: [WeaveWeftUndoAction] = []
    public var editingAsset: WeaveAsset?
    public var editingDraftText: String = ""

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
    @ObservationIgnored private var clickOutsideMonitor: Any?
    @ObservationIgnored private var keyMonitor: Any?
    @ObservationIgnored private var isContextMenuOpen = false
    @ObservationIgnored private var isDraggingCard = false

    @ObservationIgnored private let localize: (String) -> String
    @ObservationIgnored private let haptics: any WeaveHapticsPerforming
    @ObservationIgnored public var onCopyAsset: (@MainActor (WeaveAsset, Bool, Bool) async -> DirectPasteOutcome)?
    @ObservationIgnored public var onCopyText: (@MainActor (String) -> Bool)?
    @ObservationIgnored public var onTogglePin: (@MainActor (WeaveAsset) async -> Void)?
    @ObservationIgnored public var onRemoveAsset: (@MainActor (WeaveAsset) async -> Void)?
    @ObservationIgnored public var onRestoreAssets: (@MainActor ([WeaveAsset]) async -> Void)?
    @ObservationIgnored public var onPromoteToDesk: (@MainActor (WeaveAsset) async -> Void)?
    @ObservationIgnored public var onExtractOCR: (@MainActor (WeaveAsset) async -> String?)?
    @ObservationIgnored public var onUpdateText: (@MainActor (WeaveAsset, String) async -> Void)?
    @ObservationIgnored public var onApplyTransform: (@MainActor (TextTransformKind, WeaveAsset) async -> String?)?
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
        created.onEscape = { [weak self] in
            self?.handleEscape()
        }
        created.onKeyFocusLost = { [weak self] in
            guard let self, self.isSearchActive, self.editingAsset == nil else { return }
            self.dismiss()
        }

        self.dropHostView = hostView
        self.panel = created
    }

    public func shutDown() {
        cancelTimers()
        removeMonitors()
        dismissZoomPreview()
        isRevealed = false
        isSearchActive = false
        editingAsset = nil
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
        if weftSize != settings.weftSize {
            weftSize = settings.weftSize
            scrollOffset = 0
            if isRevealed {
                repositionPanel(on: screenUnderPointer())
            }
        }
    }

    public func setMistEnabled(_ enabled: Bool) {
        guard mistEnabled != enabled else { return }
        mistEnabled = enabled
        recomputeDisplayedItems()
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
        reduceTransparency = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
    }

    public func updateAssets(_ assets: [WeaveAsset]) {
        allAssets = assets
        recomputeDisplayedItems()
        for item in displayedItems.prefix(12) where item.kind == .image {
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

        onBeforeReveal?()

        hoverLeaveTimer?.invalidate()
        hoverLeaveTimer = nil

        let wasRevealed = isRevealed
        isSearchActive = openSearch
        if !openSearch {
            searchQuery = ""
        }
        recomputeDisplayedItems()

        if liveMonitoring {
            if panel == nil { install(liveMonitoring: true) }
            repositionPanel(on: targetScreen)
            if let panel {
                panel.ignoresMouseEvents = false
                if openSearch {
                    panel.holdsKey = true
                    panel.makeKeyAndOrderFront(nil)
                    searchFocusToken &+= 1
                } else {
                    panel.holdsKey = false
                    panel.orderFrontRegardless()
                }
            }
            installMonitorsIfNeeded()
        }

        isRevealed = true
        if !wasRevealed {
            gustToken &+= 1
            onVisibilityChanged?(true)
        } else if openSearch {
            searchFocusToken &+= 1
        }
    }

    public func dismiss() {
        guard isRevealed else { return }
        cancelTimers()
        dismissZoomPreview()
        removeMonitors()
        isRevealed = false
        isSearchActive = false
        searchQuery = ""
        editingAsset = nil
        selectedIDs.removeAll()
        hoveredAssetID = nil
        scrollOffset = 0
        cardHitRectsInWindow.removeAll()
        searchHitRectInWindow = .zero

        if let panel {
            panel.releaseKeyboard()
            panel.ignoresMouseEvents = true
            let panelRef = panel
            DispatchQueue.main.asyncAfter(deadline: .now() + (reduceMotion ? 0.02 : 0.24)) { [weak self] in
                guard let self, !self.isRevealed else { return }
                panelRef.orderOut(nil)
            }
        }
        onVisibilityChanged?(false)
    }

    public func toggleSearchMode() {
        if !isRevealed {
            reveal(openSearch: true, ignoreFullScreenCheck: true)
            return
        }
        isSearchActive.toggle()
        repositionPanel(on: screenUnderPointer())
        if isSearchActive {
            panel?.holdsKey = true
            panel?.makeKeyAndOrderFront(nil)
            searchFocusToken &+= 1
        } else {
            searchQuery = ""
            panel?.releaseKeyboard()
        }
    }

    public func handleEscape() {
        if editingAsset != nil {
            editingAsset = nil
            return
        }
        if !selectedIDs.isEmpty {
            selectedIDs.removeAll()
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
        if editingAsset != nil || isContextMenuOpen || isDraggingCard {
            panel.ignoresMouseEvents = false
            hoverLeaveTimer?.invalidate()
            hoverLeaveTimer = nil
            return
        }

        let inWindow = CGPoint(x: location.x - panel.frame.minX, y: panel.frame.maxY - location.y)
        let overCard = cardHitRectsInWindow.values.contains { $0.insetBy(dx: -8, dy: -8).contains(inWindow) }
        let overSearch = isSearchActive && !searchHitRectInWindow.isEmpty && searchHitRectInWindow.insetBy(dx: -8, dy: -8).contains(inWindow)
        let shouldAcceptMouse = overCard || overSearch

        if panel.ignoresMouseEvents == shouldAcceptMouse {
            panel.ignoresMouseEvents = !shouldAcceptMouse
        }

        let topBandKeepAlive = activeScreenFrame.maxY - location.y <= (WeaveWeftLayout.panelHeight(size: weftSize, searchVisible: isSearchActive) + 18)
        let keepOpen = insideIslandZone || overCard || overSearch || isSearchActive || !selectedIDs.isEmpty || topBandKeepAlive

        if keepOpen {
            hoverLeaveTimer?.invalidate()
            hoverLeaveTimer = nil
        } else if hoverLeaveTimer == nil {
            hoverLeaveTimer = Timer(timeInterval: 0.24, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.dismiss()
                }
            }
            if let hoverLeaveTimer {
                RunLoop.main.add(hoverLeaveTimer, forMode: .common)
            }
        }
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
            return
        }
        if !selectedIDs.isEmpty {
            selectedIDs.removeAll()
        }
        triggerCopy(for: asset, plainTextOnly: false, autoDismiss: isSearchActive)
    }

    public func handleCardPlainTextCopy(_ asset: WeaveAsset) {
        triggerCopy(for: asset, plainTextOnly: true, autoDismiss: isSearchActive)
    }

    public func handleCardDoubleClick(_ asset: WeaveAsset) {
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
            Task { await onQuickLook?(asset) }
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
            editingDraftText = text
            editingAsset = asset
            panel?.holdsKey = true
            panel?.makeKeyAndOrderFront(nil)
        } else if asset.kind == .image, !mistEnabled {
            runOCR(for: asset)
        }
    }

    public func commitInlineEdit() {
        guard let asset = editingAsset else { return }
        let next = editingDraftText
        editingAsset = nil
        if !isSearchActive {
            panel?.releaseKeyboard()
        }
        guard !next.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        Task {
            await onUpdateText?(asset, next)
        }
    }

    public func cancelInlineEdit() {
        editingAsset = nil
        if !isSearchActive {
            panel?.releaseKeyboard()
        }
    }

    public func triggerCopy(for asset: WeaveAsset, plainTextOnly: Bool, autoDismiss: Bool = false) {
        Task {
            let outcome = await onCopyAsset?(asset, plainTextOnly, autoDismiss) ?? .copiedOnly
            haptics.perform(.confirmation, reduceMotion: reduceMotion)
            let feedbackKey: String = {
                if outcome == .pastedDirectly { return "clipboard.pasted" }
                return plainTextOnly ? "clipboard.copiedPlainText" : "clipboard.copied"
            }()
            flashCopied(assetID: asset.id, key: feedbackKey)
            if autoDismiss {
                try? await Task.sleep(nanoseconds: 140_000_000)
                dismiss()
            }
        }
    }

    public func copySelectedItemsMerged(separator: String = "\n") {
        let targets = displayedItems.filter { selectedIDs.contains($0.id) }
        guard !targets.isEmpty else { return }
        if targets.count == 1, let single = targets.first {
            triggerCopy(for: single, plainTextOnly: false)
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
            triggerCopy(for: first, plainTextOnly: false)
        }
    }

    public func togglePin(_ asset: WeaveAsset) {
        undoStack.append(.toggledPin(assetID: asset.id, previousPinned: asset.isPinned))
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
        if asset.payloadLocation.isExternalUserFile {
            // Never delete external user files; simply take them off the Golden Weft.
            let ids = targets.map(\.id)
            hiddenFromWeftIDs.formUnion(ids)
            undoStack.append(.hiddenFromWeft(assetIDs: ids))
            recomputeDisplayedItems()
            return
        }
        undoStack.append(.removedSnapshots(assets: targets))
        Task {
            for item in targets {
                await onRemoveAsset?(item)
            }
        }
    }

    @discardableResult
    public func undoLastAction() -> Bool {
        guard let last = undoStack.popLast() else { return false }
        switch last {
        case .toggledPin(let assetID, let previousPinned):
            if let item = allAssets.first(where: { $0.id == assetID }), item.isPinned != previousPinned {
                Task { await onTogglePin?(item) }
            }
        case .hiddenFromWeft(let ids):
            hiddenFromWeftIDs.subtract(ids)
            recomputeDisplayedItems()
        case .removedSnapshots(let assets):
            Task { await onRestoreAssets?(assets) }
        }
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

    public func copyPath(for asset: WeaveAsset) {
        guard case .externalReference(let bookmark, let lastPath) = asset.payloadLocation else { return }
        let path = ClipboardDragProviderFactory.resolveExternalURL(bookmarkData: bookmark, lastKnownPath: lastPath)?.path ?? lastPath
        if onCopyText?(path) == true {
            flashCopied(assetID: asset.id, key: "clipboard.copied")
        }
    }

    public func shareAsset(_ asset: WeaveAsset) {
        guard let panel, let contentView = panel.contentView else { return }
        var shareItems: [Any] = []
        if let text = asset.readableText {
            shareItems.append(text)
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
        guard let newest = displayedItems.last else { return }
        triggerCopy(for: newest, plainTextOnly: plainTextOnly, autoDismiss: true)
    }

    public func setCardHovering(_ asset: WeaveAsset, hovering: Bool) {
        if hovering {
            hoveredAssetID = asset.id
            if hoverZoomEnabled && !mistEnabled {
                scheduleZoomPreview(for: asset)
            }
        } else if hoveredAssetID == asset.id {
            hoveredAssetID = nil
            dismissZoomPreview()
        }
    }

    public func setDragging(_ dragging: Bool) {
        isDraggingCard = dragging
        if dragging { dismissZoomPreview() }
    }

    public func setContextMenuOpen(_ open: Bool) {
        isContextMenuOpen = open
    }

    // MARK: - Scroll & Keyboard Events

    private func handleScrollWheel(_ event: NSEvent) {
        let delta = abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY)
            ? event.scrollingDeltaX
            : event.scrollingDeltaY
        let maxOffset = WeaveWeftLayout.maxScrollOffset(
            count: displayedItems.count,
            width: panelWidth,
            size: weftSize,
            pinnedCount: isSearchActive ? 0 : pinnedCount
        )
        guard maxOffset > 0 else {
            scrollOffset = 0
            return
        }
        scrollOffset = min(maxOffset, max(0, scrollOffset + delta))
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
           let num = Int(ch), (1...9).contains(num) {
            let idx = displayedItems.count - num
            if idx >= 0 && idx < displayedItems.count {
                triggerCopy(for: displayedItems[idx], plainTextOnly: modifiers.contains(.shift), autoDismiss: isSearchActive)
                return true
            }
        }
        if !isSearchActive && editingAsset == nil {
            if event.keyCode == 49, let hoveredID = hoveredAssetID,
               let asset = displayedItems.first(where: { $0.id == hoveredID }) { // Space -> QuickLook
                Task { await onQuickLook?(asset) }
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
        } else if isSearchActive && editingAsset == nil && (event.keyCode == 36 || event.keyCode == 76) {
            submitSearchMatch(plainTextOnly: modifiers.contains(.shift))
            return true
        }
        return false
    }

    // MARK: - Private Helpers

    private func recomputeDisplayedItems() {
        let result = WeaveWeftCatalog.orderedItems(
            from: allAssets,
            hiddenIDs: hiddenFromWeftIDs,
            searchQuery: isSearchActive ? searchQuery : "",
            mistEnabled: mistEnabled
        )
        displayedItems = result.items
        pinnedCount = result.pinnedCount
        let maxOffset = WeaveWeftLayout.maxScrollOffset(
            count: displayedItems.count,
            width: panelWidth,
            size: weftSize,
            pinnedCount: isSearchActive ? 0 : pinnedCount
        )
        scrollOffset = min(scrollOffset, maxOffset)
    }

    private func flashCopied(assetID: UUID, key: String) {
        copiedIDs.insert(assetID)
        copiedFeedbackByID[assetID] = key
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_150_000_000)
            self?.copiedIDs.remove(assetID)
            self?.copiedFeedbackByID.removeValue(forKey: assetID)
        }
    }

    private func repositionPanel(on screen: NSScreen?) {
        guard let screen = screen ?? screenUnderPointer() else { return }
        activeScreenFrame = screen.frame
        let visible = screen.visibleFrame
        panelWidth = visible.width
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
        guard liveMonitoring, isRevealed, hoveredAssetID == asset.id, !mistEnabled else { return }
        let zoom = zoomPanel ?? WeaveWeftZoomPanel()
        zoomPanel = zoom
        let thumb = thumbnailProvider?(asset.id)
        let preview = WeaveWeftZoomPreviewView(
            asset: asset,
            thumbnail: thumb,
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
    }

    private func installMonitorsIfNeeded() {
        if clickOutsideMonitor == nil {
            clickOutsideMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.isRevealed, !self.isContextMenuOpen, self.editingAsset == nil else { return }
                    let point = NSEvent.mouseLocation
                    // Clicking the system menu bar or anywhere outside active cards dismisses cleanly.
                    guard let panel = self.panel else { return }
                    if point.y > panel.frame.maxY {
                        self.dismiss()
                        return
                    }
                    let inWindow = CGPoint(x: point.x - panel.frame.minX, y: panel.frame.maxY - point.y)
                    let hitCard = self.cardHitRectsInWindow.values.contains { $0.contains(inWindow) }
                    let hitSearch = self.isSearchActive && self.searchHitRectInWindow.contains(inWindow)
                    if !hitCard && !hitSearch {
                        self.dismiss()
                    }
                }
            }
        }
        if keyMonitor == nil {
            keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, self.isRevealed else { return event }
                return self.handleKeyEvent(event) ? nil : event
            }
        }
    }

    private func removeMonitors() {
        if let clickOutsideMonitor {
            NSEvent.removeMonitor(clickOutsideMonitor)
            self.clickOutsideMonitor = nil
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
    }
}

private struct WeaveWeftZoomPreviewView: View {
    let asset: WeaveAsset
    let thumbnail: NSImage?
    let accentMaterial: JadeMaterial

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let thumbnail {
                Image(nsImage: thumbnail)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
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
        .environment(\.colorScheme, .light)
    }
}
