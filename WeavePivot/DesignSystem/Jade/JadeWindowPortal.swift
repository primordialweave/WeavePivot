import AppKit
import QuartzCore
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - Zero-Snapshot CoreAnimation Cross-Window Portal Coordinator

/// Orchestrates 120 Hz Zero-Snapshot GPU Cross-Window Portal Zoom Transitions (`open` & `close`)
/// using a dedicated plain `CALayer` window stage (`JadePortalHostingContainerController`) synchronized
/// with a zero-snapshot pure-`CALayer` screen-space flight bridge (`PortalFlightBridgePanel`).
///
/// Contracts:
/// - Zero synchronous CPU `NSView.cacheDisplay` (eliminates 1,200–1,900 ms macOS 26 Liquid Glass stalls).
/// - Never mutates `NSHostingView.layer` directly (immune to macOS 26 SwiftUI layer resets).
/// - True iPhone-style origin-anchored zoom out of and back into any screen anchor (Island, Menu Bar,
///   Settings button, or Desk/Clipboard card thumbnail) at 120 Hz purely on WindowServer GPU.
/// - Intercepts window closes (`windowShouldClose(_:)`) to dynamically re-query the launch source
///   (falling back cleanly on off-screen / hidden / cross-display anchors) and spring back cleanly.
/// - Supports mid-flight Spring Retargeting from live GPU `layer.presentation()` poses via monotonic `generation` tokens.
/// - Tears down synchronously with zero linger under Mist privacy, `⌘Q` quit, `Reduce Motion`, or `.reduced`.
@MainActor
public final class JadeWindowPortalCoordinator {
    public enum FlightDirection: Equatable, Sendable {
        case opening
        case closing
    }

    private static let transformAnimKey = "weave.portal.transform"
    private static let opacityAnimKey = "weave.portal.opacity"
    private static let chromeOpacityAnimKey = "weave.portal.chromeOpacity"
    private static let standardWindowButtonKinds: [NSWindow.ButtonType] = [
        .closeButton,
        .miniaturizeButton,
        .zoomButton
    ]

    private struct SavedWindowStyle {
        weak var window: NSWindow?
        let hasShadow: Bool
        let isOpaque: Bool
        let backgroundColor: NSColor?
        let ignoresMouseEvents: Bool
        let masksToBounds: Bool
        let cornerRadius: CGFloat
        let allowsGroupOpacity: Bool
    }

    private final class ActiveFlight {
        let windowID: ObjectIdentifier
        weak var window: NSWindow?
        var generation: UInt64
        var direction: FlightDirection
        var activateOnArrival: Bool
        let savedStyle: SavedWindowStyle
        var bridgePanel: PortalFlightBridgePanel?
        var onOpenComplete: (@MainActor () -> Void)?
        var onFinalClose: (@MainActor () -> Void)?
        var onDidReturnToSource: (@MainActor () -> Void)?
        var chromeRevealTask: Task<Void, Never>?
        var completionTask: Task<Void, Never>?

        init(
            windowID: ObjectIdentifier,
            window: NSWindow,
            generation: UInt64,
            direction: FlightDirection,
            activateOnArrival: Bool,
            savedStyle: SavedWindowStyle,
            bridgePanel: PortalFlightBridgePanel?,
            onOpenComplete: (@MainActor () -> Void)?,
            onFinalClose: (@MainActor () -> Void)?,
            onDidReturnToSource: (@MainActor () -> Void)? = nil
        ) {
            self.windowID = windowID
            self.window = window
            self.generation = generation
            self.direction = direction
            self.activateOnArrival = activateOnArrival
            self.savedStyle = savedStyle
            self.bridgePanel = bridgePanel
            self.onOpenComplete = onOpenComplete
            self.onFinalClose = onFinalClose
            self.onDidReturnToSource = onDidReturnToSource
        }
    }

    private var activeFlights: [ObjectIdentifier: ActiveFlight] = [:]
    private var parkedWindowStyles: [ObjectIdentifier: SavedWindowStyle] = [:]
    private var boundSources: [ObjectIdentifier: WindowLaunchSource] = [:]
    private var approvedFinalCloseWindowIDs: Set<ObjectIdentifier> = []
    private var reusableBridgePanel: PortalFlightBridgePanel?
    private var nextGeneration: UInt64 = 0

    public init() {}

    isolated deinit {
        cancelAllImmediately()
        reusableBridgePanel?.tearDownImmediately()
        reusableBridgePanel = nil
    }

    private func portalStageView(for window: NSWindow) -> NSView? {
        if let provider = window.contentViewController as? JadePortalStageProviding {
            return provider.portalAnimStageView
        }
        return window.contentView
    }

    private func acquireBridgePanel() -> PortalFlightBridgePanel {
        if let reusable = reusableBridgePanel {
            reusableBridgePanel = nil
            return reusable
        }
        return PortalFlightBridgePanel()
    }

    private func releaseBridgePanel(_ panel: PortalFlightBridgePanel?, immediate: Bool = false) {
        guard let panel else { return }
        if immediate {
            panel.tearDownImmediately()
        } else {
            panel.hideAndScheduleIdleRelease()
        }
        if reusableBridgePanel == nil {
            reusableBridgePanel = panel
        }
    }

