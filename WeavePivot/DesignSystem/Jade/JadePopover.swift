import AppKit
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - Custom Liquid Celadon Jade Floating Popover

public enum JadePopoverEdge: Sendable, Equatable {
    case bottom
    case top
    case leading
    case trailing

    /// Corresponding beak edge on the popover surface when placed on this preferred side of the anchor.
    var initialArrowEdge: JadeCalloutArrowEdge {
        switch self {
        case .bottom: .top
        case .top: .bottom
        case .leading: .trailing
        case .trailing: .leading
        }
    }
}

struct JadePopoverLayout: Sendable, Equatable {
    /// AppKit screen-space bottom-left origin of the total callout frame (body + protruding beak).
    let origin: CGPoint
    /// Total callout bounding size including the protruding beak along `arrow.edge`.
    let totalSize: CGSize
    /// Resolved beak edge and local SwiftUI offset pointing at the anchor center.
    let arrow: JadeCalloutArrow
}

enum JadePopoverPlacement {
    static let defaultGap: CGFloat = 7
    static let defaultScreenMargin: CGFloat = 10

    /// Resolves screen-space origin and directional callout beak (auto-flipping when overflowing
    /// and sliding the beak along the edge to track `anchorFrame` when clamped near screen bounds).
    static func resolve(
        bodySize: CGSize,
        anchorFrame: CGRect,
        visibleScreenFrame: CGRect,
        preferredEdge: JadePopoverEdge = .bottom,
        arrowHeight: CGFloat = JadeCalloutMetrics.popover.arrowHeight,
        tipGap: CGFloat = JadeCalloutMetrics.popover.tipGap,
        margin: CGFloat = defaultScreenMargin
    ) -> JadePopoverLayout {
        switch preferredEdge {
        case .bottom, .top:
            let totalSize = CGSize(width: bodySize.width, height: bodySize.height + arrowHeight)
            let minX = visibleScreenFrame.minX + margin
            let maxX = max(minX, visibleScreenFrame.maxX - margin - totalSize.width)
            let minY = visibleScreenFrame.minY + margin
            let maxY = max(minY, visibleScreenFrame.maxY - margin - totalSize.height)

            let belowY = anchorFrame.minY - tipGap - totalSize.height
            let aboveY = anchorFrame.maxY + tipGap
            let spaceAbove = visibleScreenFrame.maxY - anchorFrame.maxY
            let spaceBelow = anchorFrame.minY - visibleScreenFrame.minY

            let placedBelow: Bool
            if preferredEdge == .bottom {
                placedBelow = belowY >= minY ? true : (aboveY <= maxY ? false : !(spaceAbove > spaceBelow))
            } else {
                placedBelow = aboveY <= maxY ? false : (belowY >= minY ? true : (spaceBelow > spaceAbove))
            }

            let rawY = placedBelow ? belowY : aboveY
            let rawX = anchorFrame.midX - totalSize.width / 2
            let origin = CGPoint(
                x: round(clamp(rawX, min: minX, max: maxX)),
                y: round(clamp(rawY, min: minY, max: maxY))
            )
            let arrowEdge: JadeCalloutArrowEdge = placedBelow ? .top : .bottom
            let arrowOffset = anchorFrame.midX - origin.x
            return JadePopoverLayout(
                origin: origin,
                totalSize: totalSize,
                arrow: JadeCalloutArrow(edge: arrowEdge, offset: arrowOffset)
            )

        case .leading, .trailing:
            let totalSize = CGSize(width: bodySize.width + arrowHeight, height: bodySize.height)
            let minX = visibleScreenFrame.minX + margin
            let maxX = max(minX, visibleScreenFrame.maxX - margin - totalSize.width)
            let minY = visibleScreenFrame.minY + margin
            let maxY = max(minY, visibleScreenFrame.maxY - margin - totalSize.height)

            let leftX = anchorFrame.minX - tipGap - totalSize.width
            let rightX = anchorFrame.maxX + tipGap
            let spaceRight = visibleScreenFrame.maxX - anchorFrame.maxX
            let spaceLeft = anchorFrame.minX - visibleScreenFrame.minX

            let placedLeft: Bool
            if preferredEdge == .leading {
                placedLeft = leftX >= minX ? true : (rightX <= maxX ? false : !(spaceRight > spaceLeft))
            } else {
                placedLeft = rightX <= maxX ? false : (leftX >= minX ? true : (spaceLeft > spaceRight))
            }

            let rawX = placedLeft ? leftX : rightX
            let rawY = anchorFrame.midY - totalSize.height / 2
            let origin = CGPoint(
                x: round(clamp(rawX, min: minX, max: maxX)),
                y: round(clamp(rawY, min: minY, max: maxY))
            )
            let arrowEdge: JadeCalloutArrowEdge = placedLeft ? .trailing : .leading
            // Convert AppKit bottom-up `anchorFrame.midY` into SwiftUI top-down distance from top edge.
            let arrowOffset = (origin.y + totalSize.height) - anchorFrame.midY
            return JadePopoverLayout(
                origin: origin,
                totalSize: totalSize,
                arrow: JadeCalloutArrow(edge: arrowEdge, offset: arrowOffset)
            )
        }
    }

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
        resolve(
            bodySize: popoverSize,
            anchorFrame: anchorFrame,
            visibleScreenFrame: visibleScreenFrame,
            preferredEdge: preferredEdge,
            arrowHeight: 0,
            tipGap: gap,
            margin: margin
        ).origin
    }

    private static func clamp(_ value: CGFloat, min lower: CGFloat, max upper: CGFloat) -> CGFloat {
        Swift.min(Swift.max(value, lower), upper)
    }
}

