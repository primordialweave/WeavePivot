import AppKit
import CoreGraphics
import Foundation
import SwiftUI
import UniformTypeIdentifiers
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveDesignSystem
import WeaveMediaUI

/// Single stacked capture entry shown in the bottom-trailing Quick Access corner stack (`CAP-P1-06`).
public struct CaptureQuickAccessEntry: Identifiable, Sendable {
    public let id: UUID
    public var output: CaptureOutput
    public var originalOutput: CaptureOutput
    public var document: CaptureAnnotationDocument
    public let filename: String
    public let createdAt: Date

    public init(
        id: UUID = UUID(),
        output: CaptureOutput,
        originalOutput: CaptureOutput? = nil,
        document: CaptureAnnotationDocument = CaptureAnnotationDocument(),
        filename: String,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.output = output
        self.originalOutput = originalOutput ?? output
        self.document = document
        self.filename = filename
        self.createdAt = createdAt
    }
}

/// Callbacks triggered from an individual Quick Access floating card (`CAP-P1-06`, `FLOW-P1-09`).
struct CaptureQuickAccessCallbacks {
    let onCopy: @MainActor (UUID) -> Void
    let onSave: @MainActor (UUID) -> Void
    let onAnnotate: @MainActor (UUID) -> Void
    let onExtractText: @MainActor (UUID) -> Void
    let onTranslateText: (@MainActor (UUID) -> Void)?
    let onPin: @MainActor (UUID) -> Void
    let onCollectToDesk: @MainActor (UUID) -> Void
    let onSendToFlow: (@MainActor (UUID) -> Void)?
    let onDismiss: @MainActor (UUID) -> Void
    let onDismissAll: @MainActor () -> Void

    init(
        onCopy: @escaping @MainActor (UUID) -> Void,
        onSave: @escaping @MainActor (UUID) -> Void,
        onAnnotate: @escaping @MainActor (UUID) -> Void,
        onExtractText: @escaping @MainActor (UUID) -> Void,
        onTranslateText: (@MainActor (UUID) -> Void)? = nil,
        onPin: @escaping @MainActor (UUID) -> Void,
        onCollectToDesk: @escaping @MainActor (UUID) -> Void,
        onSendToFlow: (@MainActor (UUID) -> Void)? = nil,
        onDismiss: @escaping @MainActor (UUID) -> Void,
        onDismissAll: @escaping @MainActor () -> Void
    ) {
        self.onCopy = onCopy
        self.onSave = onSave
        self.onAnnotate = onAnnotate
        self.onExtractText = onExtractText
        self.onTranslateText = onTranslateText
        self.onPin = onPin
        self.onCollectToDesk = onCollectToDesk
        self.onSendToFlow = onSendToFlow
        self.onDismiss = onDismiss
        self.onDismissAll = onDismissAll
    }
}

/// Manages up to 5 stacked corner Liquid Celadon Quick Access floating cards with drag-out file promises
/// and hover-pausing cancellable auto-dismiss (`CAP-P1-06`).
@MainActor
final class CaptureQuickAccessStackManager {
    static let maxStackedCards = 5
    static let cardSize = CGSize(width: 276, height: 168)
    private static let cardSpacing: CGFloat = 10
    private static let cornerInset: CGFloat = 18

    private(set) var entries: [CaptureQuickAccessEntry] = []
    private var panels: [UUID: CaptureQuickAccessCardPanel] = [:]
    private var dismissTasks: [UUID: Task<Void, Never>] = [:]
    private var closeAllPanel: CaptureQuickAccessCloseAllPanel?
    private var cachedOnDismissAll: (@MainActor () -> Void)?
    private let presentsOverlays: Bool
    private let localize: (String) -> String

    var autoDismissSeconds: Int = 0

    init(presentsOverlays: Bool, localize: @escaping (String) -> String) {
        self.presentsOverlays = presentsOverlays
        self.localize = localize
    }

    isolated deinit {
        for task in dismissTasks.values {
            task.cancel()
        }
        dismissTasks.removeAll()
        for panel in panels.values {
            panel.orderOut(nil)
            panel.close()
        }
        panels.removeAll()
        closeAllPanel?.orderOut(nil)
        closeAllPanel?.close()
        closeAllPanel = nil
    }

