import AppKit
import SwiftUI

final class IslandPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    var escape: (() -> Void)?
    // Only the geometry-validated resting camera-gap strip may touch the notch
    // edge. AppKit otherwise shifts it down to visibleFrame, leaving a 1pt seam.
    var approvedNotchRestingFrame: CGRect?

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        if let approved = approvedNotchRestingFrame,
           frameRect.size == approved.size,
           abs(frameRect.minX - approved.minX) <= 1,
           abs(frameRect.minY - approved.minY) <= 1 {
            return approved
        }
        return super.constrainFrameRect(frameRect, to: screen)
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { escape?() } else { super.keyDown(with: event) }
    }
}

final class TrackingHostingView: NSHostingView<IslandView> {
    var pointerEntered: (() -> Void)?
    var pointerExited: (() -> Void)?
    private var pointerTracking: NSTrackingArea?
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        // inVisibleRect updates itself on layout/resize. Removing and re-adding
        // the area while pointerInside changes publishes spurious exit events.
        if pointerTracking == nil {
            let area = NSTrackingArea(rect: .zero,
                                      options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                      owner: self, userInfo: nil)
            addTrackingArea(area)
            pointerTracking = area
        }
    }

    override func mouseEntered(with event: NSEvent) { pointerEntered?() }
    override func mouseExited(with event: NSEvent) { pointerExited?() }
}
