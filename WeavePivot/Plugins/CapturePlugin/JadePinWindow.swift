import AppKit
import Observation
import SwiftUI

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

/// Pure hit-testing geometry for the top-right action bar (Copy / Pass-through / Close) of a
/// `JadePinnedWindow` so that even while click-through lock is enabled, hovering over the top-right
/// control strip cleanly restores hit-testing so the user can always unlock pass-through or close (`×`),
/// while dragging anywhere outside the control strip moves the panel smoothly.
public enum JadePinInteractionGeometry {
    /// Width of the top-right control strip in window coordinates.
    public static func controlStripRect(in windowBounds: CGRect, buttonCount: Int) -> CGRect {
        let count = max(2, buttonCount)
        // Each button is 24×24 with 6pt spacing, padded 8pt from top/trailing + 6pt hover safety halo.
        let stripWidth = CGFloat(count) * 24 + CGFloat(max(0, count - 1)) * 6 + 22
        let stripHeight: CGFloat = 44
        return CGRect(
            x: max(0, windowBounds.maxX - stripWidth),
            y: max(0, windowBounds.maxY - stripHeight),
            width: min(windowBounds.width, stripWidth),
            height: min(windowBounds.height, stripHeight)
        )
    }

    /// Returns whether the pointer (in screen coordinates) lies inside the top-right control strip of `windowFrame`.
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

    /// Returns whether a left-mouse-down at `windowPoint` (AppKit bottom-left coordinates) inside `windowSize`
    /// should initiate a window drag via `performDrag(with:)`.
    public static func shouldStartWindowDrag(
        atWindowPoint point: CGPoint,
        windowSize: CGSize,
        isTextPayload: Bool,
        buttonCount: Int,
        resizeEdgeInset: CGFloat = 6
    ) -> Bool {
        let bounds = CGRect(origin: .zero, size: windowSize)
        guard bounds.contains(point) else { return false }
        // Preserve AppKit borderless resizable edges.
        if point.x <= resizeEdgeInset || point.x >= windowSize.width - resizeEdgeInset
            || point.y <= resizeEdgeInset || point.y >= windowSize.height - resizeEdgeInset {
            return false
        }
        // Never hijack clicks destined for the top-right control strip buttons.
        if controlStripRect(in: bounds, buttonCount: buttonCount).contains(point) {
            return false
        }
        if isTextPayload {
            // For selectable text notes, the top header strip (top 46 pt) is always a dedicated drag handle,
            // while the scrollable body below keeps native text selection working.
            return point.y >= windowSize.height - 46
        }
        // For image pins, anywhere inside the frame outside the control strip drags the window.
        return true
    }
}

/// Content rendered inside a floating Jade Pinning (`青玉贴屏`) reference panel (`CLP-17`, ADR-018 #4).
public enum JadePinnedPayload {
    case image(NSImage)
    case text(title: String, body: String, onCopy: @MainActor (String) -> Void)

    var isText: Bool {
        if case .text = self { return true }
        return false
    }

    var controlButtonCount: Int {
        isText ? 3 : 2
    }
}

@MainActor
@Observable
private final class JadePinnedViewModel {
    var isClickThrough = false
    var isPointerOverControlStrip = false
}

/// First-mouse hosting view so clicks and drags on an inactive floating `JadePinnedWindow`
/// work immediately on the first click without activating the app.
@MainActor
private final class JadePinnedHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { true }
}

/// Always-on-top borderless Liquid Celadon floating reference window (`青玉贴屏`, ADR-018 #4, `CLP-17`).
/// Supports both screenshots/images (with click-through lock & scroll opacity) and selectable text notes.
final class JadePinnedWindow: NSPanel {
    private let onClose: @MainActor () -> Void
    private let isTextPayload: Bool
    private let controlButtonCount: Int
    private let viewModel = JadePinnedViewModel()
    private var globalPassThroughMonitor: Any?
    private var localPassThroughMonitor: Any?

    var clickThroughEnabled: Bool { viewModel.isClickThrough }

    override var canBecomeKey: Bool { true }

    convenience init(
        image: NSImage,
        onClose: @escaping @MainActor () -> Void
    ) {
        self.init(payload: .image(image), onClose: onClose)
    }

