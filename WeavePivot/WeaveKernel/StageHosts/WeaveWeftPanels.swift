import AppKit
import Observation
import os
import QuickLookUI
import SwiftUI
import UniformTypeIdentifiers
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveDesignSystem
import WeaveMediaUI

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

    func releaseKey(from panel: NSPanel, deferOrderOut: Bool = false) {
        guard !isReleasing, panel.isKeyWindow else { return }
        isReleasing = true
        defer { isReleasing = false }
        if NSApp?.isActive == true,
           let mainWindow = NSApp?.mainWindow,
           mainWindow !== panel,
           mainWindow.isVisible,
           mainWindow.isOnActiveSpace,
           !mainWindow.isMiniaturized,
           mainWindow.canBecomeKey {
            mainWindow.makeKey()
            return
        }
        // Transfer key momentarily to an offscreen 1×1 invisible non-activating panel and order it out:
        // AppKit resets `NSApp.keyWindow = nil` cleanly while `panel` stays continuously ordered on screen
        // with zero visual flicker and zero tracking-area teardown. When `deferOrderOut` is enabled on
        // live collapse springs, `makeKey()` immediately drops key focus on Turn 1 (~6 ms IMK deactivate)
        // and `orderOut(nil)` runs on Turn 2 (~7 ms SkyLight key-candidate resolution) so both stay inside
        // the 8.33 ms 120 Hz frame budget instead of stacking into a single 15+ ms frame drop.
        sink.orderFrontRegardless()
        sink.makeKey()
        if deferOrderOut {
            let sinkPanel = sink
            DispatchQueue.main.async {
                if sinkPanel.isVisible {
                    sinkPanel.orderOut(nil)
                }
            }
        } else {
            sink.orderOut(nil)
        }
    }
}

/// Flipped, layer-backed clipping stage hosting `WeaveWeftDropHostView` so reveal/dismiss slides
/// run 100% on CoreAnimation's GPU compositor (`transform.translation.y` + `opacity`) without
/// triggering SwiftUI view-tree re-evaluations or Canvas redraws.
@MainActor
final class WeaveWeftStageView: NSView {
    override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

/// Transparent full-width top-edge panel hosting the Golden Weft (`金纬`, `ADR-021`, `CLP-13`..`CLP-16`).
/// Non-activating panel that receives key events only while the host requests keyboard ownership.
@MainActor
final class WeaveWeftPanel: NSPanel {
    var holdsKey = false
    weak var dropHostView: WeaveWeftDropHostView?
    var onScroll: ((NSEvent) -> Bool)?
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
        canHide = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        acceptsMouseMovedEvents = true
        ignoresMouseEvents = true
        self.contentView = contentView
        self.dropHostView = contentView as? WeaveWeftDropHostView
    }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .scrollWheel, onScroll?(event) == true {
            return
        }
        if event.type == .rightMouseDown || (event.type == .leftMouseDown && event.modifierFlags.contains(.control)) {
            if onRightClick?(event) == true {
                return
            }
        }
        (dropHostView ?? (contentView as? WeaveWeftDropHostView))?.trackOutboundDrag(event)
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

/// Click-through full-height transparent panel dedicated to detached Golden Weft cards undergoing
/// gravity free-fall so they drop smoothly from the top cord all the way to the bottom edge of the
/// display without clipping or intercepting pointer/keyboard events.
@MainActor
final class WeaveWeftFreeFallPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init() {
        super.init(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 2)
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        isMovable = false
        isMovableByWindowBackground = false
        hidesOnDeactivate = false
        canHide = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        ignoresMouseEvents = true
    }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}

/// First-mouse hosting view so single/right clicks on Golden Weft cards work immediately without activating the app.
@MainActor
final class WeaveWeftFirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Drop-accepting root NSView hosting `WeaveWeftView` so Finder files can be dropped onto the Golden Weft (`CLP-15`).
@MainActor
final class WeaveWeftDropHostView: NSView, NSDraggingSource {
    struct OutboundDrag {
        let assets: [WeaveAsset]
        let thumbnail: NSImage?
    }

    private let hostingView: WeaveWeftFirstMouseHostingView<AnyView>
    var onFilesDropped: (([URL]) -> Void)?
    var onDragHoverChanged: ((Bool) -> Void)?
    var outboundDragAt: ((CGPoint) -> OutboundDrag?)?
    var prepareDragItems: (([WeaveAsset]) async -> [NSPasteboardItem])?
    var onOutboundDragChanged: ((Bool) -> Void)?
    private var dragPress: (location: CGPoint, drag: OutboundDrag)?
    private var lastDraggedEvent: NSEvent?
    private var dragPreparation: Task<Void, Never>?
    private(set) var hasActiveDragSession = false
    private let activeDragOperationMaskRaw = OSAllocatedUnfairLock(initialState: NSDragOperation.copy.rawValue)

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
    required init?(coder: NSCoder) { nil }

