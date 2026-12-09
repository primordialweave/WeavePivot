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
    private static let cornerRadiusAnimKey = "weave.portal.cornerRadius"

    private final class ActiveFlight {
        let windowID: ObjectIdentifier
        weak var window: NSWindow?
        var generation: UInt64
        var direction: FlightDirection
        var activateOnArrival: Bool
        let savedHasShadow: Bool
        let savedIsOpaque: Bool
        let savedBackgroundColor: NSColor?
        let savedIgnoresMouseEvents: Bool
        let savedMasksToBounds: Bool
        let savedCornerRadius: CGFloat
        var bridgePanel: PortalFlightBridgePanel?
        var onOpenComplete: (@MainActor () -> Void)?
        var onFinalClose: (@MainActor () -> Void)?
        var completionTask: Task<Void, Never>?

        init(
            windowID: ObjectIdentifier,
            window: NSWindow,
            generation: UInt64,
            direction: FlightDirection,
            activateOnArrival: Bool,
            savedHasShadow: Bool,
            savedIsOpaque: Bool,
            savedBackgroundColor: NSColor?,
            savedIgnoresMouseEvents: Bool,
            savedMasksToBounds: Bool,
            savedCornerRadius: CGFloat,
            bridgePanel: PortalFlightBridgePanel?,
            onOpenComplete: (@MainActor () -> Void)?,
            onFinalClose: (@MainActor () -> Void)?
        ) {
            self.windowID = windowID
            self.window = window
            self.generation = generation
            self.direction = direction
            self.activateOnArrival = activateOnArrival
            self.savedHasShadow = savedHasShadow
            self.savedIsOpaque = savedIsOpaque
            self.savedBackgroundColor = savedBackgroundColor
            self.savedIgnoresMouseEvents = savedIgnoresMouseEvents
            self.savedMasksToBounds = savedMasksToBounds
            self.savedCornerRadius = savedCornerRadius
            self.bridgePanel = bridgePanel
            self.onOpenComplete = onOpenComplete
            self.onFinalClose = onFinalClose
        }
    }

    private var activeFlights: [ObjectIdentifier: ActiveFlight] = [:]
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

    private func releaseBridgePanel(_ panel: PortalFlightBridgePanel?) {
        guard let panel else { return }
        panel.tearDownImmediately()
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

    /// Cancels any active flight and releases source binding after a window has closed.
    public func forget(window: NSWindow) {
        cancelImmediate(for: window)
        let id = ObjectIdentifier(window)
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
            let liveRadius = layer.presentation()?.cornerRadius ?? layer.cornerRadius

            nextGeneration &+= 1
            let gen = nextGeneration
            existing.generation = gen
            existing.direction = .opening
            existing.activateOnArrival = activate
            existing.onFinalClose = nil
            existing.onOpenComplete = onComplete
            existing.completionTask?.cancel()

            window.ignoresMouseEvents = existing.savedIgnoresMouseEvents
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
                fromCornerRadius: liveRadius,
                toCornerRadius: windowCornerRadius,
                transformSpring: transformSpring,
                rhythm: rhythm,
                hasBridge: existing.bridgePanel != nil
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

        let savedHasShadow = window.hasShadow
        let savedIsOpaque = window.isOpaque
        let savedBackgroundColor = window.backgroundColor
        let savedIgnoresMouse = window.ignoresMouseEvents
        let savedMasksToBounds = layer.masksToBounds
        let savedCornerRadius = layer.cornerRadius

        // Keep window background transparent & suppress detached rectangular window shadow during flight.
        if window.isOpaque { window.isOpaque = false }
        if window.backgroundColor != .clear { window.backgroundColor = .clear }
        if window.hasShadow { window.hasShadow = false }
        window.alphaValue = 1.0
        setStandardButtonsAlpha(0.0, on: window)

        let fromTransform = JadeWindowPortalGeometry.anchoredTransform(
            spec: spec,
            layerBounds: stageBounds,
            layerAnchorPoint: layer.anchorPoint
        )

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.masksToBounds = true
        layer.cornerCurve = .continuous
        layer.cornerRadius = spec.cornerRadius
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
                isDark: Self.isDarkAppearance(for: window),
                rhythm: rhythm
            )
            bridgePanel = bridge
        }

        let settleMs = applyOpenAnimations(
            on: layer,
            fromTransform: fromTransform,
            fromOpacity: 0.0,
            fromCornerRadius: spec.cornerRadius,
            toCornerRadius: windowCornerRadius,
            transformSpring: transformSpring,
            rhythm: rhythm,
            hasBridge: bridgePanel != nil
        )

        nextGeneration &+= 1
        let gen = nextGeneration
        let flight = ActiveFlight(
            windowID: windowID,
            window: window,
            generation: gen,
            direction: .opening,
            activateOnArrival: activate,
            savedHasShadow: savedHasShadow,
            savedIsOpaque: savedIsOpaque,
            savedBackgroundColor: savedBackgroundColor,
            savedIgnoresMouseEvents: savedIgnoresMouse,
            savedMasksToBounds: savedMasksToBounds,
            savedCornerRadius: savedCornerRadius,
            bridgePanel: bridgePanel,
            onOpenComplete: onComplete,
            onFinalClose: nil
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

        guard window.attachedSheet == nil,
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

        // Case 1: Mid-flight retargeting (`Esc` / `⌘W` while opening) or idempotent re-close while closing.
        if let existing = activeFlights[windowID] {
            if existing.direction == .closing {
                return false
            }

            let liveTransform = layer.presentation()?.transform ?? layer.transform
            let liveOpacity = layer.presentation()?.opacity ?? layer.opacity
            let liveRadius = layer.presentation()?.cornerRadius ?? layer.cornerRadius

            nextGeneration &+= 1
            let gen = nextGeneration
            existing.generation = gen
            existing.direction = .closing
            existing.onOpenComplete = nil
            existing.onFinalClose = onFinalClose
            existing.completionTask?.cancel()

            window.ignoresMouseEvents = true
            setStandardButtonsAlpha(0.0, on: window)

            if let validatedSource, !spec.isFallback, window.isVisible {
                let bridge = existing.bridgePanel ?? acquireBridgePanel()
                let liveBridgePose = bridge.livePresentationPose()
                bridge.launchClose(
                    screenFrame: screenFrame,
                    sourceRect: validatedSource,
                    targetFrame: targetFrame,
                    sourceCornerRadius: source?.cornerRadius ?? 14,
                    targetCornerRadius: windowCornerRadius,
                    thumbnail: source?.thumbnail,
                    isDark: Self.isDarkAppearance(for: window),
                    rhythm: rhythm,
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
                fromCornerRadius: liveRadius,
                toCornerRadius: spec.cornerRadius,
                transformSpring: transformSpring,
                rhythm: rhythm,
                hasBridge: existing.bridgePanel != nil
            )
            existing.completionTask = scheduleCompletion(
                windowID: windowID,
                generation: gen,
                delayMs: settleMs
            )
            return false
        }

        // Case 2: Resting open window -> suppress shadow/traffic lights & spring back on GPU (0 ms snapshot).
        let savedHasShadow = window.hasShadow
        let savedIsOpaque = window.isOpaque
        let savedBackgroundColor = window.backgroundColor
        let savedIgnoresMouse = window.ignoresMouseEvents
        let savedMasksToBounds = layer.masksToBounds
        let savedCornerRadius = layer.cornerRadius

        window.animationBehavior = .none
        window.ignoresMouseEvents = true
        if window.isOpaque { window.isOpaque = false }
        if window.backgroundColor != .clear { window.backgroundColor = .clear }
        if window.hasShadow { window.hasShadow = false }
        setStandardButtonsAlpha(0.0, on: window)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.masksToBounds = true
        layer.cornerCurve = .continuous
        CATransaction.commit()

        var bridgePanel: PortalFlightBridgePanel?
        if let validatedSource, !spec.isFallback, window.isVisible {
            let bridge = acquireBridgePanel()
            bridge.launchClose(
                screenFrame: screenFrame,
                sourceRect: validatedSource,
                targetFrame: targetFrame,
                sourceCornerRadius: source?.cornerRadius ?? 14,
                targetCornerRadius: windowCornerRadius,
                thumbnail: source?.thumbnail,
                isDark: Self.isDarkAppearance(for: window),
                rhythm: rhythm
            )
            bridgePanel = bridge
        }

        let settleMs = applyCloseAnimations(
            on: layer,
            fromTransform: CATransform3DIdentity,
            toTransform: toTransform,
            fromOpacity: 1.0,
            fromCornerRadius: windowCornerRadius,
            toCornerRadius: spec.cornerRadius,
            transformSpring: transformSpring,
            rhythm: rhythm,
            hasBridge: bridgePanel != nil
        )

        nextGeneration &+= 1
        let gen = nextGeneration
        let flight = ActiveFlight(
            windowID: windowID,
            window: window,
            generation: gen,
            direction: .closing,
            activateOnArrival: false,
            savedHasShadow: savedHasShadow,
            savedIsOpaque: savedIsOpaque,
            savedBackgroundColor: savedBackgroundColor,
            savedIgnoresMouseEvents: savedIgnoresMouse,
            savedMasksToBounds: savedMasksToBounds,
            savedCornerRadius: savedCornerRadius,
            bridgePanel: bridgePanel,
            onOpenComplete: nil,
            onFinalClose: onFinalClose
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
        if approveFinalClose {
            approvedFinalCloseWindowIDs.insert(windowID)
        }
        guard let flight = activeFlights.removeValue(forKey: windowID) else {
            window.alphaValue = 1.0
            setStandardButtonsAlpha(1.0, on: window)
            return
        }
        flight.completionTask?.cancel()
        flight.completionTask = nil
        releaseBridgePanel(flight.bridgePanel)
        flight.bridgePanel = nil
        restoreWindowAndLayer(flight: flight, window: window)
    }

    /// Synchronously cancels all active portal flights with zero lingering state.
    /// Invoked unconditionally on Mist Privacy activation, `⌘Q` quit, `shutDown()`, and `isolated deinit`.
    public func cancelAllImmediately() {
        let flights = Array(activeFlights.values)
        activeFlights.removeAll()
        approvedFinalCloseWindowIDs.removeAll()
        for flight in flights {
            flight.completionTask?.cancel()
            flight.completionTask = nil
            releaseBridgePanel(flight.bridgePanel)
            flight.bridgePanel = nil
            if let window = flight.window {
                restoreWindowAndLayer(flight: flight, window: window)
            }
        }
        reusableBridgePanel?.tearDownImmediately()
    }

    // MARK: - CoreAnimation Builders & Completion

    private func applyOpenAnimations(
        on layer: CALayer,
        fromTransform: CATransform3D,
        fromOpacity: Float,
        fromCornerRadius: CGFloat,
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
        layer.removeAnimation(forKey: Self.cornerRadiusAnimKey)

        transformSpring.fromValue = NSValue(caTransform3D: fromTransform)
        transformSpring.toValue = NSValue(caTransform3D: CATransform3DIdentity)
        transformSpring.fillMode = .both
        transformSpring.isRemovedOnCompletion = false
        layer.transform = CATransform3DIdentity
        layer.add(transformSpring, forKey: Self.transformAnimKey)

        let opacityAnim = CABasicAnimation(keyPath: "opacity")
        opacityAnim.fromValue = fromOpacity
        opacityAnim.toValue = Float(1.0)
        opacityAnim.duration = max(0.08, logicalDuration * (hasBridge ? 0.36 : 0.30))
        if hasBridge && fromOpacity < 0.05 {
            opacityAnim.beginTime = CACurrentMediaTime() + max(0.02, logicalDuration * 0.08)
        }
        opacityAnim.timingFunction = CAMediaTimingFunction(name: .easeOut)
        opacityAnim.fillMode = .both
        opacityAnim.isRemovedOnCompletion = false
        layer.opacity = 1.0
        layer.add(opacityAnim, forKey: Self.opacityAnimKey)

        if abs(fromCornerRadius - toCornerRadius) > 0.5,
           let radiusSpring = JadeMotion.makeCASpringAnimation(
               keyPath: "cornerRadius",
               spring: JadeMotion.portalOpenSpring,
               reduceMotion: false,
               rhythm: rhythm
           ) {
            radiusSpring.fromValue = fromCornerRadius
            radiusSpring.toValue = toCornerRadius
            radiusSpring.fillMode = .both
            radiusSpring.isRemovedOnCompletion = false
            layer.cornerRadius = toCornerRadius
            layer.add(radiusSpring, forKey: Self.cornerRadiusAnimKey)
        } else {
            layer.cornerRadius = toCornerRadius
        }
        CATransaction.commit()

        return max(90, Int((settleDuration * 1000.0).rounded()) + 16)
    }

    private func applyCloseAnimations(
        on layer: CALayer,
        fromTransform: CATransform3D,
        toTransform: CATransform3D,
        fromOpacity: Float,
        fromCornerRadius: CGFloat,
        toCornerRadius: CGFloat,
        transformSpring: CASpringAnimation,
        rhythm: MotionRhythm,
        hasBridge: Bool
    ) -> Int {
        let logicalDuration = JadeMotion.portalCloseSpring.duration * rhythm.durationScale
        let settleDuration = min(transformSpring.settlingDuration, logicalDuration * 1.18)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.removeAnimation(forKey: Self.transformAnimKey)
        layer.removeAnimation(forKey: Self.opacityAnimKey)
        layer.removeAnimation(forKey: Self.cornerRadiusAnimKey)

        transformSpring.fromValue = NSValue(caTransform3D: fromTransform)
        transformSpring.toValue = NSValue(caTransform3D: toTransform)
        transformSpring.fillMode = .both
        transformSpring.isRemovedOnCompletion = false
        layer.transform = toTransform
        layer.add(transformSpring, forKey: Self.transformAnimKey)

        let opacityAnim = CABasicAnimation(keyPath: "opacity")
        opacityAnim.fromValue = fromOpacity
        opacityAnim.toValue = Float(0.0)
        opacityAnim.duration = max(0.08, logicalDuration * (hasBridge ? 0.54 : 0.78))
        opacityAnim.timingFunction = CAMediaTimingFunction(controlPoints: 0.25, 0.0, 0.35, 1.0)
        opacityAnim.fillMode = .both
        opacityAnim.isRemovedOnCompletion = false
        layer.opacity = 0.0
        layer.add(opacityAnim, forKey: Self.opacityAnimKey)

        if abs(fromCornerRadius - toCornerRadius) > 0.5,
           let radiusSpring = JadeMotion.makeCASpringAnimation(
               keyPath: "cornerRadius",
               spring: JadeMotion.portalCloseSpring,
               reduceMotion: false,
               rhythm: rhythm
           ) {
            radiusSpring.fromValue = fromCornerRadius
            radiusSpring.toValue = toCornerRadius
            radiusSpring.fillMode = .both
            radiusSpring.isRemovedOnCompletion = false
            layer.cornerRadius = toCornerRadius
            layer.add(radiusSpring, forKey: Self.cornerRadiusAnimKey)
        }
        CATransaction.commit()

        return max(85, Int((settleDuration * 1000.0).rounded()) + 14)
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

    private func completeFlight(windowID: ObjectIdentifier, generation: UInt64) {
        guard let flight = activeFlights[windowID], flight.generation == generation else { return }
        flight.completionTask?.cancel()
        flight.completionTask = nil
        activeFlights.removeValue(forKey: windowID)
        releaseBridgePanel(flight.bridgePanel)
        flight.bridgePanel = nil

        switch flight.direction {
        case .opening:
            if let window = flight.window {
                restoreWindowAndLayer(flight: flight, window: window)
                // Only re-assert key focus if the app is still active and the window is still visible —
                // prevents stealing focus back from another app if the user switched away mid-flight.
                if flight.activateOnArrival, NSApp?.isActive == true, window.isVisible {
                    window.makeKeyAndOrderFront(nil)
                }
            }
            flight.onOpenComplete?()

        case .closing:
            if let window = flight.window {
                window.orderOut(nil)
                restoreWindowAndLayer(flight: flight, window: window)
            }
            approvedFinalCloseWindowIDs.insert(windowID)
            flight.onFinalClose?()
            // Clear approval immediately after synchronous close so reused windows aren't stuck bypassed.
            approvedFinalCloseWindowIDs.remove(windowID)
        }
    }

    private func restoreWindowAndLayer(flight: ActiveFlight, window: NSWindow) {
        if let layer = portalStageView(for: window)?.layer {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer.removeAnimation(forKey: Self.transformAnimKey)
            layer.removeAnimation(forKey: Self.opacityAnimKey)
            layer.removeAnimation(forKey: Self.cornerRadiusAnimKey)
            layer.transform = CATransform3DIdentity
            layer.opacity = 1.0
            layer.masksToBounds = flight.savedMasksToBounds
            layer.cornerRadius = flight.savedCornerRadius
            CATransaction.commit()
        }
        if window.isOpaque != flight.savedIsOpaque {
            window.isOpaque = flight.savedIsOpaque
        }
        if window.backgroundColor != flight.savedBackgroundColor {
            window.backgroundColor = flight.savedBackgroundColor
        }
        if window.hasShadow != flight.savedHasShadow {
            window.hasShadow = flight.savedHasShadow
        }
        window.alphaValue = 1.0
        window.ignoresMouseEvents = flight.savedIgnoresMouseEvents
        setStandardButtonsAlpha(1.0, on: window)
    }

    private func setStandardButtonsAlpha(_ alpha: CGFloat, on window: NSWindow) {
        window.standardWindowButton(.closeButton)?.alphaValue = alpha
        window.standardWindowButton(.miniaturizeButton)?.alphaValue = alpha
        window.standardWindowButton(.zoomButton)?.alphaValue = alpha
    }

    private func presentSynchronously(window: NSWindow, activate: Bool) {
        window.alphaValue = 1.0
        setStandardButtonsAlpha(1.0, on: window)
        if activate {
            NSApp?.activate()
            window.makeKeyAndOrderFront(nil)
        } else {
            window.orderFrontRegardless()
        }
    }
}
