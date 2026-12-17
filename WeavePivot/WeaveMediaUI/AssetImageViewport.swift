import AppKit
import CoreGraphics
import Observation
import QuickLookUI
import SwiftUI
import VisionKit
#if canImport(WeaveKernelCore)
import WeaveKernelCore
#endif
#if canImport(WeaveDesignSystem)
import WeaveDesignSystem
#endif

@MainActor
public enum SharedLiveTextAnalyzer {
    public static let shared = ImageAnalyzer()
}

@MainActor
@Observable
public final class AssetViewportZoomModel {
    public var percent: Int = 100

    public init(percent: Int = 100) {
        self.percent = percent
    }
}

public struct AssetZoomPercentDropdown: View {
    public let label: String
    public let zoomModel: AssetViewportZoomModel
    public var options: [String] = ["50%", "75%", "100%", "125%", "150%", "200%"]
    public let onSelectPercent: (Int) -> Void

    public init(
        label: String,
        zoomModel: AssetViewportZoomModel,
        options: [String] = ["50%", "75%", "100%", "125%", "150%", "200%"],
        onSelectPercent: @escaping (Int) -> Void
    ) {
        self.label = label
        self.zoomModel = zoomModel
        self.options = options
        self.onSelectPercent = onSelectPercent
    }

    public var body: some View {
        JadeDropdown(
            label: label,
            value: Binding(
                get: { "\(zoomModel.percent)%" },
                set: { value in
                    if let percent = Int(value.dropLast()) { onSelectPercent(percent) }
                }
            ),
            options: options,
            height: 32,
            radius: 16,
            fontSize: 13.5,
            horizontalPadding: 9,
            fixedWidth: 84
        )
    }
}

public struct AssetViewportContentToken: Equatable, Sendable {
    private let value: any Equatable & Sendable
    private let equals: @Sendable (any Equatable & Sendable) -> Bool

    public init<T: Equatable & Sendable>(_ value: T) {
        self.value = value
        self.equals = { other in
            guard let rhs = other as? T else { return false }
            return value == rhs
        }
    }

    public static func == (lhs: AssetViewportContentToken, rhs: AssetViewportContentToken) -> Bool {
        lhs.equals(rhs.value)
    }
}

public struct AssetImageZoomRequest: Equatable {
    public let scale: CGFloat
    public let revision: Int

    public init(scale: CGFloat, revision: Int) {
        self.scale = scale
        self.revision = revision
    }
}

/// Keeps the editing surface and the native text overlay in the same image coordinate space.
public struct AssetImageViewport<Content: View>: NSViewRepresentable {
    public let image: CGImage
    public let textSelectionEnabled: Bool
    public let fitRequest: Int
    public var zoomRequest: AssetImageZoomRequest? = nil
    public var contentToken: AssetViewportContentToken? = nil
    public var onMagnificationChanged: ((CGFloat) -> Void)? = nil
    public var zoomRelativeToFit = false
    public var showsMounting = true
    public var showsScrollers = true
    public let onCopyText: (String) -> Void
    @ViewBuilder public let editingContent: () -> Content

    public init(
        image: CGImage,
        textSelectionEnabled: Bool,
        fitRequest: Int,
        zoomRequest: AssetImageZoomRequest? = nil,
        contentToken: AssetViewportContentToken? = nil,
        onMagnificationChanged: ((CGFloat) -> Void)? = nil,
        zoomRelativeToFit: Bool = false,
        showsMounting: Bool = true,
        showsScrollers: Bool = true,
        onCopyText: @escaping (String) -> Void,
        @ViewBuilder editingContent: @escaping () -> Content
    ) {
        self.image = image
        self.textSelectionEnabled = textSelectionEnabled
        self.fitRequest = fitRequest
        self.zoomRequest = zoomRequest
        self.contentToken = contentToken
        self.onMagnificationChanged = onMagnificationChanged
        self.zoomRelativeToFit = zoomRelativeToFit
        self.showsMounting = showsMounting
        self.showsScrollers = showsScrollers
        self.onCopyText = onCopyText
        self.editingContent = editingContent
    }

