import AppKit
import SwiftUI

// MARK: - Custom Sculpted Jade Hover Tooltip (`青玉悬停提示`)

/// Placement preference for `JadeTooltip`.
enum JadeTooltipPlacement: Sendable, Equatable {
    /// Prefers above the anchor (keeping cursor clear of the text) and automatically flips below near the screen top edge.
    case automatic
    case top
    case bottom

    /// Pure screen-coordinate layout calculator (AppKit bottom-left origin).
    static func computeOrigin(
        tooltipSize: CGSize,
        anchorFrame: CGRect,
        visibleScreenFrame: CGRect,
        placement: JadeTooltipPlacement = .automatic,
        gap: CGFloat = 6,
        screenPadding: CGFloat = 8
    ) -> CGPoint {
        let aboveY = anchorFrame.maxY + gap
        let belowY = anchorFrame.minY - gap - tooltipSize.height
        let topLimit = visibleScreenFrame.maxY - screenPadding
        let bottomLimit = visibleScreenFrame.minY + screenPadding

        let aboveFits = aboveY + tooltipSize.height <= topLimit
        let belowFits = belowY >= bottomLimit

        let chosenY: CGFloat
        switch placement {
        case .automatic:
            if aboveFits {
                chosenY = aboveY
            } else if belowFits {
                chosenY = belowY
            } else {
                chosenY = min(max(aboveY, bottomLimit), max(bottomLimit, topLimit - tooltipSize.height))
            }
        case .top:
            chosenY = aboveFits || !belowFits
                ? min(max(aboveY, bottomLimit), max(bottomLimit, topLimit - tooltipSize.height))
                : belowY
        case .bottom:
            chosenY = belowFits || !aboveFits
                ? min(max(belowY, bottomLimit), max(bottomLimit, topLimit - tooltipSize.height))
                : aboveY
        }

        let idealX = anchorFrame.midX - tooltipSize.width / 2
        let minX = visibleScreenFrame.minX + screenPadding
        let maxX = max(minX, visibleScreenFrame.maxX - screenPadding - tooltipSize.width)
        let clampedX = min(max(idealX, minX), maxX)
        return CGPoint(x: clampedX.rounded(), y: chosenY.rounded())
    }
}

/// Content model rendered inside `JadeTooltipBubble`.
struct JadeTooltipContent: Equatable, Sendable {
    let title: String
    var detail: String? = nil
    var icon: JadeIconName? = nil
    var shortcut: String? = nil
    var placement: JadeTooltipPlacement = .automatic