// MARK: - Sculpted Liquid Celadon Jade Popover Shell

/// Sculpted floating Liquid Celadon Jade popover container with optional organically flared callout beak.
struct JadePopoverSurface<Content: View>: View {
    let arrow: JadeCalloutArrow?
    let metrics: JadeCalloutMetrics
    @ViewBuilder let content: () -> Content

    init(
        arrow: JadeCalloutArrow? = JadeCalloutArrow(edge: .top),
        metrics: JadeCalloutMetrics = .popover,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.arrow = arrow
        self.metrics = metrics
        self.content = content
    }

    var body: some View {
        content()
            .foregroundStyle(JadePalette.ink)
            .jadeCalloutChrome(metrics: metrics, arrow: arrow, elevation: .popover)
    }
}

// MARK: - Keyable Borderless Panel (Supports TextFields & IME Inside Popovers)

private final class JadeKeyablePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// Visual chrome style for floating Jade popovers.
public enum JadePopoverStyle: Sendable, Equatable {
    /// Standard sculpted Jade popover (`15.5 pt` radius).
    case standard
    /// Sculpted Liquid Celadon Control Center & menu-bar floating sheet (`21 pt` radius + genuine `L1` translucent glass).
    case controlCenter
}

// MARK: - Shared Floating Jade Popover Presenter

@MainActor
public final class JadePopoverPresenter {
    public static let shared = JadePopoverPresenter()

    private struct CachedHost {
        let hosting: JadeCalloutHostingView<AnyView>
        let activity: JadeWarmTabSlotActivity
        var lastUsedOrder: UInt64
    }

    private static let maxCachedHosts = 6

    private var panel: JadeKeyablePanel?
    private var stageView: JadeFloatingStageView?
    private var hostingView: JadeCalloutHostingView<AnyView>?
    private var cachedHosts: [UUID: CachedHost] = [:]
    private var cacheClock: UInt64 = 0
    private let surfaceMotion = JadeFloatingSurfaceMotion()
    private var activeToken: UUID?
    private weak var activeAnchorView: NSView?
    private weak var hostWindow: NSWindow?
    private var activeEdge: JadePopoverEdge = .bottom
    private var activeShowsArrow: Bool = true
    private var activeStyle: JadePopoverStyle = .standard
    private var activeArrow: JadeCalloutArrow = JadeCalloutArrow(edge: .top)
    private var activeShadowPadding: JadeCalloutShadowPadding = .forElevation(.popover, arrowEdge: .top)
    private var activeCalloutLocalRect: CGRect = .zero
    private var lastPanelSize: CGSize = .zero
    private var lastAnchorScreenRect: CGRect = .zero
    private weak var activeTargetScreen: NSScreen?
    private var activeMakeWrapped: (@MainActor (JadeCalloutArrow, JadeCalloutShadowPadding) -> AnyView)?
    private var isDynamicResizeScheduled = false
    private var onDismiss: (@MainActor () -> Void)?
    /// Optional Escape-key interceptor invoked before dismissing (return `true` to handle Escape inline,
    /// e.g. popping a Control Center drill-down sub-panel or exiting Edit Controls mode).
    public var onEscapeIntercept: (@MainActor () -> Bool)?

    private var localMouseMonitor: Any?
    private var globalMouseMonitor: Any?
    private var localKeyMonitor: Any?
    private var resignAppObserver: NSObjectProtocol?
    private var hostCloseObserver: NSObjectProtocol?
    private var screenSleepObserver: NSObjectProtocol?
    private weak var monitoredHostWindow: NSWindow?

    public private(set) var isVisible = false
    /// Optional host hook invoked synchronously right before any Jade popover presents (e.g. to cancel
    /// pending notch hover-wake timers or dismiss unrelated top-edge overlays).
    public var onWillPresent: (@MainActor (_ hostWindow: NSWindow?) -> Void)?

    /// Current panel screen frame for geometry verification tests (`panel.frame.maxY <= anchor.minY`).
    public var currentPanelFrame: CGRect? { panel?.frame }
    /// Current visible callout rect in panel-local coordinates (excluding transparent shadow margins).
    public var currentCalloutLocalRect: CGRect { activeCalloutLocalRect }
    #if DEBUG
    public var lastPresentTimingBreakdown: [String: Double] = [:]
    #endif

