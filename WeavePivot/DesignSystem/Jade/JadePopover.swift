import AppKit
import SwiftUI

// MARK: - Custom Liquid Celadon Jade Floating Popover

enum JadePopoverEdge: Sendable, Equatable {
    case bottom
    case top
    case leading
    case trailing
}

enum JadePopoverPlacement {
    static let defaultGap: CGFloat = 7
    static let defaultScreenMargin: CGFloat = 10

    /// Computes AppKit screen-space origin (bottom-left) for a floating popover,
    /// automatically flipping when the preferred edge overflows and clamping inside screen margins.
    static func computeOrigin(
        popoverSize: CGSize,
        anchorFrame: CGRect,
        visibleScreenFrame: CGRect,
        preferredEdge: JadePopoverEdge = .bottom,
        gap: CGFloat = defaultGap,
        margin: CGFloat = defaultScreenMargin
    ) -> CGPoint {
        let minX = visibleScreenFrame.minX + margin
        let maxX = max(minX, visibleScreenFrame.maxX - margin - popoverSize.width)
        let minY = visibleScreenFrame.minY + margin
        let maxY = max(minY, visibleScreenFrame.maxY - margin - popoverSize.height)

        let rawX: CGFloat
        let rawY: CGFloat

        switch preferredEdge {
        case .bottom:
            let belowY = anchorFrame.minY - gap - popoverSize.height
            let aboveY = anchorFrame.maxY + gap
            rawY = belowY >= minY ? belowY : (aboveY <= maxY ? aboveY : (visibleScreenFrame.maxY - anchorFrame.maxY > anchorFrame.minY - visibleScreenFrame.minY ? aboveY : belowY))
            rawX = anchorFrame.midX - popoverSize.width / 2
        case .top:
            let aboveY = anchorFrame.maxY + gap
            let belowY = anchorFrame.minY - gap - popoverSize.height
            rawY = aboveY <= maxY ? aboveY : (belowY >= minY ? belowY : (anchorFrame.minY - visibleScreenFrame.minY > visibleScreenFrame.maxY - anchorFrame.maxY ? belowY : aboveY))
            rawX = anchorFrame.midX - popoverSize.width / 2
        case .leading:
            let leftX = anchorFrame.minX - gap - popoverSize.width
            let rightX = anchorFrame.maxX + gap
            rawX = leftX >= minX ? leftX : (rightX <= maxX ? rightX : leftX)
            rawY = anchorFrame.midY - popoverSize.height / 2
        case .trailing:
            let rightX = anchorFrame.maxX + gap
            let leftX = anchorFrame.minX - gap - popoverSize.width
            rawX = rightX <= maxX ? rightX : (leftX >= minX ? leftX : rightX)
            rawY = anchorFrame.midY - popoverSize.height / 2
        }

        return CGPoint(
            x: round(clamp(rawX, min: minX, max: maxX)),
            y: round(clamp(rawY, min: minY, max: maxY))
        )
    }

    private static func clamp(_ value: CGFloat, min lower: CGFloat, max upper: CGFloat) -> CGFloat {
        Swift.min(Swift.max(value, lower), upper)
    }
}

// MARK: - Sculpted Liquid Celadon Jade Popover Shell