    isolated deinit {
        dragPreparation?.cancel()
        dragPreparation = nil
        dragPress = nil
        lastDraggedEvent = nil
        hasActiveDragSession = false
        onFilesDropped = nil
        onDragHoverChanged = nil
        outboundDragAt = nil
        prepareDragItems = nil
        onOutboundDragChanged = nil
    }

    func trackOutboundDrag(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            guard !hasActiveDragSession else { return }
            cancelDragPreparation()
            guard !event.modifierFlags.contains(.control),
                  let drag = outboundDragAt?(event.locationInWindow) else { return }
            dragPress = (event.locationInWindow, drag)
        case .leftMouseDragged:
            guard !hasActiveDragSession else { return }
            if dragPreparation != nil {
                lastDraggedEvent = event
                return
            }
            guard let press = dragPress,
                  let prepareDragItems else { return }
            let point = event.locationInWindow
            guard hypot(point.x - press.location.x, point.y - press.location.y) >= 12 else { return }
            dragPress = nil
            lastDraggedEvent = event
            dragPreparation = Task { [weak self] in
                let items = await prepareDragItems(press.drag.assets)
                guard !Task.isCancelled else { return }
                self?.startOutboundDrag(items, drag: press.drag)
            }
            onOutboundDragChanged?(true)
        case .leftMouseUp:
            cancelDragPreparation()
        default:
            break
        }
    }

    @discardableResult
    func cancelDragPreparation() -> Bool {
        dragPress = nil
        lastDraggedEvent = nil
        guard let dragPreparation else { return false }
        dragPreparation.cancel()
        self.dragPreparation = nil
        onOutboundDragChanged?(false)
        return true
    }

    private func startOutboundDrag(_ pasteboardItems: [NSPasteboardItem], drag: OutboundDrag) {
        let event = lastDraggedEvent
        lastDraggedEvent = nil
        dragPreparation = nil
        guard let event, let window, window.isVisible, (NSEvent.pressedMouseButtons & 1) != 0,
              !pasteboardItems.isEmpty else {
            onOutboundDragChanged?(false)
            return
        }

        let pointer = convert(window.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)
        let primaryType: UTType = pasteboardItems.first.flatMap { pasteboardItem in
            let fileType = pasteboardItem.string(forType: .fileURL).flatMap(URL.init(string:)).flatMap {
                UTType(filenameExtension: $0.pathExtension)
            }
            let imageType = pasteboardItem.types.lazy.compactMap { UTType($0.rawValue) }.first {
                $0.conforms(to: .image)
            }
            let fallbackType: UTType = pasteboardItem.types.contains(.string) ? .plainText : .item
            return fileType ?? imageType ?? fallbackType
        } ?? .item
        let fallbackIcon: NSImage? = drag.thumbnail == nil ? JadeFileIconCache.icon(for: primaryType) : nil
        let plaque = JadeDragPlaqueRenderer.render(
            JadeDragPlaqueSpec(
                title: drag.assets.first?.preferredDisplayTitle ?? "WeavePivot",
                thumbnail: drag.thumbnail,
                icon: fallbackIcon,
                itemCount: max(1, pasteboardItems.count),
                palette: .obsidianGold,
                isDark: true
            ),
            scale: window.backingScaleFactor
        )
        let plaqueFrame = JadeDragPhysicsSpec.draggingFrame(around: pointer, plaqueSize: plaque.size)
        let emptyStub = NSImage(size: NSSize(width: 1, height: 1))
        let items = pasteboardItems.enumerated().map { index, pasteboardItem in
            let dragItem = NSDraggingItem(pasteboardWriter: pasteboardItem)
            if index == 0 {
                dragItem.setDraggingFrame(plaqueFrame, contents: plaque.image)
            } else {
                dragItem.setDraggingFrame(
                    NSRect(x: plaqueFrame.midX, y: plaqueFrame.midY, width: 1, height: 1),
                    contents: emptyStub
                )
            }
            return dragItem
        }

        let maskRaw = PasteboardBroker.outboundDragOperationMask(for: pasteboardItems).rawValue
        activeDragOperationMaskRaw.withLock { $0 = maskRaw }
        hasActiveDragSession = true
        JadeDragFeedback.performLiftHaptic()
        let session = beginDraggingSession(with: items, event: event, source: self)
        session.draggingFormation = .none
        session.animatesToStartingPositionsOnCancelOrFail = true
    }

    nonisolated func draggingSession(
        _ session: NSDraggingSession,
        sourceOperationMaskFor context: NSDraggingContext
    ) -> NSDragOperation {
        NSDragOperation(rawValue: activeDragOperationMaskRaw.withLock { $0 })
    }

    nonisolated func draggingSession(
        _ session: NSDraggingSession,
        endedAt screenPoint: NSPoint,
        operation: NSDragOperation
    ) {
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                self.hasActiveDragSession = false
                if !operation.isEmpty {
                    JadeDragFeedback.performDropSettleHaptic()
                }
                self.onOutboundDragChanged?(false)
            }
        } else {
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.hasActiveDragSession = false
                if !operation.isEmpty {
                    JadeDragFeedback.performDropSettleHaptic()
                }
                self.onOutboundDragChanged?(false)
            }
        }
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