    private init() {}

    isolated deinit {
        removeMonitors()
    }

    public func isShowing(token: UUID) -> Bool {
        isVisible && activeToken == token
    }

    /// Returns whether the currently visible popover is anchored to `window`.
    public func isAnchored(to window: NSWindow?) -> Bool {
        guard isVisible, let window else { return false }
        return hostWindow === window
    }

    /// Returns whether `window` is the currently visible popover's floating panel.
    public func isPanel(_ window: NSWindow?) -> Bool {
        guard isVisible, let window, let panel else { return false }
        return panel === window
    }

    /// Evicts any warm cached hosting view for a popover trigger whose SwiftUI host disappeared.
    public func releaseCache(token: UUID) {
        if activeToken == token {
            dismiss()
        }
        if let removed = cachedHosts.removeValue(forKey: token) {
            removed.activity.setActive(false)
            if hostingView === removed.hosting {
                hostingView = nil
            }
            removed.hosting.removeFromSuperview()
        }
    }

    /// Exposes cached host activity state for unit tests verifying offscreen suspension.
    internal func cachedActivityIsActive(for token: UUID) -> Bool? {
        cachedHosts[token]?.activity.isActive
    }

    private func syncHostedActivity(activeToken: UUID?) {
        for (token, entry) in cachedHosts {
            entry.activity.setActive(token == activeToken)
        }
    }

