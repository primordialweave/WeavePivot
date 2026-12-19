import AppKit
import Observation
import SwiftUI
import UniformTypeIdentifiers
import VisionKit
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveDesignSystem
import WeaveMediaUI

/// Pure opacity scroll math for Jade Pinning floating reference windows (`青玉贴屏`, ADR-018 #4).
public enum JadePinOpacityModel {
    public static let minOpacity: Double = 0.25
    public static let maxOpacity: Double = 1.0

    public static func adjusted(current: Double, deltaY: CGFloat) -> Double {
        let clampedCurrent = min(maxOpacity, max(minOpacity, current))
        let next = clampedCurrent + Double(deltaY) * 0.02
        return min(maxOpacity, max(minOpacity, next))
    }
}

/// Pure scroll-to-zoom math for Jade Pinning 2.0 (`CAP-P2-04`).
public enum JadePinZoomModel {
    public static let minScale: CGFloat = 0.35
    public static let maxScale: CGFloat = 3.0

    public static func adjustedScale(current: CGFloat, deltaY: CGFloat) -> CGFloat {
        let next = current * (1.0 + deltaY * 0.012)
        return min(maxScale, max(minScale, next))
    }

    public static func scaledFrame(
        currentFrame: CGRect,
        baseSize: CGSize,
        nextScale: CGFloat
    ) -> CGRect {
        let clampedScale = min(maxScale, max(minScale, nextScale))
        let nextW = max(140, min(2400, (baseSize.width * clampedScale).rounded()))
        let nextH = max(90, min(1800, (baseSize.height * clampedScale).rounded()))
        let cx = currentFrame.midX
        let cy = currentFrame.midY
        return CGRect(
            x: (cx - nextW * 0.5).rounded(),
            y: (cy - nextH * 0.5).rounded(),
            width: nextW,
            height: nextH
        )
    }
}

/// Screen-edge fold dock geometry turning a pinned reference into an unobtrusive `8pt` Celadon Jade micro-tab (`CAP-P2-04`).
public enum JadePinEdgeDock: Equatable, Sendable {
    case leading
    case trailing

    public static let microTabWidth: CGFloat = 10
    public static let microTabHeight: CGFloat = 78

    /// Computes the folded `8-10 pt` micro-tab rect pinned flush to the target screen edge.
    public static func foldedFrame(for originalFrame: CGRect, edge: JadePinEdgeDock, on screenVisibleFrame: CGRect) -> CGRect {
        let y = min(
            max(screenVisibleFrame.minY + 12, originalFrame.midY - microTabHeight * 0.5),
            screenVisibleFrame.maxY - microTabHeight - 12
        )
        let x: CGFloat = edge == .leading
            ? screenVisibleFrame.minX
            : (screenVisibleFrame.maxX - microTabWidth)
        return CGRect(x: x.rounded(), y: y.rounded(), width: microTabWidth, height: microTabHeight)
    }

    /// Detects if `frame` was dragged flush against a screen's left or right edge (`<= threshold`).
    public static func detectedFlushEdge(frame: CGRect, in screenVisibleFrame: CGRect, threshold: CGFloat = 4) -> JadePinEdgeDock? {
        if frame.minX <= screenVisibleFrame.minX + threshold {
            return .leading
        }
        if frame.maxX >= screenVisibleFrame.maxX - threshold {
            return .trailing
        }
        return nil
    }
}

/// Pure hit-testing geometry for the top-right action bar of a `JadePinnedWindow` so that even while
/// click-through lock is enabled, hovering over the top-right control strip cleanly restores hit-testing.
public enum JadePinInteractionGeometry {
    public static func controlStripRect(in windowBounds: CGRect, buttonCount: Int) -> CGRect {
        let count = max(2, buttonCount)
        let stripWidth = CGFloat(count) * 24 + CGFloat(max(0, count - 1)) * 6 + 22
        let stripHeight: CGFloat = 44
        return CGRect(
            x: max(0, windowBounds.maxX - stripWidth),
            y: max(0, windowBounds.maxY - stripHeight),
            width: min(windowBounds.width, stripWidth),
            height: min(windowBounds.height, stripHeight)
        )
    }

    public static func isPointInControlStrip(
        screenPoint: CGPoint,
        windowFrame: CGRect,
        buttonCount: Int
    ) -> Bool {
        guard windowFrame.contains(screenPoint) else { return false }
        let local = CGPoint(x: screenPoint.x - windowFrame.minX, y: screenPoint.y - windowFrame.minY)
        return controlStripRect(in: CGRect(origin: .zero, size: windowFrame.size), buttonCount: buttonCount)
            .contains(local)
    }

    public static func shouldStartWindowDrag(
        atWindowPoint point: CGPoint,
        windowSize: CGSize,
        isTextPayload: Bool,
        buttonCount: Int,
        resizeEdgeInset: CGFloat = 6
    ) -> Bool {
        let bounds = CGRect(origin: .zero, size: windowSize)
        guard bounds.contains(point) else { return false }
        if point.x <= resizeEdgeInset || point.x >= windowSize.width - resizeEdgeInset
            || point.y <= resizeEdgeInset || point.y >= windowSize.height - resizeEdgeInset {
            return false
        }
        if controlStripRect(in: bounds, buttonCount: buttonCount).contains(point) {
            return false
        }
        if isTextPayload {
            return point.y >= windowSize.height - 46
        }
        return true
    }
}

