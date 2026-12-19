import AppKit
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - Custom Sculpted Jade Hover Tooltip (`青玉悬停提示`)

struct JadeTooltipLayout: Sendable, Equatable {
    /// AppKit screen-space bottom-left origin of the total tooltip callout frame (body + beak).
    let origin: CGPoint
    /// Total callout bounding size including the protruding beak.
    let totalSize: CGSize
    /// Resolved beak edge (`.bottom` when above anchor, `.top` when below) and SwiftUI local X offset.
    let arrow: JadeCalloutArrow
}

/// Placement preference for `JadeTooltip`.
public enum JadeTooltipPlacement: Sendable, Equatable {
    /// Prefers above the anchor (keeping cursor clear of the text) and automatically flips below near the screen top edge.
    case automatic
    case top
    case bottom

    /// Pure screen-coordinate layout calculator returning both origin and directional callout beak.
    static func resolve(
        bodySize: CGSize,
        anchorFrame: CGRect,
        visibleScreenFrame: CGRect,
        placement: JadeTooltipPlacement = .automatic,
        arrowHeight: CGFloat = JadeCalloutMetrics.tooltip(hasDetail: false).arrowHeight,
        tipGap: CGFloat = JadeCalloutMetrics.tooltip(hasDetail: false).tipGap,
        screenPadding: CGFloat = 8
    ) -> JadeTooltipLayout {
        let totalSize = CGSize(width: bodySize.width, height: bodySize.height + arrowHeight)
        let aboveY = anchorFrame.maxY + tipGap
        let belowY = anchorFrame.minY - tipGap - totalSize.height
        let topLimit = visibleScreenFrame.maxY - screenPadding
        let bottomLimit = visibleScreenFrame.minY + screenPadding

        let aboveFits = aboveY + totalSize.height <= topLimit
        let belowFits = belowY >= bottomLimit

        let placedAbove: Bool
        switch placement {
        case .automatic:
            placedAbove = aboveFits || !belowFits
        case .top:
            placedAbove = aboveFits || !belowFits
        case .bottom:
            placedAbove = !belowFits && aboveFits
        }

        let rawY = placedAbove ? aboveY : belowY
        let chosenY = min(max(rawY, bottomLimit), max(bottomLimit, topLimit - totalSize.height))

        let idealX = anchorFrame.midX - totalSize.width / 2
        let minX = visibleScreenFrame.minX + screenPadding
        let maxX = max(minX, visibleScreenFrame.maxX - screenPadding - totalSize.width)
        let clampedX = min(max(idealX, minX), maxX)
        let origin = CGPoint(x: clampedX.rounded(), y: chosenY.rounded())

        let arrowEdge: JadeCalloutArrowEdge = placedAbove ? .bottom : .top
        let arrowOffset = anchorFrame.midX - origin.x
        return JadeTooltipLayout(
            origin: origin,
            totalSize: totalSize,
            arrow: JadeCalloutArrow(edge: arrowEdge, offset: arrowOffset)
        )
    }

    /// Pure screen-coordinate layout calculator (AppKit bottom-left origin).
    static func computeOrigin(
        tooltipSize: CGSize,
        anchorFrame: CGRect,
        visibleScreenFrame: CGRect,
        placement: JadeTooltipPlacement = .automatic,
        gap: CGFloat = 6,
        screenPadding: CGFloat = 8
    ) -> CGPoint {
        resolve(
            bodySize: tooltipSize,
            anchorFrame: anchorFrame,
            visibleScreenFrame: visibleScreenFrame,
            placement: placement,
            arrowHeight: 0,
            tipGap: gap,
            screenPadding: screenPadding
        ).origin
    }
}

