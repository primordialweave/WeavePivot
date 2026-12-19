import AppKit
import QuartzCore
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

extension JadeWarmTabDeckView {
    // MARK: - Private Pure-GPU CoreAnimation & Memory Management Helpers

    func scheduleSettledCursorRectInvalidation(motionDisabled: Bool) {
        deferredCursorRectRefreshTask?.cancel()
        if motionDisabled {
            deferredCursorRectRefreshTask = Task { @MainActor [weak self] in
                await Task.yield()
                guard !Task.isCancelled, let self else { return }
                self.deferredCursorRectRefreshTask = nil
                guard let hostWindow = self.window, hostWindow.isVisible else { return }
                hostWindow.invalidateCursorRects(for: self)
            }
            return
        }
        deferredCursorRectRefreshTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(230), tolerance: .milliseconds(30))
            guard !Task.isCancelled, let self else { return }
            self.deferredCursorRectRefreshTask = nil
            guard let hostWindow = self.window, hostWindow.isVisible else { return }
            hostWindow.invalidateCursorRects(for: self)
        }
    }

    func flushPendingHiddenWindowRefreshIfNeeded() {
        hiddenWindowRefreshTask?.cancel()
        hiddenWindowRefreshTask = nil
        guard let pending = pendingHiddenWindowRefresh else { return }
        pendingHiddenWindowRefresh = nil
        pending()
    }

    func scheduleHiddenWindowRefreshAfterTransition() {
        hiddenWindowRefreshTask?.cancel()
        hiddenWindowRefreshTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(1000), tolerance: .milliseconds(100))
            while !Task.isCancelled &&
                (JadeTransitionActivity.shared.isTransitioning
                 || !JadeTransitionActivity.shared.hasBeenQuiet(for: 1.2)) {
                try? await Task.sleep(for: .milliseconds(150), tolerance: .milliseconds(30))
            }
            guard !Task.isCancelled, let self else { return }
            self.flushPendingHiddenWindowRefreshIfNeeded()
        }
    }

    func scheduleAlternateSignatureSlotIdleEviction() {
        alternateSlotEvictionTask?.cancel()
        alternateSlotEvictionTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(12), tolerance: .milliseconds(500))
            guard !Task.isCancelled, let self else { return }
            while !Task.isCancelled && JadeTransitionActivity.shared.isTransitioning {
                try? await Task.sleep(for: .milliseconds(150), tolerance: .milliseconds(30))
            }
            guard !Task.isCancelled else { return }
            self.tearDownAlternateSignatureSlot()
        }
    }

    func scheduleIdleAlternateTwinPrewarmIfNeeded(
        activeKey: Key,
        twinSignature: String?,
        twinToken: InvalidationToken?,
        twinBuilder: (@MainActor (Key) -> PageContent)?
    ) {
        alternateTwinPrewarmTask?.cancel()
        alternateTwinPrewarmTask = nil
        guard let twinSignature, let twinToken, let twinBuilder, window?.isVisible == true else { return }
        if let existingAlt = alternateSignatureSlot,
           existingAlt.slot.key == activeKey,
           existingAlt.signature == twinSignature,
           existingAlt.slot.lastToken == twinToken {
            return
        }
        let expectedCurrentSig = lastEvictionSignature
        alternateTwinPrewarmTask = Task { @MainActor [weak self] in
            // Wait for genuine user idle (> 2.2 s of continuous quiet) so background twin construction
            // NEVER overlaps with tab-switching, floating overlays, Grid <-> List morphs, or Window Portal cycles.
            try? await Task.sleep(for: .milliseconds(1800), tolerance: .milliseconds(150))
            guard !Task.isCancelled, let self else { return }
            while !Task.isCancelled &&
                (JadeScrollActivity.shared.isScrolling
                 || JadeTransitionActivity.shared.isTransitioning
                 || !JadeTransitionActivity.shared.hasBeenQuiet(for: 2.2)) {
                try? await Task.sleep(for: .milliseconds(180), tolerance: .milliseconds(35))
            }
            guard !Task.isCancelled,
                  self.window?.isVisible == true,
                  self.currentKey == activeKey,
                  self.lastEvictionSignature == expectedCurrentSig,
                  self.bounds.width > 1,
                  self.bounds.height > 1 else {
                return
            }
            if let existingAlt = self.alternateSignatureSlot,
               existingAlt.slot.key == activeKey,
               existingAlt.signature == twinSignature,
               existingAlt.slot.lastToken == twinToken {
                return
            }
            self.tearDownAlternateSignatureSlot()
            let parkedFrame = CGRect(origin: Self.parkedHiddenOrigin, size: self.bounds.size)
            let stageView = JadeWarmTabSlotStageView(frame: parkedFrame)
            stageView.wantsLayer = true
            stageView.autoresizingMask = []
            stageView.appearance = Self.resolvedNSAppearance(from: twinSignature)

            let activity = JadeWarmTabSlotActivity(isActive: false)
            var tx = Transaction()
            tx.disablesAnimations = true
            tx.animation = nil
            let hostingView: JadeFirstMouseHostingView<JadeWarmTabSlotWrapper<PageContent>> = withTransaction(tx) {
                JadeFirstMouseHostingView(
                    rootView: JadeWarmTabSlotWrapper(
                        activity: activity,
                        content: twinBuilder(activeKey)
                    )
                )
            }
            hostingView.sizingOptions = []
            hostingView.frame = stageView.bounds
            hostingView.autoresizingMask = [.width, .height]
            stageView.addSubview(hostingView)
            if let firstSubview = self.subviews.first {
                self.addSubview(stageView, positioned: .below, relativeTo: firstSubview)
            } else {
                self.addSubview(stageView)
            }
            stageView.layer?.masksToBounds = false
            stageView.layer?.opacity = 0.0
            stageView.layer?.zPosition = -1.0
            stageView.layoutSubtreeIfNeeded()

            let created = PageSlot(
                key: activeKey,
                stageView: stageView,
                activity: activity,
                hostingView: hostingView,
                token: twinToken,
                isRestingHidden: true,
                hasBeenVisiblyShown: true
            )
            self.alternateSignatureSlot = (signature: twinSignature, slot: created)
            self.scheduleAlternateSignatureSlotIdleEviction()
        }
    }

    func tearDownAlternateSignatureSlot() {
        alternateTwinPrewarmTask?.cancel()
        alternateTwinPrewarmTask = nil
        alternateSlotEvictionTask?.cancel()
        alternateSlotEvictionTask = nil
        guard let alt = alternateSignatureSlot else { return }
        alternateSignatureSlot = nil
        alt.slot.activity.setActive(false)
        alt.slot.hideTask?.cancel()
        alt.slot.hideTask = nil
        alt.slot.stageView.layer?.removeAllAnimations()
        alt.slot.stageView.removeFromSuperview()
    }

    func tearDownWindowObserver() {
        idleEvictionTask?.cancel()
        idleEvictionTask = nil
        hiddenWindowRefreshTask?.cancel()
        hiddenWindowRefreshTask = nil
        if let observer = windowCloseObserver {
            NotificationCenter.default.removeObserver(observer)
            windowCloseObserver = nil
        }
        if let observer = windowOcclusionObserver {
            NotificationCenter.default.removeObserver(observer)
            windowOcclusionObserver = nil
        }
    }

    func scheduleIdleMemoryEviction() {
        idleEvictionTask?.cancel()
        // Wait 3s after window close so immediate re-open keeps warm tabs, then evict inactive slots
        // to reclaim WindowServer IOSurface / CoreAnimation backing memory while the app sits idle.
        idleEvictionTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(3), tolerance: .milliseconds(250))
            guard !Task.isCancelled, let self else { return }
            if self.window?.isVisible != true {
                self.evictInactiveSlots()
            }
        }
    }

    func scheduleIdlePrewarmIfNeeded(
        keys: [Key],
        invalidationToken: InvalidationToken,
        pageBuilder: @escaping @MainActor (Key) -> PageContent
    ) {
        let missing = keys.filter { $0 != currentKey && slots[$0] == nil }
        guard !missing.isEmpty, slots.count < maxCachedSlots else { return }
        let expectedSignature = lastEvictionSignature
        prewarmTask = Task { @MainActor [weak self] in
            // Wait until mount/expand/switch springs, theme transitions, and floating overlays settle
            // for genuine idle (> 1.5 s continuous quiet) before warming sibling slots off-screen.
            try? await Task.sleep(for: .milliseconds(1200), tolerance: .milliseconds(100))
            for key in missing {
                guard !Task.isCancelled, let self else { return }
                while !Task.isCancelled &&
                    (JadeScrollActivity.shared.isScrolling
                     || JadeTransitionActivity.shared.isTransitioning
                     || !JadeTransitionActivity.shared.hasBeenQuiet(for: 1.5)) {
                    try? await Task.sleep(for: .milliseconds(150), tolerance: .milliseconds(30))
                }
                guard !Task.isCancelled else { return }
                guard self.lastEvictionSignature == expectedSignature,
                      self.window?.isVisible == true,
                      self.bounds.width > 1,
                      self.bounds.height > 1,
                      self.slots.count < self.maxCachedSlots else {
                    return
                }
                if self.slots[key] == nil {
                    self.prewarmSlotIfNeeded(
                        key: key,
                        invalidationToken: invalidationToken,
                        pageBuilder: pageBuilder
                    )
                    // Stagger sibling prewarming so main-thread input & 120 Hz frames stay unblocked.
                    try? await Task.sleep(for: .milliseconds(320), tolerance: .milliseconds(40))
                }
            }
        }
    }

    func evictInactiveSlots(keeping activeKey: Key) {
        let keysToRemove = slots.keys.filter { $0 != activeKey }
        for key in keysToRemove {
            evictSlot(forKey: key)
        }
    }

    func evictExcessRestingSlots() {
        guard slots.count > maxCachedSlots else { return }
        let restingCandidates = slots.values
            .filter { $0.isRestingHidden && $0.key != currentKey }
            .sorted { $0.lastAccessOrder < $1.lastAccessOrder }
        let excess = slots.count - maxCachedSlots
        for candidate in restingCandidates.prefix(excess) {
            evictSlot(forKey: candidate.key)
        }
    }

    func evictSlot(forKey key: Key) {
        guard let slot = slots.removeValue(forKey: key) else { return }
        slot.activity.setActive(false)
        slot.hideTask?.cancel()
        slot.hideTask = nil
        slot.stageView.layer?.removeAllAnimations()
        slot.stageView.removeFromSuperview()
    }

    func syncFrame(of slot: PageSlot) {
        let deckBounds = bounds
        if slot.stageView.frame != deckBounds {
            slot.stageView.frame = deckBounds
        }
        if slot.hostingView.frame != slot.stageView.bounds {
            slot.hostingView.frame = slot.stageView.bounds
        }
    }

    func settleImmediately(slot: PageSlot, hidden: Bool) {
        slot.hideTask?.cancel()
        slot.hideTask = nil
        slot.generation &+= 1
        slot.isRestingHidden = hidden
        slot.activeScaleMotion = nil
        slot.activeOpacityMotion = nil
        if hidden {
            // Park origin off-window while preserving `frame.size` and `isHidden = false`:
            // keeps `CABackingStore` hot with zero SwiftUI relayout while preventing hidden
            // tabs' AppKit cursor rects / `.pointerStyle` tracking areas from bleeding through.
            if slot.stageView.frame.origin != Self.parkedHiddenOrigin {
                slot.stageView.frame.origin = Self.parkedHiddenOrigin
            }
        } else {
            syncFrame(of: slot)
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        slot.stageView.layer?.removeAnimation(forKey: Self.transformAnimKey)
        slot.stageView.layer?.removeAnimation(forKey: Self.opacityAnimKey)
        slot.stageView.layer?.transform = CATransform3DIdentity
        slot.stageView.layer?.opacity = hidden ? 0.0 : 1.0
        slot.stageView.layer?.zPosition = hidden ? -1.0 : 2.0
        CATransaction.commit()
        let hasPendingCursorRectRefresh = deferredCursorRectRefreshTask != nil
        let hasOtherActiveExit = slots.values.contains { $0 !== slot && $0.hideTask != nil }
        if !hasPendingCursorRectRefresh && !hasOtherActiveExit {
            window?.invalidateCursorRects(for: self)
        }
        JadeActiveCursorCoordinator.shared.refreshForCurrentPointerIfTracking(window: window)
        if hidden {
            evictExcessRestingSlots()
        }
    }

    /// Accelerates an already-exiting third slot (e.g., slot A during rapid `A -> B -> C` switches)
    /// from its live opacity to `0` over `45–65 ms` strictly beneath B (`zPosition = 1`) and
    /// C (`zPosition = 2`), preventing a harsh 1-frame pop-out before parking off-window.
    func accelerateExitingSlot(slot: PageSlot, motionDisabled: Bool) {
        guard !motionDisabled, let layer = slot.stageView.layer else {
            settleImmediately(slot: slot, hidden: true)
            return
        }
        let now = CACurrentMediaTime()
        let liveOpacity: Float
        if let presentation = layer.presentation() {
            liveOpacity = presentation.opacity
        } else if let opacityMotion = slot.activeOpacityMotion, opacityMotion.duration > 0 {
            let progress = min(1.0, max(0.0, (now - opacityMotion.startTime) / opacityMotion.duration))
            liveOpacity = opacityMotion.fromOpacity * Float(1.0 - progress)
        } else {
            liveOpacity = layer.opacity
        }
        guard liveOpacity > 0.02 else {
            settleImmediately(slot: slot, hidden: true)
            return
        }

        slot.hideTask?.cancel()
        slot.hideTask = nil
        slot.generation &+= 1
        let exitGen = slot.generation
        let exitingKey = slot.key
        slot.isRestingHidden = false

        let fadeDuration = max(0.045, min(0.065, Double(liveOpacity) * 0.08))
        let settleMs = Int((fadeDuration * 1000.0).rounded()) + 16
        slot.activeOpacityMotion = PageSlot.ActiveOpacityMotion(
            startTime: now,
            fromOpacity: liveOpacity,
            duration: fadeDuration
        )

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.zPosition = 0.0
        layer.removeAnimation(forKey: Self.opacityAnimKey)
        let opacityAnim = CABasicAnimation(keyPath: "opacity")
        opacityAnim.fromValue = liveOpacity
        opacityAnim.toValue = Float(0.0)
        opacityAnim.duration = fadeDuration
        opacityAnim.timingFunction = CAMediaTimingFunction(name: .easeOut)
        opacityAnim.fillMode = .both
        opacityAnim.isRemovedOnCompletion = false
        layer.opacity = 0.0
        layer.add(opacityAnim, forKey: Self.opacityAnimKey)
        CATransaction.commit()

        slot.hideTask = Task { @MainActor [weak self, weak slot] in
            try? await Task.sleep(for: .milliseconds(settleMs))
            guard !Task.isCancelled,
                  let self,
                  let slot,
                  slot.generation == exitGen,
                  self.currentKey != exitingKey else { return }
            self.settleImmediately(slot: slot, hidden: true)
        }
    }

    func applyInteractiveScrub(
        to slot: PageSlot,
        offsetX: CGFloat,
        rhythm: MotionRhythm,
        motionDisabled: Bool,
        styleDurationScale: Double,
        styleBounceScale: Double
    ) {
        let clampedOffset = motionDisabled ? 0 : offsetX
        guard abs(clampedOffset - lastScrubOffsetX) > 0.01 else { return }
        lastScrubOffsetX = clampedOffset
        guard let layer = slot.stageView.layer else { return }
        let layerBounds = layer.bounds.width > 0 ? layer.bounds : bounds

        if abs(clampedOffset) > 0.01 {
            let progress = min(1.0, abs(clampedOffset) / 48.0)
            let scrubScale = max(0.985, 1.0 - progress * 0.012)
            let transform = Self.sharedAxisTransform(
                offsetX: clampedOffset,
                offsetY: 0,
                scale: scrubScale,
                bounds: layerBounds,
                anchorPoint: layer.anchorPoint
            )
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer.removeAnimation(forKey: Self.transformAnimKey)
            layer.transform = transform
            CATransaction.commit()
        } else {
            // Cancelled horizontal scrub below threshold: spring smoothly back from live GPU pose.
            let fromTransform = layer.presentation()?.transform ?? layer.transform
            guard !motionDisabled,
                  let snapSpring = JadeMotion.makeCASpringAnimation(
                      keyPath: "transform",
                      spring: Spring(
                          duration: 0.24 * styleDurationScale,
                          bounce: min(0.20, 0.10 * styleBounceScale)
                      ),
                      reduceMotion: false,
                      rhythm: rhythm
                  ) else {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                layer.removeAnimation(forKey: Self.transformAnimKey)
                layer.transform = CATransform3DIdentity
                CATransaction.commit()
                return
            }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer.removeAnimation(forKey: Self.transformAnimKey)
            snapSpring.fromValue = NSValue(caTransform3D: fromTransform)
            snapSpring.toValue = NSValue(caTransform3D: CATransform3DIdentity)
            snapSpring.isRemovedOnCompletion = true
            layer.transform = CATransform3DIdentity
            layer.add(snapSpring, forKey: Self.transformAnimKey)
            CATransaction.commit()
        }
    }

    func animateEnter(
        slot: PageSlot,
        direction: CGFloat,
        rhythm: MotionRhythm,
        motionDisabled: Bool,
        transitionStyle: JadeWarmTabTransitionStyle,
        releaseVelocityPtPerSec: CGFloat,
        styleDurationScale: Double,
        styleBounceScale: Double
    ) {
        slot.hideTask?.cancel()
        slot.hideTask = nil
        slot.generation &+= 1

        let wasHidden = slot.isRestingHidden
        slot.isRestingHidden = false

        let enterSpringSpec: Spring
        let incomingOffsetX: CGFloat
        let incomingOffsetY: CGFloat
        let incomingScale: CGFloat
        let baseDelay: Double
        let opacityFraction: Double
        let normalizedInitialVelocity: CGFloat

        switch transitionStyle {
        case .verticalSharedAxis:
            enterSpringSpec = JadeMotion.pageEnterSpring
            incomingOffsetX = 0
            incomingOffsetY = direction * JadeSharedAxisSpec.incomingOffset
            incomingScale = JadeSharedAxisSpec.incomingScale
            baseDelay = JadeSharedAxisSpec.enterDelay
            opacityFraction = 0.62
            normalizedInitialVelocity = 0
        case let .layeredDepthDissolve(
            inScale,
            _,
            enterDelay,
            enterDuration,
            _
        ):
            enterSpringSpec = Spring(
                duration: max(0.11, enterDuration * styleDurationScale),
                bounce: 0.0
            )
            incomingOffsetX = 0
            incomingOffsetY = 0
            incomingScale = inScale
            baseDelay = enterDelay * styleDurationScale
            opacityFraction = 0.72
            normalizedInitialVelocity = 0
        case let .horizontalDepthParallax(
            inOffsetX,
            _,
            inScale,
            _,
            enterDelay,
            enterDuration,
            enterBounce,
            _
        ):
            enterSpringSpec = Spring(
                duration: max(0.12, enterDuration * styleDurationScale),
                bounce: min(0.24, max(0.0, enterBounce * styleBounceScale))
            )
            incomingOffsetX = direction * inOffsetX
            incomingOffsetY = 0
            incomingScale = inScale
            // Zero stagger on live flick gestures so hand momentum transfers instantaneously.
            baseDelay = abs(releaseVelocityPtPerSec) > 40 ? 0.0 : (enterDelay * styleDurationScale)
            opacityFraction = 0.44
            normalizedInitialVelocity = abs(releaseVelocityPtPerSec) > 1
                ? min(12.0, abs(releaseVelocityPtPerSec) / max(inOffsetX, 1.0))
                : 0
        }

        let now = CACurrentMediaTime()
        let layerBounds = (slot.stageView.layer?.bounds.width ?? 0) > 0
            ? (slot.stageView.layer?.bounds ?? bounds)
            : bounds

        var resolvedInitialVelocity = normalizedInitialVelocity
        var resolvedRawScaleVelocity: Double = 0
        var analyticalLiveScale: Double?
        if !wasHidden, abs(releaseVelocityPtPerSec) <= 1, let prior = slot.activeScaleMotion {
            let elapsed = max(0.0, now - prior.startTime)
            let sample = JadeMotion.evaluateCriticallyDampedSpring(
                from: prior.fromScale,
                to: prior.toScale,
                duration: prior.duration,
                elapsed: elapsed,
                initialVelocity: prior.initialVelocity
            )
            analyticalLiveScale = sample.value
            resolvedRawScaleVelocity = sample.velocity
            let presentationScale = slot.stageView.layer?.presentation().map { Double($0.transform.m11) }
            let liveScale = (presentationScale.map { $0 > 0.01 ? $0 : sample.value }) ?? sample.value
            resolvedInitialVelocity = JadeMotion.normalizedCASpringVelocity(
                rawVelocity: sample.velocity,
                from: liveScale,
                to: 1.0
            )
        }

        guard !motionDisabled,
              let layer = slot.stageView.layer,
              let transformSpring = JadeMotion.makeCASpringAnimation(
                  keyPath: "transform",
                  spring: enterSpringSpec,
                  reduceMotion: false,
                  rhythm: rhythm,
                  initialVelocity: resolvedInitialVelocity
              ) else {
            slot.lastEnterInitialVelocity = 0
            settleImmediately(slot: slot, hidden: false)
            return
        }

        let fromTransform: CATransform3D
        let fromOpacity: Float
        let delay: CFTimeInterval
        let effectiveFromScale: Double

        if wasHidden {
            fromTransform = Self.sharedAxisTransform(
                offsetX: incomingOffsetX,
                offsetY: incomingOffsetY,
                scale: incomingScale,
                bounds: layerBounds,
                anchorPoint: layer.anchorPoint
            )
            fromOpacity = 0.0
            delay = baseDelay * rhythm.durationScale
            effectiveFromScale = Double(incomingScale)
        } else {
            // C¹ Spring Retargeting: pick up seamlessly from live GPU presentation pose & velocity mid-exit.
            if let presentation = layer.presentation() {
                fromTransform = presentation.transform
                fromOpacity = presentation.opacity
                effectiveFromScale = Double(presentation.transform.m11) > 0.01
                    ? Double(presentation.transform.m11)
                    : (analyticalLiveScale ?? 1.0)
            } else {
                let liveScale = analyticalLiveScale ?? (Double(layer.transform.m11) > 0.01 ? Double(layer.transform.m11) : 1.0)
                let fallbackOffsetX: CGFloat = incomingOffsetX == 0 ? 0 : layer.transform.m41
                let fallbackOffsetY: CGFloat = incomingOffsetY == 0 ? 0 : layer.transform.m42
                fromTransform = Self.sharedAxisTransform(
                    offsetX: fallbackOffsetX,
                    offsetY: fallbackOffsetY,
                    scale: CGFloat(liveScale),
                    bounds: layerBounds,
                    anchorPoint: layer.anchorPoint
                )
                if let opacityMotion = slot.activeOpacityMotion, opacityMotion.duration > 0 {
                    let progress = min(1.0, max(0.0, (now - opacityMotion.startTime) / opacityMotion.duration))
                    fromOpacity = opacityMotion.fromOpacity * Float(1.0 - progress)
                } else {
                    fromOpacity = layer.opacity
                }
                effectiveFromScale = liveScale
            }
            delay = 0.0
        }

        let startTime = delay > 0 ? (now + delay) : 0.0
        let logicalEnterDuration = enterSpringSpec.duration * rhythm.durationScale
        let opacityDuration = max(0.06, logicalEnterDuration * opacityFraction)
        slot.lastEnterInitialVelocity = resolvedInitialVelocity
        slot.activeScaleMotion = PageSlot.ActiveScaleMotion(
            startTime: startTime > 0 ? startTime : now,
            fromScale: effectiveFromScale,
            toScale: 1.0,
            duration: logicalEnterDuration,
            initialVelocity: resolvedRawScaleVelocity
        )
        slot.activeOpacityMotion = nil
        JadeTransitionActivity.shared.markTransition(
            duration: delay + max(logicalEnterDuration, 0.16) + 0.04
        )

        // Pure-GPU zPosition + transform + opacity: zero NSView subview mutation & zero isHidden backing-store eviction.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.zPosition = 2.0
        layer.removeAnimation(forKey: Self.transformAnimKey)
        layer.removeAnimation(forKey: Self.opacityAnimKey)

        transformSpring.fromValue = NSValue(caTransform3D: fromTransform)
        transformSpring.toValue = NSValue(caTransform3D: CATransform3DIdentity)
        transformSpring.isRemovedOnCompletion = true
        if startTime > 0 {
            transformSpring.beginTime = startTime
            transformSpring.fillMode = .backwards
        }
        layer.transform = CATransform3DIdentity
        layer.add(transformSpring, forKey: Self.transformAnimKey)

        let opacityAnim = CABasicAnimation(keyPath: "opacity")
        opacityAnim.fromValue = fromOpacity
        opacityAnim.toValue = Float(1.0)
        opacityAnim.duration = opacityDuration
        opacityAnim.timingFunction = CAMediaTimingFunction(name: .easeOut)
        opacityAnim.isRemovedOnCompletion = true
        if startTime > 0 {
            opacityAnim.beginTime = startTime
            opacityAnim.fillMode = .backwards
        }
        layer.opacity = 1.0
        layer.add(opacityAnim, forKey: Self.opacityAnimKey)
        CATransaction.commit()
    }

    func animateExit(
        slot: PageSlot,
        direction: CGFloat,
        rhythm: MotionRhythm,
        motionDisabled: Bool,
        transitionStyle: JadeWarmTabTransitionStyle,
        styleDurationScale: Double
    ) {
        slot.hideTask?.cancel()
        slot.hideTask = nil
        slot.generation &+= 1
        let exitGen = slot.generation
        let exitingKey = slot.key

        let exitSpringSpec: Spring
        let outgoingOffsetX: CGFloat
        let outgoingOffsetY: CGFloat
        let outgoingScale: CGFloat
        let opacityFraction: Double

        switch transitionStyle {
        case .verticalSharedAxis:
            exitSpringSpec = JadeMotion.pageExitSpring
            outgoingOffsetX = 0
            outgoingOffsetY = -direction * JadeSharedAxisSpec.outgoingOffset
            outgoingScale = 1.0
            opacityFraction = 0.82
        case let .layeredDepthDissolve(
            _,
            outScale,
            _,
            _,
            exitDuration
        ):
            exitSpringSpec = Spring(
                duration: max(0.075, exitDuration * styleDurationScale),
                bounce: 0.0
            )
            outgoingOffsetX = 0
            outgoingOffsetY = 0
            outgoingScale = outScale
            opacityFraction = 0.85
        case let .horizontalDepthParallax(
            _,
            outOffsetX,
            _,
            outScale,
            _,
            _,
            _,
            exitDuration
        ):
            exitSpringSpec = Spring(
                duration: max(0.08, exitDuration * styleDurationScale),
                bounce: 0.0
            )
            outgoingOffsetX = -direction * outOffsetX
            outgoingOffsetY = 0
            outgoingScale = outScale
            opacityFraction = 0.78
        }

        let now = CACurrentMediaTime()
        var exitRawScaleVelocity: Double = 0
        var exitNormalizedVelocity: CGFloat = 0
        var analyticalLiveScale: Double?
        if let prior = slot.activeScaleMotion {
            let elapsed = max(0.0, now - prior.startTime)
            let sample = JadeMotion.evaluateCriticallyDampedSpring(
                from: prior.fromScale,
                to: prior.toScale,
                duration: prior.duration,
                elapsed: elapsed,
                initialVelocity: prior.initialVelocity
            )
            analyticalLiveScale = sample.value
            exitRawScaleVelocity = sample.velocity
            let presentationScale = slot.stageView.layer?.presentation().map { Double($0.transform.m11) }
            let liveScale = (presentationScale.map { $0 > 0.01 ? $0 : sample.value }) ?? sample.value
            exitNormalizedVelocity = JadeMotion.normalizedCASpringVelocity(
                rawVelocity: sample.velocity,
                from: liveScale,
                to: Double(outgoingScale)
            )
        }

        guard !motionDisabled,
              !slot.isRestingHidden,
              let layer = slot.stageView.layer,
              let transformSpring = JadeMotion.makeCASpringAnimation(
                  keyPath: "transform",
                  spring: exitSpringSpec,
                  reduceMotion: false,
                  rhythm: rhythm,
                  initialVelocity: exitNormalizedVelocity
              ) else {
            settleImmediately(slot: slot, hidden: true)
            return
        }

        let layerBounds = layer.bounds.width > 0 ? layer.bounds : bounds
        let fromTransform = layer.presentation()?.transform ?? layer.transform
        let fromOpacity = layer.presentation()?.opacity ?? layer.opacity
        let effectiveFromScale = Double(fromTransform.m11) > 0.01
            ? Double(fromTransform.m11)
            : (analyticalLiveScale ?? 1.0)

        // Preserve live horizontal scrub direction so an outgoing slot pushed past threshold never reverses.
        let resolvedExitOffsetX: CGFloat
        if outgoingOffsetX != 0 {
            let currentTx = fromTransform.m41
            let extraTravel = abs(outgoingOffsetX) * 0.65
            if direction > 0 {
                resolvedExitOffsetX = min(currentTx - extraTravel, outgoingOffsetX)
            } else {
                resolvedExitOffsetX = max(currentTx + extraTravel, outgoingOffsetX)
            }
        } else {
            resolvedExitOffsetX = 0
        }

        let toTransform = Self.sharedAxisTransform(
            offsetX: resolvedExitOffsetX,
            offsetY: outgoingOffsetY,
            scale: outgoingScale,
            bounds: layerBounds,
            anchorPoint: layer.anchorPoint
        )

        let logicalDuration = exitSpringSpec.duration * rhythm.durationScale
        let opacityDuration = max(0.06, logicalDuration * opacityFraction)
        let settleMs = max(65, Int((logicalDuration * 1000.0).rounded()) + 16)
        slot.activeScaleMotion = PageSlot.ActiveScaleMotion(
            startTime: now,
            fromScale: effectiveFromScale,
            toScale: Double(outgoingScale),
            duration: logicalDuration,
            initialVelocity: exitRawScaleVelocity
        )
        slot.activeOpacityMotion = PageSlot.ActiveOpacityMotion(
            startTime: now,
            fromOpacity: fromOpacity,
            duration: opacityDuration
        )

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.zPosition = 1.0
        layer.removeAnimation(forKey: Self.transformAnimKey)
        layer.removeAnimation(forKey: Self.opacityAnimKey)

        transformSpring.fromValue = NSValue(caTransform3D: fromTransform)
        transformSpring.toValue = NSValue(caTransform3D: toTransform)
        transformSpring.fillMode = .both
        transformSpring.isRemovedOnCompletion = false
        layer.transform = toTransform
        layer.add(transformSpring, forKey: Self.transformAnimKey)

        let opacityAnim = CABasicAnimation(keyPath: "opacity")
        opacityAnim.fromValue = fromOpacity
        opacityAnim.toValue = Float(0.0)
        opacityAnim.duration = opacityDuration
        opacityAnim.timingFunction = CAMediaTimingFunction(name: .easeOut)
        opacityAnim.fillMode = .both
        opacityAnim.isRemovedOnCompletion = false
        layer.opacity = 0.0
        layer.add(opacityAnim, forKey: Self.opacityAnimKey)
        CATransaction.commit()

        slot.hideTask = Task { @MainActor [weak self, weak slot] in
            try? await Task.sleep(for: .milliseconds(settleMs))
            guard !Task.isCancelled,
                  let self,
                  let slot,
                  slot.generation == exitGen,
                  self.currentKey != exitingKey else { return }
            self.settleImmediately(slot: slot, hidden: true)
        }
    }

    static func sharedAxisTransform(
        offsetX: CGFloat = 0,
        offsetY: CGFloat = 0,
        scale: CGFloat,
        bounds: CGRect,
        anchorPoint: CGPoint
    ) -> CATransform3D {
        let pivotX = bounds.width * (0.5 - anchorPoint.x)
        let pivotY = bounds.height * (0.5 - anchorPoint.y)
        var t = CATransform3DIdentity
        t = CATransform3DTranslate(t, pivotX + offsetX, pivotY + offsetY, 0)
        t = CATransform3DScale(t, scale, scale, 1.0)
        t = CATransform3DTranslate(t, -pivotX, -pivotY, 0)
        return t
    }
}