    public func presentOrUpdate<Content: View>(
        token: UUID,
        from anchorView: NSView,
        preferredEdge: JadePopoverEdge,
        accentMaterial: JadeMaterial,
        language: ShellLanguage = JadeAppearanceRuntime.shared.language,
        colorSchemeOverride: ColorScheme? = nil,
        surfacePalette: JadeSurfacePalette? = nil,
        fromMenuBar: Bool = false,
        showsArrow: Bool = true,
        style: JadePopoverStyle = .standard,
        content: Content,
        onDismiss: @escaping @MainActor () -> Void
    ) {
        let window = anchorView.window
        let rawButtonFrame: CGRect? = window.flatMap { window in
            guard window.isVisible else { return nil }
            let rect = window.convertToScreen(anchorView.convert(anchorView.bounds, to: nil))
            return rect.isEmpty ? nil : rect
        }
        let targetScreen: NSScreen?
        let anchorInScreen: CGRect
        if fromMenuBar {
            let eventType = NSApp?.currentEvent?.type
            let pointer: CGPoint? = (eventType == .leftMouseUp || eventType == .rightMouseUp)
                ? NSEvent.mouseLocation
                : nil
            let screen = pointer.flatMap { pt in NSScreen.screens.first(where: { $0.frame.contains(pt) }) }
                ?? rawButtonFrame.flatMap { rect in NSScreen.screens.first(where: { $0.frame.intersects(rect) }) }
                ?? window?.screen
                ?? NSScreen.main
                ?? NSScreen.screens.first
            targetScreen = screen
            guard let screen,
                  let resolvedAnchor = JadeMenuPlacement.menuBarAnchor(
                      buttonFrame: rawButtonFrame,
                      pointer: pointer,
                      screenFrame: screen.frame,
                      thickness: max(NSStatusBar.system.thickness, 22)
                  ) else {
                if isShowing(token: token) { dismiss() }
                return
            }
            anchorInScreen = resolvedAnchor
        } else {
            guard let window, window.isVisible, let rawButtonFrame else {
                if isShowing(token: token) { dismiss() }
                return
            }
            targetScreen = window.screen ?? NSScreen.main
            anchorInScreen = rawButtonFrame
        }
        guard anchorInScreen.width > 0, anchorInScreen.height > 0 else {
            return
        }

        let resolvedPalette = surfacePalette ?? .celadon
        let resolvedAccent: JadeMaterial = resolvedPalette == .obsidianGold ? .obsidianGold : accentMaterial
        let resolvedScheme = colorSchemeOverride
            ?? (resolvedPalette == .obsidianGold ? .dark : JadeAppearanceRuntime.shared.resolvedColorScheme)
        let resolvedTooltipStyle: JadeTooltipVisualStyle = resolvedPalette == .obsidianGold ? .obsidianGold : .celadonJade
        let calloutMetrics: JadeCalloutMetrics = Self.calloutMetrics(for: style, showsArrow: showsArrow)
        let surfaceMotion = self.surfaceMotion
        let slotActivity = cachedHosts[token]?.activity ?? JadeWarmTabSlotActivity(isActive: false)
        let makeWrapped: @MainActor (JadeCalloutArrow, JadeCalloutShadowPadding) -> AnyView = { [weak self] arrow, padding in
            AnyView(
                JadeFloatingSurfaceContainer(motion: surfaceMotion) {
                    JadePopoverSurface(arrow: showsArrow ? arrow : nil, metrics: calloutMetrics) {
                        content
                            .onGeometryChange(for: CGSize.self) { proxy in
                                proxy.size
                            } action: { _, innerSize in
                                guard let self,
                                      self.isVisible,
                                      self.activeToken == token,
                                      innerSize.width > 0,
                                      innerSize.height > 0 else {
                                    return
                                }
                                let beakW: CGFloat = (showsArrow && !arrow.edge.isVertical) ? calloutMetrics.arrowHeight : 0
                                let beakH: CGFloat = (showsArrow && arrow.edge.isVertical) ? calloutMetrics.arrowHeight : 0
                                let expectedWidth = innerSize.width + beakW + self.activeShadowPadding.horizontalTotal
                                let expectedHeight = innerSize.height + beakH + self.activeShadowPadding.verticalTotal
                                if abs(expectedWidth - self.lastPanelSize.width) >= 1
                                    || abs(expectedHeight - self.lastPanelSize.height) >= 1 {
                                    self.scheduleDynamicResizeIfNeeded(for: token)
                                }
                            }
                    }
                    .onGeometryChange(for: CGSize.self) { proxy in
                        proxy.size
                    } action: { _, newSize in
                        guard let self,
                              self.isVisible,
                              self.activeToken == token,
                              newSize.width > 0,
                              newSize.height > 0 else {
                            return
                        }
                        let expectedWidth = newSize.width + self.activeShadowPadding.horizontalTotal
                        let expectedHeight = newSize.height + self.activeShadowPadding.verticalTotal
                        if abs(expectedWidth - self.lastPanelSize.width) >= 1
                            || abs(expectedHeight - self.lastPanelSize.height) >= 1 {
                            self.scheduleDynamicResizeIfNeeded(for: token)
                        }
                    }
                }
                .padding(padding.edgeInsets)
                .environment(\.jadeAccentMaterial, resolvedAccent)
                .environment(\.jadeSurfacePalette, resolvedPalette)
                .environment(\.jadeTooltipVisualStyle, resolvedTooltipStyle)
                .environment(\.jadeAppearance, JadeAppearanceRuntime.shared.preferences)
                .environment(\.colorScheme, resolvedScheme)
                .environment(\.jadeLanguage, language)
                .environment(\.jadeCursorActiveAlways, true)
                .environment(\.jadeWarmTabActivity, slotActivity)
                .fontDesign(JadeAppearanceRuntime.shared.preferences.fontStyle.swiftUIDesign)
            )
        }

        if isVisible && activeToken == token, let hosting = hostingView, let panel, let stage = stageView {
            let edgeChanged = self.activeEdge != preferredEdge
                || self.activeShowsArrow != showsArrow
                || self.activeStyle != style
            let anchorMoved = abs(anchorInScreen.minX - lastAnchorScreenRect.minX) > 0.5
                || abs(anchorInScreen.minY - lastAnchorScreenRect.minY) > 0.5
                || abs(anchorInScreen.width - lastAnchorScreenRect.width) > 0.5
                || abs(anchorInScreen.height - lastAnchorScreenRect.height) > 0.5
            let seedArrow = edgeChanged ? JadeCalloutArrow(edge: preferredEdge.initialArrowEdge) : self.activeArrow
            let seedPadding = JadeCalloutShadowPadding.forElevation(.popover, arrowEdge: showsArrow ? seedArrow.edge : nil)
            self.activeAnchorView = anchorView
            self.activeEdge = preferredEdge
            self.activeShowsArrow = showsArrow
            self.activeStyle = style
            self.activeArrow = seedArrow
            self.activeShadowPadding = seedPadding
            self.activeTargetScreen = targetScreen
            self.activeMakeWrapped = makeWrapped
            self.onDismiss = onDismiss
            hosting.rootView = makeWrapped(seedArrow, seedPadding)
            repositionIfNeeded(
                panel: panel,
                stage: stage,
                hosting: hosting,
                anchorInScreen: anchorInScreen,
                in: window,
                screen: targetScreen,
                edge: preferredEdge,
                showsArrow: showsArrow,
                style: style,
                currentArrow: seedArrow,
                currentPadding: seedPadding,
                makeWrapped: makeWrapped,
                force: edgeChanged || anchorMoved
            )
            return
        }

        // Switching directly from another open popover: notify previous owner WITHOUT calling
        // `panel.orderOut(nil)` or tearing down same-window monitors so the live WindowServer
        // IOSurface and cached hosting subviews stay warm with 0ms monitor churn.
        let reusingSameWindowMonitors = !fromMenuBar && isVisible && window != nil && monitoredHostWindow === window
        if isVisible {
            let previousDismiss = self.onDismiss
            self.onDismiss = nil
            self.onEscapeIntercept = nil
            self.activeToken = nil
            self.activeMakeWrapped = nil
            self.activeTargetScreen = nil
            self.isDynamicResizeScheduled = false
            self.isVisible = false
            syncHostedActivity(activeToken: nil)
            if !reusingSameWindowMonitors {
                removeMonitors()
            }
            previousDismiss?()
        }
        JadeTooltipPresenter.shared.hideImmediate()
        onWillPresent?(window)

        let initialArrow = JadeCalloutArrow(edge: preferredEdge.initialArrowEdge)
        let initialPadding = JadeCalloutShadowPadding.forElevation(.popover, arrowEdge: showsArrow ? initialArrow.edge : nil)
        self.activeToken = token
        self.activeAnchorView = anchorView
        self.hostWindow = window
        self.activeEdge = preferredEdge
        self.activeShowsArrow = showsArrow
        self.activeStyle = style
        self.activeArrow = initialArrow
        self.activeShadowPadding = initialPadding
        self.activeTargetScreen = targetScreen
        self.activeMakeWrapped = makeWrapped
        self.isDynamicResizeScheduled = false
        self.onDismiss = onDismiss

        #if DEBUG
        let tStart = ProcessInfo.processInfo.systemUptime
        #endif
        let panel = ensurePanel()
        let stage = ensureStageView(on: panel)
        let hosting = ensureHostingView(
            for: token,
            activity: slotActivity,
            on: stage,
            rootView: makeWrapped(initialArrow, initialPadding)
        )
        #if DEBUG
        let tAfterHost = ProcessInfo.processInfo.systemUptime
        #endif
        self.hostingView = hosting
        panel.ignoresMouseEvents = false
        panel.hidesOnDeactivate = !fromMenuBar && !(window?.styleMask.contains(.nonactivatingPanel) ?? false)
        panel.level = NSWindow.Level(rawValue: max((window?.level.rawValue ?? NSWindow.Level.statusBar.rawValue) + 1, NSWindow.Level.popUpMenu.rawValue))
        panel.minSize = .zero

        guard repositionIfNeeded(
            panel: panel,
            stage: stage,
            hosting: hosting,
            anchorInScreen: anchorInScreen,
            in: window,
            screen: targetScreen,
            edge: preferredEdge,
            showsArrow: showsArrow,
            style: style,
            currentArrow: initialArrow,
            currentPadding: initialPadding,
            makeWrapped: makeWrapped,
            force: true
        ) else {
            removeMonitors()
            surfaceMotion.snapHidden(panel: panel)
            self.activeToken = nil
            self.activeAnchorView = nil
            self.hostWindow = nil
            self.activeTargetScreen = nil
            self.activeMakeWrapped = nil
            self.isDynamicResizeScheduled = false
            self.onDismiss = nil
            return
        }
        #if DEBUG
        let tAfterReposition = ProcessInfo.processInfo.systemUptime
        #endif

        let directional = JadeFloatingSurfaceMotion.directionalParams(for: self.activeArrow.edge, travel: 6, scale: 0.94)
        surfaceMotion.present(
            on: panel,
            anchor: directional.anchor,
            hiddenOffset: directional.offset,
            hiddenScale: directional.scale,
            enterAnimation: JadeMotion.sheet,
            enterSpring: JadeMotion.Preset.sheet.springSpec,
            isRetargetingVisiblePanel: false
        )
        if fromMenuBar {
            panel.makeKey()
        }
        #if DEBUG
        let tAfterPresent = ProcessInfo.processInfo.systemUptime
        #endif

        isVisible = true
        syncHostedActivity(activeToken: token)
        if !reusingSameWindowMonitors {
            installMonitors(for: window, fromMenuBar: fromMenuBar)
        }
        #if DEBUG
        let tEnd = ProcessInfo.processInfo.systemUptime
        lastPresentTimingBreakdown = [
            "hostMs": (tAfterHost - tStart) * 1000.0,
            "repositionMs": (tAfterReposition - tAfterHost) * 1000.0,
            "motionOrderFrontMs": (tAfterPresent - tAfterReposition) * 1000.0,
            "monitorsMs": (tEnd - tAfterPresent) * 1000.0,
        ]
        #endif
    }