    var count: Int { entries.count }
    var isEmpty: Bool { entries.isEmpty }

    func entry(for id: UUID) -> CaptureQuickAccessEntry? {
        entries.first { $0.id == id }
    }

    /// Returns the live screen frame (`AppKit` global points) and owning `CGDirectDisplayID` of a stacked Quick Access card.
    func cardScreenOrigin(for id: UUID) -> (rect: CGRect, displayID: UInt32)? {
        guard let panel = panels[id] else { return nil }
        let frame = panel.frame
        let screen = panel.screen
            ?? NSScreen.screens.first(where: { $0.frame.intersects(frame) })
            ?? NSScreen.main
        let displayID = (screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
        return (frame, displayID)
    }

    /// Pushes a new Quick Access card to the bottom of the stack, evicting the oldest if exceeding 5 cards.
    @discardableResult
    func push(
        entry: CaptureQuickAccessEntry,
        callbacks: CaptureQuickAccessCallbacks
    ) -> UUID {
        cachedOnDismissAll = callbacks.onDismissAll
        entries.insert(entry, at: 0)
        while entries.count > Self.maxStackedCards {
            if let evicted = entries.popLast() {
                tearDownCard(id: evicted.id)
            }
        }

        if presentsOverlays, NSApp != nil {
            let panel = CaptureQuickAccessCardPanel(
                entry: entry,
                localize: localize,
                callbacks: callbacks,
                onHoverChanged: { [weak self] hovering in
                    self?.handleHover(hovering, id: entry.id)
                }
            )
            panels[entry.id] = panel
            panel.orderFrontRegardless()
            relayoutStack(callbacks: callbacks)
        }
        scheduleAutoDismissIfNeeded(for: entry.id)
        return entry.id
    }

    /// Updates an existing card after non-destructive annotation edits.
    func update(
        id: UUID,
        output: CaptureOutput,
        document: CaptureAnnotationDocument,
        callbacks: CaptureQuickAccessCallbacks
    ) {
        cachedOnDismissAll = callbacks.onDismissAll
        guard let idx = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[idx].output = output
        entries[idx].document = document
        if presentsOverlays, NSApp != nil {
            tearDownCard(id: id)
            let refreshed = CaptureQuickAccessCardPanel(
                entry: entries[idx],
                localize: localize,
                callbacks: callbacks,
                onHoverChanged: { [weak self] hovering in
                    self?.handleHover(hovering, id: id)
                }
            )
            panels[id] = refreshed
            refreshed.orderFrontRegardless()
            relayoutStack(callbacks: callbacks)
        }
        scheduleAutoDismissIfNeeded(for: id)
    }

    func dismiss(id: UUID, callbacks: CaptureQuickAccessCallbacks? = nil) {
        entries.removeAll { $0.id == id }
        tearDownCard(id: id)
        if presentsOverlays, NSApp != nil {
            relayoutStack(callbacks: callbacks)
        }
    }

    func dismissAll() {
        let ids = entries.map(\.id)
        entries.removeAll()
        cachedOnDismissAll = nil
        for id in ids {
            tearDownCard(id: id)
        }
        closeAllPanel?.orderOut(nil)
        closeAllPanel?.close()
        closeAllPanel = nil
    }

    private func tearDownCard(id: UUID) {
        dismissTasks[id]?.cancel()
        dismissTasks.removeValue(forKey: id)
        if let panel = panels.removeValue(forKey: id) {
            panel.orderOut(nil)
            panel.close()
        }
    }

    private func handleHover(_ hovering: Bool, id: UUID) {
        if hovering {
            dismissTasks[id]?.cancel()
            dismissTasks.removeValue(forKey: id)
        } else {
            scheduleAutoDismissIfNeeded(for: id)
        }
    }

    private func scheduleAutoDismissIfNeeded(for id: UUID) {
        dismissTasks[id]?.cancel()
        dismissTasks.removeValue(forKey: id)
        guard autoDismissSeconds > 0 else { return }
        let seconds = autoDismissSeconds
        dismissTasks[id] = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.dismiss(id: id)
        }
    }