    var isEmpty: Bool {
        title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

/// Sculpted Liquid Celadon Glass tooltip surface used both inside the floating `NSPanel`
/// presenter and inline in Design System previews.
struct JadeTooltipBubble: View {
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.jadeForceOpaqueFallback) private var forceOpaqueFallback

    let content: JadeTooltipContent

    init(
        _ title: String,
        detail: String? = nil,
        icon: JadeIconName? = nil,
        shortcut: String? = nil
    ) {
        self.content = JadeTooltipContent(title: title, detail: detail, icon: icon, shortcut: shortcut)
    }

    init(content: JadeTooltipContent) {
        self.content = content
    }

    private var flat: Bool {
        forceOpaqueFallback || reduceTransparency || contrast == .increased
    }

    var body: some View {
        let hasDetail = !(content.detail?.isEmpty ?? true)
        let cornerRadius: CGFloat = hasDetail ? 12 : 10.5
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let softSpec = accentMaterial.softSelectionSpec

        JadeTooltipMaxWidthLayout(maxWidth: 272) {
            HStack(alignment: hasDetail ? .top : .center, spacing: 6.5) {
                if let icon = content.icon {
                    JadeIcon(name: icon, size: 15.5, style: .relief, useSemanticMaterial: true)
                        .padding(.top, hasDetail ? 1 : 0)
                        .accessibilityHidden(true)
                }

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(content.title)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(JadePalette.ink)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)

                        if let shortcut = content.shortcut, !shortcut.isEmpty {
                            WeaveKeycapBadge(shortcut)
                                .fixedSize()
                        }
                    }

                    if let detail = content.detail, !detail.isEmpty {
                        Text(detail)
                            .font(.system(size: 11, weight: .regular))
                            .foregroundStyle(JadePalette.secondaryInk)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(.horizontal, 10.5)
            .padding(.vertical, hasDetail ? 7 : 6)
        }
        .background {
            if flat {
                shape.fill(JadePalette.milky)
            } else {
                shape.fill(
                    LinearGradient(
                        colors: [
                            JadePalette.milky.opacity(0.98),
                            JadePalette.pearl.opacity(0.96)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .shadow(.inner(color: .white.opacity(0.95), radius: 1.4, x: 0, y: 1.1))
                    .shadow(.inner(color: softSpec.deepEdge.opacity(0.16), radius: 2.2, x: 0, y: -1.4))
                )
            }
        }
        .overlay {
            shape.strokeBorder(
                LinearGradient(
                    colors: flat
                        ? [JadePalette.deep.opacity(0.58), JadePalette.deep.opacity(0.58)]
                        : [.white.opacity(0.92), accentMaterial.spec.body.opacity(0.28), JadePalette.deep.opacity(0.20)],
                    startPoint: .top,
                    endPoint: .bottom
                ),
                lineWidth: flat ? 1.1 : 0.95
            )
            .allowsHitTesting(false)
        }
        .shadow(color: JadePalette.deep.opacity(flat ? 0.12 : 0.18), radius: flat ? 4 : 10, y: flat ? 2 : 4)
        .shadow(color: JadePalette.deep.opacity(flat ? 0 : 0.08), radius: 2, y: 1)
        .accessibilityElement(children: .combine)
    }
}

/// Shrink-wraps tooltip content tightly while capping maximum width so long details wrap cleanly.
private struct JadeTooltipMaxWidthLayout: Layout {
    let maxWidth: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let child = subviews.first else { return .zero }
        let limit = min(proposal.width ?? maxWidth, maxWidth)
        let measured = child.sizeThatFits(ProposedViewSize(width: limit, height: proposal.height))
        return CGSize(width: min(ceil(measured.width), limit), height: ceil(measured.height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let child = subviews.first else { return }
        child.place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(bounds.size))
    }
}

// MARK: - Single Floating Non-Activating NSPanel Tooltip Presenter

/// Shared zero-idle-CPU floating tooltip presenter using a mouse-transparent borderless `NSPanel`.
/// Never clipped by `ScrollView`, `clipShape`, `.toolbar`, or window bounds.
@MainActor
final class JadeTooltipPresenter {
    static let shared = JadeTooltipPresenter()

    static let coldDelayNanoseconds: UInt64 = 340_000_000
    static let warmDelayNanoseconds: UInt64 = 70_000_000
    static let warmHandoffWindowSeconds: TimeInterval = 0.42
    private static let shadowInset: CGFloat = 16

    private var panel: NSPanel?
    private var activeToken: UUID?
    private var pendingTask: Task<Void, Never>?
    private var lastDismissedAt: Date?
    private var localEventMonitor: Any?
    private var globalEventMonitor: Any?
    private var globalMouseMovedMonitor: Any?
    private var windowObservers: [NSObjectProtocol] = []
    private var ignoresMouseEventsObservation: NSKeyValueObservation?
    private(set) var isVisible = false

    private init() {}

    func scheduleShow(
        token: UUID,
        from anchorView: NSView,
        content: JadeTooltipContent,
        accentMaterial: JadeMaterial
    ) {
        guard !content.isEmpty else { return }
        pendingTask?.cancel()
        activeToken = token

        let now = Date()
        let isWarm = isVisible || (lastDismissedAt.map { now.timeIntervalSince($0) <= Self.warmHandoffWindowSeconds } ?? false)
        let delay = isWarm ? Self.warmDelayNanoseconds : Self.coldDelayNanoseconds

        pendingTask = Task { @MainActor [weak self, weak anchorView] in
            if delay > 0 {
                do { try await Task.sleep(nanoseconds: delay) } catch { return }
            }
            guard !Task.isCancelled,
                  let self,
                  self.activeToken == token,
                  let anchorView,
                  let hostWindow = anchorView.window,
                  hostWindow.isVisible,
                  !hostWindow.ignoresMouseEvents,
                  hostWindow.occlusionState.contains(.visible),
                  !anchorView.visibleRect.isEmpty else {
                return
            }
            let anchorInWindow = anchorView.convert(anchorView.visibleRect, to: nil)
            let anchorInScreen = hostWindow.convertToScreen(anchorInWindow)
            guard anchorInScreen.contains(NSEvent.mouseLocation) else {
                return
            }
            self.present(from: anchorView, in: hostWindow, content: content, accentMaterial: accentMaterial)
        }
    }

    func updateIfVisible(
        token: UUID,
        from anchorView: NSView,
        content: JadeTooltipContent,
        accentMaterial: JadeMaterial
    ) {
        guard isVisible, activeToken == token, let hostWindow = anchorView.window, hostWindow.isVisible else { return }
        if content.isEmpty {
            dismiss(token: token)
        } else {
            present(from: anchorView, in: hostWindow, content: content, accentMaterial: accentMaterial)
        }
    }

    func dismiss(token: UUID) {
        guard activeToken == token else { return }
        hideImmediate()
    }

    func hideImmediate() {
        pendingTask?.cancel()
        pendingTask = nil
        activeToken = nil
        if isVisible {
            lastDismissedAt = Date()
        }
        isVisible = false
        removeMonitors()
        panel?.orderOut(nil)
    }

    private func present(
        from anchorView: NSView,
        in hostWindow: NSWindow,
        content: JadeTooltipContent,
        accentMaterial: JadeMaterial
    ) {
        let anchorInWindow = anchorView.convert(anchorView.bounds, to: nil)
        let anchorInScreen = hostWindow.convertToScreen(anchorInWindow)
        guard anchorInScreen.width > 0, anchorInScreen.height > 0 else { return }

        let screen = hostWindow.screen ?? NSScreen.main
        let visibleFrame = screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)

        let rootView = JadeTooltipBubble(content: content)
            .padding(Self.shadowInset)
            .environment(\.jadeAccentMaterial, accentMaterial)
            .environment(\.colorScheme, .light)

        let hosting = NSHostingView(rootView: rootView)
        let paddedSize = hosting.fittingSize
        let bubbleSize = CGSize(
            width: max(1, paddedSize.width - Self.shadowInset * 2),
            height: max(1, paddedSize.height - Self.shadowInset * 2)
        )

        let bubbleOrigin = JadeTooltipPlacement.computeOrigin(
            tooltipSize: bubbleSize,
            anchorFrame: anchorInScreen,
            visibleScreenFrame: visibleFrame,
            placement: content.placement
        )
        let panelFrame = CGRect(
            x: bubbleOrigin.x - Self.shadowInset,
            y: bubbleOrigin.y - Self.shadowInset,
            width: paddedSize.width,
            height: paddedSize.height
        )

        let panel = ensurePanel()
        let requiredLevel = max(NSWindow.Level.statusBar.rawValue, hostWindow.level.rawValue + 1)
        panel.level = NSWindow.Level(rawValue: requiredLevel)
        panel.contentView = hosting
        panel.setFrame(panelFrame, display: true)

        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if !isVisible && !reduceMotion {
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.12
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().alphaValue = 1
            }
        } else {
            panel.alphaValue = 1
            panel.orderFrontRegardless()
        }

        isVisible = true
        installMonitors(for: hostWindow, anchorScreenRect: anchorInScreen)
    }

    private func ensurePanel() -> NSPanel {
        if let existing = panel { return existing }
        let created = NSPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        created.isOpaque = false
        created.backgroundColor = .clear
        created.hasShadow = false
        created.ignoresMouseEvents = true
        // Keep tooltips visible above `.nonactivatingPanel` hosts (Weave Island, Golden Weft, JadePin)
        // when `NSApp.isActive == false`; regular windows still dismiss via `didResignActiveNotification`.
        created.hidesOnDeactivate = false
        created.level = .statusBar
        created.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel = created
        return created
    }

    private func installMonitors(for hostWindow: NSWindow, anchorScreenRect: CGRect) {
        removeMonitors()
        localEventMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel, .keyDown]
        ) { [weak self] event in
            self?.hideImmediate()
            return event
        }
        globalEventMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.hideImmediate()
            }
        }
        if hostWindow.styleMask.contains(.nonactivatingPanel) {
            let expandedAnchor = anchorScreenRect.insetBy(dx: -4, dy: -4)
            globalMouseMovedMonitor = NSEvent.addGlobalMonitorForEvents(
                matching: [.mouseMoved]
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.isVisible else { return }
                    if !expandedAnchor.contains(NSEvent.mouseLocation) {
                        self.hideImmediate()
                    }
                }
            }
            ignoresMouseEventsObservation = hostWindow.observe(\.ignoresMouseEvents, options: [.new]) { [weak self] window, _ in
                Task { @MainActor [weak self, weak window] in
                    guard let window else {
                        self?.hideImmediate()
                        return
                    }
                    if window.ignoresMouseEvents {
                        self?.hideImmediate()
                    }
                }
            }
        }
        let nc = NotificationCenter.default
        windowObservers.append(
            nc.addObserver(
                forName: NSWindow.didResignKeyNotification,
                object: hostWindow,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.hideImmediate()
                }
            }
        )
        windowObservers.append(
            nc.addObserver(
                forName: NSWindow.willCloseNotification,
                object: hostWindow,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.hideImmediate()
                }
            }
        )
        windowObservers.append(
            nc.addObserver(
                forName: NSWindow.didMoveNotification,
                object: hostWindow,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.hideImmediate()
                }
            }
        )
        windowObservers.append(
            nc.addObserver(
                forName: NSWindow.didResizeNotification,
                object: hostWindow,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.hideImmediate()
                }
            }
        )
        windowObservers.append(
            nc.addObserver(
                forName: NSWindow.didChangeOcclusionStateNotification,
                object: hostWindow,
                queue: .main
            ) { [weak self, weak hostWindow] _ in
                MainActor.assumeIsolated {
                    guard let hostWindow else {
                        self?.hideImmediate()
                        return
                    }
                    if !hostWindow.isVisible || !hostWindow.occlusionState.contains(.visible) {
                        self?.hideImmediate()
                    }
                }
            }
        )
        // Regular activating windows dismiss tooltips when the user switches apps;
        // `.nonactivatingPanel` hosts stay visible while inactive and dismiss via mouse/close/occlusion.
        if !hostWindow.styleMask.contains(.nonactivatingPanel) {
            windowObservers.append(
                nc.addObserver(
                    forName: NSApplication.didResignActiveNotification,
                    object: nil,
                    queue: .main
                ) { [weak self] _ in
                    MainActor.assumeIsolated {
                        self?.hideImmediate()
                    }
                }
            )
        }
    }

    private func removeMonitors() {
        if let localEventMonitor {
            NSEvent.removeMonitor(localEventMonitor)
            self.localEventMonitor = nil
        }
        if let globalEventMonitor {
            NSEvent.removeMonitor(globalEventMonitor)
            self.globalEventMonitor = nil
        }
        if let globalMouseMovedMonitor {
            NSEvent.removeMonitor(globalMouseMovedMonitor)
            self.globalMouseMovedMonitor = nil
        }
        ignoresMouseEventsObservation?.invalidate()
        ignoresMouseEventsObservation = nil
        let nc = NotificationCenter.default
        for observer in windowObservers {
            nc.removeObserver(observer)
        }
        windowObservers.removeAll()
    }
}