    public func dismiss(token: UUID) {
        guard activeToken == token else { return }
        dismiss()
    }

    public func dismiss(animated: Bool = true) {
        let callback = onDismiss
        onDismiss = nil
        onEscapeIntercept = nil
        activeToken = nil
        activeAnchorView = nil
        hostWindow = nil
        activeTargetScreen = nil
        activeMakeWrapped = nil
        isDynamicResizeScheduled = false
        activeArrow = JadeCalloutArrow(edge: .top)
        activeCalloutLocalRect = .zero
        lastPanelSize = .zero
        lastAnchorScreenRect = .zero
        isVisible = false
        syncHostedActivity(activeToken: nil)
        removeMonitors()
        if animated {
            panel?.ignoresMouseEvents = true
            surfaceMotion.dismiss(
                panel: panel,
                exitAnimation: JadeMotion.exit,
                exitSpring: JadeMotion.Preset.exit.springSpec
            )
        } else {
            surfaceMotion.snapHidden(panel: panel)
        }
        JadeActiveCursorCoordinator.shared.refreshForCurrentPointer()
        callback?()
    }

    private static func calloutMetrics(for style: JadePopoverStyle, showsArrow: Bool) -> JadeCalloutMetrics {
        switch (style, showsArrow) {
        case (.controlCenter, true): .controlCenterBeaked
        case (.controlCenter, false): .controlCenter
        case (.standard, true): .popover
        case (.standard, false): .controlCenter
        }
    }