    private func relayoutStack(callbacks: CaptureQuickAccessCallbacks?) {
        let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let cardW = Self.cardSize.width
        let cardH = Self.cardSize.height
        let x = visible.maxX - cardW - Self.cornerInset

        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        for (index, entry) in entries.enumerated() {
            guard let panel = panels[entry.id] else { continue }
            let y = visible.minY + Self.cornerInset + CGFloat(index) * (cardH + Self.cardSpacing)
            let target = CGRect(x: x.rounded(), y: y.rounded(), width: cardW, height: cardH)
            panel.setFrame(target, display: true, animate: panel.frame.origin != .zero && !reduceMotion)
        }

        if entries.count >= 2, let onDismissAll = callbacks?.onDismissAll ?? cachedOnDismissAll {
            if closeAllPanel == nil {
                closeAllPanel = CaptureQuickAccessCloseAllPanel(localize: localize, onDismissAll: onDismissAll)
            }
            let topY = visible.minY + Self.cornerInset + CGFloat(entries.count) * (cardH + Self.cardSpacing)
            let pillSize = CGSize(width: 112, height: 32)
            let pillFrame = CGRect(
                x: (visible.maxX - pillSize.width - Self.cornerInset).rounded(),
                y: topY.rounded(),
                width: pillSize.width,
                height: pillSize.height
            )
            closeAllPanel?.setFrame(pillFrame, display: true)
            closeAllPanel?.orderFrontRegardless()
        } else {
            closeAllPanel?.orderOut(nil)
            closeAllPanel?.close()
            closeAllPanel = nil
        }
    }
}

/// Delivers the initial click into controls hosted by an inactive floating capture panel.
@MainActor
private final class CaptureQuickAccessFirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Compact floating "Close All" Liquid Celadon pill shown above ≥2 stacked Quick Access cards.
final class CaptureQuickAccessCloseAllPanel: NSPanel {
    override var canBecomeKey: Bool { false }

    init(localize: @escaping (String) -> String, onDismissAll: @escaping @MainActor () -> Void) {
        super.init(
            contentRect: CGRect(x: 0, y: 0, width: 112, height: 32),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        hidesOnDeactivate = false
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        isReleasedWhenClosed = false
        contentView = CaptureQuickAccessFirstMouseHostingView(
            rootView: JadePill(
                localize("capture.quickAccess.closeAll"),
                icon: .xmark,
                emphasis: .soft,
                height: 28,
                horizontalPadding: 10,
                action: onDismissAll
            )
            .padding(2)
            .environment(\.jadeTooltipActiveAlways, true)
        )
    }
}

/// Individual Liquid Celadon Quick Access corner floating card supporting direct file-promise drag-out (`CAP-P1-06`).
final class CaptureQuickAccessCardPanel: NSPanel {
    override var canBecomeKey: Bool { true }

    init(
        entry: CaptureQuickAccessEntry,
        localize: @escaping (String) -> String,
        callbacks: CaptureQuickAccessCallbacks,
        onHoverChanged: @escaping @MainActor (Bool) -> Void
    ) {
        let size = CaptureQuickAccessStackManager.cardSize
        super.init(
            contentRect: CGRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        hidesOnDeactivate = false
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        isReleasedWhenClosed = false

        let host = CaptureQuickAccessFirstMouseHostingView(
            rootView: CaptureQuickAccessCardView(
                entry: entry,
                localize: localize,
                callbacks: callbacks,
                onHoverChanged: onHoverChanged
            )
            .environment(\.jadeTooltipActiveAlways, true)
        )
        host.frame = CGRect(origin: .zero, size: size)
        contentView = host
        setContentSize(size)
    }
}

private struct CaptureQuickAccessCardView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false
    @State private var appeared = false

    let entry: CaptureQuickAccessEntry
    let localize: (String) -> String
    let callbacks: CaptureQuickAccessCallbacks
    let onHoverChanged: @MainActor (Bool) -> Void

