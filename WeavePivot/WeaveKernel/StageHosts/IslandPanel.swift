import AppKit
import SwiftUI

/// Callback bridge connecting AppKit drag-destination & key events back to `IslandStageHost`.
@MainActor
final class IslandPanelCallbacks {
    var onDragEntered: (() -> Bool)?
    var onDragExited: (() -> Void)?
    var onDragDropped: (([URL]) -> Bool)?
    var onDragSessionEnded: (() -> Void)?
    var onEscapePressed: (() -> Void)?
    var onMoveSelection: ((Int) -> Void)?
    var onSubmitSelection: (() -> Void)?
    var onKeyFocusLost: (() -> Void)?
}

/// Borderless, non-activating panel fused cleanly to the top screen edge (ADR-004 / ADR-017).
@MainActor
final class IslandPanel: NSPanel {
    /// True ONLY when explicit click or hotkey opens compact/expanded; hover & drag magnet never take key.
    var holdsKey = false

    override var canBecomeKey: Bool { holdsKey }
    override var canBecomeMain: Bool { false }

    init(frame: CGRect) {
        super.init(
            contentRect: frame,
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
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        ignoresMouseEvents = true
    }

    /// Overrides AppKit's menu-bar constraint so `panel.frame.maxY == screen.frame.maxY` holds on notched displays.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }

    func releaseKeyboard() {
        holdsKey = false
        if isKeyWindow {
            orderOut(nil)
            orderFrontRegardless()
        }
    }

    override func resignKey() {
        super.resignKey()
        if holdsKey {
            (contentView as? IslandHostContainerView)?.callbacks.onKeyFocusLost?()
        }
    }

    override func keyDown(with event: NSEvent) {
        if handleNavigationKey(event) { return }
        super.keyDown(with: event)
    }

    override func cancelOperation(_ sender: Any?) {
        (contentView as? IslandHostContainerView)?.callbacks.onEscapePressed?()
    }

    @discardableResult
    func handleNavigationKey(_ event: NSEvent) -> Bool {
        guard let container = contentView as? IslandHostContainerView else { return false }
        switch event.keyCode {
        case 53: // Escape
            container.callbacks.onEscapePressed?()
            return true
        case 126: // Up arrow
            container.callbacks.onMoveSelection?(-1)
            return true
        case 125: // Down arrow
            container.callbacks.onMoveSelection?(1)
            return true
        case 36, 76: // Return / Enter
            container.callbacks.onSubmitSelection?()
            return true
        default:
            return false
        }
    }
}

/// AppKit container view hosting the SwiftUI island root and serving as `.copy`-only file drop destination.
@MainActor
final class IslandHostContainerView: NSView {
    let callbacks: IslandPanelCallbacks
    private let hostingView: NSHostingView<AnyView>

    init(rootView: AnyView, callbacks: IslandPanelCallbacks) {
        self.callbacks = callbacks
        self.hostingView = NSHostingView(rootView: rootView)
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

        // Only `public.file-url` in V0.1 (ADR-018); never modifies source files.
        registerForDraggedTypes([.fileURL])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func updateRootView(_ view: AnyView) {
        hostingView.rootView = view
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        guard hasFileURLs(in: sender.draggingPasteboard),
              callbacks.onDragEntered?() == true else {
            return []
        }
        return .copy
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        guard hasFileURLs(in: sender.draggingPasteboard) else { return [] }
        return .copy
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        callbacks.onDragExited?()
    }

    override func prepareForDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        hasFileURLs(in: sender.draggingPasteboard)
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        let urls = extractFileURLs(from: sender.draggingPasteboard)
        guard !urls.isEmpty else { return false }
        return callbacks.onDragDropped?(urls) ?? false
    }

    override func draggingEnded(_ sender: any NSDraggingInfo) {
        callbacks.onDragSessionEnded?()
    }

    private func hasFileURLs(in pasteboard: NSPasteboard) -> Bool {
        pasteboard.types?.contains(.fileURL) == true
    }

    private func extractFileURLs(from pasteboard: NSPasteboard) -> [URL] {
        let objects = pasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL]
        return objects ?? []
    }
}