    @discardableResult
    private func repositionIfNeeded(
        panel: NSPanel,
        stage: JadeFloatingStageView,
        hosting: JadeCalloutHostingView<AnyView>,
        anchorInScreen: CGRect,
        in window: NSWindow?,
        screen: NSScreen?,
        edge: JadePopoverEdge,
        showsArrow: Bool,
        style: JadePopoverStyle,
        currentArrow: JadeCalloutArrow,
        currentPadding: JadeCalloutShadowPadding,
        makeWrapped: @MainActor (JadeCalloutArrow, JadeCalloutShadowPadding) -> AnyView,
        force: Bool
    ) -> Bool {
        guard anchorInScreen.width > 0, anchorInScreen.height > 0 else { return false }

        var paddedSize = hosting.fittingSize
        guard paddedSize.width > currentPadding.horizontalTotal,
              paddedSize.height > currentPadding.verticalTotal else {
            return false
        }
        if !force,
           abs(paddedSize.width - lastPanelSize.width) < 1,
           abs(paddedSize.height - lastPanelSize.height) < 1 {
            return true
        }

        let metrics: JadeCalloutMetrics = Self.calloutMetrics(for: style, showsArrow: showsArrow)
        let arrowHeight = metrics.arrowHeight
        let totalWidth = max(1, paddedSize.width - currentPadding.horizontalTotal)
        let totalHeight = max(1, paddedSize.height - currentPadding.verticalTotal)
        let bodySize = currentArrow.edge.isVertical
            ? CGSize(width: totalWidth, height: max(1, totalHeight - arrowHeight))
            : CGSize(width: max(1, totalWidth - arrowHeight), height: totalHeight)

        let boundingFrame = JadeCalloutScreenBounds.boundingFrame(
            for: window,
            anchorRect: anchorInScreen,
            on: screen ?? window?.screen ?? NSScreen.main
        )
        let layout = JadePopoverPlacement.resolve(
            bodySize: bodySize,
            anchorFrame: anchorInScreen,
            visibleScreenFrame: boundingFrame,
            preferredEdge: edge,
            arrowHeight: arrowHeight,
            tipGap: metrics.tipGap
        )
        let resolvedPadding = JadeCalloutShadowPadding.forElevation(.popover, arrowEdge: showsArrow ? layout.arrow.edge : nil)
        let arrowSpan = layout.arrow.edge.isVertical ? layout.totalSize.width : layout.totalSize.height
        let needsRebuild = resolvedPadding != currentPadding
            || (showsArrow && !layout.arrow.isVisuallyEquivalent(to: currentArrow, alongSpan: arrowSpan))

        self.activeArrow = layout.arrow
        self.activeShadowPadding = resolvedPadding
        if needsRebuild {
            hosting.rootView = makeWrapped(layout.arrow, resolvedPadding)
            paddedSize = CGSize(
                width: layout.totalSize.width + resolvedPadding.horizontalTotal,
                height: layout.totalSize.height + resolvedPadding.verticalTotal
            )
        }

        lastPanelSize = paddedSize
        lastAnchorScreenRect = anchorInScreen

        let frame = resolvedPadding.panelFrame(forCalloutOrigin: layout.origin, totalSize: layout.totalSize)
        let calloutLocal = resolvedPadding.calloutLocalRect(forPanelSize: frame.size)
        self.activeCalloutLocalRect = calloutLocal
        stage.interactiveRect = calloutLocal
        hosting.interactiveRect = calloutLocal
        stage.mountHostedView(hosting, size: frame.size)
        panel.minSize = .zero
        panel.setFrame(frame, display: isVisible)
        return true
    }