@MainActor
final class WeaveWeftSharingSession {
    struct Target {
        let title: String
        let perform: @MainActor ([Any]) -> Void
    }

    private let token = UUID()
    private var items: [Any]
    private var isDismissalScheduled = false
    private let resolveTargets: @MainActor ([Any]) -> [Target]
    private let canShare: @MainActor (WeaveWeftSharingSession) -> Bool
    private let onDismiss: @MainActor (WeaveWeftSharingSession) -> Void

    init(
        items: [Any],
        resolveTargets: (@MainActor ([Any]) -> [Target])? = nil,
        canShare: @escaping @MainActor (WeaveWeftSharingSession) -> Bool = { _ in true },
        onDismiss: @escaping @MainActor (WeaveWeftSharingSession) -> Void
    ) {
        self.items = items
        self.resolveTargets = resolveTargets ?? Self.systemTargets
        self.canShare = canShare
        self.onDismiss = onDismiss
    }

    func show(relativeTo anchor: NSRect, of view: NSView, title: String, emptyMessage: String) {
        guard let window = view.window else {
            close()
            return
        }
        let point = window.convertPoint(toScreen: view.convert(CGPoint(x: anchor.midX, y: anchor.minY), to: nil))
        JadeMenuPresenter.shared.presentContextMenu(
            at: point,
            in: window,
            token: token,
            entries: entries(title: title, emptyMessage: emptyMessage),
            accentMaterial: .obsidianGold,
            surfacePalette: .obsidianGold,
            onDismiss: { [weak self] in self?.scheduleDismissal() }
        )
    }

    func entries(title: String, emptyMessage: String) -> [JadeMenuEntry] {
        guard !items.isEmpty, canShare(self) else { return [] }
        let targets = resolveTargets(items)
        let heading = JadeMenuEntry.section(title, id: "weft.share.title")
        if targets.isEmpty {
            return [heading, .section(emptyMessage, id: "weft.share.noServices")]
        }
        return [heading] + targets.enumerated().map { index, target in
            .item(target.title, id: "weft.share.target.\(index)") { [weak self] in
                self?.perform(target)
            }
        }
    }

    func close() {
        items.removeAll()
        JadeMenuPresenter.shared.dismiss(token: token, immediately: true)
        scheduleDismissal()
    }

    private func perform(_ target: Target) {
        guard !items.isEmpty, canShare(self) else { return }
        let payload = items
        items.removeAll()
        target.perform(payload)
    }

    private func scheduleDismissal() {
        guard !isDismissalScheduled else { return }
        isDismissalScheduled = true
        // The menu orders out before dispatching the selected row on the same event turn.
        Task { @MainActor [self] in
            items.removeAll()
            onDismiss(self)
        }
    }

    private static func systemTargets(for items: [Any]) -> [Target] {
        let names: [NSSharingService.Name] = [
            .sendViaAirDrop, .composeMessage, .composeEmail, .addToSafariReadingList,
            .addToIPhoto, .useAsDesktopPicture, .cloudSharing
        ]
        return names.compactMap { name in
            guard let service = NSSharingService(named: name), service.canPerform(withItems: items) else { return nil }
            return Target(title: service.title) { payload in
                guard service.canPerform(withItems: payload) else { return }
                service.perform(withItems: payload)
            }
        }
    }
}