    var body: some View {
        ZStack(alignment: .topLeading) {
            // Direct AppKit NSFilePromiseProvider draggable thumbnail (`CAP-P1-06`)
            CaptureDraggableImageThumb(
                cgImage: entry.output.cgImage,
                encodedData: entry.output.pngData,
                format: entry.output.format,
                filename: entry.filename
            )
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(.white.opacity(0.45), lineWidth: 0.8)
            )
            .padding(7)

            // Subtle dimension badge at top-leading
            Text("\(entry.output.region.pixelWidth)×\(entry.output.region.pixelHeight)")
                .font(.system(size: 10, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(.white)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(Capsule().fill(Color.black.opacity(0.62)))
                .padding(12)
                .allowsHitTesting(false)

            // Top-trailing close button
            HStack {
                Spacer()
                JadeIconButton(
                    icon: .xmark,
                    title: localize("component.action.close"),
                    size: 22,
                    standAlone: false
                ) {
                    callbacks.onDismiss(entry.id)
                }
                .padding(10)
            }

            // Bottom floating hover quick-action strip
            if isHovered {
                VStack {
                    Spacer()
                    HStack(spacing: 4) {
                        JadeIconButton(icon: .copy, title: localize("capture.action.copy"), size: 26, standAlone: false) {
                            callbacks.onCopy(entry.id)
                        }
                        JadeIconButton(icon: .pencil, title: localize("capture.action.annotate"), size: 26, standAlone: false) {
                            callbacks.onAnnotate(entry.id)
                        }
                        JadeIconButton(icon: .pinOnScreen, title: localize("capture.action.pin"), size: 26, standAlone: false) {
                            callbacks.onPin(entry.id)
                        }
                        JadeIconButton(icon: .ocr, title: localize("capture.action.ocr"), size: 26, standAlone: false) {
                            callbacks.onExtractText(entry.id)
                        }
                        if let onTranslateText = callbacks.onTranslateText {
                            JadeIconButton(icon: .translateText, title: localize("capture.action.ocrTranslate"), size: 26, standAlone: false) {
                                onTranslateText(entry.id)
                            }
                        }
                        JadeIconButton(icon: .save, title: localize("capture.action.save"), size: 26, standAlone: false) {
                            callbacks.onSave(entry.id)
                        }
                        JadeIconButton(icon: .saveToDesk, title: localize("capture.action.collect"), size: 26, standAlone: false) {
                            callbacks.onCollectToDesk(entry.id)
                        }
                        if let onSendToFlow = callbacks.onSendToFlow {
                            JadeIconButton(icon: .flow, title: localize("desk.batch.sendToFlow"), size: 26, standAlone: false) {
                                onSendToFlow(entry.id)
                            }
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        Capsule()
                            .fill(JadePalette.milky.opacity(0.94))
                            .overlay(
                                Capsule()
                                    .strokeBorder(JadePalette.divider.opacity(0.45), lineWidth: 0.75)
                            )
                            .shadow(color: Color.black.opacity(0.14), radius: 8, y: 3)
                    )
                    .padding(.bottom, 11)
                }
                .frame(maxWidth: .infinity)
                .transition(.opacity)
            }
        }
        .frame(width: CaptureQuickAccessStackManager.cardSize.width, height: CaptureQuickAccessStackManager.cardSize.height)
        .nativeJadeGlass(
            in: RoundedRectangle(cornerRadius: 16, style: .continuous),
            tint: nil,
            interactive: true
        )
        .scaleEffect(appeared ? 1.0 : 0.94)
        .opacity(appeared ? 1.0 : 0.0)
        .onHover { hovering in
            withAnimation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion)) {
                isHovered = hovering
            }
            onHoverChanged(hovering)
        }
        .onAppear {
            if reduceMotion {
                appeared = true
            } else {
                withAnimation(JadeMotion.resolve(JadeMotion.enter, reduceMotion: reduceMotion)) {
                    appeared = true
                }
            }
        }
    }
}

/// AppKit NSView providing real `NSFilePromiseProvider` cross-app drag-out for WeChat/Slack/Figma/Finder (`CAP-P1-06`).
private struct CaptureDraggableImageThumb: NSViewRepresentable {
    let cgImage: CGImage
    let encodedData: Data
    let format: ImageOutputFormat
    let filename: String