/// Sculpted floating popover container without macOS system white bezel or speech-bubble arrow.
struct JadePopoverSurface<Content: View>: View {
    @ViewBuilder let content: () -> Content

    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.jadeForceOpaqueFallback) private var forceOpaqueFallback
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    private var flat: Bool {
        forceOpaqueFallback || reduceTransparency || contrast == .increased
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 15.5, style: .continuous)
        let softSpec = accentMaterial.softSelectionSpec

        content()
            .foregroundStyle(JadePalette.ink)
            .background {
                if flat {
                    shape.fill(JadePalette.milky)
                } else {
                    shape.fill(
                        LinearGradient(
                            colors: [
                                JadePalette.milky.opacity(0.99),
                                JadePalette.pearl.opacity(0.97)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .shadow(.inner(color: .white.opacity(0.96), radius: 1.6, x: 0, y: 1.2))
                        .shadow(.inner(color: softSpec.deepEdge.opacity(0.14), radius: 2.8, x: 0, y: -1.6))
                    )
                }
            }
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(
                    LinearGradient(
                        colors: flat
                            ? [JadePalette.deep.opacity(0.55), JadePalette.deep.opacity(0.55)]
                            : [.white.opacity(0.95), accentMaterial.spec.body.opacity(0.28), JadePalette.deep.opacity(0.18)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: flat ? 1.1 : 0.95
                )
                .allowsHitTesting(false)
            }
            .shadow(color: JadePalette.deep.opacity(flat ? 0.14 : 0.21), radius: flat ? 7 : 18, y: flat ? 3 : 8)
            .shadow(color: JadePalette.deep.opacity(flat ? 0 : 0.08), radius: 3.5, y: 1.5)
    }
}

// MARK: - Keyable Borderless Panel (Supports TextFields & IME Inside Popovers)

private final class JadeKeyablePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

// MARK: - Shared Floating Jade Popover Presenter

@MainActor
final class JadePopoverPresenter {
    static let shared = JadePopoverPresenter()

    private static let shadowInset: CGFloat = 20

    private var panel: JadeKeyablePanel?
    private var hostingView: NSHostingView<AnyView>?
    private var activeToken: UUID?
    private weak var activeAnchorView: NSView?
    private weak var hostWindow: NSWindow?
    private var activeEdge: JadePopoverEdge = .bottom
    private var lastPanelSize: CGSize = .zero
    private var onDismiss: (@MainActor () -> Void)?

    private var localMouseMonitor: Any?
    private var globalMouseMonitor: Any?
    private var localKeyMonitor: Any?
    private var resignAppObserver: NSObjectProtocol?
    private var hostCloseObserver: NSObjectProtocol?

    private(set) var isVisible = false

    private init() {}

    func isShowing(token: UUID) -> Bool {
        isVisible && activeToken == token
    }

    func presentOrUpdate<Content: View>(
        token: UUID,
        from anchorView: NSView,
        preferredEdge: JadePopoverEdge,
        accentMaterial: JadeMaterial,
        content: Content,
        onDismiss: @escaping @MainActor () -> Void
    ) {
        guard let window = anchorView.window, window.isVisible else {
            if isShowing(token: token) { dismiss() }
            return
        }

        let wrapped = AnyView(
            JadePopoverSurface { content }
                .padding(Self.shadowInset)
                .environment(\.jadeAccentMaterial, accentMaterial)
                .environment(\.colorScheme, .light)
        )

        if isVisible && activeToken == token, let hosting = hostingView, let panel {
            self.activeAnchorView = anchorView
            self.activeEdge = preferredEdge
            self.onDismiss = onDismiss
            hosting.rootView = wrapped
            repositionIfNeeded(panel: panel, hosting: hosting, anchorView: anchorView, in: window, edge: preferredEdge, force: false)
            return
        }

        if isVisible {
            dismiss()
        }
        JadeTooltipPresenter.shared.hideImmediate()

        self.activeToken = token
        self.activeAnchorView = anchorView
        self.hostWindow = window
        self.activeEdge = preferredEdge
        self.onDismiss = onDismiss

        let hosting = NSHostingView(rootView: wrapped)
        self.hostingView = hosting

        let panel = ensurePanel()
        panel.level = NSWindow.Level(rawValue: max(window.level.rawValue + 1, NSWindow.Level.popUpMenu.rawValue))
        panel.contentView = hosting
        repositionIfNeeded(panel: panel, hosting: hosting, anchorView: anchorView, in: window, edge: preferredEdge, force: true)

        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if reduceMotion {
            panel.alphaValue = 1
            panel.orderFrontRegardless()
        } else {
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.15
                ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.23, 1.0, 0.32, 1.0)
                panel.animator().alphaValue = 1
            }
        }

        isVisible = true
        installMonitors(for: window)
    }

    func dismiss(token: UUID) {
        guard activeToken == token else { return }
        dismiss()
    }

    func dismiss() {
        let callback = onDismiss
        onDismiss = nil
        activeToken = nil
        activeAnchorView = nil
        hostWindow = nil
        hostingView = nil
        lastPanelSize = .zero
        isVisible = false
        removeMonitors()
        panel?.orderOut(nil)
        callback?()
    }

    private func repositionIfNeeded(
        panel: NSPanel,
        hosting: NSHostingView<AnyView>,
        anchorView: NSView,
        in window: NSWindow,
        edge: JadePopoverEdge,
        force: Bool
    ) {
        let anchorInWindow = anchorView.convert(anchorView.bounds, to: nil)
        let anchorInScreen = window.convertToScreen(anchorInWindow)
        guard anchorInScreen.width > 0, anchorInScreen.height > 0 else { return }

        let paddedSize = hosting.fittingSize
        guard paddedSize.width > Self.shadowInset * 2, paddedSize.height > Self.shadowInset * 2 else { return }
        if !force,
           abs(paddedSize.width - lastPanelSize.width) < 1,
           abs(paddedSize.height - lastPanelSize.height) < 1 {
            return
        }
        lastPanelSize = paddedSize

        let popoverSize = CGSize(
            width: max(1, paddedSize.width - Self.shadowInset * 2),
            height: max(1, paddedSize.height - Self.shadowInset * 2)
        )
        let visibleFrame = (window.screen ?? NSScreen.main)?.visibleFrame
            ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let origin = JadePopoverPlacement.computeOrigin(
            popoverSize: popoverSize,
            anchorFrame: anchorInScreen,
            visibleScreenFrame: visibleFrame,
            preferredEdge: edge
        )
        let frame = CGRect(
            x: origin.x - Self.shadowInset,
            y: origin.y - Self.shadowInset,
            width: paddedSize.width,
            height: paddedSize.height
        )
        panel.setFrame(frame, display: true)
    }

    private func ensurePanel() -> JadeKeyablePanel {
        if let existing = panel { return existing }
        let created = JadeKeyablePanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        created.isOpaque = false
        created.backgroundColor = .clear
        created.hasShadow = false
        created.ignoresMouseEvents = false
        created.becomesKeyOnlyIfNeeded = true
        created.acceptsMouseMovedEvents = true
        created.hidesOnDeactivate = true
        created.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel = created
        return created
    }

    private func installMonitors(for window: NSWindow) {
        removeMonitors()

        localMouseMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] event in
            guard let self, self.isVisible else { return event }
            if event.window === self.panel {
                return event
            }
            let clickInAnchor = self.isEventInsideAnchor(event)
            self.dismiss()
            return clickInAnchor && event.type == .leftMouseDown ? nil : event
        }

        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.dismiss()
            }
        }

        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.isVisible else { return event }
            if event.keyCode == 53 { // Escape
                if let textView = self.panel?.firstResponder as? NSTextView, textView.hasMarkedText() {
                    return event
                }
                self.dismiss()
                return nil
            }
            return event
        }

        resignAppObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.dismiss()
            }
        }

        hostCloseObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification,
            object: window,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.dismiss()
            }
        }
    }

    private func isEventInsideAnchor(_ event: NSEvent) -> Bool {
        guard let anchor = activeAnchorView,
              let anchorWindow = anchor.window,
              event.window === anchorWindow else {
            return false
        }
        let point = anchor.convert(event.locationInWindow, from: nil)
        return anchor.bounds.contains(point)
    }

    private func removeMonitors() {
        if let localMouseMonitor {
            NSEvent.removeMonitor(localMouseMonitor)
            self.localMouseMonitor = nil
        }
        if let globalMouseMonitor {
            NSEvent.removeMonitor(globalMouseMonitor)
            self.globalMouseMonitor = nil
        }
        if let localKeyMonitor {
            NSEvent.removeMonitor(localKeyMonitor)
            self.localKeyMonitor = nil
        }
        if let resignAppObserver {
            NotificationCenter.default.removeObserver(resignAppObserver)
            self.resignAppObserver = nil
        }
        if let hostCloseObserver {
            NotificationCenter.default.removeObserver(hostCloseObserver)
            self.hostCloseObserver = nil
        }
    }
}