    /// Re-measures and resizes the active popover when async SwiftUI state (e.g. cold snapshot load
    /// or permission/active deck transition) changes the hosted view's intrinsic content size.
    /// Deferred onto the next main runloop turn so AppKit never triggers re-entrant `NSHostingView` layout.
    private func scheduleDynamicResizeIfNeeded(for token: UUID) {
        guard isVisible, activeToken == token, !isDynamicResizeScheduled else { return }
        isDynamicResizeScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.isDynamicResizeScheduled = false
            guard self.isVisible,
                  self.activeToken == token,
                  let panel = self.panel,
                  let stage = self.stageView,
                  let hosting = self.hostingView,
                  let makeWrapped = self.activeMakeWrapped else {
                return
            }
            if let window = self.hostWindow, !window.isVisible {
                return
            }
            _ = self.repositionIfNeeded(
                panel: panel,
                stage: stage,
                hosting: hosting,
                anchorInScreen: self.lastAnchorScreenRect,
                in: self.hostWindow,
                screen: self.activeTargetScreen,
                edge: self.activeEdge,
                showsArrow: self.activeShowsArrow,
                style: self.activeStyle,
                currentArrow: self.activeArrow,
                currentPadding: self.activeShadowPadding,
                makeWrapped: makeWrapped,
                force: false
            )
        }
    }

    private func ensureStageView(on panel: JadeKeyablePanel) -> JadeFloatingStageView {
        if let existing = stageView {
            if panel.contentView !== existing {
                panel.contentView = existing
            }
            return existing
        }
        let created = JadeFloatingStageView(frame: .zero)
        panel.contentView = created
        stageView = created
        return created
    }

    /// Per-token LRU cache of `JadeCalloutHostingView<AnyView>` kept attached inside `stage.animContainer`
    /// so switching between distinct toolbar popovers (e.g. Profiles <-> Theme) keeps each concrete SwiftUI
    /// `AttributeGraph` and window attachment warm without teardown/rebuild.
    private func ensureHostingView(
        for token: UUID,
        activity: JadeWarmTabSlotActivity,
        on stage: JadeFloatingStageView,
        rootView: AnyView
    ) -> JadeCalloutHostingView<AnyView> {
        cacheClock &+= 1
        if var cached = cachedHosts[token] {
            cached.lastUsedOrder = cacheClock
            cachedHosts[token] = cached
            if cached.hosting.superview !== stage.animContainer {
                stage.animContainer.addSubview(cached.hosting)
            }
            cached.hosting.onIntrinsicContentSizeChanged = { [weak self] in
                self?.scheduleDynamicResizeIfNeeded(for: token)
            }
            cached.hosting.rootView = rootView
            return cached.hosting
        }
        let created = JadeCalloutHostingView(rootView: rootView)
        created.sizingOptions = [.intrinsicContentSize]
        created.wantsLayer = true
        created.onIntrinsicContentSizeChanged = { [weak self] in
            self?.scheduleDynamicResizeIfNeeded(for: token)
        }
        stage.animContainer.addSubview(created)
        cachedHosts[token] = CachedHost(hosting: created, activity: activity, lastUsedOrder: cacheClock)
        if cachedHosts.count > Self.maxCachedHosts {
            if let oldest = cachedHosts
                .filter({ $0.key != token && $0.key != activeToken })
                .min(by: { $0.value.lastUsedOrder < $1.value.lastUsedOrder })?.key {
                if let evicted = cachedHosts.removeValue(forKey: oldest) {
                    evicted.activity.setActive(false)
                    evicted.hosting.removeFromSuperview()
                }
            }
        }
        return created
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
        created.minSize = .zero
        created.ignoresMouseEvents = false
        created.becomesKeyOnlyIfNeeded = true
        created.acceptsMouseMovedEvents = true
        created.hidesOnDeactivate = true
        created.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel = created
        return created
    }

    private func installMonitors(for window: NSWindow?, fromMenuBar: Bool = false) {
        removeMonitors()
        monitoredHostWindow = window

        localMouseMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] event in
            guard let self, self.isVisible else { return event }
            if JadeMenuPresenter.shared.ownsWindow(event.window) {
                return event
            }
            if event.window === self.panel {
                // Only treat clicks inside the visible callout body/beak as inside-popover;
                // clicks landing in transparent shadow padding dismiss immediately.
                if self.activeCalloutLocalRect.isEmpty || self.activeCalloutLocalRect.contains(event.locationInWindow) {
                    return event
                }
                self.dismiss()
                return event
            }
            let clickInAnchor = self.isEventInsideAnchor(event)
            self.dismiss()
            return clickInAnchor && event.type == .leftMouseDown ? nil : event
        }

        // Non-activating floating panels (Island / Weft) and menu-bar popovers need a WindowServer
        // global mouse tap so clicks in other applications dismiss cleanly.
        if fromMenuBar || window?.styleMask.contains(.nonactivatingPanel) == true {
            globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(
                matching: [.leftMouseDown, .rightMouseDown]
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.dismiss()
                }
            }
        }

        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.isVisible else { return event }
            if event.keyCode == 53 { // Escape
                if JadeMenuPresenter.shared.isVisible {
                    return event
                }
                if let textView = self.panel?.firstResponder as? NSTextView, textView.hasMarkedText() {
                    return event
                }
                if self.onEscapeIntercept?() == true {
                    return nil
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

        if let window {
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

        screenSleepObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.screensDidSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.dismiss(animated: false)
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
        monitoredHostWindow = nil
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
        if let screenSleepObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(screenSleepObserver)
            self.screenSleepObserver = nil
        }
    }
}