// MARK: - Environment Flag for Non-Activating Panels

private struct JadeTooltipActiveAlwaysKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// Set to `true` on root views hosted inside `.nonactivatingPanel` windows (Weave Island,
    /// Golden Weft, JadePin) so `JadeTooltip` uses `.activeAlways` `NSTrackingArea` hover detection
    /// even when `NSApp.isActive == false`, while regular windows keep zero-idle-NSView lazy probes.
    var jadeTooltipActiveAlways: Bool {
        get { self[JadeTooltipActiveAlwaysKey.self] }
        set { self[JadeTooltipActiveAlwaysKey.self] = newValue }
    }
}

// MARK: - Zero-Idle-Overhead SwiftUI Hover Anchor Modifier

/// Only mounts the tiny transparent `NSView` probe while actively hovered on regular windows
/// (0 AppKit views at rest across 121-icon grids and toolbars, 0 `ImageRenderer` placeholder artifacts),
/// and uses an `.activeAlways` tracking-area probe inside `.nonactivatingPanel` hosts (`ISL-MT-18`).
private struct JadeTooltipModifier: ViewModifier {
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.jadeTooltipActiveAlways) private var activeAlways
    @State private var isHovered = false
    @State private var token = UUID()

    let content: JadeTooltipContent

    func body(content view: Content) -> some View {
        view
            .background {
                if !self.content.isEmpty {
                    if activeAlways {
                        JadeTooltipActiveAlwaysProbe(
                            token: token,
                            content: self.content,
                            accentMaterial: accentMaterial
                        )
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    } else if isHovered {
                        JadeTooltipAnchorProbe(
                            token: token,
                            content: self.content,
                            accentMaterial: accentMaterial
                        )
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    }
                }
            }
            .onHover { hovering in
                guard !activeAlways else { return }
                isHovered = hovering
                if !hovering {
                    JadeTooltipPresenter.shared.dismiss(token: token)
                }
            }
            .onDisappear {
                isHovered = false
                JadeTooltipPresenter.shared.dismiss(token: token)
            }
    }
}