    public static var canSelectText: Bool { ImageAnalyzer.isSupported }

    public func makeNSView(context: Context) -> AssetImageScrollView<Content> {
        AssetImageScrollView(content: editingContent())
    }

    public func updateNSView(_ scrollView: AssetImageScrollView<Content>, context: Context) {
        scrollView.onCopyText = onCopyText
        scrollView.onMagnificationChanged = onMagnificationChanged
        scrollView.update(
            image: image,
            content: editingContent(),
            contentToken: contentToken,
            textSelectionEnabled: textSelectionEnabled && Self.canSelectText,
            fitRequest: fitRequest,
            zoomRequest: zoomRequest,
            isDark: context.environment.colorScheme == .dark,
            zoomRelativeToFit: zoomRelativeToFit,
            showsMounting: showsMounting,
            showsScrollers: showsScrollers
        )
    }

    public static func dismantleNSView(_ scrollView: AssetImageScrollView<Content>, coordinator: ()) {
        scrollView.clearTextAnalysis()
    }
}

@MainActor
public protocol AssetImageTextSelectionCopying: AnyObject {
    func copyTextSelection() -> Bool
}

@MainActor
public final class AssetImageWindow: NSWindow {
    public weak var imageTextSelection: (any AssetImageTextSelectionCopying)?
    public var onBundleNavigate: ((Int) -> Void)? {
        didSet {
            if onBundleNavigate == nil {
                bundleSwipe.reset()
                lastBundleScrollTime = nil
                suppressesBundleMomentum = false
            }
        }
    }

    private var bundleSwipe = IslandSwipeCompartmentRecognizer()
    private var lastBundleScrollTime: TimeInterval?
    private var suppressesBundleMomentum = false

    public override func sendEvent(_ event: NSEvent) {
        if let onBundleNavigate, attachedSheet == nil,
           event.modifierFlags.intersection([.command, .option, .shift, .control]).isEmpty {
            switch event.type {
            case .keyDown where !(firstResponder is NSText) && !isResponderInsideQLPreviewView(firstResponder):
                if event.specialKey == .leftArrow {
                    onBundleNavigate(-1)
                    return
                }
                if event.specialKey == .rightArrow {
                    onBundleNavigate(1)
                    return
                }
            case .scrollWheel:
                if handleBundleScroll(event, navigate: onBundleNavigate) { return }
            default:
                break
            }
        }
        super.sendEvent(event)
    }

    private func handleBundleScroll(_ event: NSEvent, navigate: (Int) -> Void) -> Bool {
        guard event.hasPreciseScrollingDeltas else { return false }
        if !event.momentumPhase.isEmpty {
            return suppressesBundleMomentum
        }

        let phase = event.phase
        // Some precise devices omit phase boundaries. A pause separates their gesture bursts.
        let startsUnphasedGesture = phase.isEmpty &&
            lastBundleScrollTime.map { event.timestamp - $0 >= 0.16 } ?? true
        let startsGesture = phase.contains(.began) || phase.contains(.mayBegin) || startsUnphasedGesture
        lastBundleScrollTime = event.timestamp
        if startsGesture { suppressesBundleMomentum = false }

        let action = bundleSwipe.process(.init(
            isBeganOrMayBegin: startsGesture,
            isEndedOrCancelled: phase.contains(.ended) || phase.contains(.cancelled),
            deltaX: event.scrollingDeltaX,
            deltaY: event.scrollingDeltaY,
            isDirectionInverted: event.isDirectionInvertedFromDevice,
            isInsideHorizontalScrollable: startsGesture && canScrollHorizontally(at: event.locationInWindow),
            timestamp: event.timestamp
        ))
        switch action {
        case .passThrough:
            return false
        case .swallow, .scrubbing, .cancelScrub:
            suppressesBundleMomentum = true
        case .switchCompartment(let direction):
            suppressesBundleMomentum = true
            navigate(direction)
        }
        return true
    }