/// Content rendered inside a floating Jade Pinning (`青玉贴屏 2.0`, `CAP-P2-04`, `CAP-P3-01`) reference panel (`CLP-17`, ADR-018 #4).
public enum JadePinnedPayload {
    case image(NSImage)
    case text(title: String, body: String, onCopy: @MainActor (String) -> Void)
    /// Dual-image Diff Curtain & translucent overlay comparison pin with one-click animated GIF export (`CAP-P3-01`).
    case diffComparison(before: NSImage, after: NSImage, onExportGIF: @MainActor (CaptureDiffGIFStyle) async -> Bool)

    var isText: Bool {
        if case .text = self { return true }
        return false
    }

    var isDiffComparison: Bool {
        if case .diffComparison = self { return true }
        return false
    }

    var controlButtonCount: Int {
        switch self {
        case .image, .text: 4
        case .diffComparison: 5
        }
    }
}

@MainActor
@Observable
private final class JadePinnedViewModel {
    var payload: JadePinnedPayload
    var isClickThrough = false
    var isPointerOverControlStrip = false
    var isLiveTextEnabled = false
    var foldedEdge: JadePinEdgeDock? = nil
    var pickedColorToast: String? = nil
    var diffMode: CaptureDiffComparisonMode = .curtainSplit
    var diffSplitFraction: CGFloat = 0.5
    var diffBlendOpacity: Double = 0.5

    init(payload: JadePinnedPayload) {
        self.payload = payload
    }
}

@MainActor
private final class JadePinnedHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { true }
}

/// Snapshot of a pinned window's visual transform preserved across close & reopen (`O-01`, `CAP-P2-04`).
public struct JadePinnedWindowRestoreState: Equatable, Sendable {
    public let zoomScale: CGFloat
    public let opacity: Double
    public let frame: CGRect

    public init(zoomScale: CGFloat, opacity: Double, frame: CGRect) {
        self.zoomScale = zoomScale
        self.opacity = opacity
        self.frame = frame
    }
}

/// Always-on-top borderless Liquid Celadon floating reference window (`青玉贴屏 2.0`, `CLP-17`, `CAP-P2-04`).
/// Supports VisionKit Live Text selection, scroll-to-zoom, `⌥`+scroll opacity, screen-edge `8pt` Jade micro-tab folding,
/// `⌥`+Click eyedropper (HEX + OKLCH), `Space` quick annotate, `⌘`+Drag direct file-promise drag-out, and click-through lock.
final class JadePinnedWindow: NSPanel, NSDraggingSource {
    private let localize: (String) -> String
    private let filenameTemplateProvider: @MainActor () -> String
    private let onClose: @MainActor () -> Void
    private let onRequestAnnotate: (@MainActor (NSImage) -> Void)?
    private let onColorPicked: (@MainActor (String) -> Void)?
    private let isTextPayload: Bool
    private let controlButtonCount: Int
    private let viewModel: JadePinnedViewModel
    private let baseWindowSize: CGSize
    private var zoomScale: CGFloat = 1.0
    private var preFoldFrame: CGRect?
    private var globalPassThroughMonitor: Any?
    private var localPassThroughMonitor: Any?
    private var activePromiseDelegate: JadePinFilePromiseDelegate?

    var clickThroughEnabled: Bool { viewModel.isClickThrough }
    var isFoldedToEdge: Bool { viewModel.foldedEdge != nil }
    var currentZoomScale: CGFloat { zoomScale }
    var currentImage: NSImage? {
        if case .image(let img) = viewModel.payload { return img }
        return nil
    }

    override var canBecomeKey: Bool { true }

    convenience init(
        image: NSImage,
        localize: @escaping (String) -> String = { $0 },
        filenameTemplateProvider: @escaping @MainActor () -> String = { CaptureFilenameFormatter.defaultTemplate },
        onRequestAnnotate: (@MainActor (NSImage) -> Void)? = nil,
        onColorPicked: (@MainActor (String) -> Void)? = nil,
        onClose: @escaping @MainActor () -> Void
    ) {
        self.init(
            payload: .image(image),
            localize: localize,
            filenameTemplateProvider: filenameTemplateProvider,
            onRequestAnnotate: onRequestAnnotate,
            onColorPicked: onColorPicked,
            onClose: onClose
        )
    }

