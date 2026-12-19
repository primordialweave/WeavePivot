import AppKit
import SwiftUI

// MARK: - Zero-Idle-NSView Hover-Only Right-Click Context Menu Registry

@MainActor
final class JadeContextMenuRegistry {
    static let shared = JadeContextMenuRegistry()

    private struct Registration {
        let token: UUID
        let accent: JadeMaterial
        let palette: JadeSurfacePalette
        let depth: Int
        weak var warmTabActivity: JadeWarmTabSlotActivity?
        weak var anchorView: NSView?
        weak var targetWindow: NSWindow?
        let provider: @MainActor () -> [JadeMenuEntry]

        @MainActor
        var isActive: Bool {
            warmTabActivity.isActive
        }

        @MainActor
        var resolvedWindow: NSWindow? {
            anchorView?.window ?? targetWindow
        }
    }

    private var hoveredStack: [Registration] = []
    private var monitor: Any?
    private var resignActiveObserver: NSObjectProtocol?

    private init() {}

    isolated deinit {
        tearDownMonitors()
    }

    func enter(
        token: UUID,
        accent: JadeMaterial,
        palette: JadeSurfacePalette,
        depth: Int,
        warmTabActivity: JadeWarmTabSlotActivity? = nil,
        anchorView: NSView? = nil,
        targetWindow: NSWindow? = nil,
        provider: @escaping @MainActor () -> [JadeMenuEntry]
    ) {
        let resolvedWindow = anchorView?.window ?? targetWindow
        guard resolvedWindow != nil else {
            leave(token: token)
            return
        }
        hoveredStack.removeAll { $0.token == token }
        hoveredStack.append(
            Registration(
                token: token,
                accent: accent,
                palette: palette,
                depth: depth,
                warmTabActivity: warmTabActivity,
                anchorView: anchorView,
                targetWindow: resolvedWindow,
                provider: provider
            )
        )
        ensureMonitor()
    }

    func leave(token: UUID) {
        hoveredStack.removeAll { $0.token == token }
    }

    func resolveMenu(
        for eventWindow: NSWindow,
        locationInWindow: CGPoint? = nil
    ) -> (accent: JadeMaterial, palette: JadeSurfacePalette, entries: [JadeMenuEntry])? {
        guard eventWindow.isVisible,
              !eventWindow.ignoresMouseEvents,
              eventWindow.alphaValue > 0.01 else {
            return nil
        }

        // Prune inactive, detached, or hidden/click-through window registrations so a floating panel
        // that flipped `ignoresMouseEvents = true` or closed mid-hover can never linger in the stack.
        hoveredStack.removeAll { reg in
            guard reg.isActive, let owner = reg.resolvedWindow else { return true }
            return !owner.isVisible || owner.ignoresMouseEvents || owner.alphaValue <= 0.01
        }
        guard !hoveredStack.isEmpty else { return nil }

        let matchingWindow = hoveredStack.reversed().filter { reg in
            guard reg.resolvedWindow === eventWindow else { return false }
            guard let anchorView = reg.anchorView else { return true }
            guard anchorView.jadeIsEffectivelyVisibleInHierarchy else { return false }

            let clippedVisible = anchorView.bounds.intersection(anchorView.visibleRect)
            guard !clippedVisible.isNull, !clippedVisible.isEmpty else { return false }

            if let locationInWindow {
                let localPoint = anchorView.convert(locationInWindow, from: nil)
                guard clippedVisible.contains(localPoint) else { return false }

                if let myStage = anchorView.jadeEnclosingWarmTabStage {
                    guard !myStage.isRestingHidden else { return false }
                    if let contentView = eventWindow.contentView {
                        let pointInContent = contentView.convert(locationInWindow, from: nil)
                        if let hitView = contentView.hitTest(pointInContent),
                           let hitStage = hitView.jadeEnclosingWarmTabStage,
                           hitStage !== myStage {
                            return false
                        }
                    }
                }
            } else if let myStage = anchorView.jadeEnclosingWarmTabStage, myStage.isRestingHidden {
                return false
            }

            return true
        }

        let ordered = matchingWindow.sorted { $0.depth > $1.depth }
        for candidate in ordered {
            let entries = candidate.provider()
            if !entries.isEmpty {
                return (candidate.accent, candidate.palette, entries)
            }
        }
        return nil
    }