    private static func isDarkAppearance(for window: NSWindow) -> Bool {
        window.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    // MARK: - Inspection Surface (Deterministic Unit Tests)

    public var activeFlightCount: Int {
        activeFlights.count
    }

    public func flightDirection(for window: NSWindow) -> FlightDirection? {
        activeFlights[ObjectIdentifier(window)]?.direction
    }

    public func flightGeneration(for window: NSWindow) -> UInt64? {
        activeFlights[ObjectIdentifier(window)]?.generation
    }

    public func boundSourceID(for window: NSWindow) -> String? {
        boundSources[ObjectIdentifier(window)]?.id
    }

    public func isFlightActive(for window: NSWindow) -> Bool {
        activeFlights[ObjectIdentifier(window)] != nil
    }

    /// Associates a `WindowLaunchSource` with `window` for Spatial Consistency on subsequent closes.
    public func bindSource(_ source: WindowLaunchSource, to window: NSWindow) {
        boundSources[ObjectIdentifier(window)] = source
    }

    /// Pre-parks a hidden prewarmed window (`!window.isVisible`) into portal-ready non-opaque flight state
    /// while recording its resting opaque/shadow style, so the very first animated `present()` skips
    /// flipping `isOpaque` / `hasShadow` on Frame 0 while still restoring `isOpaque = true` on landing.
    public func preparkHiddenWindow(_ window: NSWindow) {
        guard !window.isVisible else { return }
        let windowID = ObjectIdentifier(window)
        guard activeFlights[windowID] == nil, parkedWindowStyles[windowID] == nil else { return }
        guard let stageView = portalStageView(for: window) else { return }
        stageView.wantsLayer = true
        guard let layer = stageView.layer else { return }
        let savedStyle = SavedWindowStyle(
            window: window,
            hasShadow: window.hasShadow,
            isOpaque: window.isOpaque,
            backgroundColor: window.backgroundColor,
            ignoresMouseEvents: window.ignoresMouseEvents,
            masksToBounds: layer.masksToBounds,
            cornerRadius: layer.cornerRadius,
            allowsGroupOpacity: layer.allowsGroupOpacity
        )
        if window.isOpaque { window.isOpaque = false }
        if window.backgroundColor != .clear { window.backgroundColor = .clear }
        if window.hasShadow { window.hasShadow = false }
        setStandardWindowButtonsAlpha(0.0, for: window)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.masksToBounds = true
        layer.cornerCurve = .continuous
        layer.allowsGroupOpacity = false
        layer.opacity = 0.0
        CATransaction.commit()
        parkedWindowStyles[windowID] = savedStyle
    }

    /// Cancels any active flight and releases source binding after a window has closed.
    public func forget(window: NSWindow) {
        let id = ObjectIdentifier(window)
        if let parked = parkedWindowStyles.removeValue(forKey: id) {
            restoreWindowAndLayer(style: parked, window: window)
        }
        cancelImmediate(for: window)
        boundSources.removeValue(forKey: id)
        approvedFinalCloseWindowIDs.remove(id)
    }

    // MARK: - Present (Open / Retarget Mid-Close)

    /// Opens `window` with a zero-snapshot GPU spring portal from `source` (or retargets an in-flight
    /// close smoothly back open from its live `layer.presentation()` pose).
    public func present(
        window: NSWindow,
        source: WindowLaunchSource,
        activate: Bool,
        rhythm: MotionRhythm,
        reduceMotion: Bool,
        windowCornerRadius: CGFloat = JadeWindowPortalGeometry.defaultWindowCornerRadius,
        onComplete: (@MainActor () -> Void)? = nil
    ) {
        let windowID = ObjectIdentifier(window)
        window.animationBehavior = .none
        boundSources[windowID] = source
        approvedFinalCloseWindowIDs.remove(windowID)

        guard let transformSpring = JadeMotion.makeCASpringAnimation(
            keyPath: "transform",
            spring: JadeMotion.portalOpenSpring,
            reduceMotion: reduceMotion,
            rhythm: rhythm
        ) else {
            cancelImmediate(for: window)
            presentSynchronously(window: window, activate: activate)
            onComplete?()
            return
        }

        // Spring Retargeting: if this window already has an active portal flight (e.g., mid-close),
        // reverse smoothly from the live GPU presentation pose with zero recreation.
        if let existing = activeFlights[windowID], let stageView = portalStageView(for: window) {
            stageView.wantsLayer = true
            guard let layer = stageView.layer else {
                cancelImmediate(for: window)
                presentSynchronously(window: window, activate: activate)
                onComplete?()
                return
            }

            let liveTransform = layer.presentation()?.transform ?? layer.transform
            let liveOpacity = layer.presentation()?.opacity ?? layer.opacity

            nextGeneration &+= 1
            let gen = nextGeneration
            existing.generation = gen
            existing.direction = .opening
            existing.activateOnArrival = activate
            existing.onFinalClose = nil
            existing.onDidReturnToSource = nil
            existing.onOpenComplete = onComplete
            existing.chromeRevealTask?.cancel()
            existing.chromeRevealTask = nil
            existing.completionTask?.cancel()
            setStandardWindowButtonsAlpha(0.0, for: window)

            window.ignoresMouseEvents = existing.savedStyle.ignoresMouseEvents
            if activate {
                NSApp?.activate()
                window.makeKeyAndOrderFront(nil)
            } else {
                window.orderFrontRegardless()
            }

            if let bridge = existing.bridgePanel {
                if let liveBridgePose = bridge.livePresentationPose(),
                   let screenFrame = JadeWindowPortalGeometry.resolveDisplayFrame(
                       targetFrame: window.frame,
                       screens: NSScreen.screens.map(\.frame)
                   ),
                   let validatedSource = JadeWindowPortalGeometry.validateSourceRect(
                       source.resolveScreenRect(),
                       targetFrame: window.frame,
                       screenFrame: screenFrame
                   ) {
                    bridge.launchOpen(
                        screenFrame: screenFrame,
                        sourceRect: validatedSource,
                        targetFrame: window.frame,
                        sourceCornerRadius: source.cornerRadius,
                        targetCornerRadius: windowCornerRadius,
                        thumbnail: source.thumbnail,
                        prefersObsidianCapsule: source.prefersObsidianCapsule,
                        isDark: Self.isDarkAppearance(for: window),
                        rhythm: rhythm,
                        fromLivePose: liveBridgePose
                    )
                } else {
                    releaseBridgePanel(bridge)
                    existing.bridgePanel = nil
                }
            }

            let settleMs = applyOpenAnimations(
                on: layer,
                fromTransform: liveTransform,
                fromOpacity: liveOpacity,
                toCornerRadius: windowCornerRadius,
                transformSpring: transformSpring,
                rhythm: rhythm,
                hasBridge: existing.bridgePanel != nil
            )
            JadeTransitionActivity.shared.markTransition(duration: TimeInterval(settleMs) / 1000.0)
            existing.chromeRevealTask = scheduleChromeReveal(
                windowID: windowID,
                generation: gen,
                rhythm: rhythm
            )
            existing.completionTask = scheduleCompletion(
                windowID: windowID,
                generation: gen,
                delayMs: settleMs
            )
            return
        }

        guard let stageView = portalStageView(for: window) else {
            presentSynchronously(window: window, activate: activate)
            onComplete?()
            return
        }

        let screenFrames = NSScreen.screens.map(\.frame)
        guard let screenFrame = JadeWindowPortalGeometry.resolveDisplayFrame(
            targetFrame: window.frame,
            screens: screenFrames
        ) else {
            presentSynchronously(window: window, activate: activate)
            onComplete?()
            return
        }

        let targetFrame = window.frame
        if let contentView = window.contentView,
           stageView !== contentView,
           stageView.bounds.size != contentView.bounds.size {
            stageView.frame = contentView.bounds
        }
        // Commit any pending initial SwiftUI/AppKit layout BEFORE starting the CoreAnimation spring
        // clock so cold windows (first Settings/Asset open) animate cleanly from Frame 0 instead of
        // burning the first 40–80 ms of the spring inside initial layout.
        if stageView.needsLayout || window.contentView?.needsLayout == true {
            window.layoutIfNeeded()
        }

        let validatedSource = JadeWindowPortalGeometry.validateSourceRect(
            source.resolveScreenRect(),
            targetFrame: targetFrame,
            screenFrame: screenFrame
        )
        let stageBounds = stageView.bounds.width > 0 && stageView.bounds.height > 0
            ? stageView.bounds
            : CGRect(origin: .zero, size: targetFrame.size)
        let spec = JadeWindowPortalGeometry.directPortalSpec(
            sourceRect: validatedSource,
            targetFrame: targetFrame,
            contentBounds: stageBounds,
            isFlipped: stageView.isFlipped,
            sourceCornerRadius: source.cornerRadius,
            targetCornerRadius: windowCornerRadius
        )

        stageView.wantsLayer = true
        guard let layer = stageView.layer else {
            presentSynchronously(window: window, activate: activate)
            onComplete?()
            return
        }

        // Reuse any portal-ready style parked at the end of a previous animated close so repeated
        // close -> open cycles never ping-pong `isOpaque` / `backgroundColor` / `hasShadow` while hidden.
        let savedStyle = parkedWindowStyles.removeValue(forKey: windowID) ?? SavedWindowStyle(
            window: window,
            hasShadow: window.hasShadow,
            isOpaque: window.isOpaque,
            backgroundColor: window.backgroundColor,
            ignoresMouseEvents: window.ignoresMouseEvents,
            masksToBounds: layer.masksToBounds,
            cornerRadius: layer.cornerRadius,
            allowsGroupOpacity: layer.allowsGroupOpacity
        )

        // Mark transition activity BEFORE ordering the window front so `.onAppear` / `.task` / warm-tab
        // prewarmers immediately observe `isTransitioning == true` and yield during the opening spring.
        let estimatedOpenDuration = max(0.18, JadeMotion.portalOpenSpring.duration * rhythm.durationScale * 1.42)
        JadeTransitionActivity.shared.markTransition(duration: estimatedOpenDuration)

        // Keep window background transparent & suppress detached rectangular window shadow during flight.
        if window.isOpaque { window.isOpaque = false }
        if window.backgroundColor != .clear { window.backgroundColor = .clear }
        if window.hasShadow { window.hasShadow = false }
        window.alphaValue = 1.0
        setStandardWindowButtonsAlpha(0.0, for: window)

        let fromTransform = JadeWindowPortalGeometry.anchoredTransform(
            spec: spec,
            layerBounds: stageBounds,
            layerAnchorPoint: layer.anchorPoint
        )

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if !layer.masksToBounds { layer.masksToBounds = true }
        if layer.cornerCurve != .continuous { layer.cornerCurve = .continuous }
        if abs(layer.cornerRadius - windowCornerRadius) > 0.05 { layer.cornerRadius = windowCornerRadius }
        // Avoid allocating a 15 MB per-frame full-window offscreen group-opacity FBO over 300+
        // sublayers and live Liquid Glass backdrop views during the ~100 ms cross-dissolve.
        if layer.allowsGroupOpacity { layer.allowsGroupOpacity = false }
        layer.transform = fromTransform
        layer.opacity = 0.0
        CATransaction.commit()

        if activate {
            NSApp?.activate()
            window.makeKeyAndOrderFront(nil)
        } else {
            window.orderFrontRegardless()
        }

        var bridgePanel: PortalFlightBridgePanel?
        if let validatedSource, !spec.isFallback, window.isVisible {
            let bridge = acquireBridgePanel()
            bridge.launchOpen(
                screenFrame: screenFrame,
                sourceRect: validatedSource,
                targetFrame: targetFrame,
                sourceCornerRadius: source.cornerRadius,
                targetCornerRadius: windowCornerRadius,
                thumbnail: source.thumbnail,
                prefersObsidianCapsule: source.prefersObsidianCapsule,
                isDark: Self.isDarkAppearance(for: window),
                rhythm: rhythm
            )
            bridgePanel = bridge
            source.onDidReturn?()
        }

        let settleMs = applyOpenAnimations(
            on: layer,
            fromTransform: fromTransform,
            fromOpacity: 0.0,
            toCornerRadius: windowCornerRadius,
            transformSpring: transformSpring,
            rhythm: rhythm,
            hasBridge: bridgePanel != nil
        )
        JadeTransitionActivity.shared.markTransition(duration: TimeInterval(settleMs) / 1000.0)

        nextGeneration &+= 1
        let gen = nextGeneration
        let flight = ActiveFlight(
            windowID: windowID,
            window: window,
            generation: gen,
            direction: .opening,
            activateOnArrival: activate,
            savedStyle: savedStyle,
            bridgePanel: bridgePanel,
            onOpenComplete: onComplete,
            onFinalClose: nil
        )
        flight.chromeRevealTask = scheduleChromeReveal(
            windowID: windowID,
            generation: gen,
            rhythm: rhythm
        )
        flight.completionTask = scheduleCompletion(
            windowID: windowID,
            generation: gen,
            delayMs: settleMs
        )
        activeFlights[windowID] = flight
    }

    // MARK: - Close Interception & Return Flight

    /// Call directly from `NSWindowDelegate.windowShouldClose(_:)`.
    /// Returns `true` when AppKit should close `window` immediately (already approved, Reduce Motion,
    /// `.reduced` rhythm, fullscreen, or attached sheet). Returns `false` when the coordinator intercepted
    /// the close and is flying the window back toward its dynamically re-queried source anchor.
    public func interceptClose(
        window: NSWindow,
        rhythm: MotionRhythm,
        reduceMotion: Bool,
        windowCornerRadius: CGFloat = JadeWindowPortalGeometry.defaultWindowCornerRadius,
        onFinalClose: @escaping @MainActor () -> Void
    ) -> Bool {
        let windowID = ObjectIdentifier(window)
        if approvedFinalCloseWindowIDs.remove(windowID) != nil {
            return true
        }

        guard (window.isVisible || activeFlights[windowID] != nil),
              window.attachedSheet == nil,
              !window.styleMask.contains(.fullScreen),
              let transformSpring = JadeMotion.makeCASpringAnimation(
                  keyPath: "transform",
                  spring: JadeMotion.portalCloseSpring,
                  reduceMotion: reduceMotion,
                  rhythm: rhythm
              ) else {
            cancelImmediate(for: window)
            return true
        }

        guard let stageView = portalStageView(for: window) else {
            cancelImmediate(for: window)
            return true
        }
        stageView.wantsLayer = true
        guard let layer = stageView.layer else {
            cancelImmediate(for: window)
            return true
        }

        let screenFrames = NSScreen.screens.map(\.frame)
        guard let screenFrame = JadeWindowPortalGeometry.resolveDisplayFrame(
            targetFrame: window.frame,
            screens: screenFrames
        ) else {
            cancelImmediate(for: window)
            return true
        }

        // Dynamic Anchor Re-Query at close time (handles scrolled cards, switched tabs, hidden windows, cross-display).
        let targetFrame = window.frame
        let source = boundSources[windowID]
        let validatedSource = JadeWindowPortalGeometry.validateSourceRect(
            source?.resolveScreenRect(),
            targetFrame: targetFrame,
            screenFrame: screenFrame
        )
        let stageBounds = stageView.bounds.width > 0 && stageView.bounds.height > 0
            ? stageView.bounds
            : CGRect(origin: .zero, size: targetFrame.size)
        let spec = JadeWindowPortalGeometry.directPortalSpec(
            sourceRect: validatedSource,
            targetFrame: targetFrame,
            contentBounds: stageBounds,
            isFlipped: stageView.isFlipped,
            sourceCornerRadius: source?.cornerRadius ?? 14,
            targetCornerRadius: windowCornerRadius
        )
        let toTransform = JadeWindowPortalGeometry.anchoredTransform(
            spec: spec,
            layerBounds: stageBounds,
            layerAnchorPoint: layer.anchorPoint
        )

        let logicalCloseDuration = JadeMotion.portalCloseSpring.duration * rhythm.durationScale
        let closeSettleDuration = min(transformSpring.settlingDuration, logicalCloseDuration * 1.48)

        // Case 1: Mid-flight retargeting (`Esc` / `⌘W` while opening) or idempotent re-close while closing.
        if let existing = activeFlights[windowID] {
            if existing.direction == .closing {
                return false
            }

            let liveTransform = layer.presentation()?.transform ?? layer.transform
            let liveOpacity = layer.presentation()?.opacity ?? layer.opacity

            nextGeneration &+= 1
            let gen = nextGeneration
            existing.generation = gen
            existing.direction = .closing
            existing.onOpenComplete = nil
            existing.onFinalClose = onFinalClose
            existing.onDidReturnToSource = (validatedSource != nil && !spec.isFallback) ? source?.onDidReturn : nil
            existing.chromeRevealTask?.cancel()
            existing.chromeRevealTask = nil
            existing.completionTask?.cancel()

            window.ignoresMouseEvents = true
            setStandardWindowButtonsAlpha(0.0, for: window)

            if let validatedSource, !spec.isFallback, window.isVisible {
                source?.onWillReturn?()
                let bridge = existing.bridgePanel ?? acquireBridgePanel()
                let liveBridgePose = bridge.livePresentationPose()
                bridge.launchClose(
                    screenFrame: screenFrame,
                    sourceRect: validatedSource,
                    targetFrame: targetFrame,
                    sourceCornerRadius: source?.cornerRadius ?? 14,
                    targetCornerRadius: windowCornerRadius,
                    thumbnail: source?.thumbnail,
                    prefersObsidianCapsule: source?.prefersObsidianCapsule ?? false,
                    isDark: Self.isDarkAppearance(for: window),
                    rhythm: rhythm,
                    settleDurationSeconds: closeSettleDuration,
                    fromLivePose: liveBridgePose
                )
                existing.bridgePanel = bridge
            } else {
                releaseBridgePanel(existing.bridgePanel)
                existing.bridgePanel = nil
            }

            let settleMs = applyCloseAnimations(
                on: layer,
                fromTransform: liveTransform,
                toTransform: toTransform,
                fromOpacity: liveOpacity,
                windowCornerRadius: windowCornerRadius,
                transformSpring: transformSpring,
                settleDuration: closeSettleDuration,
                hasBridge: existing.bridgePanel != nil
            )
            JadeTransitionActivity.shared.markTransition(duration: TimeInterval(settleMs) / 1000.0)
            existing.completionTask = scheduleCompletion(
                windowID: windowID,
                generation: gen,
                delayMs: settleMs
            )
            return false
        }

        // Case 2: Resting window -> suppress shadow and spring the entire hosted surface back on GPU.
        let savedStyle = parkedWindowStyles.removeValue(forKey: windowID) ?? SavedWindowStyle(
            window: window,
            hasShadow: window.hasShadow,
            isOpaque: window.isOpaque,
            backgroundColor: window.backgroundColor,
            ignoresMouseEvents: window.ignoresMouseEvents,
            masksToBounds: layer.masksToBounds,
            cornerRadius: layer.cornerRadius,
            allowsGroupOpacity: layer.allowsGroupOpacity
        )

        window.animationBehavior = .none
        window.ignoresMouseEvents = true
        if window.isOpaque { window.isOpaque = false }
        if window.backgroundColor != .clear { window.backgroundColor = .clear }
        if window.hasShadow { window.hasShadow = false }
        setStandardWindowButtonsAlpha(0.0, for: window)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if !layer.masksToBounds { layer.masksToBounds = true }
        if layer.cornerCurve != .continuous { layer.cornerCurve = .continuous }
        if abs(layer.cornerRadius - windowCornerRadius) > 0.05 { layer.cornerRadius = windowCornerRadius }
        if layer.allowsGroupOpacity { layer.allowsGroupOpacity = false }
        CATransaction.commit()

        var bridgePanel: PortalFlightBridgePanel?
        if let validatedSource, !spec.isFallback, window.isVisible {
            source?.onWillReturn?()
            let bridge = acquireBridgePanel()
            bridge.launchClose(
                screenFrame: screenFrame,
                sourceRect: validatedSource,
                targetFrame: targetFrame,
                sourceCornerRadius: source?.cornerRadius ?? 14,
                targetCornerRadius: windowCornerRadius,
                thumbnail: source?.thumbnail,
                prefersObsidianCapsule: source?.prefersObsidianCapsule ?? false,
                isDark: Self.isDarkAppearance(for: window),
                rhythm: rhythm,
                settleDurationSeconds: closeSettleDuration
            )
            bridgePanel = bridge
        }

        let settleMs = applyCloseAnimations(
            on: layer,
            fromTransform: CATransform3DIdentity,
            toTransform: toTransform,
            fromOpacity: 1.0,
            windowCornerRadius: windowCornerRadius,
            transformSpring: transformSpring,
            settleDuration: closeSettleDuration,
            hasBridge: bridgePanel != nil
        )
        JadeTransitionActivity.shared.markTransition(duration: TimeInterval(settleMs) / 1000.0)

        nextGeneration &+= 1
        let gen = nextGeneration
        let flight = ActiveFlight(
            windowID: windowID,
            window: window,
            generation: gen,
            direction: .closing,
            activateOnArrival: false,
            savedStyle: savedStyle,
            bridgePanel: bridgePanel,
            onOpenComplete: nil,
            onFinalClose: onFinalClose,
            onDidReturnToSource: bridgePanel != nil ? source?.onDidReturn : nil
        )
        flight.completionTask = scheduleCompletion(
            windowID: windowID,
            generation: gen,
            delayMs: settleMs
        )
        activeFlights[windowID] = flight
        return false
    }

    // MARK: - Immediate Teardown (Mist Privacy, Quit, Shutdown, Reduce Motion)

    /// Synchronously cancels any active portal flight for `window` and approves immediate close.
    public func cancelImmediate(for window: NSWindow, approveFinalClose: Bool = false) {
        let windowID = ObjectIdentifier(window)
        // When `completeFlight(.closing)` invokes `onFinalClose` -> `window.close()`, AppKit dispatches
        // `windowWillClose` synchronously while `approvedFinalCloseWindowIDs` contains `windowID`.
        // Keep the parked portal-ready style intact for that normal animated close landing.
        let isLandingApprovedAnimatedClose = !approveFinalClose && approvedFinalCloseWindowIDs.contains(windowID)
        if approveFinalClose {
            approvedFinalCloseWindowIDs.insert(windowID)
        }
        guard let flight = activeFlights.removeValue(forKey: windowID) else {
            if !isLandingApprovedAnimatedClose, let parked = parkedWindowStyles.removeValue(forKey: windowID) {
                restoreWindowAndLayer(style: parked, window: window)
            } else {
                window.alphaValue = 1.0
                if !isLandingApprovedAnimatedClose {
                    setStandardWindowButtonsAlpha(1.0, for: window)
                }
            }
            return
        }
        flight.chromeRevealTask?.cancel()
        flight.chromeRevealTask = nil
        flight.completionTask?.cancel()
        flight.completionTask = nil
        releaseBridgePanel(flight.bridgePanel, immediate: true)
        flight.bridgePanel = nil
        restoreWindowAndLayer(style: flight.savedStyle, window: window)
    }

    /// Synchronously cancels all active portal flights with zero lingering state.
    /// Invoked unconditionally on Mist Privacy activation, `⌘Q` quit, `shutDown()`, and `isolated deinit`.
    public func cancelAllImmediately() {
        let flights = Array(activeFlights.values)
        activeFlights.removeAll()
        let parked = Array(parkedWindowStyles.values)
        parkedWindowStyles.removeAll()
        approvedFinalCloseWindowIDs.removeAll()
        for flight in flights {
            flight.chromeRevealTask?.cancel()
            flight.chromeRevealTask = nil
            flight.completionTask?.cancel()
            flight.completionTask = nil
            releaseBridgePanel(flight.bridgePanel, immediate: true)
            flight.bridgePanel = nil
            if let window = flight.window {
                restoreWindowAndLayer(style: flight.savedStyle, window: window)
            }
        }
        for style in parked {
            if let window = style.window {
                restoreWindowAndLayer(style: style, window: window)
            }
        }
        reusableBridgePanel?.tearDownImmediately()
        JadeTransitionActivity.shared.clear()
    }

    // MARK: - CoreAnimation Builders & Completion

    private func applyOpenAnimations(
        on layer: CALayer,
        fromTransform: CATransform3D,
        fromOpacity: Float,
        toCornerRadius: CGFloat,
        transformSpring: CASpringAnimation,
        rhythm: MotionRhythm,
        hasBridge: Bool
    ) -> Int {
        let logicalDuration = JadeMotion.portalOpenSpring.duration * rhythm.durationScale
        let settleDuration = min(transformSpring.settlingDuration, logicalDuration * 1.38)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.removeAnimation(forKey: Self.transformAnimKey)
        layer.removeAnimation(forKey: Self.opacityAnimKey)
        layer.cornerRadius = toCornerRadius

        transformSpring.fromValue = NSValue(caTransform3D: fromTransform)
        transformSpring.toValue = NSValue(caTransform3D: CATransform3DIdentity)
        transformSpring.fillMode = .both
        transformSpring.isRemovedOnCompletion = false
        layer.transform = CATransform3DIdentity
        layer.add(transformSpring, forKey: Self.transformAnimKey)

        let opacityAnim = CABasicAnimation(keyPath: "opacity")
        opacityAnim.fromValue = fromOpacity
        opacityAnim.toValue = Float(1.0)
        opacityAnim.duration = max(0.09, logicalDuration * (hasBridge ? 0.44 : 0.34))
        if hasBridge && fromOpacity < 0.05 {
            opacityAnim.beginTime = CACurrentMediaTime() + max(0.02, logicalDuration * 0.07)
        }
        opacityAnim.timingFunction = CAMediaTimingFunction(name: .easeOut)
        opacityAnim.fillMode = .both
        opacityAnim.isRemovedOnCompletion = false
        layer.opacity = 1.0
        layer.add(opacityAnim, forKey: Self.opacityAnimKey)
        CATransaction.commit()

        return max(90, Int((settleDuration * 1000.0).rounded()) + 16)
    }

    private func applyCloseAnimations(
        on layer: CALayer,
        fromTransform: CATransform3D,
        toTransform: CATransform3D,
        fromOpacity: Float,
        windowCornerRadius: CGFloat,
        transformSpring: CASpringAnimation,
        settleDuration: TimeInterval,
        hasBridge: Bool
    ) -> Int {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.removeAnimation(forKey: Self.transformAnimKey)
        layer.removeAnimation(forKey: Self.opacityAnimKey)
        layer.cornerRadius = windowCornerRadius

        transformSpring.fromValue = NSValue(caTransform3D: fromTransform)
        transformSpring.toValue = NSValue(caTransform3D: toTransform)
        transformSpring.fillMode = .both
        transformSpring.isRemovedOnCompletion = false
        layer.transform = toTransform
        layer.add(transformSpring, forKey: Self.transformAnimKey)

        // Hold real live window UI opaque through the first half of the return flight so it never
        // appears to vanish halfway, then smoothly hand off to `PortalFlightBridgePanel` as it docks.
        let opacityAnim = CAKeyframeAnimation(keyPath: "opacity")
        let midOpacity = max(Float(0.0), fromOpacity * (hasBridge ? 0.88 : 0.82))
        opacityAnim.values = [fromOpacity, midOpacity, Float(0.0)]
        opacityAnim.keyTimes = [0.0, hasBridge ? 0.48 : 0.54, 1.0]
        opacityAnim.duration = max(0.14, settleDuration * (hasBridge ? 0.84 : 0.94))
        opacityAnim.timingFunctions = [
            CAMediaTimingFunction(name: .linear),
            CAMediaTimingFunction(controlPoints: 0.30, 0.0, 0.35, 1.0),
        ]
        opacityAnim.fillMode = .both
        opacityAnim.isRemovedOnCompletion = false
        layer.opacity = 0.0
        layer.add(opacityAnim, forKey: Self.opacityAnimKey)
        CATransaction.commit()

        return max(95, Int((settleDuration * 1000.0).rounded()) + 16)
    }

    private func scheduleCompletion(
        windowID: ObjectIdentifier,
        generation: UInt64,
        delayMs: Int
    ) -> Task<Void, Never> {
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(delayMs), tolerance: .milliseconds(6))
            guard !Task.isCancelled else { return }
            self?.completeFlight(windowID: windowID, generation: generation)
        }
    }

    private func scheduleChromeReveal(
        windowID: ObjectIdentifier,
        generation: UInt64,
        rhythm: MotionRhythm
    ) -> Task<Void, Never> {
        let logicalDuration = JadeMotion.portalOpenSpring.duration * rhythm.durationScale
        let delayMs = max(60, Int((logicalDuration * 0.52 * 1000.0).rounded()))
        return Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(delayMs), tolerance: .milliseconds(6))
            guard !Task.isCancelled,
                  let self,
                  let flight = self.activeFlights[windowID],
                  flight.generation == generation,
                  flight.direction == .opening,
                  let window = flight.window else {
                return
            }
            self.setStandardWindowButtonsAlpha(1.0, for: window, animatedDuration: 0.11)
        }
    }

    private func setStandardWindowButtonsAlpha(
        _ alpha: CGFloat,
        for window: NSWindow,
        animatedDuration: TimeInterval = 0
    ) {
        for kind in Self.standardWindowButtonKinds {
            guard let button = window.standardWindowButton(kind), !button.isHidden else { continue }
            if animatedDuration > 0, let buttonLayer = button.layer {
                let fromOpacity = buttonLayer.presentation()?.opacity ?? Float(button.alphaValue)
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                buttonLayer.removeAnimation(forKey: Self.chromeOpacityAnimKey)
                let anim = CABasicAnimation(keyPath: "opacity")
                anim.fromValue = fromOpacity
                anim.toValue = Float(alpha)
                anim.duration = animatedDuration
                anim.timingFunction = CAMediaTimingFunction(name: .easeOut)
                button.alphaValue = alpha
                buttonLayer.add(anim, forKey: Self.chromeOpacityAnimKey)
                CATransaction.commit()
            } else {
                button.layer?.removeAnimation(forKey: Self.chromeOpacityAnimKey)
                button.alphaValue = alpha
            }
        }
    }

    private func completeFlight(windowID: ObjectIdentifier, generation: UInt64) {
        guard let flight = activeFlights[windowID], flight.generation == generation else { return }
        flight.chromeRevealTask?.cancel()
        flight.chromeRevealTask = nil
        flight.completionTask?.cancel()
        flight.completionTask = nil
        activeFlights.removeValue(forKey: windowID)
        releaseBridgePanel(flight.bridgePanel)
        flight.bridgePanel = nil

        switch flight.direction {
        case .opening:
            if let window = flight.window {
                restoreWindowAndLayer(style: flight.savedStyle, window: window)
                // Only re-assert key focus if the app is still active, the window is visible,
                // and it is not already key (avoids redundant focus churn on arrival).
                if flight.activateOnArrival, NSApp?.isActive == true, window.isVisible, !window.isKeyWindow {
                    window.makeKeyAndOrderFront(nil)
                }
            }
            flight.onOpenComplete?()

        case .closing:
            if let window = flight.window {
                // Park the closed reusable window with `layer.opacity = 0` and its non-opaque flight surface
                // intact instead of flipping `isOpaque = true` / `backgroundColor` / `layer.opacity = 1` on an
                // ordered-out window (which previously forced a 50–68 ms 300-layer BGRX backing-store rebuild on
                // every close AND another 30–98 ms BGRA rebuild on the next open).
                parkClosedWindowAndLayer(style: flight.savedStyle, window: window, windowID: windowID)
            }
            approvedFinalCloseWindowIDs.insert(windowID)
            flight.onFinalClose?()
            // Ensure hidden even if caller's `onFinalClose` did not invoke `window.close()`.
            if let window = flight.window, window.isVisible {
                window.orderOut(nil)
            }
            // Clear approval immediately after synchronous close so reused windows aren't stuck bypassed.
            approvedFinalCloseWindowIDs.remove(windowID)
            flight.onDidReturnToSource?()
        }
    }

    private func parkClosedWindowAndLayer(style: SavedWindowStyle, window: NSWindow, windowID: ObjectIdentifier) {
        if let layer = portalStageView(for: window)?.layer {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer.removeAnimation(forKey: Self.transformAnimKey)
            layer.removeAnimation(forKey: Self.opacityAnimKey)
            layer.transform = CATransform3DIdentity
            layer.opacity = 0.0
            CATransaction.commit()
        }
        window.alphaValue = 1.0
        window.ignoresMouseEvents = style.ignoresMouseEvents
        setStandardWindowButtonsAlpha(0.0, for: window)
        parkedWindowStyles[windowID] = style
    }

    private func restoreWindowAndLayer(style: SavedWindowStyle, window: NSWindow) {
        if let layer = portalStageView(for: window)?.layer {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer.removeAnimation(forKey: Self.transformAnimKey)
            layer.removeAnimation(forKey: Self.opacityAnimKey)
            layer.transform = CATransform3DIdentity
            layer.opacity = 1.0
            if layer.masksToBounds != style.masksToBounds {
                layer.masksToBounds = style.masksToBounds
            }
            if abs(layer.cornerRadius - style.cornerRadius) > 0.05 {
                layer.cornerRadius = style.cornerRadius
            }
            if layer.allowsGroupOpacity != style.allowsGroupOpacity {
                layer.allowsGroupOpacity = style.allowsGroupOpacity
            }
            CATransaction.commit()
        }
        if window.isOpaque != style.isOpaque {
            window.isOpaque = style.isOpaque
        }
        if window.backgroundColor != style.backgroundColor {
            window.backgroundColor = style.backgroundColor
        }
        if window.hasShadow != style.hasShadow {
            window.hasShadow = style.hasShadow
        }
        window.alphaValue = 1.0
        window.ignoresMouseEvents = style.ignoresMouseEvents
        setStandardWindowButtonsAlpha(1.0, for: window)
    }

    private func presentSynchronously(window: NSWindow, activate: Bool) {
        let windowID = ObjectIdentifier(window)
        if let parked = parkedWindowStyles.removeValue(forKey: windowID) {
            restoreWindowAndLayer(style: parked, window: window)
        }
        window.alphaValue = 1.0
        setStandardWindowButtonsAlpha(1.0, for: window)
        if activate {
            NSApp?.activate()
            window.makeKeyAndOrderFront(nil)
        } else {
            window.orderFrontRegardless()
        }
    }
}