private struct JadeTooltipActiveAlwaysProbe: NSViewRepresentable {
    let token: UUID
    let content: JadeTooltipContent
    let accentMaterial: JadeMaterial

    func makeNSView(context: Context) -> ActiveAlwaysTrackingView {
        let view = ActiveAlwaysTrackingView()
        view.token = token
        view.tooltipContent = content
        view.accentMaterial = accentMaterial
        return view
    }

    func updateNSView(_ view: ActiveAlwaysTrackingView, context: Context) {
        view.token = token
        view.tooltipContent = content
        view.accentMaterial = accentMaterial
        if content.isEmpty {
            JadeTooltipPresenter.shared.dismiss(token: token)
        } else {
            JadeTooltipPresenter.shared.updateIfVisible(
                token: token,
                from: view,
                content: content,
                accentMaterial: accentMaterial
            )
        }
    }

    static func dismantleNSView(_ view: ActiveAlwaysTrackingView, coordinator: ()) {
        view.teardown()
    }

    @MainActor
    final class ActiveAlwaysTrackingView: NSView {
        var token: UUID?
        var tooltipContent: JadeTooltipContent?
        var accentMaterial: JadeMaterial = .imperialEmerald
        private var trackingArea: NSTrackingArea?
        private var isPointerInside = false

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            if let existing = trackingArea {
                removeTrackingArea(existing)
            }
            let area = NSTrackingArea(
                rect: .zero,
                options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                owner: self,
                userInfo: nil
            )
            addTrackingArea(area)
            trackingArea = area
        }