// MARK: - SwiftUI Modifier (Lazy Hover/Presented Anchor Probe — Zero Idle NSViews)

private struct JadePopoverModifier<PopoverContent: View>: ViewModifier {
    @Binding var isPresented: Bool
    let edge: JadePopoverEdge
    let colorSchemeOverride: ColorScheme?
    @ViewBuilder let popoverContent: () -> PopoverContent

    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.jadeSurfacePalette) private var surfacePalette
    @Environment(\.jadeLanguage) private var jadeLanguage
    @State private var token = UUID()

    func body(content: Content) -> some View {
        let resolvedLanguage = jadeLanguage == .system ? JadeAppearanceRuntime.shared.language : jadeLanguage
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
                            language: resolvedLanguage,
                            colorSchemeOverride: colorSchemeOverride,
                            surfacePalette: surfacePalette,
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
                JadePopoverPresenter.shared.releaseCache(token: token)
            }
    }
}

extension View {
    /// Presents a custom Liquid Celadon Jade floating callout popover with an organically flared beak.
    public func jadePopover<Content: View>(
        isPresented: Binding<Bool>,
        edge: JadePopoverEdge = .bottom,
        colorScheme: ColorScheme? = nil,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        modifier(
            JadePopoverModifier(
                isPresented: isPresented,
                edge: edge,
                colorSchemeOverride: colorScheme,
                popoverContent: content
            )
        )
    }

    /// Intercepts unmodified Spacebar presses targeting the host window when no text field, sheet,
    /// Jade menu, or Jade popover is active so Quick Look previews trigger reliably from both List and Grid workspaces.
    public func jadeSpacebarQuickLook(
        isEnabled: Bool,
        action: @escaping @MainActor () -> Void
    ) -> some View {
        background(
            JadeSpacebarQuickLookProbe(isEnabled: isEnabled, action: action)
                .frame(width: 0, height: 0)
                .allowsHitTesting(false)
        )
    }
}

// MARK: - Window-Scoped Spacebar QuickLook Policy & Monitor

@MainActor
enum JadeSpacebarKeyPolicy {
    static func shouldHandleSpacebar(
        event: NSEvent,
        in hostWindow: NSWindow,
        isEnabled: Bool,
        isOverlayActive: Bool = JadeMenuPresenter.shared.isVisible || JadePopoverPresenter.shared.isVisible
    ) -> Bool {
        guard isEnabled,
              event.type == .keyDown,
              event.keyCode == 49,
              !event.isARepeat,
              event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty,
              event.window === hostWindow,
              hostWindow.attachedSheet == nil,
              !isOverlayActive else {
            return false
        }
        if let responder = hostWindow.firstResponder, isTextInputResponder(responder) {
            return false
        }
        return true
    }

    static func isTextInputResponder(_ responder: NSResponder) -> Bool {
        if responder is NSText || responder is NSTextField {
            return true
        }
        if let view = responder as? NSView,
           let fieldEditor = view.window?.fieldEditor(false, for: nil),
           fieldEditor === view {
            return true
        }
        return false
    }
}

private struct JadeSpacebarQuickLookProbe: NSViewRepresentable {
    let isEnabled: Bool
    let action: @MainActor () -> Void

    func makeNSView(context: Context) -> SpacebarMonitorNSView {
        let view = SpacebarMonitorNSView()
        view.isEnabled = isEnabled
        view.onSpacebar = action
        return view
    }

    func updateNSView(_ nsView: SpacebarMonitorNSView, context: Context) {
        nsView.isEnabled = isEnabled
        nsView.onSpacebar = action
    }

    static func dismantleNSView(_ nsView: SpacebarMonitorNSView, coordinator: ()) {
        nsView.tearDownMonitor()
    }

    @MainActor
    final class SpacebarMonitorNSView: NSView {
        var isEnabled = false
        var onSpacebar: (@MainActor () -> Void)?
        private var localKeyMonitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window != nil {
                installMonitorIfNeeded()
            } else {
                tearDownMonitor()
            }
        }

        private func installMonitorIfNeeded() {
            guard localKeyMonitor == nil else { return }
            localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self,
                      self.jadeIsEffectivelyVisibleInHierarchy,
                      let hostWindow = self.window,
                      JadeSpacebarKeyPolicy.shouldHandleSpacebar(
                          event: event,
                          in: hostWindow,
                          isEnabled: self.isEnabled
                      ) else {
                    return event
                }
                self.onSpacebar?()
                return nil
            }
        }

        func tearDownMonitor() {
            if let monitor = localKeyMonitor {
                NSEvent.removeMonitor(monitor)
                localKeyMonitor = nil
            }
        }

        isolated deinit {
            tearDownMonitor()
        }
    }
}
