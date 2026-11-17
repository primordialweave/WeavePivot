import AppKit

@MainActor
final class RegionSelectionWindow: NSWindow {
    init(screen: NSScreen, accepted: @escaping (CGRect) -> Void, cancelled: @escaping () -> Void) {
        super.init(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        isReleasedWhenClosed = false; isOpaque = false
        backgroundColor = .clear; level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let selection = RegionSelectionView(frame: CGRect(origin: .zero, size: screen.frame.size))
        selection.accepted = { [weak self] local in
            guard let self else { return }
            let global = self.convertToScreen(local)
            accepted(global)
        }
        selection.cancelled = cancelled
        contentView = selection
        makeFirstResponder(selection)
    }
    override var canBecomeKey: Bool { true }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

@MainActor
final class RegionSelectionView: NSView {
    var accepted: ((CGRect) -> Void)?
    var cancelled: (() -> Void)?
    private var anchor: CGPoint?
    private var selection: CGRect
    override var acceptsFirstResponder: Bool { true }

    override init(frame: CGRect) {
        selection = CGRect(x: frame.width / 3, y: frame.height / 3,
                           width: frame.width / 3, height: frame.height / 3)
        super.init(frame: frame)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(L10n.text("selection.instructions"))
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) not used") }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.withAlphaComponent(0.25).setFill(); bounds.fill()
        NSColor.selectedControlColor.setStroke()
        let border = NSBezierPath(rect: selection.standardized); border.lineWidth = 2; border.stroke()
    }
    override func mouseDown(with event: NSEvent) {
        anchor = convert(event.locationInWindow, from: nil)
        selection = CGRect(origin: anchor!, size: .zero)
        needsDisplay = true
    }
    override func mouseDragged(with event: NSEvent) {
        guard let anchor else { return }
        let point = convert(event.locationInWindow, from: nil)
        selection = CGRect(x: anchor.x, y: anchor.y, width: point.x - anchor.x, height: point.y - anchor.y)
        needsDisplay = true
    }
    override func mouseUp(with event: NSEvent) {
        mouseDragged(with: event)
        let rect = selection.standardized.intersection(bounds)
        if !rect.isEmpty { accepted?(rect) }
        anchor = nil
    }
    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 53: cancelled?()
        case 36, 76: accepted?(selection.standardized.intersection(bounds))
        case 123, 124, 125, 126:
            let previous = selection
            let amount: CGFloat = event.modifierFlags.contains(.option) ? 1 : 8
            let dx: CGFloat = event.keyCode == 123 ? -amount : event.keyCode == 124 ? amount : 0
            let dy: CGFloat = event.keyCode == 125 ? -amount : event.keyCode == 126 ? amount : 0
            if event.modifierFlags.contains(.shift) {
                selection.size.width = max(1, selection.width + dx)
                selection.size.height = max(1, selection.height + dy)
            } else { selection = selection.offsetBy(dx: dx, dy: dy) }
            let clipped = selection.standardized.intersection(bounds)
            selection = clipped.isNull || clipped.isEmpty ? previous : clipped
            needsDisplay = true
        default: super.keyDown(with: event)
        }
    }
}