// MARK: - SwiftUI Modifier (Lazy Hover/Presented Anchor Probe — Zero Idle NSViews)

private struct JadePopoverModifier<PopoverContent: View>: ViewModifier {
    @Binding var isPresented: Bool
    let edge: JadePopoverEdge
    @ViewBuilder let popoverContent: () -> PopoverContent

    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @State private var token = UUID()

    func body(content: Content) -> some View {
        content
            .background {
                if isPresented {
                    JadeMenuAnchorProbe { anchorView in
                        guard isPresented else { return }
                        JadePopoverPresenter.shared.presentOrUpdate(
                            token: token,
                            from: anchorView,
                            preferredEdge: edge,
                            accentMaterial: accentMaterial,
                            content: popoverContent()
                        ) {
                            if isPresented {
                                isPresented = false
                            }
                        }
                    }
                    .allowsHitTesting(false)
                }
            }
            .onChange(of: isPresented) { _, shown in
                if !shown {
                    JadePopoverPresenter.shared.dismiss(token: token)
                }
            }
            .onDisappear {
                JadePopoverPresenter.shared.dismiss(token: token)
            }
    }
}

extension View {
    /// Presents a custom Liquid Celadon Jade floating popover without macOS system white bezel/arrow.
    func jadePopover<Content: View>(
        isPresented: Binding<Bool>,
        edge: JadePopoverEdge = .bottom,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        modifier(JadePopoverModifier(isPresented: isPresented, edge: edge, popoverContent: content))
    }
}