    func makeNSView(context: Context) -> CaptureDraggableThumbNSView {
        CaptureDraggableThumbNSView(cgImage: cgImage, encodedData: encodedData, format: format, filename: filename)
    }

    func updateNSView(_ nsView: CaptureDraggableThumbNSView, context: Context) {
        nsView.configure(cgImage: cgImage, encodedData: encodedData, format: format, filename: filename)
    }
}

private final class CaptureFilePromiseDelegate: NSObject, NSFilePromiseProviderDelegate, @unchecked Sendable {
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

private final class CaptureDraggableThumbNSView: NSView, NSDraggingSource {
    private var cgImage: CGImage
    private var encodedData: Data
    private var format: ImageOutputFormat
    private var filename: String
    private var mouseDownLocation: NSPoint?
    private var mouseDownEvent: NSEvent?
    private var activePromiseDelegate: CaptureFilePromiseDelegate?
    private let cursorToken = UUID()

    init(cgImage: CGImage, encodedData: Data, format: ImageOutputFormat, filename: String) {
        self.cgImage = cgImage
        self.encodedData = encodedData
        self.format = format
        self.filename = filename
        super.init(frame: .zero)
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    isolated deinit {
        JadeActiveCursorCoordinator.shared.clearDragOverride(token: cursorToken)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil {
            JadeActiveCursorCoordinator.shared.clearDragOverride(token: cursorToken)
        }
        super.viewWillMove(toWindow: newWindow)
    }

    func configure(cgImage: CGImage, encodedData: Data, format: ImageOutputFormat, filename: String) {
        self.cgImage = cgImage
        self.encodedData = encodedData
        self.format = format
        self.filename = filename
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        NSColor(srgbRed: 0.05, green: 0.10, blue: 0.09, alpha: 0.18).setFill()
        bounds.fill()

        let imgW = max(1, CGFloat(cgImage.width))
        let imgH = max(1, CGFloat(cgImage.height))
        let scale = min(bounds.width / imgW, bounds.height / imgH)
        let drawW = imgW * scale
        let drawH = imgH * scale
        let target = NSRect(
            x: (bounds.width - drawW) * 0.5,
            y: (bounds.height - drawH) * 0.5,
            width: drawW,
            height: drawH
        )
        if let ctx = NSGraphicsContext.current?.cgContext {
            ctx.interpolationQuality = .high
            ctx.draw(cgImage, in: target)
        }
    }

    override func mouseDown(with event: NSEvent) {
        mouseDownLocation = convert(event.locationInWindow, from: nil)
        mouseDownEvent = event
        JadeActiveCursorCoordinator.shared.setDragOverride(token: cursorToken, style: .grabbing)
    }

    override func mouseUp(with event: NSEvent) {
        mouseDownLocation = nil
        mouseDownEvent = nil
        JadeActiveCursorCoordinator.shared.clearDragOverride(token: cursorToken)
    }

    override func mouseDragged(with event: NSEvent) {
        let current = convert(event.locationInWindow, from: nil)
        guard let start = mouseDownLocation, hypot(current.x - start.x, current.y - start.y) >= 4 else { return }
        let dragEvent = mouseDownEvent ?? event
        mouseDownLocation = nil
        mouseDownEvent = nil
        JadeActiveCursorCoordinator.shared.clearDragOverride(token: cursorToken)

        let delegate = CaptureFilePromiseDelegate(data: encodedData, filename: filename)
        activePromiseDelegate = delegate
        let provider = NSFilePromiseProvider(fileType: format.utType.identifier, delegate: delegate)
        let dragItem = NSDraggingItem(pasteboardWriter: provider)
        let preview = NSImage(cgImage: cgImage, size: bounds.size)
        dragItem.setDraggingFrame(bounds, contents: preview)
        beginDraggingSession(with: [dragItem], event: dragEvent, source: self)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        .copy
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        JadeActiveCursorCoordinator.shared.clearDragOverride(token: cursorToken)
    }
}