    private func isResponderInsideQLPreviewView(_ responder: NSResponder?) -> Bool {
        var current = responder as? NSView
        while let view = current {
            if view is QLPreviewView { return true }
            current = view.superview
        }
        return false
    }

    private func canScrollHorizontally(at windowPoint: CGPoint) -> Bool {
        guard let contentView else { return false }
        let point = contentView.superview?.convert(windowPoint, from: nil) ?? windowPoint
        var hit = contentView.hitTest(point)
        while let view = hit {
            if view is QLPreviewView {
                return true
            }
            if let scroll = view as? NSScrollView,
               let document = scroll.documentView,
               document.frame.width > scroll.contentView.bounds.width + 1 {
                return true
            }
            hit = view.superview
        }
        return false
    }

    public override func keyDown(with event: NSEvent) {
        if event.keyCode == 53,
           attachedSheet == nil,
           !(firstResponder is NSText),
           !isResponderInsideQLPreviewView(firstResponder) {
            performClose(nil)
            return
        }
        super.keyDown(with: event)
    }

    /// Bypasses AppKit's synchronous 100 ms red-button highlight spin-loop so `⌘W` and `Esc`
    /// trigger `windowShouldClose` -> GPU portal close on the very next display vsync.
    public override func performClose(_ sender: Any?) {
        guard attachedSheet == nil else {
            super.performClose(sender)
            return
        }
        guard styleMask.contains(.closable) else {
            NSSound.beep()
            return
        }
        if delegate?.windowShouldClose?(self) ?? true {
            close()
        }
    }