        override func mouseEntered(with event: NSEvent) {
            isPointerInside = true
            guard let token, let content = tooltipContent, !content.isEmpty else { return }
            JadeTooltipPresenter.shared.scheduleShow(
                token: token,
                from: self,
                content: content,
                accentMaterial: accentMaterial
            )
        }

        override func mouseExited(with event: NSEvent) {
            isPointerInside = false
            if let token {
                JadeTooltipPresenter.shared.dismiss(token: token)
            }
        }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            super.viewWillMove(toWindow: newWindow)
            if newWindow == nil {
                teardown()
            }
        }

        func teardown() {
            if isPointerInside, let token {
                JadeTooltipPresenter.shared.dismiss(token: token)
            }
            isPointerInside = false
            if let existing = trackingArea {
                removeTrackingArea(existing)
                trackingArea = nil
            }
        }
    }
}

private struct JadeTooltipAnchorProbe: NSViewRepresentable {
    let token: UUID
    let content: JadeTooltipContent
    let accentMaterial: JadeMaterial

    func makeNSView(context: Context) -> AnchorView {
        let view = AnchorView()
        view.token = token
        view.tooltipContent = content
        view.accentMaterial = accentMaterial
        return view
    }

    func updateNSView(_ view: AnchorView, context: Context) {
        view.token = token
        view.tooltipContent = content
        view.accentMaterial = accentMaterial
        JadeTooltipPresenter.shared.updateIfVisible(
            token: token,
            from: view,
            content: content,
            accentMaterial: accentMaterial
        )
    }

    static func dismantleNSView(_ view: AnchorView, coordinator: ()) {
        view.didSchedule = false
        if let token = view.token {
            JadeTooltipPresenter.shared.dismiss(token: token)
        }
    }

    @MainActor
    final class AnchorView: NSView {
        var token: UUID?
        var tooltipContent: JadeTooltipContent?
        var accentMaterial: JadeMaterial = .imperialEmerald
        var didSchedule = false

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard window != nil, !didSchedule else { return }
            didSchedule = true
            DispatchQueue.main.async { [weak self] in
                guard let self,
                      self.didSchedule,
                      self.window != nil,
                      let token = self.token,
                      let content = self.tooltipContent else {
                    return
                }
                JadeTooltipPresenter.shared.scheduleShow(
                    token: token,
                    from: self,
                    content: content,
                    accentMaterial: self.accentMaterial
                )
            }
        }
    }
}

// MARK: - View Extension

extension View {
    /// Attaches WeavePivot's custom sculpted Liquid Celadon Glass hover tooltip (`JadeTooltip`).
    /// Use on every icon button, icon tile, swatch, and compact control instead of system `.help(...)`.
    func jadeTooltip(
        _ title: String,
        detail: String? = nil,
        icon: JadeIconName? = nil,
        shortcut: String? = nil,
        placement: JadeTooltipPlacement = .automatic
    ) -> some View {
        modifier(
            JadeTooltipModifier(
                content: JadeTooltipContent(
                    title: title,
                    detail: detail,
                    icon: icon,
                    shortcut: shortcut,
                    placement: placement
                )
            )
        )
    }
}