/// Optional centered hover-zoom floating preview panel (`CLP-15`).
@MainActor
final class WeaveWeftZoomPanel: NSPanel {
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
        hasShadow = false
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Stage coordinator for WeavePivot's Golden Weft (`金纬`, `ADR-021`, `CLP-13`..`CLP-17`).
/// Strictly decoupled from feature plugins through callback injection wired in `ApplicationController`.

struct WeaveWeftZoomPreviewView: View {
    let asset: WeaveAsset
    @Bindable var host: WeaveWeftHost
    let accentMaterial: JadeMaterial

    var body: some View {
        let _ = host.thumbnailRevision
        let thumbnail = host.thumbnailProvider?(asset.id)
        let isVideo = JadeIconName.forAsset(asset) == .video

        VStack(alignment: .leading, spacing: 8) {
            if asset.isMultiFileBundle {
                let paths = asset.allExternalFilePaths
                let gridPaths = Array(paths.prefix(4).enumerated())
                JadeUniformGridLayout(.fixed(2), columnSpacing: 8, rowSpacing: 8) {
                    ForEach(gridPaths, id: \.offset) { _, path in
                        let tileThumb = host.filePathThumbnailProvider?(path)
                            ?? (path == paths.first ? thumbnail : nil)
                        let tileVideo = WeftSlipcasePreviewTileView.isVideoPath(path)
                        let tileImage = WeftSlipcasePreviewTileView.isImagePath(path)
                        VStack(spacing: 4) {
                            ZStack {
                                if let tileThumb {
                                    Color.clear
                                        .overlay(alignment: (!tileVideo && !tileImage) ? .top : .center) {
                                            Image(nsImage: tileThumb)
                                                .resizable()
                                                .interpolation(.high)
                                                .scaledToFill()
                                        }
                                        .clipped()
                                        .overlay {
                                            if tileVideo {
                                                JadeVideoPlayBadge(diameter: 24)
                                            }
                                        }
                                } else {
                                    Image(nsImage: JadeFileIconCache.shared.icon(forFilePath: path))
                                        .resizable()
                                        .scaledToFit()
                                        .frame(width: 44, height: 44)
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .frame(height: 92)
                            .background(ObsidianGoldPalette.shell)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(ObsidianGoldPalette.warmWashHover, lineWidth: 0.8)
                            )

                            JadeAssetTitlePlaque(title: URL(fileURLWithPath: path).lastPathComponent, size: .compact)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            } else {
                let artifactForm = WeftArtifactClassifier.classify(asset)
                switch artifactForm {
                case .bambooCodeSlip, .filmReelFrame, .acousticJadeDisc, .pigmentColorDish, .sealedArchiveCasket:
                    JadeInspectorArtifactPreviewCard(asset: asset, height: 296, thumbnail: thumbnail, isMasked: false)
                default:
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
                        .padding(4)
                        .background(ObsidianGoldPalette.shell)
                        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .strokeBorder(ObsidianGoldPalette.warmWashHover, lineWidth: 0.8)
                        )
                    } else {
                        if asset.kind == .text {
                            Text(asset.preferredDisplayTitle)
                                .font(JadeTypography.cardTitleProminent)
                                .foregroundStyle(ObsidianGoldPalette.primaryText)
                                .lineLimit(1)
                        } else {
                            JadeAssetTitlePlaque(title: asset.preferredDisplayTitle, size: .standard, maxWidth: 300)
                        }
                        Text(asset.readableText ?? asset.defaultSearchableText)
                            .font(JadeTypography.code)
                            .foregroundStyle(ObsidianGoldPalette.primaryText)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                            .padding(10)
                            .clipped()
                            .background(ObsidianGoldPalette.shell, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(ObsidianGoldPalette.warmWashHover, lineWidth: 0.8)
                            )
                    }
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(ObsidianGoldPalette.tile)
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(ObsidianGoldPalette.burnished.opacity(0.45), lineWidth: 1.0)
                )
        )
        .environment(\.jadeAccentMaterial, .obsidianGold)
        .environment(\.jadeSurfacePalette, .obsidianGold)
        .environment(\.jadeAppearance, host.appearancePreferences)
        .environment(\.jadeTypography, JadeTypographyScale(preferences: host.appearancePreferences))
        .environment(\.colorScheme, .dark)
        .fontDesign(host.appearancePreferences.fontStyle.swiftUIDesign)
        .onAppear {
            if ThumbnailService.supportsThumbnail(for: asset) {
                host.requestThumbnail?(asset)
            }
        }
    }
}