    public override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .option, .shift, .control])
        if modifiers == .command,
           event.charactersIgnoringModifiers?.lowercased() == "c",
           attachedSheet == nil,
           imageTextSelection?.copyTextSelection() == true {
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

@MainActor
public final class AssetImageScrollView<Content: View>: NSScrollView, ImageAnalysisOverlayViewDelegate, AssetImageTextSelectionCopying {
    private let surface = NSView(frame: .zero)
    private let mounting = AssetScrollMountingHost(rootView: AssetScrollMounting(isDark: false, scale: 1))
    private let editor: NSHostingView<Content>
    private let textOverlay = ImageAnalysisOverlayView()
    private var displayedImage: CGImage?
    private var analysisTask: Task<Void, Never>?
    private var textSelectionEnabled = false
    private weak var selectionWindow: AssetImageWindow?
    var onCopyText: ((String) -> Void)?
    var onMagnificationChanged: ((CGFloat) -> Void)?
    private var hasSetInitialRootView = false
    private var lastContentToken: AssetViewportContentToken?
    private var lastReportedMagnification: CGFloat?
    private var lastReportedPercent: Int?
    private var pendingReportedScale: CGFloat?
    private var lastMagnificationEmitUptime: TimeInterval = -1.0
    private var magnificationReportTask: Task<Void, Never>?
    private var lastFitRequest: Int?
    private var lastZoomRequest: AssetImageZoomRequest?
    private var pendingZoomRequest: AssetImageZoomRequest?
    private var fitsOnResize = true
    private var lastFittedSize = CGSize.zero
    private var zoomRelativeToFit = false
    private var showsMounting = true

    init(content: Content) {
        editor = JadeFirstMouseHostingView(rootView: content)
        super.init(frame: .zero)
        contentView = AssetImageCenteredClipView()
        drawsBackground = false
        hasVerticalScroller = true
        hasHorizontalScroller = true
        verticalScroller = JadeOverlayScroller()
        horizontalScroller = JadeOverlayScroller()
        autohidesScrollers = true
        usesPredominantAxisScrolling = false
        horizontalScrollElasticity = .none
        verticalScrollElasticity = .none
        allowsMagnification = true
        minMagnification = 0.02
        maxMagnification = 16

        mounting.sizingOptions = []
        mounting.autoresizingMask = [.width, .height]
        surface.addSubview(mounting)

        editor.sizingOptions = []
        surface.addSubview(editor)

        textOverlay.delegate = self
        textOverlay.preferredInteractionTypes = [.textSelection]
        textOverlay.isHidden = true
        surface.addSubview(textOverlay)
        documentView = surface
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    isolated deinit {
        analysisTask?.cancel()
        magnificationReportTask?.cancel()
    }

    func update(
        image: CGImage,
        content: Content,
        contentToken: AssetViewportContentToken? = nil,
        textSelectionEnabled: Bool,
        fitRequest: Int,
        zoomRequest: AssetImageZoomRequest? = nil,
        isDark: Bool = false,
        zoomRelativeToFit: Bool = false,
        showsMounting: Bool = true,
        showsScrollers: Bool = true
    ) {
        if hasVerticalScroller != showsScrollers { hasVerticalScroller = showsScrollers }
        if hasHorizontalScroller != showsScrollers { hasHorizontalScroller = showsScrollers }
        if !hasSetInitialRootView || contentToken == nil || contentToken != lastContentToken {
            editor.rootView = content
            hasSetInitialRootView = true
            lastContentToken = contentToken
        }
        self.zoomRelativeToFit = zoomRelativeToFit
        let mountingChanged = self.showsMounting != showsMounting
        self.showsMounting = showsMounting
        let imageChanged = displayedImage !== image
        if imageChanged {
            clearTextAnalysis()
            displayedImage = image
        }
        if imageChanged || mountingChanged {
            // Keep the hosting view bounded even for a long screenshot or a high-resolution photo.
            let longest = CGFloat(max(image.width, image.height))
            let scale = min(1, 1600 / longest)
            let imageSize = CGSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
            let mountScale = AssetScrollMounting.scale(for: imageSize)
            let inset = showsMounting ? AssetScrollMounting.imageInsets(scale: mountScale) : .zero
            let mountedSize = CGSize(width: imageSize.width + inset.width * 2, height: imageSize.height + inset.height * 2)
            let sizeChanged = surface.frame.size != mountedSize
            surface.setFrameSize(mountedSize)
            mounting.frame = surface.bounds
            let pictureRect = CGRect(origin: CGPoint(x: inset.width, y: inset.height), size: imageSize)
            editor.frame = pictureRect
            textOverlay.frame = pictureRect
            if sizeChanged { lastFittedSize = .zero }
        }

        let mountScale = AssetScrollMounting.scale(for: editor.frame.size)
        mounting.isHidden = !showsMounting
        if showsMounting && (mounting.rootView.isDark != isDark || mounting.rootView.scale != mountScale) {
            mounting.rootView = AssetScrollMounting(isDark: isDark, scale: mountScale)
        }

        let changedSelectionMode = self.textSelectionEnabled != textSelectionEnabled
        self.textSelectionEnabled = textSelectionEnabled
        textOverlay.isHidden = !textSelectionEnabled
        if textSelectionEnabled && (imageChanged || changedSelectionMode) {
            if textOverlay.analysis == nil {
                analyzeText(in: image)
            }
            textOverlay.selectableItemsHighlighted = true
        } else if changedSelectionMode {
            analysisTask?.cancel()
            analysisTask = nil
            textOverlay.resetSelection()
        }

        if lastFitRequest != fitRequest {
            lastFitRequest = fitRequest
            fitsOnResize = true
            lastFittedSize = .zero
        }
        if zoomRequest == nil {
            pendingZoomRequest = nil
            lastZoomRequest = nil
        } else if zoomRequest != lastZoomRequest {
            pendingZoomRequest = zoomRequest
        }
        applyPendingZoom()
        fitIfNeeded()
        reportMagnification()
    }

    public override func reflectScrolledClipView(_ cView: NSClipView) {
        super.reflectScrolledClipView(cView)
        reportMagnification()
    }

    private func reportMagnification() {
        let scale = magnification / (zoomRelativeToFit ? fittedMagnification ?? magnification : 1)
        guard onMagnificationChanged != nil, scale.isFinite else { return }
        let percent = Int((scale * 100).rounded())
        if let lastPercent = lastReportedPercent, percent == lastPercent,
           let lastScale = lastReportedMagnification, abs(scale - lastScale) < 0.005 {
            return
        }
        lastReportedMagnification = scale
        lastReportedPercent = percent
        pendingReportedScale = scale

        let now = ProcessInfo.processInfo.systemUptime
        let elapsed = now - lastMagnificationEmitUptime
        let minInterval: TimeInterval = 0.032
        if elapsed >= minInterval && magnificationReportTask == nil {
            lastMagnificationEmitUptime = now
            let emitted = scale
            pendingReportedScale = nil
            magnificationReportTask = Task { @MainActor [weak self] in
                guard let self else { return }
                self.magnificationReportTask = nil
                self.onMagnificationChanged?(emitted)
                self.flushPendingMagnificationIfNeeded()
            }
        } else if magnificationReportTask == nil {
            let remainingNs = UInt64(max(1, (minInterval - elapsed) * 1_000_000_000))
            magnificationReportTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: remainingNs)
                guard let self, !Task.isCancelled else { return }
                self.magnificationReportTask = nil
                self.flushPendingMagnificationIfNeeded()
            }
        }
    }

    private func flushPendingMagnificationIfNeeded() {
        guard let pending = pendingReportedScale else { return }
        pendingReportedScale = nil
        lastMagnificationEmitUptime = ProcessInfo.processInfo.systemUptime
        onMagnificationChanged?(pending)
    }

    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if selectionWindow?.imageTextSelection === self {
            selectionWindow?.imageTextSelection = nil
        }
        selectionWindow = window as? AssetImageWindow
        selectionWindow?.imageTextSelection = self
    }

    public func copyTextSelection() -> Bool {
        guard textSelectionEnabled, !textOverlay.isHidden, textOverlay.hasActiveTextSelection,
              let onCopyText else { return false }
        let selection = textOverlay.selectedText
        guard !selection.isEmpty else { return false }
        onCopyText(selection)
        return true
    }

    public override func layout() {
        super.layout()
        applyPendingZoom()
        fitIfNeeded()
        reportMagnification()
    }

    public override func magnify(with event: NSEvent) {
        fitsOnResize = false
        super.magnify(with: event)
    }

    public override func scrollWheel(with event: NSEvent) {
        guard event.modifierFlags.contains(.control) else {
            super.scrollWheel(with: event)
            return
        }
        guard event.momentumPhase.isEmpty, event.scrollingDeltaY != 0 else { return }
        fitsOnResize = false
        let speed: CGFloat = event.hasPreciseScrollingDeltas ? 0.012 : 0.14
        let exponent = min(1, max(-1, event.scrollingDeltaY * speed))
        let point = contentView.convert(event.locationInWindow, from: nil)
        setMagnification(magnification * exp(exponent), centeredAt: point)
    }

    public func contentsRect(for overlayView: ImageAnalysisOverlayView) -> CGRect {
        // VisionKit takes a normalized content rectangle. Both layers fill the image surface.
        CGRect(x: 0, y: 0, width: 1, height: 1)
    }

    public func contentView(for overlayView: ImageAnalysisOverlayView) -> NSView? {
        editor
    }

    func clearTextAnalysis() {
        analysisTask?.cancel()
        analysisTask = nil
        textOverlay.resetSelection()
        textOverlay.analysis = nil
    }

    private func applyPendingZoom() {
        guard let request = pendingZoomRequest, let fit = fittedMagnification else { return }
        pendingZoomRequest = nil
        lastZoomRequest = request
        fitsOnResize = false
        let clip = contentView.bounds
        setMagnification(request.scale * (zoomRelativeToFit ? fit : 1),
                         centeredAt: CGPoint(x: clip.midX, y: clip.midY))
    }

    private var fittedMagnification: CGFloat? {
        let viewport = contentView.frame.size
        let imageSize = surface.frame.size
        let inset: CGFloat = 18
        guard viewport.width > 2 * inset, viewport.height > 2 * inset,
              imageSize.width > 0, imageSize.height > 0 else { return nil }
        return max(minMagnification, min(
            (viewport.width - 2 * inset) / imageSize.width,
            (viewport.height - 2 * inset) / imageSize.height,
            1
        ))
    }

    private func fitIfNeeded() {
        let viewport = contentView.frame.size
        guard fitsOnResize, viewport != lastFittedSize, let scale = fittedMagnification else { return }
        lastFittedSize = viewport
        magnification = scale
        contentView.scroll(to: contentView.constrainBoundsRect(contentView.bounds).origin)
        reflectScrolledClipView(contentView)
    }

    private func analyzeText(in image: CGImage) {
        analysisTask?.cancel()
        analysisTask = Task { @MainActor [weak self] in
            let analyzer = SharedLiveTextAnalyzer.shared
            var configuration = ImageAnalyzer.Configuration([.text])
            configuration.locales = ["zh-Hans", "zh-Hant", "en-US"]
            let analysis = try? await analyzer.analyze(image, orientation: .up, configuration: configuration)
            guard !Task.isCancelled, let self else { return }
            self.textOverlay.analysis = analysis
            self.textOverlay.selectableItemsHighlighted = true
            self.analysisTask = nil
        }
    }
}