    private func clearAllHovered() {
        hoveredStack.removeAll()
        tearDownMonitors()
    }

    private func tearDownMonitors() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
        if let observer = resignActiveObserver {
            NotificationCenter.default.removeObserver(observer)
            self.resignActiveObserver = nil
        }
    }

    private func ensureMonitor() {
        if resignActiveObserver == nil {
            resignActiveObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didResignActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.clearAllHovered()
                }
            }
        }
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.rightMouseDown, .leftMouseDown]) { [weak self] event in
            guard let self, !self.hoveredStack.isEmpty else { return event }
            let isRightClick = event.type == .rightMouseDown
            let isControlClick = event.type == .leftMouseDown && event.modifierFlags.contains(.control)
            guard isRightClick || isControlClick else { return event }
            guard let eventWindow = event.window else { return event }
            guard let resolved = self.resolveMenu(
                for: eventWindow,
                locationInWindow: event.locationInWindow
            ) else { return event }
            JadeMenuPresenter.shared.presentContextMenu(
                at: NSEvent.mouseLocation,
                in: eventWindow,
                entries: resolved.entries,
                accentMaterial: resolved.accent,
                surfacePalette: resolved.palette
            )
            return nil
        }
    }
}

/// Click-through, zero-drawing geometry/window anchor mounted ONLY while the target view is hovered
/// (0 idle `NSView`s across large card grids at rest). Binds each registration to its exact owning
/// `NSWindow` and clipped visible frame so stale hovers can never leak across windows or empty space.
@MainActor
private final class JadeContextMenuAnchorNSView: NSView {
    var registeredToken: UUID?
    var onAttachmentChanged: ((JadeContextMenuAnchorNSView) -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        clipsToBounds = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    override var mouseDownCanMoveWindow: Bool { false }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        onAttachmentChanged?(self)
    }
}

private struct JadeContextMenuAnchorProbe: NSViewRepresentable {
    let token: UUID
    let accent: JadeMaterial
    let palette: JadeSurfacePalette
    let depth: Int
    let warmTabActivity: JadeWarmTabSlotActivity?
    let entriesProvider: @MainActor () -> [JadeMenuEntry]

    func makeNSView(context: Context) -> JadeContextMenuAnchorNSView {
        let view = JadeContextMenuAnchorNSView(frame: .zero)
        bind(view)
        return view
    }

    func updateNSView(_ nsView: JadeContextMenuAnchorNSView, context: Context) {
        bind(nsView)
    }

    func sizeThatFits(
        _ proposal: ProposedViewSize,
        nsView: JadeContextMenuAnchorNSView,
        context: Context
    ) -> CGSize? {
        proposal.replacingUnspecifiedDimensions(by: .zero)
    }

    static func dismantleNSView(_ nsView: JadeContextMenuAnchorNSView, coordinator: ()) {
        nsView.onAttachmentChanged = nil
        if let token = nsView.registeredToken {
            JadeContextMenuRegistry.shared.leave(token: token)
            nsView.registeredToken = nil
        }
    }

    @MainActor
    private func bind(_ view: JadeContextMenuAnchorNSView) {
        let token = token
        let accent = accent
        let palette = palette
        let depth = depth
        let warmTabActivity = warmTabActivity
        let entriesProvider = entriesProvider

        view.registeredToken = token
        let sync: @MainActor (JadeContextMenuAnchorNSView) -> Void = { anchor in
            if anchor.window != nil && warmTabActivity.isActive {
                JadeContextMenuRegistry.shared.enter(
                    token: token,
                    accent: accent,
                    palette: palette,
                    depth: depth,
                    warmTabActivity: warmTabActivity,
                    anchorView: anchor,
                    provider: entriesProvider
                )
            } else {
                JadeContextMenuRegistry.shared.leave(token: token)
            }
        }
        view.onAttachmentChanged = sync
        sync(view)
    }
}

