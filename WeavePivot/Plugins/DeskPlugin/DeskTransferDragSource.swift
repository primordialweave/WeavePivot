import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WeaveDesignSystem
import WeavePluginKit
import WeaveServices

/// A simultaneous drag gesture keeps the existing row buttons, preview double-click and
/// accessibility surface. AppKit supplies the native multi-item session and copy-only contract.
struct DeskTransferDragSource: ViewModifier {
    let asset: WeaveAsset
    let store: DeskStore
    @State private var source = DeskTransferDragSession()

    func body(content: Content) -> some View {
        content.simultaneousGesture(
            DragGesture(minimumDistance: 6)
                .onChanged { _ in
                    guard !store.mistEnabled, let event = NSApp?.currentEvent,
                          event.type == .leftMouseDragged, !event.modifierFlags.contains(.control) else { return }
                    source.start(event: event, asset: asset, store: store)
                }
                .onEnded { _ in source.releaseGesture() }
        )
        .onDisappear { source.releaseGesture() }
    }
}

@MainActor
private final class DeskTransferDragSession: NSObject, NSDraggingSource {
    private var preparation: Task<Void, Never>?
    private var started = false

    func start(event: NSEvent, asset: WeaveAsset, store: DeskStore) {
        guard !started, preparation == nil, let view = event.window?.contentView else { return }
        let assets = store.transferSelection(startingAt: asset)
        let broker = store.transferBroker ?? PasteboardBroker()
        started = true
        preparation = Task { @MainActor [weak self, weak view] in
            guard let self, let view else { return }
            let prepared = await store.prepareTransferItems(assets, broker: broker, forDrag: true)
            self.preparation = nil
            guard !Task.isCancelled, !store.mistEnabled, !prepared.isEmpty,
                  let window = view.window, window.isVisible, NSEvent.pressedMouseButtons & 1 != 0 else { return }
            let point = view.convert(window.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)
            let frame = NSRect(x: point.x - 20, y: point.y - 20, width: 40, height: 40)
            let items = prepared.enumerated().map { index, item in
                let type = item.string(forType: .fileURL).flatMap(URL.init(string:)).flatMap { UTType(filenameExtension: $0.pathExtension) }
                    ?? item.types.lazy.compactMap { UTType($0.rawValue) }.first
                    ?? .item
                let preview = (index == 0 ? store.thumbnails[asset.id] : nil) ?? JadeFileIconCache.icon(for: type)
                let draggingItem = NSDraggingItem(pasteboardWriter: item)
                draggingItem.setDraggingFrame(frame, contents: preview)
                return draggingItem
            }
            let session = view.beginDraggingSession(with: items, event: event, source: self)
            session.draggingFormation = .stack
        }
    }

    func releaseGesture() {
        preparation?.cancel()
        preparation = nil
        started = false
    }

    nonisolated func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        .copy
    }

    nonisolated func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        Task { @MainActor in self.releaseGesture() }
    }
}