    init(
        payload: JadePinnedPayload,
        localize: @escaping (String) -> String = { $0 },
        filenameTemplateProvider: @escaping @MainActor () -> String = { CaptureFilenameFormatter.defaultTemplate },
        onRequestAnnotate: (@MainActor (NSImage) -> Void)? = nil,
        onColorPicked: (@MainActor (String) -> Void)? = nil,
        onClose: @escaping @MainActor () -> Void
    ) {
        self.localize = localize
        self.filenameTemplateProvider = filenameTemplateProvider
        self.onClose = onClose
        self.onRequestAnnotate = onRequestAnnotate
        self.onColorPicked = onColorPicked
        self.isTextPayload = payload.isText
        self.controlButtonCount = payload.controlButtonCount
        self.viewModel = JadePinnedViewModel(payload: payload)

        let initialSize: CGSize
        switch payload {
        case .image(let image):
            initialSize = Self.preferredWindowSize(for: image.size)
        case .diffComparison(let before, let after, _):
            let maxSize = CGSize(
                width: max(before.size.width, after.size.width),
                height: max(before.size.height, after.size.height)
            )
            initialSize = Self.preferredWindowSize(for: maxSize)
        case .text(_, let body, _):
            let lines = max(3, min(14, body.components(separatedBy: .newlines).count))
            initialSize = CGSize(width: 320, height: CGFloat(84 + lines * 18))
        }
        self.baseWindowSize = initialSize

        super.init(
            contentRect: CGRect(origin: .zero, size: initialSize),
            styleMask: [.borderless, .nonactivatingPanel, .resizable],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        isMovable = true
        isMovableByWindowBackground = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        canHide = false
        acceptsMouseMovedEvents = true
        minSize = NSSize(width: 140, height: 90)
        center()

        contentView = JadePinnedHostingView(
            rootView: JadePinnedContentView(
                model: viewModel,
                localize: localize,
                onToggleLiveText: { [weak self] in
                    self?.viewModel.isLiveTextEnabled.toggle()
                },
                onToggleFold: { [weak self] in
                    self?.toggleEdgeFold()
                },
                onToggleClickThrough: { [weak self] in
                    self?.toggleClickThrough()
                },
                onClose: { [weak self] in
                    self?.performCloseAction()
                }
            )
            .environment(\.jadeTooltipActiveAlways, true)
        )
    }

    isolated deinit {
        removePassThroughEscapeMonitors()
    }

    /// Captures the current zoom, opacity, and unfolded frame so reopening restores the user's exact presentation (`O-01`).
    func captureRestoreState() -> JadePinnedWindowRestoreState {
        JadePinnedWindowRestoreState(
            zoomScale: zoomScale,
            opacity: Double(alphaValue),
            frame: preFoldFrame ?? frame
        )
    }

    /// Re-applies a previously saved zoom, opacity, and frame (`O-01`).
    func applyRestoreState(_ state: JadePinnedWindowRestoreState) {
        let clampedScale = min(JadePinZoomModel.maxScale, max(JadePinZoomModel.minScale, state.zoomScale))
        zoomScale = clampedScale
        let clampedOpacity = min(JadePinOpacityModel.maxOpacity, max(JadePinOpacityModel.minOpacity, state.opacity))
        alphaValue = CGFloat(clampedOpacity)
        if state.frame.width >= minSize.width, state.frame.height >= minSize.height {
            setFrame(state.frame, display: true)
        } else {
            let scaled = JadePinZoomModel.scaledFrame(currentFrame: frame, baseSize: baseWindowSize, nextScale: clampedScale)
            setFrame(scaled, display: true)
        }
    }

    /// Replaces the displayed image in place (e.g. after `Space` inline annotation commit).
    func updatePinnedImage(_ image: NSImage) {
        viewModel.payload = .image(image)
    }

    func toggleEdgeFold(edge explicitEdge: JadePinEdgeDock? = nil) {
        if viewModel.foldedEdge != nil {
            unfoldFromEdge()
        } else {
            let screen = self.screen ?? NSScreen.main
            let visible = screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
            let edge = explicitEdge ?? (frame.midX < visible.midX ? .leading : .trailing)
            foldToEdge(edge, in: visible)
        }
    }

    func foldToEdge(_ edge: JadePinEdgeDock, in visibleFrame: CGRect) {
        guard viewModel.foldedEdge == nil else { return }
        preFoldFrame = frame
        viewModel.foldedEdge = edge
        minSize = NSSize(width: JadePinEdgeDock.microTabWidth, height: JadePinEdgeDock.microTabHeight)
        let target = JadePinEdgeDock.foldedFrame(for: frame, edge: edge, on: visibleFrame)
        setFrame(target, display: true, animate: !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }

    func unfoldFromEdge() {
        guard viewModel.foldedEdge != nil else { return }
        viewModel.foldedEdge = nil
        minSize = NSSize(width: 140, height: 90)
        if let saved = preFoldFrame {
            setFrame(saved, display: true, animate: !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
            preFoldFrame = nil
        }
    }

    func toggleClickThrough() {
        setClickThrough(!viewModel.isClickThrough)
    }

    func setClickThrough(_ enabled: Bool) {
        viewModel.isClickThrough = enabled
        if enabled {
            viewModel.isLiveTextEnabled = false
            installPassThroughEscapeMonitors()
            updatePassThroughHitTesting(forScreenPoint: NSEvent.mouseLocation)
        } else {
            removePassThroughEscapeMonitors()
            viewModel.isPointerOverControlStrip = false
            ignoresMouseEvents = false
        }
    }

    func updatePassThroughHitTesting(forScreenPoint screenPoint: CGPoint) {
        guard viewModel.isClickThrough else {
            if ignoresMouseEvents { ignoresMouseEvents = false }
            if viewModel.isPointerOverControlStrip {
                viewModel.isPointerOverControlStrip = false
            }
            return
        }
        let overControls = JadePinInteractionGeometry.isPointInControlStrip(
            screenPoint: screenPoint,
            windowFrame: frame,
            buttonCount: controlButtonCount
        )
        if viewModel.isPointerOverControlStrip != overControls {
            viewModel.isPointerOverControlStrip = overControls
        }
        let shouldIgnore = !overControls
        if ignoresMouseEvents != shouldIgnore {
            ignoresMouseEvents = shouldIgnore
        }
    }

    private func installPassThroughEscapeMonitors() {
        guard globalPassThroughMonitor == nil, localPassThroughMonitor == nil else { return }
        let mask: NSEvent.EventTypeMask = [
            .mouseMoved, .leftMouseDragged, .rightMouseDragged, .leftMouseUp, .rightMouseUp
        ]
        globalPassThroughMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.updatePassThroughHitTesting(forScreenPoint: NSEvent.mouseLocation)
            }
        }
        localPassThroughMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            MainActor.assumeIsolated {
                self?.updatePassThroughHitTesting(forScreenPoint: NSEvent.mouseLocation)
            }
            return event
        }
    }

