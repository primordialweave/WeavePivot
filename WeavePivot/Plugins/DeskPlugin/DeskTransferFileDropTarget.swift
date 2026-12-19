import AppKit
import SwiftUI

/// Finder declares the original file URL on the drag pasteboard. SwiftUI can instead vend
/// a provider for the file's contents (notably text and images). Read the native declaration
/// while the drop is active; ordinary clicks and controls continue through this overlay.
struct DeskTransferFileDropTarget: NSViewRepresentable {
    let enabled: Bool
    @Binding var isTargeted: Bool
    let receive: (NSPasteboard) -> Bool

    func makeNSView(context: Context) -> Destination {
        let view = Destination()
        view.registerForDraggedTypes([.fileURL])
        view.setAccessibilityElement(false)
        return view
    }

    func updateNSView(_ view: Destination, context: Context) {
        view.target = self
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: Destination, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions(by: .zero)
    }

    final class Destination: NSView {
        var target: DeskTransferFileDropTarget?
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
            guard let target, target.enabled, sender.draggingSourceOperationMask.contains(.copy),
                  sender.draggingPasteboard.availableType(from: [.init(DeskTransferInput.deskDragMarker)]) == nil else { return [] }
            target.isTargeted = true
            return .copy
        }
        override func draggingExited(_ sender: (any NSDraggingInfo)?) { target?.isTargeted = false }
        override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
            target?.isTargeted = false
            guard let target, target.enabled else { return false }
            return target.receive(sender.draggingPasteboard)
        }
    }
}