/// Visual palette persona for `JadeTooltipBubble` (`ADR-030`).
/// - `.celadonJade`: Sculpted Liquid Celadon Glass for Weave Desk & main windows (default).
/// - `.obsidianGold`: Deep Obsidian & Burnished Champagne-Gold (`玄曜鎏金`) for top-edge Weave Island & Golden Weft.
public enum JadeTooltipVisualStyle: String, Sendable, Equatable {
    case celadonJade
    case obsidianGold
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

/// Sculpted Liquid Celadon Glass / Obsidian-Gold tooltip callout surface used both inside the floating `NSPanel`
/// presenter and inline in Design System previews.
public struct JadeTooltipBubble: View {
    @Environment(\.jadeTooltipVisualStyle) private var envVisualStyle
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    let content: JadeTooltipContent
    let arrow: JadeCalloutArrow?
    var styleOverride: JadeTooltipVisualStyle? = nil

    private var effectiveStyle: JadeTooltipVisualStyle {
        styleOverride ?? envVisualStyle
    }

    public init(
        _ title: String,
        detail: String? = nil,
        icon: JadeIconName? = nil,
        shortcut: String? = nil,
        visualStyle: JadeTooltipVisualStyle? = nil
    ) {
        self.init(title, detail: detail, icon: icon, shortcut: shortcut, arrow: JadeCalloutArrow(edge: .bottom), visualStyle: visualStyle)
    }

    init(
        _ title: String,
        detail: String? = nil,
        icon: JadeIconName? = nil,
        shortcut: String? = nil,
        arrow: JadeCalloutArrow? = JadeCalloutArrow(edge: .bottom),
        visualStyle: JadeTooltipVisualStyle? = nil
    ) {
        self.content = JadeTooltipContent(title: title, detail: detail, icon: icon, shortcut: shortcut)
        self.arrow = arrow
        self.styleOverride = visualStyle
    }

    init(
        content: JadeTooltipContent,
        arrow: JadeCalloutArrow? = JadeCalloutArrow(edge: .bottom),
        visualStyle: JadeTooltipVisualStyle? = nil
    ) {
        self.content = content
        self.arrow = arrow
        self.styleOverride = visualStyle
    }

    private static let obsidianTop = Color(red: 20.0 / 255.0, green: 20.0 / 255.0, blue: 26.0 / 255.0)
    private static let obsidianBottom = Color(red: 11.0 / 255.0, green: 11.0 / 255.0, blue: 14.0 / 255.0)
    private static let champagneGold = Color(red: 246.0 / 255.0, green: 223.0 / 255.0, blue: 170.0 / 255.0)
    private static let burnishedGold = Color(red: 223.0 / 255.0, green: 184.0 / 255.0, blue: 108.0 / 255.0)
    private static let antiqueBronze = Color(red: 158.0 / 255.0, green: 123.0 / 255.0, blue: 59.0 / 255.0)
    private static let warmIvory = Color(red: 245.0 / 255.0, green: 239.0 / 255.0, blue: 228.0 / 255.0)
    private static let mutedWarmGold = Color(red: 180.0 / 255.0, green: 168.0 / 255.0, blue: 148.0 / 255.0)