    private func removePassThroughEscapeMonitors() {
        if let globalPassThroughMonitor {
            NSEvent.removeMonitor(globalPassThroughMonitor)
            self.globalPassThroughMonitor = nil
        }
        if let localPassThroughMonitor {
            NSEvent.removeMonitor(localPassThroughMonitor)
            self.localPassThroughMonitor = nil
        }
    }

    private func performCloseAction() {
        removePassThroughEscapeMonitors()
        JadeTooltipPresenter.shared.hideImmediate()
        onClose()
    }

    override func orderOut(_ sender: Any?) {
        removePassThroughEscapeMonitors()
        super.orderOut(sender)
    }

    override func close() {
        removePassThroughEscapeMonitors()
        super.close()
    }

    override func sendEvent(_ event: NSEvent) {
        if viewModel.foldedEdge != nil, event.type == .leftMouseDown {
            unfoldFromEdge()
            return
        }

        if event.type == .leftMouseDown, !viewModel.isClickThrough {
            // `⌥` + Click samples exact pixel HEX & OKLCH color right off the pinned image (`CAP-P2-04`)
            if event.modifierFlags.contains(.option), case .image(let nsImage) = viewModel.payload {
                if pickColor(from: nsImage, atWindowPoint: event.locationInWindow) {
                    return
                }
            }

            // `⌘` + Drag initiates native file-promise drag-out into WeChat / Slack / Figma / Finder (`CAP-P2-04`)
            if event.modifierFlags.contains(.command), case .image(let nsImage) = viewModel.payload {
                if startDirectImageDrag(image: nsImage, event: event) {
                    return
                }
            }

            // When Live Text selection mode is active on an image, let VisionKit handle drags inside the image.
            if !viewModel.isLiveTextEnabled {
                let shouldDrag = JadePinInteractionGeometry.shouldStartWindowDrag(
                    atWindowPoint: event.locationInWindow,
                    windowSize: frame.size,
                    isTextPayload: isTextPayload || viewModel.payload.isDiffComparison,
                    buttonCount: controlButtonCount
                )
                if shouldDrag {
                    JadeTooltipPresenter.shared.hideImmediate()
                    performDrag(with: event)
                    // Auto-fold into `8pt` micro-tab if dragged flush against left/right screen edge (`CAP-P2-04`).
                    if let visible = screen?.visibleFrame,
                       let edge = JadePinEdgeDock.detectedFlushEdge(frame: frame, in: visible) {
                        foldToEdge(edge, in: visible)
                    }
                    return
                }
            }
        }
        super.sendEvent(event)
    }

    override func scrollWheel(with event: NSEvent) {
        guard !viewModel.isClickThrough, viewModel.foldedEdge == nil else { return }
        if isTextPayload && !event.modifierFlags.contains(.option) {
            super.scrollWheel(with: event)
            return
        }
        // `⌥` + Scroll adjusts opacity; plain Scroll zooms image pin smoothly (`CAP-P2-04`).
        if event.modifierFlags.contains(.option) || isTextPayload {
            let next = JadePinOpacityModel.adjusted(current: Double(alphaValue), deltaY: event.scrollingDeltaY)
            alphaValue = CGFloat(next)
        } else {
            zoomScale = JadePinZoomModel.adjustedScale(current: zoomScale, deltaY: event.scrollingDeltaY)
            let target = JadePinZoomModel.scaledFrame(currentFrame: frame, baseSize: baseWindowSize, nextScale: zoomScale)
            setFrame(target, display: true)
        }
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { // Escape closes
            performCloseAction()
            return
        }
        if event.keyCode == 49, case .image(let img) = viewModel.payload { // Space -> quick annotate (`CAP-P2-04`)
            onRequestAnnotate?(img)
            return
        }
        super.keyDown(with: event)
    }

    private func pickColor(from image: NSImage, atWindowPoint pt: CGPoint) -> Bool {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              frame.width > 1, frame.height > 1 else { return false }
        let normX = min(1, max(0, pt.x / frame.width))
        let normY = min(1, max(0, 1.0 - (pt.y / frame.height)))
        guard let rgba = CapturePrecisionInstrumentEngine.sampleRGBA(in: cgImage, normalizedPoint: CGPoint(x: normX, y: normY)) else {
            return false
        }
        let hex = AssetContextDetector.hexColorString(for: rgba)
        let oklch = AssetContextDetector.oklchColorString(for: rgba)
        viewModel.pickedColorToast = "\(hex) · \(oklch)"
        onColorPicked?(hex)
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1.8))
            self?.viewModel.pickedColorToast = nil
        }
        return true
    }

    private func startDirectImageDrag(image: NSImage, event: NSEvent) -> Bool {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let pngData = try? SystemScreenCaptureBroker.encodePNG(from: cgImage),
              let contentView else { return false }
        let filename = CaptureFilenameFormatter.format(
            template: filenameTemplateProvider(),
            appName: "Pin",
            pixelWidth: cgImage.width,
            pixelHeight: cgImage.height,
            extension: "png"
        )
        let delegate = JadePinFilePromiseDelegate(data: pngData, filename: filename)
        activePromiseDelegate = delegate
        let provider = NSFilePromiseProvider(fileType: UTType.png.identifier, delegate: delegate)
        let dragItem = NSDraggingItem(pasteboardWriter: provider)
        dragItem.setDraggingFrame(contentView.bounds, contents: image)
        contentView.beginDraggingSession(with: [dragItem], event: event, source: self)
        return true
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        .copy
    }

    private static func preferredWindowSize(for imageSize: CGSize) -> CGSize {
        let maxEdge: CGFloat = 380
        let safeW = max(1, imageSize.width)
        let safeH = max(1, imageSize.height)
        let scale = min(1.0, min(maxEdge / safeW, maxEdge / safeH))
        return CGSize(
            width: max(180, (safeW * scale).rounded()),
            height: max(120, (safeH * scale).rounded())
        )
    }
}

