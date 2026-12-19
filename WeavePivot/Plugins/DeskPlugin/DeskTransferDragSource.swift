import AppKit
import os
import SwiftUI
import UniformTypeIdentifiers
import WeaveDesignSystem
import WeavePluginKit
import WeaveServices

/// A simultaneous drag gesture keeps the existing row buttons, preview double-click and
/// accessibility surface. AppKit supplies the native multi-item session and copy-only contract.
struct DeskTransferDragSource: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let asset: WeaveAsset
    let store: DeskStore
    @State private var source = DeskTransferDragSession()
    @State private var isDragging = false

    func body(content: Content) -> some View {
        content
            .jadeDragSourceLift(isDragging: !store.mistEnabled && isDragging)
            .jadeCursor(.grabbing, isActive: !store.mistEnabled && isDragging)
            .simultaneousGesture(
                DragGesture(minimumDistance: JadeDragPhysicsSpec.outboundLiftThreshold)
                    .onChanged { _ in
                        guard !store.mistEnabled, let event = NSApp?.currentEvent,
                              event.type == .leftMouseDragged, !event.modifierFlags.contains(.control) else { return }
                        isDragging = true
                        source.start(
                            event: event,
                            asset: asset,
                            store: store,
                            isDark: colorScheme == .dark,
                            reduceMotion: reduceMotion
                        ) {
                            isDragging = false
                        }
                    }
                    .onEnded { _ in
                        isDragging = false
                        source.releaseGesture()
                    }
            )
            .onDisappear {
                isDragging = false
                source.releaseGesture()
            }
    }
}

@MainActor
private final class DeskTransferDragSession: NSObject, NSDraggingSource {
    private struct ActiveDragContext {
        let assets: [WeaveAsset]
        let store: DeskStore
        weak var sourceWindow: NSWindow?
        let fallbackSourceWindowFrame: NSRect
        let reduceMotion: Bool
    }

    private var preparation: Task<Void, Never>?
    private var started = false
    private var onEnded: (@MainActor () -> Void)?
    private var activeDragContext: ActiveDragContext?
    private let activeDragOperationMaskRaw = OSAllocatedUnfairLock(initialState: NSDragOperation.copy.rawValue)

    func start(
        event: NSEvent,
        asset: WeaveAsset,
        store: DeskStore,
        isDark: Bool,
        reduceMotion: Bool,
        onEnded: @escaping @MainActor () -> Void
    ) {
        guard !started, preparation == nil, let view = event.window?.contentView else { return }
        let assets = store.transferSelection(startingAt: asset)
        let broker = store.transferBroker ?? PasteboardBroker()
        started = true
        self.onEnded = onEnded
        preparation = Task { @MainActor [weak self, weak view] in
            guard let self, let view else { return }
            let prepared = await store.prepareTransferItems(assets, broker: broker, forDrag: true)
            self.preparation = nil
            guard !Task.isCancelled, !store.mistEnabled, !prepared.isEmpty,
                  let window = view.window, window.isVisible, NSEvent.pressedMouseButtons & 1 != 0 else {
                self.releaseGesture()
                return
            }
            let point = view.convert(window.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)
            let primaryType = prepared.first.flatMap { item -> UTType? in
                item.string(forType: .fileURL).flatMap(URL.init(string:)).flatMap { UTType(filenameExtension: $0.pathExtension) }
                    ?? item.types.lazy.compactMap { UTType($0.rawValue) }.first
            } ?? .item
            let thumbnail = store.thumbnails[asset.id]
            let fallbackIcon: NSImage? = thumbnail == nil ? JadeFileIconCache.icon(for: primaryType) : nil
            let scale = window.backingScaleFactor
            let plaque = JadeDragPlaqueRenderer.render(
                JadeDragPlaqueSpec(
                    title: asset.preferredDisplayTitle,
                    thumbnail: thumbnail,
                    icon: fallbackIcon,
                    itemCount: prepared.count,
                    palette: .celadon,
                    isDark: isDark
                ),
                scale: scale
            )
            let plaqueFrame = JadeDragPhysicsSpec.draggingFrame(around: point, plaqueSize: plaque.size)
            let emptyStub = NSImage(size: NSSize(width: 1, height: 1))
            let items = prepared.enumerated().map { index, item in
                let draggingItem = NSDraggingItem(pasteboardWriter: item)
                if index == 0 {
                    draggingItem.setDraggingFrame(plaqueFrame, contents: plaque.image)
                } else {
                    draggingItem.setDraggingFrame(
                        NSRect(x: plaqueFrame.midX, y: plaqueFrame.midY, width: 1, height: 1),
                        contents: emptyStub
                    )
                }
                return draggingItem
            }
            let dragMaskRaw = PasteboardBroker.outboundDragOperationMask(for: prepared).rawValue
            activeDragOperationMaskRaw.withLock {
                $0 = dragMaskRaw
            }
            activeDragContext = ActiveDragContext(
                assets: assets,
                store: store,
                sourceWindow: window,
                fallbackSourceWindowFrame: window.frame,
                reduceMotion: reduceMotion
            )
            JadeDragFeedback.performLiftHaptic(reduceMotion: reduceMotion)
            let session = view.beginDraggingSession(with: items, event: event, source: self)
            session.draggingFormation = .none
            session.animatesToStartingPositionsOnCancelOrFail = true
        }
    }

    func releaseGesture() {
        preparation?.cancel()
        preparation = nil
        started = false
        let callback = onEnded
        onEnded = nil
        callback?()
    }

    nonisolated func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        NSDragOperation(rawValue: activeDragOperationMaskRaw.withLock { $0 })
    }

    nonisolated func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        Task { @MainActor in
            let context = self.activeDragContext
            self.activeDragContext = nil
            self.releaseGesture()
            guard let context else { return }
            if !operation.isEmpty {
                JadeDragFeedback.performDropSettleHaptic(reduceMotion: context.reduceMotion)
            }
            let sourceFrame = context.sourceWindow?.frame ?? context.fallbackSourceWindowFrame
            await context.store.handleCompletedDragOut(
                assets: context.assets,
                operation: operation,
                droppedInsideSourceWindow: sourceFrame.contains(screenPoint)
            )
        }
    }
}