    public var body: some View {
        let hasDetail = !(content.detail?.isEmpty ?? true)
        let metrics = JadeCalloutMetrics.tooltip(hasDetail: hasDetail)
        let isObsidianGold = effectiveStyle == .obsidianGold

        let innerBody = JadeTooltipMaxWidthLayout(maxWidth: 272) {
            HStack(alignment: hasDetail ? .top : .center, spacing: 6.5) {
                if let icon = content.icon {
                    if isObsidianGold {
                        JadeIcon(
                            name: icon,
                            size: 15,
                            style: .engraved,
                            monochromeColor: Self.champagneGold
                        )
                        .padding(.top, hasDetail ? 1 : 0)
                        .accessibilityHidden(true)
                    } else {
                        JadeIcon(name: icon, size: 15.5, style: .relief, useSemanticMaterial: true)
                            .padding(.top, hasDetail ? 1 : 0)
                            .accessibilityHidden(true)
                    }
                }

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(content.title)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(isObsidianGold ? Self.warmIvory : JadePalette.ink)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)

                        if let shortcut = content.shortcut, !shortcut.isEmpty {
                            if isObsidianGold {
                                obsidianGoldKeycap(shortcut)
                                    .fixedSize()
                            } else {
                                JadeKeycapBadge(shortcut)
                                    .fixedSize()
                            }
                        }
                    }

                    if let detail = content.detail, !detail.isEmpty {
                        Text(detail)
                            .font(.system(size: 11, weight: .regular))
                            .foregroundStyle(isObsidianGold ? Self.mutedWarmGold : JadePalette.secondaryInk)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(.horizontal, 11)
            .padding(.vertical, hasDetail ? 7 : 6)
        }

        Group {
            if isObsidianGold {
                let shape = JadeCalloutShape(metrics: metrics, arrow: arrow)
                let bodyClip = RoundedRectangle(cornerRadius: metrics.cornerRadius, style: .continuous)
                innerBody
                    .clipShape(bodyClip)
                    .padding(arrow?.edge.edgeSet ?? [], arrow == nil ? 0 : metrics.arrowHeight)
                    .background {
                        shape.fill(
                            LinearGradient(
                                colors: reduceTransparency
                                    ? [Self.obsidianBottom, Self.obsidianBottom]
                                    : [Self.obsidianTop, Self.obsidianBottom],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                    }
                    .overlay {
                        shape.strokeBorder(
                            LinearGradient(
                                colors: [
                                    Self.champagneGold.opacity(0.62),
                                    Self.burnishedGold.opacity(0.32),
                                    Self.antiqueBronze.opacity(0.38)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 0.95
                        )
                        .allowsHitTesting(false)
                    }
                    .shadow(color: Color.black.opacity(reduceTransparency ? 0.25 : 0.50), radius: reduceTransparency ? 4 : 10, y: reduceTransparency ? 2 : 4)
            } else {
                innerBody
                    .jadeCalloutChrome(metrics: metrics, arrow: arrow, elevation: .tooltip)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func obsidianGoldKeycap(_ shortcut: String) -> some View {
        Text(shortcut)
            .font(JadeTypography.islandCompactDigits)
            .foregroundStyle(Self.champagneGold)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Self.burnishedGold.opacity(0.16), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(Self.champagneGold.opacity(0.34), lineWidth: 0.6)
            )
            .lineLimit(1)
    }
}

/// Shrink-wraps tooltip content tightly while capping maximum width so long details wrap cleanly.
private struct JadeTooltipMaxWidthLayout: Layout {
    let maxWidth: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let child = subviews.first else { return .zero }
        // Guard against AppKit/SwiftUI 0-width minimum-size probes so single-line titles never falsely wrap.
        let limit: CGFloat
        if let proposedW = proposal.width, proposedW > 0 {
            limit = min(proposedW, maxWidth)
        } else {
            limit = maxWidth
        }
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
public final class JadeTooltipPresenter {
    public static let shared = JadeTooltipPresenter()

    static let coldDelayNanoseconds: UInt64 = 340_000_000
    /// MOTION_STANDARD V3.0 Tier 0 warm tooltip group handoff: 0 ms delay + 0 ms animation when moving across adjacent toolbar controls.
    static let warmDelayNanoseconds: UInt64 = 0
    static let warmHandoffWindowSeconds: TimeInterval = 0.42
    private static let shadowInset: CGFloat = 16

    private var panel: NSPanel?
    private var stageView: JadeFloatingStageView?
    private var hostingView: NSHostingView<AnyView>?
    private let surfaceMotion = JadeFloatingSurfaceMotion()
    private var activeToken: UUID?
    private var pendingTask: Task<Void, Never>?
    private var lastDismissedAt: Date?
    private var localEventMonitor: Any?
    private var globalEventMonitor: Any?
    private var globalMouseMovedMonitor: Any?
    private var windowObservers: [NSObjectProtocol] = []
    private var ignoresMouseEventsObservation: NSKeyValueObservation?
    public private(set) var isVisible = false

    private init() {}

    isolated deinit {
        pendingTask?.cancel()
        removeMonitors()
    }

    var isWarmHandoffActive: Bool {
        let now = Date()
        return isVisible || (lastDismissedAt.map { now.timeIntervalSince($0) <= Self.warmHandoffWindowSeconds } ?? false)
    }

    var nextHoverDelayNanoseconds: UInt64 {
        isWarmHandoffActive ? Self.warmDelayNanoseconds : Self.coldDelayNanoseconds
    }

    func scheduleShow(
        token: UUID,
        from anchorView: NSView,
        content: JadeTooltipContent,
        accentMaterial: JadeMaterial,
        visualStyle: JadeTooltipVisualStyle = .celadonJade,
        delayOverride: UInt64? = nil
    ) {
        guard !content.isEmpty,
              (!JadePopoverPresenter.shared.isVisible || JadePopoverPresenter.shared.isPanel(anchorView.window)),
              !JadeMenuPresenter.shared.isVisible,
              anchorView.jadeIsTooltipAnchorEligible(checkingPointer: true) else { return }
        pendingTask?.cancel()
        activeToken = token

        let isWarm = isWarmHandoffActive
        let delay = delayOverride ?? (isWarm ? Self.warmDelayNanoseconds : Self.coldDelayNanoseconds)

        pendingTask = Task { @MainActor [weak self, weak anchorView] in
            if delay > 0 {
                do { try await Task.sleep(nanoseconds: delay) } catch { return }
            }
            guard !Task.isCancelled,
                  let self,
                  self.activeToken == token,
                  !JadeScrollActivity.shared.isScrolling,
                  !JadeMenuPresenter.shared.isVisible,
                  let anchorView,
                  let hostWindow = anchorView.window,
                  (!JadePopoverPresenter.shared.isVisible || JadePopoverPresenter.shared.isPanel(hostWindow)),
                  anchorView.jadeIsTooltipAnchorEligible(checkingPointer: true) else {
                return
            }
            self.present(
                from: anchorView,
                in: hostWindow,
                content: content,
                accentMaterial: accentMaterial,
                visualStyle: visualStyle,
                animatedEntry: !isWarm
            )
        }
    }

    func updateIfVisible(
        token: UUID,
        from anchorView: NSView,
        content: JadeTooltipContent,
        accentMaterial: JadeMaterial,
        visualStyle: JadeTooltipVisualStyle = .celadonJade
    ) {
        guard isVisible, activeToken == token else { return }
        guard let hostWindow = anchorView.window,
              !content.isEmpty,
              anchorView.jadeIsTooltipAnchorEligible(checkingPointer: false) else {
            dismiss(token: token)
            return
        }
        present(
            from: anchorView,
            in: hostWindow,
            content: content,
            accentMaterial: accentMaterial,
            visualStyle: visualStyle,
            animatedEntry: false
        )
    }

    public func dismiss(token: UUID) {
        guard activeToken == token else { return }
        pendingTask?.cancel()
        pendingTask = nil
        activeToken = nil
        if isVisible {
            lastDismissedAt = Date()
        }
        isVisible = false
        removeMonitors()
        surfaceMotion.dismiss(panel: panel, exitAnimation: JadeMotion.exit)
    }

    public func hideImmediate() {
        pendingTask?.cancel()
        pendingTask = nil
        activeToken = nil
        if isVisible {
            lastDismissedAt = Date()
        }
        isVisible = false
        removeMonitors()
        surfaceMotion.snapHidden(panel: panel)
    }

    private func present(
        from anchorView: NSView,
        in hostWindow: NSWindow,
        content: JadeTooltipContent,
        accentMaterial: JadeMaterial,
        visualStyle: JadeTooltipVisualStyle = .celadonJade,
        animatedEntry: Bool = true
    ) {
        let anchorInWindow = anchorView.convert(anchorView.bounds, to: nil)
        let anchorInScreen = hostWindow.convertToScreen(anchorInWindow)
        guard anchorInScreen.width > 0, anchorInScreen.height > 0 else { return }

        let screen = hostWindow.screen ?? NSScreen.main
        let boundingFrame = JadeCalloutScreenBounds.boundingFrame(
            for: hostWindow,
            anchorRect: anchorInScreen,
            on: screen
        )

        let hasDetail = !(content.detail?.isEmpty ?? true)
        let metrics = JadeCalloutMetrics.tooltip(hasDetail: hasDetail)
        let seedArrow = JadeCalloutArrow(edge: content.placement == .bottom ? .top : .bottom)
        let surfaceMotion = self.surfaceMotion
        let makeRootView: (JadeCalloutArrow) -> AnyView = { arrow in
            AnyView(
                JadeFloatingSurfaceContainer(motion: surfaceMotion) {
                    JadeTooltipBubble(content: content, arrow: arrow, visualStyle: visualStyle)
                }
                .padding(Self.shadowInset)
                .environment(\.jadeTooltipVisualStyle, visualStyle)
                .environment(\.jadeAccentMaterial, accentMaterial)
                .environment(\.jadeAppearance, JadeAppearanceRuntime.shared.preferences)
                .environment(\.colorScheme, visualStyle == .obsidianGold ? .dark : JadeAppearanceRuntime.shared.resolvedColorScheme)
                .fontDesign(JadeAppearanceRuntime.shared.preferences.fontStyle.swiftUIDesign)
            )
        }

        let panel = ensurePanel()
        let stage: JadeFloatingStageView
        if let existingStage = stageView {
            if panel.contentView !== existingStage { panel.contentView = existingStage }
            stage = existingStage
        } else {
            let createdStage = JadeFloatingStageView(frame: .zero)
            panel.contentView = createdStage
            stageView = createdStage
            stage = createdStage
        }
        let wasPanelVisible = panel.isVisible
        let hosting: NSHostingView<AnyView>
        if let existing = hostingView {
            existing.rootView = makeRootView(seedArrow)
            hosting = existing
        } else {
            let created = NSHostingView(rootView: makeRootView(seedArrow))
            // Prevent NSHostingView from writing a 0-width wrapped `.minSize` onto `NSPanel`, which
            // would inflate the panel height and add a phantom gap between the anchor and beak tip.
            created.sizingOptions = [.intrinsicContentSize]
            created.wantsLayer = true
            hostingView = created
            hosting = created
        }
        let paddedSize = hosting.fittingSize
        let totalWidth = max(1, paddedSize.width - Self.shadowInset * 2)
        let totalHeight = max(1, paddedSize.height - Self.shadowInset * 2)
        let bodySize = CGSize(width: totalWidth, height: max(1, totalHeight - metrics.arrowHeight))

        let layout = JadeTooltipPlacement.resolve(
            bodySize: bodySize,
            anchorFrame: anchorInScreen,
            visibleScreenFrame: boundingFrame,
            placement: content.placement,
            arrowHeight: metrics.arrowHeight,
            tipGap: metrics.tipGap
        )
        let arrowSpan = layout.arrow.edge.isVertical ? totalWidth : totalHeight
        if !layout.arrow.isVisuallyEquivalent(to: seedArrow, alongSpan: arrowSpan) {
            hosting.rootView = makeRootView(layout.arrow)
        }
        let panelFrame = CGRect(
            x: layout.origin.x - Self.shadowInset,
            y: layout.origin.y - Self.shadowInset,
            width: paddedSize.width,
            height: paddedSize.height
        )

        let requiredLevel = max(NSWindow.Level.statusBar.rawValue, hostWindow.level.rawValue + 1)
        panel.level = NSWindow.Level(rawValue: requiredLevel)
        panel.minSize = .zero
        stage.mountHostedView(hosting, size: paddedSize)
        panel.setFrame(panelFrame, display: false)

        let directional = JadeFloatingSurfaceMotion.directionalParams(for: layout.arrow.edge, travel: 4, scale: 0.96)
        surfaceMotion.present(
            on: panel,
            anchor: directional.anchor,
            hiddenOffset: directional.offset,
            hiddenScale: directional.scale,
            enterAnimation: JadeMotion.hover,
            enterSpring: JadeMotion.Preset.hover.springSpec,
            isRetargetingVisiblePanel: wasPanelVisible,
            animatedEntry: animatedEntry
        )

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
        created.minSize = .zero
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
        // Only non-activating floating panels (Island / Weft / JadePin) need global WindowServer event
        // monitors; regular windows dismiss cleanly via `didResignActiveNotification` with 0ms IPC cost.
        if hostWindow.styleMask.contains(.nonactivatingPanel) {
            globalEventMonitor = NSEvent.addGlobalMonitorForEvents(
                matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.hideImmediate()
                }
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

private struct JadeTooltipVisualStyleKey: EnvironmentKey {
    static let defaultValue: JadeTooltipVisualStyle = .celadonJade
}

extension EnvironmentValues {
    /// Set to `true` on root views hosted inside `.nonactivatingPanel` windows (Weave Island,
    /// Golden Weft, JadePin) so `JadeTooltip` uses `.activeAlways` `NSTrackingArea` hover detection
    /// even when `NSApp.isActive == false`, while regular windows keep zero-idle-NSView lazy probes.
    public var jadeTooltipActiveAlways: Bool {
        get { self[JadeTooltipActiveAlwaysKey.self] }
        set { self[JadeTooltipActiveAlwaysKey.self] = newValue }
    }

    /// Overrides the tooltip callout palette (e.g. `.obsidianGold` on top-edge Weave Island & Golden Weft).
    public var jadeTooltipVisualStyle: JadeTooltipVisualStyle {
        get { self[JadeTooltipVisualStyleKey.self] }
        set { self[JadeTooltipVisualStyleKey.self] = newValue }
    }
}

@MainActor
internal extension NSView {
    /// Returns `true` only when `self` is visibly rendered in a live, interactive window, not inside
    /// a resting-hidden or exiting `JadeWarmTabDeck` slot, and (when `checkingPointer` is `true`)
    /// the pointer actually rests inside `visibleRect` without being occluded by another warm tab slot.
    func jadeIsTooltipAnchorEligible(checkingPointer: Bool) -> Bool {
        // macOS 14+ defaults `NSView.clipsToBounds` to `false`, so `visibleRect` extends beyond `bounds`
        // to the entire window unless explicitly intersected with `bounds`.
        let clippedVisibleRect = bounds.intersection(visibleRect)
        guard jadeIsEffectivelyVisibleInHierarchy,
              let hostWindow = window,
              hostWindow.isVisible,
              !hostWindow.ignoresMouseEvents,
              hostWindow.occlusionState.contains(.visible),
              !clippedVisibleRect.isNull,
              !clippedVisibleRect.isEmpty else {
            return false
        }

        guard checkingPointer else { return true }

        let screenPoint = NSEvent.mouseLocation
        let windowPoint = hostWindow.convertPoint(fromScreen: screenPoint)
        let localPoint = convert(windowPoint, from: nil)
        guard clippedVisibleRect.contains(localPoint) else { return false }

        // Prevent hidden/background warm-tab slots (mounted with `isHidden = false` and `layer.opacity = 0`)
        // from ever showing tooltips through the currently active tab.
        if let myStage = jadeEnclosingWarmTabStage {
            guard !myStage.isRestingHidden else { return false }
            if let contentView = hostWindow.contentView {
                let pointInContent = contentView.convert(windowPoint, from: nil)
                if let hitView = contentView.hitTest(pointInContent),
                   let hitStage = hitView.jadeEnclosingWarmTabStage,
                   hitStage !== myStage {
                    return false
                }
            }
        }
        return true
    }
}

// MARK: - Zero-Idle-Overhead SwiftUI Hover Anchor Modifier

/// Only mounts the tiny transparent `NSView` probe while actively hovered on regular windows
/// (0 AppKit views at rest across 121-icon grids and toolbars, 0 `ImageRenderer` placeholder artifacts),
/// and uses an `.activeAlways` tracking-area probe inside `.nonactivatingPanel` hosts (`ISL-MT-18`).
private struct JadeTooltipModifier: ViewModifier {
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.jadeTooltipActiveAlways) private var activeAlways
    @Environment(\.jadeTooltipVisualStyle) private var visualStyle
    @Environment(\.jadeWarmTabActivity) private var warmTabActivity
    @State private var mountProbe = false
    @State private var dwellTask: Task<Void, Never>?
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
                            accentMaterial: accentMaterial,
                            visualStyle: visualStyle,
                            warmTabActivity: warmTabActivity
                        )
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    } else if mountProbe {
                        JadeTooltipAnchorProbe(
                            token: token,
                            content: self.content,
                            accentMaterial: accentMaterial,
                            visualStyle: visualStyle
                        )
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    }
                }
            }
            .onHover { hovering in
                guard !activeAlways else { return }
                dwellTask?.cancel()
                dwellTask = nil
                if hovering {
                    guard warmTabActivity.isActive,
                          !self.content.isEmpty,
                          !JadeScrollActivity.shared.isScrolling else { return }
                    let delay = JadeTooltipPresenter.shared.nextHoverDelayNanoseconds
                    dwellTask = Task { @MainActor in
                        if delay > 0 {
                            do { try await Task.sleep(nanoseconds: delay) } catch { return }
                        }
                        guard !Task.isCancelled,
                              warmTabActivity.isActive,
                              !JadeScrollActivity.shared.isScrolling else { return }
                        mountProbe = true
                    }
                } else {
                    if mountProbe {
                        mountProbe = false
                    }
                    JadeTooltipPresenter.shared.dismiss(token: token)
                }
            }
            .onJadeWarmTabActiveChange { isActive in
                if !isActive {
                    dwellTask?.cancel()
                    dwellTask = nil
                    if mountProbe {
                        mountProbe = false
                    }
                    JadeTooltipPresenter.shared.dismiss(token: token)
                }
            }
            .onDisappear {
                dwellTask?.cancel()
                dwellTask = nil
                if mountProbe {
                    mountProbe = false
                }
                JadeTooltipPresenter.shared.dismiss(token: token)
            }
    }
}

private struct JadeTooltipActiveAlwaysProbe: NSViewRepresentable {
    let token: UUID
    let content: JadeTooltipContent
    let accentMaterial: JadeMaterial
    let visualStyle: JadeTooltipVisualStyle
    let warmTabActivity: JadeWarmTabSlotActivity?

    func makeNSView(context: Context) -> ActiveAlwaysTrackingView {
        let view = ActiveAlwaysTrackingView()
        view.token = token
        view.tooltipContent = content
        view.accentMaterial = accentMaterial
        view.visualStyle = visualStyle
        view.bindWarmTabActivity(warmTabActivity)
        return view
    }

    func updateNSView(_ view: ActiveAlwaysTrackingView, context: Context) {
        view.token = token
        view.tooltipContent = content
        view.accentMaterial = accentMaterial
        view.visualStyle = visualStyle
        view.bindWarmTabActivity(warmTabActivity)
        if content.isEmpty || !warmTabActivity.isActive {
            JadeTooltipPresenter.shared.dismiss(token: token)
        } else {
            JadeTooltipPresenter.shared.updateIfVisible(
                token: token,
                from: view,
                content: content,
                accentMaterial: accentMaterial,
                visualStyle: visualStyle
            )
        }
    }

    func sizeThatFits(
        _ proposal: ProposedViewSize,
        nsView: ActiveAlwaysTrackingView,
        context: Context
    ) -> CGSize? {
        proposal.replacingUnspecifiedDimensions(by: .zero)
    }

    static func dismantleNSView(_ view: ActiveAlwaysTrackingView, coordinator: ()) {
        view.teardown()
    }

    @MainActor
    final class ActiveAlwaysTrackingView: NSView {
        var token: UUID?
        var tooltipContent: JadeTooltipContent?
        var accentMaterial: JadeMaterial = .imperialEmerald
        var visualStyle: JadeTooltipVisualStyle = .celadonJade
        private var trackingArea: NSTrackingArea?
        private var isPointerInside = false
        private weak var boundActivity: JadeWarmTabSlotActivity?
        private var activitySubscriptionToken: UUID?
        private var isSlotActive = true

        isolated deinit {
            teardown()
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        func bindWarmTabActivity(_ activity: JadeWarmTabSlotActivity?) {
            if boundActivity === activity {
                let active = activity.isActive
                if isSlotActive != active {
                    handleSlotActivityChanged(active)
                }
                return
            }
            if let existingToken = activitySubscriptionToken {
                boundActivity?.unsubscribe(existingToken)
                activitySubscriptionToken = nil
            }
            boundActivity = activity
            if let activity {
                activitySubscriptionToken = activity.subscribe(initial: true) { [weak self] active in
                    self?.handleSlotActivityChanged(active)
                }
            } else {
                handleSlotActivityChanged(true)
            }
        }

        private func handleSlotActivityChanged(_ active: Bool) {
            isSlotActive = active
            if !active {
                if isPointerInside, let token {
                    JadeTooltipPresenter.shared.dismiss(token: token)
                }
                isPointerInside = false
                if let existing = trackingArea {
                    removeTrackingArea(existing)
                    trackingArea = nil
                }
            } else if window != nil && trackingArea == nil {
                updateTrackingAreas()
            }
        }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            if let existing = trackingArea {
                removeTrackingArea(existing)
                trackingArea = nil
            }
            guard isSlotActive else { return }
            // Keep `visibleRect` bounded to `bounds` on macOS 14+ (`clipsToBounds` defaults to `false`),
            // otherwise `.inVisibleRect` tracks the entire window instead of just this anchor.
            clipsToBounds = true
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
            guard isSlotActive,
                  let token,
                  let content = tooltipContent,
                  !content.isEmpty,
                  jadeIsTooltipAnchorEligible(checkingPointer: true) else {
                isPointerInside = false
                return
            }
            isPointerInside = true
            JadeTooltipPresenter.shared.scheduleShow(
                token: token,
                from: self,
                content: content,
                accentMaterial: accentMaterial,
                visualStyle: visualStyle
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
            if let existingToken = activitySubscriptionToken {
                boundActivity?.unsubscribe(existingToken)
                activitySubscriptionToken = nil
            }
            boundActivity = nil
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
    let visualStyle: JadeTooltipVisualStyle

    func makeNSView(context: Context) -> AnchorView {
        let view = AnchorView()
        view.token = token
        view.tooltipContent = content
        view.accentMaterial = accentMaterial
        view.visualStyle = visualStyle
        return view
    }

    func updateNSView(_ view: AnchorView, context: Context) {
        view.token = token
        view.tooltipContent = content
        view.accentMaterial = accentMaterial
        view.visualStyle = visualStyle
        JadeTooltipPresenter.shared.updateIfVisible(
            token: token,
            from: view,
            content: content,
            accentMaterial: accentMaterial,
            visualStyle: visualStyle
        )
    }

    func sizeThatFits(
        _ proposal: ProposedViewSize,
        nsView: AnchorView,
        context: Context
    ) -> CGSize? {
        proposal.replacingUnspecifiedDimensions(by: .zero)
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
        var visualStyle: JadeTooltipVisualStyle = .celadonJade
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
                    accentMaterial: self.accentMaterial,
                    visualStyle: self.visualStyle,
                    delayOverride: 0
                )
            }
        }
    }
}

// MARK: - View Extension

extension View {
    /// Attaches WeavePivot's custom sculpted Liquid Celadon Glass hover tooltip (`JadeTooltip`).
    /// Use on every icon button, icon tile, swatch, and compact control instead of system `.help(...)`.
    public func jadeTooltip(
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