private final class JadePinFilePromiseDelegate: NSObject, NSFilePromiseProviderDelegate, @unchecked Sendable {
    private let data: Data
    private let filename: String

    init(data: Data, filename: String) {
        self.data = data
        self.filename = filename
    }

    func filePromiseProvider(_ filePromiseProvider: NSFilePromiseProvider, fileNameForType fileType: String) -> String {
        filename
    }

    func filePromiseProvider(
        _ filePromiseProvider: NSFilePromiseProvider,
        writePromiseTo url: URL,
        completionHandler: @escaping (Error?) -> Void
    ) {
        do {
            try data.write(to: url, options: .atomic)
            completionHandler(nil)
        } catch {
            completionHandler(error)
        }
    }
}

/// Manages multiple simultaneously held floating `青玉贴屏 2.0` windows linked by `WeaveAsset.id` (`CLP-17`, `CAP-P2-04`),
/// including a recently-closed recovery stack (`reopenLastClosed`) preserving zoom, opacity, and frame (`O-01`).
@MainActor
public final class JadePinOverlayManager {
    private let localize: (String) -> String
    private var windowsByAssetID: [UUID: JadePinnedWindow] = [:]
    private var payloadsByAssetID: [UUID: JadePinnedPayload] = [:]
    private var recentlyClosedStack: [(assetID: UUID, payload: JadePinnedPayload, restoreState: JadePinnedWindowRestoreState)] = []
    private var isMistShielded: Bool = false
    private var annotationWindow: CaptureAnnotationWindow?
    private var annotationAssetID: UUID?
    private var annotationPrepTask: Task<Void, Never>?
    public var onHeldAssetIDsChanged: (@MainActor (Set<UUID>) -> Void)?
    public var onColorPicked: (@MainActor (String) -> Void)?
    public var onRequestAnnotate: (@MainActor (UUID, NSImage) -> Void)?

    public init(localize: @escaping (String) -> String = { $0 }) {
        self.localize = localize
    }

    isolated deinit {
        dismissAnnotationWindow()
    }

    public var heldAssetIDs: Set<UUID> {
        Set(windowsByAssetID.keys)
    }

    public var count: Int {
        windowsByAssetID.count
    }

    public var canReopenLastClosed: Bool {
        !recentlyClosedStack.isEmpty
    }

    public func isHeld(_ assetID: UUID) -> Bool {
        windowsByAssetID[assetID] != nil
    }

    /// Reads the live zoom, opacity, and unfolded frame for an active pinned window (`O-01`).
    public func restoreState(for assetID: UUID) -> JadePinnedWindowRestoreState? {
        windowsByAssetID[assetID]?.captureRestoreState()
    }

    /// Applies an explicit zoom, opacity, and frame transform to an active pinned window (used for state restore & testing).
    public func applyRestoreState(_ state: JadePinnedWindowRestoreState, to assetID: UUID) {
        windowsByAssetID[assetID]?.applyRestoreState(state)
    }

    public func setMistEnabled(_ enabled: Bool) {
        isMistShielded = enabled
        if enabled {
            recentlyClosedStack.removeAll()
            dismissAll()
        }
    }

    public func pin(
        assetID: UUID,
        payload: JadePinnedPayload,
        restoreState: JadePinnedWindowRestoreState? = nil,
        presentWindow: Bool = true
    ) {
        guard !isMistShielded else { return }
        if let existing = windowsByAssetID[assetID] {
            if let restoreState { existing.applyRestoreState(restoreState) }
            if presentWindow { existing.orderFrontRegardless() }
            return
        }
        let window = JadePinnedWindow(
            payload: payload,
            localize: localize,
            onRequestAnnotate: { [weak self] image in
                guard let self else { return }
                if let handler = self.onRequestAnnotate {
                    handler(assetID, image)
                } else {
                    self.openAnnotationStudio(for: assetID, image: image)
                }
            },
            onColorPicked: { [weak self] hex in
                guard let self else { return }
                if let handler = self.onColorPicked {
                    handler(hex)
                } else {
                    CaptureCoordinator.defaultTextPasteboardWrite(hex)
                }
            },
            onClose: { [weak self] in
                self?.unpin(assetID: assetID)
            }
        )
        if let restoreState {
            window.applyRestoreState(restoreState)
        } else {
            let offset = CGFloat(windowsByAssetID.count % 6) * 24
            if offset > 0 {
                window.setFrameOrigin(NSPoint(x: window.frame.origin.x + offset, y: window.frame.origin.y - offset))
            }
        }
        windowsByAssetID[assetID] = window
        payloadsByAssetID[assetID] = payload
        if presentWindow {
            window.orderFrontRegardless()
        }
        onHeldAssetIDsChanged?(heldAssetIDs)
    }