    init(
        payload: JadePinnedPayload,
        onClose: @escaping @MainActor () -> Void
    ) {
        self.onClose = onClose
        self.isTextPayload = payload.isText
        self.controlButtonCount = payload.controlButtonCount
        let initialSize: CGSize
        switch payload {
        case .image(let image):
            initialSize = Self.preferredWindowSize(for: image.size)
        case .text(_, let body, _):
            let lines = max(3, min(14, body.components(separatedBy: .newlines).count))
            initialSize = CGSize(width: 320, height: CGFloat(84 + lines * 18))
        }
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
        acceptsMouseMovedEvents = true
        minSize = NSSize(width: 160, height: 100)
        center()

        contentView = JadePinnedHostingView(
            rootView: JadePinnedContentView(
                payload: payload,
                model: viewModel,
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

    func toggleClickThrough() {
        setClickThrough(!viewModel.isClickThrough)
    }

    func setClickThrough(_ enabled: Bool) {
        viewModel.isClickThrough = enabled
        if enabled {
            installPassThroughEscapeMonitors()
            updatePassThroughHitTesting(forScreenPoint: NSEvent.mouseLocation)
        } else {
            removePassThroughEscapeMonitors()
            viewModel.isPointerOverControlStrip = false
            ignoresMouseEvents = false
        }
    }

    /// Updates `ignoresMouseEvents` while click-through lock is enabled:
    /// - Pointer inside the top-right control strip (`PIN` / `×`) → temporarily accept mouse events so
    ///   the user can always unlock pass-through or close the floating pin window.
    /// - Pointer anywhere else over the image/note → pass clicks straight through to the app underneath.
    func updatePassThroughHitTesting(forScreenPoint screenPoint: CGPoint) {
        guard viewModel.isClickThrough else {
            if ignoresMouseEvents { ignoresMouseEvents = false }
            viewModel.isPointerOverControlStrip = false
            return
        }
        let overControls = JadePinInteractionGeometry.isPointInControlStrip(
            screenPoint: screenPoint,
            windowFrame: frame,
            buttonCount: controlButtonCount
        )
        viewModel.isPointerOverControlStrip = overControls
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
        if event.type == .leftMouseDown, !viewModel.isClickThrough {
            let shouldDrag = JadePinInteractionGeometry.shouldStartWindowDrag(
                atWindowPoint: event.locationInWindow,
                windowSize: frame.size,
                isTextPayload: isTextPayload,
                buttonCount: controlButtonCount
            )
            if shouldDrag {
                JadeTooltipPresenter.shared.hideImmediate()
                performDrag(with: event)
                return
            }
        }
        super.sendEvent(event)
    }

    override func scrollWheel(with event: NSEvent) {
        guard !viewModel.isClickThrough else { return }
        // For text slips, allow normal vertical scrolling unless Option is held to modulate opacity.
        if isTextPayload && !event.modifierFlags.contains(.option) {
            super.scrollWheel(with: event)
            return
        }
        let next = JadePinOpacityModel.adjusted(current: Double(alphaValue), deltaY: event.scrollingDeltaY)
        alphaValue = CGFloat(next)
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {
            performCloseAction()
            return
        }
        super.keyDown(with: event)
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

/// Manages multiple simultaneously held floating `青玉贴屏` windows linked by `WeaveAsset.id` (`CLP-17`).
@MainActor
public final class JadePinOverlayManager {
    private var windowsByAssetID: [UUID: JadePinnedWindow] = [:]
    public var onHeldAssetIDsChanged: (@MainActor (Set<UUID>) -> Void)?

    public init() {}

    public var heldAssetIDs: Set<UUID> {
        Set(windowsByAssetID.keys)
    }

    public var count: Int {
        windowsByAssetID.count
    }

    public func isHeld(_ assetID: UUID) -> Bool {
        windowsByAssetID[assetID] != nil
    }

    public func pin(
        assetID: UUID,
        payload: JadePinnedPayload,
        presentWindow: Bool = true
    ) {
        if let existing = windowsByAssetID[assetID] {
            if presentWindow { existing.orderFrontRegardless() }
            return
        }
        let window = JadePinnedWindow(payload: payload) { [weak self] in
            self?.unpin(assetID: assetID)
        }
        let offset = CGFloat(windowsByAssetID.count % 6) * 24
        if offset > 0 {
            window.setFrameOrigin(NSPoint(x: window.frame.origin.x + offset, y: window.frame.origin.y - offset))
        }
        windowsByAssetID[assetID] = window
        if presentWindow {
            window.orderFrontRegardless()
        }
        onHeldAssetIDsChanged?(heldAssetIDs)
    }

    public func unpin(assetID: UUID) {
        guard let window = windowsByAssetID.removeValue(forKey: assetID) else { return }
        window.orderOut(nil)
        window.close()
        onHeldAssetIDsChanged?(heldAssetIDs)
    }

    public func dismissAll() {
        let windows = Array(windowsByAssetID.values)
        windowsByAssetID.removeAll()
        for window in windows {
            window.orderOut(nil)
            window.close()
        }
        onHeldAssetIDsChanged?([])
    }
}

private struct JadePinnedContentView: View {
    let payload: JadePinnedPayload
    let model: JadePinnedViewModel
    let onToggleClickThrough: @MainActor () -> Void
    let onClose: @MainActor () -> Void

    @State private var isHovering = false
    @State private var copied = false

    private var showsControls: Bool {
        isHovering || model.isClickThrough || model.isPointerOverControlStrip
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Group {
                switch payload {
                case .image(let image):
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(WeaveColorToken.surfaceCard.color)

                case .text(let title, let bodyText, _):
                    VStack(alignment: .leading, spacing: 8) {
                        Text(title)
                            .font(JadeTypography.cardTitleProminent)
                            .foregroundStyle(JadePalette.ink)
                            .lineLimit(1)
                            .padding(.trailing, 82)
                        JadeDivider(opacity: 0.16)
                        ScrollView {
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
            .clipShape(RoundedRectangle(cornerRadius: CGFloat(WeaveRadius.md.value), style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: CGFloat(WeaveRadius.md.value), style: .continuous)
                    .strokeBorder(
                        WeaveColorToken.jadePrimary.color.opacity(model.isClickThrough ? 0.42 : 0.68),
                        style: model.isClickThrough
                            ? StrokeStyle(lineWidth: 1.5, dash: [6, 4])
                            : StrokeStyle(lineWidth: 1.5)
                    )
            )

            if showsControls {
                HStack(spacing: 6) {
                    if case .text(_, let bodyText, let onCopy) = payload {
                        Button {
                            onCopy(bodyText)
                            copied = true
                        } label: {
                            JadeIcon(
                                name: copied ? .check : .copy,
                                size: 13,
                                style: .engraved,
                                monochromeColor: .white
                            )
                            .frame(width: 24, height: 24)
                            .background(JadePalette.deep.opacity(0.76), in: Circle())
                            .overlay(Circle().strokeBorder(.white.opacity(0.28), lineWidth: 0.7))
                        }
                        .buttonStyle(JadePressableStyle(scale: 0.92))
                        .jadeTooltip(copied ? "✓" : "Copy", icon: copied ? .check : .copy)
                    }

                    Button(action: onToggleClickThrough) {
                        JadeIcon(
                            name: model.isClickThrough ? .shield : .pinFilled,
                            size: 13,
                            style: .engraved,
                            monochromeColor: .white
                        )
                        .frame(width: 24, height: 24)
                        .background(
                            (model.isClickThrough ? WeaveColorToken.jadePrimary.color : JadePalette.deep).opacity(0.84),
                            in: Circle()
                        )
                        .overlay(Circle().strokeBorder(.white.opacity(0.32), lineWidth: 0.7))
                    }
                    .buttonStyle(JadePressableStyle(scale: 0.92))
                    .jadeTooltip(
                        model.isClickThrough ? "Unlock Click-Through" : "Click-Through Lock",
                        icon: model.isClickThrough ? .shield : .pinFilled
                    )

                    Button(action: onClose) {
                        JadeIcon(
                            name: .xmark,
                            size: 12,
                            style: .engraved,
                            monochromeColor: .white
                        )
                        .frame(width: 24, height: 24)
                        .background(JadePalette.deep.opacity(0.76), in: Circle())
                        .overlay(Circle().strokeBorder(.white.opacity(0.28), lineWidth: 0.7))
                    }
                    .buttonStyle(JadePressableStyle(scale: 0.92))
                    .jadeTooltip("Close", icon: .xmark)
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
