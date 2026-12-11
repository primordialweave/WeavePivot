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
        let windowNumber: Int
        let provider: @MainActor () -> [JadeMenuEntry]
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
        provider: @escaping @MainActor () -> [JadeMenuEntry]
    ) {
        let hoveredWindowNumber = NSWindow.windowNumber(at: NSEvent.mouseLocation, belowWindowWithWindowNumber: 0)
        hoveredStack.removeAll { $0.token == token }
        hoveredStack.append(
            Registration(
                token: token,
                accent: accent,
                palette: palette,
                depth: depth,
                windowNumber: hoveredWindowNumber,
                provider: provider
            )
        )
        ensureMonitor()
    }

    func leave(token: UUID) {
        hoveredStack.removeAll { $0.token == token }
        if hoveredStack.isEmpty {
            tearDownMonitors()
        }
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
            let matches = self.hoveredStack.reversed().filter {
                $0.windowNumber == 0 || $0.windowNumber == eventWindow.windowNumber
            }
            guard let top = matches.max(by: { $0.depth < $1.depth }) else { return event }
            let entries = top.provider()
            guard !entries.isEmpty else { return event }
            JadeMenuPresenter.shared.presentContextMenu(
                at: NSEvent.mouseLocation,
                in: eventWindow,
                entries: entries,
                accentMaterial: top.accent,
                surfacePalette: top.palette
            )
            return nil
        }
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

    func body(content: Content) -> some View {
        content
            .environment(\.jadeContextMenuDepth, depth + 1)
            .onHover { hovering in
                if hovering && warmTabActivity.isActive {
                    JadeContextMenuRegistry.shared.enter(
                        token: token,
                        accent: accentMaterial,
                        palette: surfacePalette,
                        depth: depth,
                        provider: entriesProvider
                    )
                } else {
                    JadeContextMenuRegistry.shared.leave(token: token)
                }
            }
            .onJadeWarmTabActiveChange { active in
                if !active {
                    JadeContextMenuRegistry.shared.leave(token: token)
                }
            }
            .onDisappear {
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
}