    /// Pins a dual-image Diff Curtain comparison window (`CAP-P3-01`) with interactive divider, blend mode & animated GIF export.
    public func pinDiffComparison(
        assetID: UUID = UUID(),
        before: NSImage,
        after: NSImage,
        onExportGIF: @escaping @MainActor (CaptureDiffGIFStyle) async -> Bool = { _ in false },
        presentWindow: Bool = true
    ) {
        pin(
            assetID: assetID,
            payload: .diffComparison(before: before, after: after, onExportGIF: onExportGIF),
            presentWindow: presentWindow
        )
    }

    public func unpin(assetID: UUID) {
        if annotationAssetID == assetID {
            dismissAnnotationWindow()
        }
        guard let window = windowsByAssetID.removeValue(forKey: assetID) else { return }
        let savedState = window.captureRestoreState()
        if let payload = payloadsByAssetID.removeValue(forKey: assetID) {
            recentlyClosedStack.append((assetID: assetID, payload: payload, restoreState: savedState))
            if recentlyClosedStack.count > 5 {
                recentlyClosedStack.removeFirst(recentlyClosedStack.count - 5)
            }
        }
        window.orderOut(nil)
        window.close()
        onHeldAssetIDsChanged?(heldAssetIDs)
    }

    /// Reopens the most recently closed pinned reference window with its saved zoom, opacity, and frame (`CAP-P2-04`, `O-01`).
    @discardableResult
    public func reopenLastClosed(presentWindow: Bool = true) -> Bool {
        guard !isMistShielded, let entry = recentlyClosedStack.popLast() else { return false }
        pin(assetID: entry.assetID, payload: entry.payload, restoreState: entry.restoreState, presentWindow: presentWindow)
        return true
    }

    public func dismissAll() {
        dismissAnnotationWindow()
        let windows = Array(windowsByAssetID.values)
        windowsByAssetID.removeAll()
        payloadsByAssetID.removeAll()
        for window in windows {
            window.orderOut(nil)
            window.close()
        }
        onHeldAssetIDsChanged?([])
    }

    private func openAnnotationStudio(for assetID: UUID, image: NSImage) {
        guard !isMistShielded,
              NSApp != nil,
              windowsByAssetID[assetID] != nil,
              let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return
        }
        dismissAnnotationWindow()
        annotationAssetID = assetID
        annotationPrepTask = Task { @MainActor [weak self] in
            let pngData: Data? = await Task.detached(priority: .userInitiated) {
                try? SystemScreenCaptureBroker.encodePNG(from: cgImage)
            }.value
            guard let self,
                  !Task.isCancelled,
                  !self.isMistShielded,
                  self.annotationAssetID == assetID,
                  self.windowsByAssetID[assetID] != nil,
                  let pngData else {
                return
            }
            let rect = CGRect(x: 0, y: 0, width: CGFloat(cgImage.width), height: CGFloat(cgImage.height))
            let output = CaptureOutput(
                region: CaptureRegion(
                    displayID: 0,
                    globalPointsRect: rect,
                    displayLocalSourceRect: rect,
                    pixelWidth: cgImage.width,
                    pixelHeight: cgImage.height,
                    backingScaleFactor: 2.0
                ),
                pngData: pngData,
                cgImage: cgImage,
                format: .png
            )
            let editor = CaptureAnnotationWindow(
                output: output,
                localize: self.localize,
                onCommit: { [weak self] updated in
                    guard let self else { return }
                    let nsImg = NSImage(
                        cgImage: updated.cgImage,
                        size: NSSize(width: updated.cgImage.width, height: updated.cgImage.height)
                    )
                    self.windowsByAssetID[assetID]?.updatePinnedImage(nsImg)
                    if self.payloadsByAssetID[assetID] != nil {
                        self.payloadsByAssetID[assetID] = .image(nsImg)
                    }
                    self.dismissAnnotationWindow()
                },
                onCancel: { [weak self] in
                    self?.dismissAnnotationWindow()
                }
            )
            self.annotationWindow = editor
            let launchSource = WindowLaunchSource(
                id: "pin.window.\(assetID.uuidString)",
                cornerRadius: 12,
                thumbnail: image
            ) { [weak self] in
                guard let self, let pinned = self.windowsByAssetID[assetID], pinned.isVisible else { return nil }
                return pinned.frame
            }
            editor.presentWithPortal(source: launchSource)
        }
    }

    private func dismissAnnotationWindow() {
        annotationPrepTask?.cancel()
        annotationPrepTask = nil
        annotationAssetID = nil
        if let editor = annotationWindow {
            editor.suppressCancelOnClose()
            editor.orderOut(nil)
            editor.close()
            annotationWindow = nil
        }
    }
}

/// VisionKit Live Text image overlay enabling native text selection, link clicking, and QR interaction on pinned screenshots (`CAP-P2-04`).
private struct JadePinLiveTextImageView: NSViewRepresentable {
    let image: NSImage
    let liveTextEnabled: Bool

    func makeNSView(context: Context) -> JadePinLiveTextContainerView {
        JadePinLiveTextContainerView(image: image, liveTextEnabled: liveTextEnabled)
    }

    func updateNSView(_ nsView: JadePinLiveTextContainerView, context: Context) {
        nsView.update(image: image, liveTextEnabled: liveTextEnabled)
    }
}