@MainActor
private final class AssetImageCenteredClipView: NSClipView {
    override func constrainBoundsRect(_ proposedBounds: NSRect) -> NSRect {
        var bounds = super.constrainBoundsRect(proposedBounds)
        guard let image = documentView?.frame else { return bounds }
        if bounds.width > image.width { bounds.origin.x = image.midX - bounds.width / 2 }
        if bounds.height > image.height { bounds.origin.y = image.midY - bounds.height / 2 }
        return bounds
    }
}


private final class AssetScrollMountingHost: NSHostingView<AssetScrollMounting> {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

private struct AssetScrollMounting: View {
    let isDark: Bool
    let scale: CGFloat

    static func scale(for imageSize: CGSize) -> CGFloat {
        min(3, max(1, min(imageSize.width, imageSize.height) / 180))
    }

    static func imageInsets(scale: CGFloat) -> CGSize {
        CGSize(width: 18 * scale, height: 16 * scale)
    }

    var body: some View {
        let gold = WeftSongScrollPalette.warmGold
        let inset = Self.imageInsets(scale: scale)
        ZStack {
            RoundedRectangle(cornerRadius: 3.5 * scale, style: .continuous)
                .fill(LinearGradient(colors: WeftSongScrollPalette.silk(isDark: isDark), startPoint: .top, endPoint: .bottom))
                .overlay {
                    RoundedRectangle(cornerRadius: 3.5 * scale, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [isDark ? WeftSongScrollPalette.brightGold.opacity(0.35) : .white.opacity(0.85), gold.opacity(0.32)],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 0.8 * scale
                        )
                }
                .padding(.horizontal, 7 * scale)
                .padding(.vertical, 1 * scale)

            Rectangle()
                .strokeBorder(gold.opacity(isDark ? 0.62 : 0.52), lineWidth: 0.75 * scale)
                .padding(.horizontal, inset.width - 0.75 * scale)
                .padding(.vertical, inset.height - 0.75 * scale)

            VStack(spacing: 0) {
                WeftSongScrollDowel(isDark: isDark, scale: scale)
                Spacer(minLength: 0)
                WeftSongScrollDowel(isDark: isDark, scale: scale)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