private extension EnvironmentValues {
    @Entry var jadeContextMenuDepth = 0
}

private struct JadeContextMenuModifier: ViewModifier {
    let entriesProvider: @MainActor () -> [JadeMenuEntry]

    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.jadeSurfacePalette) private var surfacePalette
    @Environment(\.jadeContextMenuDepth) private var depth
    @Environment(\.jadeWarmTabActivity) private var warmTabActivity
    @State private var token = UUID()
    @State private var isHovered = false

    func body(content: Content) -> some View {
        content
            .environment(\.jadeContextMenuDepth, depth + 1)
            .background {
                if isHovered && warmTabActivity.isActive {
                    JadeContextMenuAnchorProbe(
                        token: token,
                        accent: accentMaterial,
                        palette: surfacePalette,
                        depth: depth,
                        warmTabActivity: warmTabActivity,
                        entriesProvider: entriesProvider
                    )
                    .allowsHitTesting(false)
                }
            }
            .onHover { hovering in
                let activeHover = hovering && warmTabActivity.isActive
                isHovered = activeHover
                if !activeHover {
                    JadeContextMenuRegistry.shared.leave(token: token)
                }
            }
            .onJadeWarmTabActiveChange { active in
                if !active {
                    isHovered = false
                    JadeContextMenuRegistry.shared.leave(token: token)
                }
            }
            .onDisappear {
                isHovered = false
                JadeContextMenuRegistry.shared.leave(token: token)
            }
    }
}

extension View {
    /// Attaches a sculpted Liquid Celadon Jade right-click / Control-click context menu.
    /// Zero idle `NSView`s and zero `ImageRenderer` placeholder artifacts.
    public func jadeContextMenu(
        @JadeMenuBuilder _ entries: @escaping @MainActor () -> [JadeMenuEntry]
    ) -> some View {
        modifier(JadeContextMenuModifier(entriesProvider: entries))
    }
}

// MARK: - Lazy Anchor Probe for Dropdown Menus & Popovers

/// Layout-aware anchor probe view that fires reliably as soon as AppKit attaches the view to a
/// window with non-zero bounds — eliminating the `0×0` invisible-popover race while remaining
/// completely non-hit-testing and zero-idle-view when unmounted.
@MainActor
final class JadeAnchorProbeView: NSView {
    var onReady: ((NSView) -> Void)?
    private var pendingReport = false
    private var lastReportedBounds: CGRect = .zero

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func scheduleReport(force: Bool = false) {
        guard window != nil, bounds.width > 0, bounds.height > 0 else { return }
        if !force && bounds == lastReportedBounds { return }
        guard !pendingReport else { return }
        pendingReport = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.pendingReport = false
            guard self.window != nil, self.bounds.width > 0, self.bounds.height > 0 else { return }
            self.lastReportedBounds = self.bounds
            self.onReady?(self)
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        scheduleReport(force: true)
    }

    override func layout() {
        super.layout()
        if lastReportedBounds.isEmpty || bounds != lastReportedBounds {
            scheduleReport(force: true)
        }
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        if lastReportedBounds.isEmpty && newSize.width > 0 && newSize.height > 0 {
            scheduleReport(force: true)
        }
    }
}

/// Mounted ONLY while a dropdown/popover trigger is hovered, focused, or actively opening —
/// zero idle NSViews & zero ImageRenderer artifacts.
struct JadeMenuAnchorProbe: NSViewRepresentable {
    let onView: (NSView) -> Void

    func makeNSView(context: Context) -> JadeAnchorProbeView {
        let view = JadeAnchorProbeView(frame: .zero)
        view.translatesAutoresizingMaskIntoConstraints = false
        view.onReady = onView
        view.scheduleReport(force: true)
        return view
    }

    func updateNSView(_ nsView: JadeAnchorProbeView, context: Context) {
        nsView.onReady = onView
        nsView.scheduleReport(force: true)
    }

    func sizeThatFits(
        _ proposal: ProposedViewSize,
        nsView: JadeAnchorProbeView,
        context: Context
    ) -> CGSize? {
        proposal.replacingUnspecifiedDimensions(by: .zero)
    }
}