@MainActor
private final class JadePinLiveTextContainerView: NSView {
    private let imageView = NSImageView()
    private let overlayView = ImageAnalysisOverlayView()
    private var currentImage: NSImage
    private var liveTextEnabled: Bool
    private var analysisTask: Task<Void, Never>?

    init(image: NSImage, liveTextEnabled: Bool) {
        self.currentImage = image
        self.liveTextEnabled = liveTextEnabled
        super.init(frame: .zero)

        imageView.image = image
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.autoresizingMask = [.width, .height]
        imageView.frame = bounds
        addSubview(imageView)

        overlayView.autoresizingMask = [.width, .height]
        overlayView.frame = bounds
        overlayView.trackingImageView = imageView
        overlayView.preferredInteractionTypes = [.textSelection, .dataDetectors]
        overlayView.isHidden = !liveTextEnabled
        addSubview(overlayView)

        if liveTextEnabled {
            triggerAnalysisIfSupported()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    isolated deinit {
        analysisTask?.cancel()
    }

    func update(image: NSImage, liveTextEnabled: Bool) {
        let imageChanged = image !== currentImage
        let modeChanged = liveTextEnabled != self.liveTextEnabled
        self.currentImage = image
        self.liveTextEnabled = liveTextEnabled
        if imageChanged {
            imageView.image = image
        }
        overlayView.isHidden = !liveTextEnabled
        if liveTextEnabled && (imageChanged || modeChanged || overlayView.analysis == nil) {
            triggerAnalysisIfSupported()
        } else if !liveTextEnabled {
            analysisTask?.cancel()
        }
    }

    private func triggerAnalysisIfSupported() {
        guard ImageAnalyzer.isSupported else { return }
        analysisTask?.cancel()
        let img = currentImage
        analysisTask = Task { @MainActor [weak self] in
            let analyzer = SharedLiveTextAnalyzer.shared
            let config = ImageAnalyzer.Configuration([.text, .machineReadableCode])
            if let analysis = try? await analyzer.analyze(img, orientation: .up, configuration: config),
               !Task.isCancelled {
                self?.overlayView.analysis = analysis
            }
        }
    }
}

private struct JadePinnedContentView: View {
    let model: JadePinnedViewModel
    let localize: (String) -> String
    let onToggleLiveText: @MainActor () -> Void
    let onToggleFold: @MainActor () -> Void
    let onToggleClickThrough: @MainActor () -> Void
    let onClose: @MainActor () -> Void

    @State private var isHovering = false
    @State private var copied = false
    @State private var isExportingDiffGIF = false

    private var showsControls: Bool {
        isHovering || model.isClickThrough || model.isPointerOverControlStrip || model.isLiveTextEnabled
    }

    var body: some View {
        if model.foldedEdge != nil {
            // Unobtrusive 8-10pt Celadon Jade screen-edge micro-tab (`CAP-P2-04`, `F-04`)
            Button(action: onToggleFold) {
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [JadePalette.gemTop, JadePalette.gemBottom],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .strokeBorder(.white.opacity(0.65), lineWidth: 0.8)
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(localize("capture.pin.a11y.unfold"))
        } else {
            ZStack(alignment: .topTrailing) {
                Group {
                    switch model.payload {
                    case .image(let image):
                        JadePinLiveTextImageView(image: image, liveTextEnabled: model.isLiveTextEnabled)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(JadePalette.milky)

                    case .diffComparison(let beforeImage, let afterImage, _):
                        diffComparisonCanvas(before: beforeImage, after: afterImage)

                    case .text(let title, let bodyText, _):
                        VStack(alignment: .leading, spacing: 8) {
                            Text(title)
                                .font(JadeTypography.cardTitleProminent)
                                .foregroundStyle(JadePalette.ink)
                                .lineLimit(1)
                                .padding(.trailing, 108)
                            JadeDivider(opacity: 0.16)
                            JadeScrollViewport {
                                Text(bodyText)
                                    .font(JadeTypography.code)
                                    .foregroundStyle(JadePalette.ink)
                                    .textSelection(.enabled)
                                    .lineSpacing(4)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .background(JadePalette.milky.opacity(0.96))
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: JadeRadius.md, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: JadeRadius.md, style: .continuous)
                        .strokeBorder(
                            JadePalette.jade.opacity(model.isClickThrough ? 0.42 : 0.68),
                            style: model.isClickThrough
                                ? StrokeStyle(lineWidth: 1.5, dash: [6, 4])
                                : StrokeStyle(lineWidth: 1.5)
                        )
                )

                if let colorToast = model.pickedColorToast {
                    VStack {
                        Spacer()
                        Text(colorToast)
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Capsule().fill(Color.black.opacity(0.78)))
                            .padding(.bottom, 10)
                    }
                    .frame(maxWidth: .infinity)
                    .allowsHitTesting(false)
                }

                if showsControls {
                    HStack(spacing: 6) {
                        if case .text(_, let bodyText, let onCopy) = model.payload {
                            controlButton(
                                icon: copied ? .check : .copy,
                                active: copied,
                                tooltip: copied ? localize("capture.pin.a11y.copied") : localize("capture.pin.a11y.copy")
                            ) {
                                onCopy(bodyText)
                                copied = true
                            }
                        } else if case .diffComparison(_, _, let onExportGIF) = model.payload {
                            controlButton(
                                icon: model.diffMode == .curtainSplit ? .overlayLayers : .layoutSplit,
                                active: model.diffMode == .opacityBlend,
                                tooltip: model.diffMode == .curtainSplit
                                    ? localize("capture.pin.a11y.blendOverlay")
                                    : localize("capture.pin.a11y.diffCurtain")
                            ) {
                                model.diffMode = model.diffMode == .curtainSplit ? .opacityBlend : .curtainSplit
                            }
                            controlButton(
                                icon: .export,
                                active: isExportingDiffGIF,
                                tooltip: localize("capture.pin.a11y.exportDiffGIF")
                            ) {
                                guard !isExportingDiffGIF else { return }
                                isExportingDiffGIF = true
                                Task { @MainActor in
                                    let succeeded = await onExportGIF(.curtainWipe)
                                    isExportingDiffGIF = false
                                    guard succeeded else { return }
                                    model.pickedColorToast = "GIF"
                                    try? await Task.sleep(for: .seconds(1.2))
                                    if model.pickedColorToast == "GIF" {
                                        model.pickedColorToast = nil
                                    }
                                }
                            }
                        } else if ImageAnalyzer.isSupported {
                            controlButton(
                                icon: .ocr,
                                active: model.isLiveTextEnabled,
                                tooltip: localize("capture.pin.a11y.liveText")
                            ) {
                                onToggleLiveText()
                            }
                        }

                        controlButton(
                            icon: .dockToEdge,
                            active: false,
                            tooltip: localize("capture.pin.a11y.foldToEdge")
                        ) {
                            onToggleFold()
                        }

                        controlButton(
                            icon: .clickThrough,
                            active: model.isClickThrough,
                            tooltip: model.isClickThrough
                                ? localize("capture.pin.a11y.unlockClickThrough")
                                : localize("capture.pin.a11y.lockClickThrough")
                        ) {
                            onToggleClickThrough()
                        }

                        controlButton(
                            icon: .xmark,
                            active: false,
                            tooltip: localize("capture.pin.a11y.close")
                        ) {
                            onClose()
                        }
                    }
                    .padding(8)
                    .opacity(model.isClickThrough && !model.isPointerOverControlStrip ? 0.52 : 1.0)
                }
            }
            .onHover { isHovering = $0 }
            .task(id: copied) {
                guard copied else { return }
                try? await Task.sleep(for: .seconds(0.9))
                copied = false
            }
        }
    }

    @ViewBuilder
    private func diffComparisonCanvas(before: NSImage, after: NSImage) -> some View {
        GeometryReader { geo in
            let w = max(1, geo.size.width)
            let h = max(1, geo.size.height)
            let splitX = w * CaptureDiffCurtainEngine.clampedSplit(model.diffSplitFraction)

            ZStack(alignment: .bottom) {
                ZStack {
                    Image(nsImage: before)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: w, height: h)

                    switch model.diffMode {
                    case .curtainSplit:
                        Image(nsImage: after)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: w, height: h)
                            .mask(
                                HStack(spacing: 0) {
                                    Color.clear.frame(width: splitX)
                                    Color.white.frame(maxWidth: .infinity)
                                }
                            )

                        // Celadon Jade vertical divider & interactive grip capsule
                        ZStack {
                            Rectangle()
                                .fill(.white.opacity(0.76))
                                .frame(width: 4, height: h)
                            Rectangle()
                                .fill(JadePalette.jade)
                                .frame(width: 2, height: h)
                            Capsule()
                                .fill(JadePalette.deep.opacity(0.92))
                                .overlay(Capsule().strokeBorder(.white.opacity(0.85), lineWidth: 1))
                                .frame(width: 14, height: 36)
                        }
                        .position(x: splitX, y: h * 0.5)
                        .allowsHitTesting(false)

                    case .opacityBlend:
                        Image(nsImage: after)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: w, height: h)
                            .opacity(model.diffBlendOpacity)
                    }
                }
                .contentShape(Rectangle())
                .jadeCursor(.resizeHorizontal, isActive: model.diffMode == .curtainSplit && !model.isClickThrough)
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            guard model.diffMode == .curtainSplit else { return }
                            model.diffSplitFraction = min(0.96, max(0.04, value.location.x / w))
                        }
                )

                if model.diffMode == .opacityBlend {
                    JadeSlider(
                        label: localize("capture.pin.opacity"),
                        value: Binding(
                            get: { model.diffBlendOpacity * 100.0 },
                            set: { model.diffBlendOpacity = $0 / 100.0 }
                        ),
                        range: 0...100,
                        step: 5,
                        display: "\(Int((model.diffBlendOpacity * 100).rounded()))%",
                        readoutWidth: 42
                    )
                    .frame(width: min(210, max(130, w - 32)))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(Color.black.opacity(0.62)))
                    .padding(.bottom, 10)
                }
            }
            .frame(width: w, height: h)
            .background(JadePalette.milky)
        }
    }

    private func controlButton(
        icon: JadeIconName,
        active: Bool,
        tooltip: String,
        action: @escaping @MainActor () -> Void
    ) -> some View {
        Button(action: action) {
            JadeIcon(
                name: icon,
                size: 12.5,
                style: .engraved,
                monochromeColor: .white
            )
            .frame(width: 24, height: 24)
            .background(
                (active ? JadePalette.jade : JadePalette.deep).opacity(0.84),
                in: Circle()
            )
            .overlay(Circle().strokeBorder(.white.opacity(0.30), lineWidth: 0.7))
        }
        .buttonStyle(JadePressableStyle(scale: 0.92))
        .accessibilityLabel(tooltip)
        .jadeTooltip(tooltip, icon: icon)
    }
}
