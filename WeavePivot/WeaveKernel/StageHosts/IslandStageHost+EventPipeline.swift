import AppKit
import Observation
import SwiftUI
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveDesignSystem

/// Lightweight recent item rendered inside the expanded Weave Island Shelf compartment.

@MainActor
extension IslandStageHost {
    // MARK: - State Dispatch & Effects

    #if DEBUG
    func debugDispatchForProof(_ event: IslandEvent) {
        dispatch(event)
    }
    #endif

    func dispatch(_ event: IslandEvent) {
        if livePreviewMode != .off {
            switch event {
            case .outsideClicked, .keyFocusLost, .pointerEntered, .pointerLeft, .hoverWakeExpired, .completionHoldExpired:
                return
            default:
                break
            }
        }

        let previousState = context.state
        let previousHoldsKey = context.holdsKey
        let previousMagnet = context.isDragMagnetActive
        let previousCompartment = context.activeCompartment
        let previousPluginCompartment = context.activePluginCompartmentID
        let previousResultPresentation = context.resultPresentation

        var nextContext = context
        let effects = IslandStateMachine.reduce(&nextContext, event: event)

        // When entering `.expanded` from a non-expanded state (unless explicitly selecting a compartment),
        // open the user's configured default compartment (`ADR-024`).
        if previousState != .expanded && nextContext.state == .expanded {
            switch event {
            case .compartmentSelected, .pluginCompartmentSelected:
                break
            default:
                nextContext.activePluginCompartmentID = nil
                nextContext.activeCompartment = islandPreferences.defaultCompartment
            }
        }

        if case .hoverWakeExpired = event,
           previousState == .dormant,
           nextContext.state == .awake,
           !nextContext.isDragMagnetActive,
           showsTransientPulseActionStrip {
            hoverWakeTimer?.invalidate()
            hoverWakeTimer = nil
            nextContext.state = .dormant
            nextContext.holdsKey = false
            context = nextContext
            return
        }

        // Strict Island / Weft mutual exclusion + configurable hover behavior (`ADR-021`, `ADR-024`):
        if case .hoverWakeExpired = event,
           previousState == .dormant,
           nextContext.state == .awake,
           !nextContext.isDragMagnetActive,
           liveMonitoringEnabled {
            let hasActiveOverlay = JadePopoverPresenter.shared.isVisible || JadeMenuPresenter.shared.isVisible
            let suppressForInteraction = shouldSuppressHoverWakeForActiveInteraction(
                hasActiveOverlay: hasActiveOverlay,
                pressedMouseButtons: NSEvent.pressedMouseButtons,
                pointerLocation: panel != nil ? NSEvent.mouseLocation : nil
            )
            if suppressForInteraction
                || showsTransientPulseActionStrip
                || (isFrontmostFullScreen && islandPreferences.fullScreenPolicy != .keepActive) {
                hoverWakeTimer?.invalidate()
                hoverWakeTimer = nil
                nextContext.state = .dormant
                if suppressForInteraction {
                    nextContext.pointerInside = false
                }
                nextContext.holdsKey = false
                context = nextContext
                if suppressForInteraction {
                    resumeDeferredTransientPulseDismissIfNeeded()
                }
                if !dormantLayoutMatchesExpected() {
                    recomputeLayout(
                        for: activeScreen(),
                        animation: WeaveMotion.hoverWake.animation(reduceMotion: reduceMotion)
                    )
                }
                return
            }
            switch islandPreferences.hoverAction {
            case .revealWeft:
                hoverWakeTimer?.invalidate()
                hoverWakeTimer = nil
                nextContext.state = .dormant
                nextContext.holdsKey = false
                context = nextContext
                guard !isWeftVisible, !isVerticalGestureActive else { return }
                syncGoldRimAmbientState()
                onWeftRevealRequested?(activeScreen(), false)
                return
            case .rimShimmerOnly:
                nextContext.state = .dormant
                nextContext.holdsKey = false
                context = nextContext
                guard !isWeftVisible, !isVerticalGestureActive else { return }
                triggerGoldRimPulse()
                return
            case .peekIsland:
                // Fall through and present slim `.awake` wing peek.
                break
            }
        }

        // (2) Whenever Island explicitly expands or opens its Drop Dock, dismiss Golden Weft first
        //     so both `.statusBar + 1` panels never overlap below `safeAreaTop`.
        if isWeftVisible && (
            nextContext.state == .compact
            || nextContext.state == .expanded
            || nextContext.state == .error
            || nextContext.isDragMagnetActive
        ) {
            onWeftDismissRequested?()
        }

        let previousPointerInside = context.pointerInside
        let isScreenChange: Bool = if case .screenConfigurationChanged = event { true } else { false }
        let compartmentChanged = previousCompartment != nextContext.activeCompartment
            || previousPluginCompartment != nextContext.activePluginCompartmentID
        let resultPresChanged = previousResultPresentation != nextContext.resultPresentation
        let hoverDormantChanged = dormantHoverBloomActive(for: context) != dormantHoverBloomActive(for: nextContext)
        let liveDormantChanged = nextContext.state == .dormant
            && liveDormantWingsActive(for: context) != liveDormantWingsActive(for: nextContext)
        let pulseModeChanged = nextContext.state == .dormant
            && dormantTransientPulseMode(for: context) != dormantTransientPulseMode(for: nextContext)
        let staleDormantLayout = nextContext.state == .dormant && !dormantLayoutMatchesExpected(for: nextContext)
        let needsLayout = isScreenChange
            || previousState != nextContext.state
            || previousMagnet != nextContext.isDragMagnetActive
            || compartmentChanged
            || resultPresChanged
            || hoverDormantChanged
            || liveDormantChanged
            || pulseModeChanged
            || staleDormantLayout

        let willAcquireKeyFocus = nextContext.holdsKey && !previousHoldsKey
        let willFocusSearch = willAcquireKeyFocus || effects.contains(.focusSearchInput)
        let shouldIncrementFocusToken = willFocusSearch
            && (nextContext.state == .compact || (nextContext.state == .expanded && nextContext.activePluginCompartmentID == nil))
        if needsLayout {
            let previousExternalCompanion = layout.externalCompanionRect
            let screen = activeScreen()
            let nextLayout = Self.resolveLayout(
                state: nextContext.state,
                screen: screen,
                isDragMagnetActive: nextContext.isDragMagnetActive,
                hasLiveDormantWings: liveDormantWingsActive(for: nextContext),
                hasResidentCompanion: residentWukongActive(for: nextContext),
                usesWukongSymmetricWings: isWukongVisorEnabled,
                isPointerHoveringDormant: dormantHoverBloomActive(for: nextContext),
                isWeftVisible: isWeftVisible,
                transientPulseMode: dormantTransientPulseMode(for: nextContext),
                hasFlowDropSlots: !pinnedDropFlows.isEmpty,
                detachedPosition: islandPreferences.detachedPosition,
                expandedContent: expandedContentMetrics(for: nextContext),
                resultPresentation: nextContext.resultPresentation,
                cornerSoftness: appearance.cornerSoftness,
                sizePreset: islandPreferences.sizePreset,
                detachedStyle: islandPreferences.detachedStyle
            )
            let verticalReleaseVelPt = pendingReleaseVelocityPtPerSec
            pendingReleaseVelocityPtPerSec = 0
            let horizontalReleaseVelPt = pendingCompartmentReleaseVelocityPtPerSec
            pendingCompartmentReleaseVelocityPtPerSec = 0
            lastCompartmentReleaseVelocity = compartmentChanged ? horizontalReleaseVelPt : 0
            let effectiveCurrentHeight = layout.islandRect.height + motion.pullDeltaY
            let remainingVerticalSpan = nextLayout.islandRect.height - effectiveCurrentHeight
            // Strictly isolate X-axis compartment swipe velocity from Y-axis shell height resizing:
            // vertical velocity only injects when a vertical pull/push caused a height transition.
            let normalizedVelocity = compartmentChanged
                ? 0
                : MotionVelocityTracker.normalizedSpringVelocity(
                    velocityPtPerSec: verticalReleaseVelPt,
                    remainingDistancePt: remainingVerticalSpan
                )
            let animation: Animation?
            if isScreenChange {
                animation = nil
            } else if (hoverDormantChanged || liveDormantChanged) && previousState == nextContext.state {
                animation = WeaveMotion.hoverWake.animation(reduceMotion: reduceMotion)
            } else {
                animation = transitionAnimation(
                    from: previousState,
                    to: nextContext.state,
                    isSameStateResize: compartmentChanged || resultPresChanged || previousMagnet != nextContext.isDragMagnetActive,
                    initialVelocityNormalized: normalizedVelocity
                )
            }
            if !isScreenChange && residentWukongActive(for: nextContext) {
                if previousExternalCompanion != nil && nextLayout.externalCompanionRect == nil {
                    motion.triggerWukongWingVault(enteringWing: true, reduceMotion: reduceMotion)
                } else if previousState == .dormant
                    && previousExternalCompanion == nil
                    && nextLayout.externalCompanionRect != nil
                    && nextContext.state == .dormant {
                    // Only play the dormant wing-out hop when retracting from dormant hover wings;
                    // open -> dormant collapse keeps Wukong strictly locked to the single collapse spring.
                    motion.triggerWukongWingVault(enteringWing: false, reduceMotion: reduceMotion)
                } else if previousState != .dormant && nextContext.state == .dormant {
                    motion.wukongWingVaultDirection = 0
                }
            } else if previousState != .dormant && nextContext.state == .dormant {
                motion.wukongWingVaultDirection = 0
            }
            if let animation {
                JadeTransitionActivity.shared.markTransition(
                    duration: nextContext.isDragMagnetActive ? 0.60 : 0.45
                )
                withAnimation(animation) {
                    context = nextContext
                    layout = nextLayout
                    motion.pullDeltaY = 0
                    motion.pullWidthDelta = 0
                    motion.swipeScrubOffset = 0
                    if shouldIncrementFocusToken {
                        focusToken &+= 1
                    }
                }
            } else {
                if nextContext.isDragMagnetActive {
                    JadeTransitionActivity.shared.markTransition(duration: 0.60)
                }
                context = nextContext
                layout = nextLayout
                motion.pullDeltaY = 0
                motion.pullWidthDelta = 0
                motion.swipeScrubOffset = 0
                if shouldIncrementFocusToken {
                    focusToken &+= 1
                }
            }
            applyResolvedLayoutToPanel(nextLayout, screen: screen)
        } else {
            context = nextContext
            if shouldIncrementFocusToken {
                focusToken &+= 1
            }
        }

        if context.state == .dormant {
            if previousState != .dormant || !isVerticalGestureActive {
                isVerticalGestureActive = false
                verticalPullRecognizer.reset()
                motion.resetInteractiveTransients()
            }
            let preserveTransientDormantReaction = previousState == .result
                && motion.wukongOverrideTemperament == .savorSmile
            let leavingInteractiveState = previousState != .dormant || previousPointerInside
            if !context.pointerInside
                && !isWeftVisible
                && motion.wukongRakeLockTargetInPanel == nil
                && leavingInteractiveState
                && !preserveTransientDormantReaction {
                wukongTemperamentResetTask?.cancel()
                wukongPokeTracker.reset()
                wukongShakeDetector.reset()
                motion.snapWukongToDormantRest()
            } else if !previousPointerInside && context.pointerInside && !isWeftVisible {
                let gain = CGFloat(islandPreferences.companionLiveliness.motionGain)
                motion.applyWukongShellImpulse(
                    earVelocity: 6.2 * gain,
                    jellyVelocity: 5.4 * gain,
                    tailVelocity: 5.6 * gain,
                    reduceMotion: reduceMotion
                )
            }
        } else if context.isDragMagnetActive {
            isVerticalGestureActive = false
            verticalPullRecognizer.reset()
        }

        if previousState != context.state && context.state != .dormant && isWukongVisorEnabled {
            let gain = CGFloat(islandPreferences.companionLiveliness.motionGain)
            motion.applyWukongShellImpulse(
                earVelocity: 7.5 * gain,
                jellyVelocity: (context.state == .expanded ? 9.2 : 6.4) * gain,
                tailVelocity: 6.8 * gain,
                reduceMotion: reduceMotion
            )
        }
        if previousState != context.state {
            syncWukongWakeMicroIdleLoop()
        }
        if previousPointerInside && !context.pointerInside {
            resumeDeferredTransientPulseDismissIfNeeded()
        }

        syncPanelWindowState(
            previousHoldsKey: previousHoldsKey,
            stateChanged: previousState != context.state,
            incrementFocusTokenOnKeyAcquire: !shouldIncrementFocusToken
        )

        for effect in effects {
            if case .focusSearchInput = effect, shouldIncrementFocusToken {
                continue
            }
            applyEffect(effect)
        }

        if previousState == .result && context.state != .result && context.state != .dormant {
            pendingGoldRimPulse = false
        }

        if isScreenChange {
            refreshFullScreenStateIfStale(force: true)
            syncGoldRimAmbientState()
        } else if previousState != context.state {
            syncFullScreenVisibility()
            syncGoldRimAmbientState()
        }
        if previousState != .expanded && context.state == .expanded {
            refreshActiveIslandWidgetSnapshots()
        }
        syncDormantScrollMonitors()
    }

    /// Pure predicate deciding whether a pending `.hoverWakeExpired` must be suppressed because the user is
    /// interacting with a dropdown/menu/popover, holding a mouse button, or has already moved out of the hover zone.
    func shouldSuppressHoverWakeForActiveInteraction(
        hasActiveOverlay: Bool,
        pressedMouseButtons: Int,
        pointerLocation: CGPoint?
    ) -> Bool {
        if hasActiveOverlay || pressedMouseButtons != 0 {
            return true
        }
        if let pointerLocation, !layout.containsInHoverZone(pointerLocation, currentlyInside: true) {
            return true
        }
        return false
    }

    /// Immediately cancels any armed dormant hover-wake timer (e.g. when the user clicks a dropdown, menu bar
    /// button, or popover anchored outside `IslandPanel`) so Golden Weft never pops open over the menu.
    func cancelPendingHoverWake(forExternalOverlayHost hostWindow: NSWindow? = nil) {
        if let hostWindow, let panel, hostWindow === panel {
            return
        }
        let hadTimer = hoverWakeTimer != nil
        hoverWakeTimer?.invalidate()
        hoverWakeTimer = nil
        if context.state == .dormant && (context.pointerInside || hadTimer) {
            dispatch(.pointerLeft)
        }
    }

    func applyEffect(_ effect: IslandEffect) {
        switch effect {
        case .cancelPendingTimers:
            hoverWakeTimer?.invalidate()
            hoverWakeTimer = nil
            completionHoldTimer?.invalidate()
            completionHoldTimer = nil
            pointerExitCollapseTimer?.invalidate()
            pointerExitCollapseTimer = nil

        case .scheduleHoverWake(let generation):
            guard !showsTransientPulseActionStrip else { break }
            let delay = Double(islandPreferences.hoverDelayMilliseconds) / 1000.0
            hoverWakeTimer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.dispatch(.hoverWakeExpired(generation: generation))
                }
            }
            if let hoverWakeTimer {
                RunLoop.main.add(hoverWakeTimer, forMode: .common)
            }

        case .scheduleCompletionHold(let generation):
            // Calm Sneak Peek tag rests slightly longer (1.15 s) so users can glance or move up to act;
            // after hovering off the expanded strip it retracts briskly in 600 ms.
            let delay: TimeInterval = (context.resultPresentation == .sneakPeekSlim || context.resultPresentation == .inlineWings)
                ? 1.15
                : Double(WeaveMotion.completionHold.milliseconds) / 1000.0
            completionHoldTimer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.dispatch(.completionHoldExpired(generation: generation))
                }
            }
            if let completionHoldTimer {
                RunLoop.main.add(completionHoldTimer, forMode: .common)
            }

        case .schedulePointerExitCollapse(let generation):
            guard livePreviewMode == .off,
                  !isBentoEditing,
                  !isOutboundDragActive,
                  !isVerticalGestureActive else { break }
            pointerExitCollapseTimer?.invalidate()
            let delay: TimeInterval = 0.38
            pointerExitCollapseTimer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.pointerExitCollapseTimer = nil
                    guard self.livePreviewMode == .off,
                          !self.isBentoEditing,
                          !self.isOutboundDragActive,
                          !self.isVerticalGestureActive,
                          !JadePopoverPresenter.shared.isAnchored(to: self.panel),
                          !JadeMenuPresenter.shared.isAnchored(to: self.panel) else { return }
                    if self.liveMonitoringEnabled,
                       self.layout.containsInHoverZone(NSEvent.mouseLocation, currentlyInside: true) {
                        self.dispatch(.pointerEntered)
                        return
                    }
                    self.dispatch(.pointerExitCollapseExpired(generation: generation))
                }
            }
            if let pointerExitCollapseTimer {
                RunLoop.main.add(pointerExitCollapseTimer, forMode: .common)
            }

        case .triggerInkBloom:
            // Replaced legacy 60 Hz blurred Canvas mask (which fought Liquid Glass) with native
            // fluid spring morph + `.blurReplace` focus reveal (`ADR-024`).
            bloomAmount = 0

        case .triggerJadeRipple:
            if islandPreferences.jadeRippleEnabled && JadeRippleSpec.isEnabled(reduceMotion: reduceMotion) {
                motion.rippleToken &+= 1
            }
            performHaptic(.confirmation)

        case .releaseKeyboard:
            panel?.releaseKeyboard()

        case .focusSearchInput:
            if showsSearchField {
                focusToken &+= 1
            }
        }
    }

    func syncPanelWindowState(
        previousHoldsKey: Bool,
        stateChanged: Bool = true,
        incrementFocusTokenOnKeyAcquire: Bool = true
    ) {
        guard let panel else { return }

        panel.activeHitCanvasRect = layout.islandRect
        panel.companionHitCanvasRect = layout.externalCompanionRect ?? .zero
        panel.satelliteHitCanvasRect = activeSatelliteCanvasRect ?? .zero
        panel.accessoryHitCanvasRect = layout.belowAccessoryRect ?? .zero
        panel.activeHitEarRadius = context.state == .dormant
            ? (layout.mode == .notchFused ? 1.5 : 2)
            : layout.earRadius
        panel.activeHitBottomPadding = context.state == .dormant
            ? (isWeftVisible ? 0 : (layout.mode == .notchFused ? 1.5 : 2))
            : 2
        // Horizontal wheel/swipe inside the Bento Smart Stack grid or Desk Tray passes straight to child views.
        panel.horizontalScrollExclusionCanvasRect = (context.state == .expanded && queryText.isEmpty && (context.activeCompartment == .shelf || context.activeCompartment == .hub))
            ? CGRect(
                x: layout.islandRect.minX,
                y: layout.bodyRect.minY + 38,
                width: layout.islandRect.width,
                height: max(0, layout.bodyRect.height - 38)
            )
            : .zero

        updatePanelMousePassthrough(pointer: latestPointerLocation)

        if context.holdsKey && !previousHoldsKey {
            panel.holdsKey = true
            panel.makeKeyAndOrderFront(nil)
            if incrementFocusTokenOnKeyAcquire && showsSearchField {
                focusToken &+= 1
            }
        } else if !context.holdsKey && (previousHoldsKey || panel.isKeyWindow) {
            panel.releaseKeyboard(immediate: suppressesMotion)
        } else if context.state != .dormant && !isWeftVisible && stateChanged && !panel.isKeyWindow {
            // Ensure IslandPanel stays ordered above a dismissing WeftPanel (same `.statusBar + 1` level)
            // on state entry without re-issuing WindowServer ordering IPC when already key/frontmost.
            panel.orderFrontRegardless()
        }

        if context.state == .dormant {
            JadeTooltipPresenter.shared.hideImmediate()
            if !queryText.isEmpty { queryText = "" }
            if isBentoEditing { isBentoEditing = false }
            if searchSession != IslandSearchSession() {
                searchSession = IslandSearchSession()
            }
            if !searchHits.isEmpty { searchHits = [] }
            if searchSelection != 0 { searchSelection = 0 }
            if latestResultPreview != nil { latestResultPreview = nil }
            if latestResultThumbnail != nil { latestResultThumbnail = nil }
        }
    }

    func updatePanelMousePassthrough(pointer: CGPoint?) {
        guard let panel else { return }
        let shouldAcceptMouse: Bool
        if !liveMonitoringEnabled {
            // In automated smoke/unit mode there is no live pointer sampler:
            // dormant stays mouse-transparent while any open state accepts mouse events.
            shouldAcceptMouse = context.state != .dormant && !isWeftVisible
        } else if context.isDragMagnetActive {
            // While the Dual-Zone Drop Dock is open, keep mouse/drag delivery constrained to the exact
            // Drop Dock hit rect (`dropHitScreenRect`) rather than the entire 310 pt transparent panel tail,
            // so retreating downward past `leaveDistance` never traps `draggingExited` (`ISL-MT-14`).
            if let pointer, !pendingDropEnd {
                shouldAcceptMouse = layout.dropHitScreenRect.contains(pointer)
            } else {
                shouldAcceptMouse = true
            }
        } else if pendingDropEnd || isOutboundDragActive || isVerticalGestureActive {
            shouldAcceptMouse = true
        } else if context.state == .dormant {
            // Accept direct clicks ONLY when the cursor is strictly inside the dormant notch / capsule silhouette:
            // - When `isWeftVisible` on `detachedCapsule`, yield 100% to Weft (same below-menu-bar vertical band).
            // - When `isWeftVisible` on `notchFused`, restrict strictly to the physical notch above `safeAreaTop`.
            // - Otherwise accept clicks across the dormant silhouette with `<= 1.5 pt` rim pad so flanking menu bar
            //   icons remain 100% click-through and right-clickable.
            if let pointer, dragDetector.phase != .draggingFiles {
                let inSatellite = layout.satelliteOrbScreenRect(
                    hasBadge: activeSatelliteBadge != nil,
                    isDragMagnetActive: false
                )?.insetBy(dx: -3, dy: -3).contains(pointer) == true
                shouldAcceptMouse = inSatellite || layout.containsDormantClickPoint(pointer, isWeftVisible: isWeftVisible)
            } else {
                shouldAcceptMouse = false
            }
        } else if isWeftVisible {
            shouldAcceptMouse = false
        } else if let pointer {
            let inSatellite = layout.satelliteOrbScreenRect(
                hasBadge: activeSatelliteBadge != nil,
                isDragMagnetActive: context.isDragMagnetActive
            )?.insetBy(dx: -3, dy: -3).contains(pointer) == true
            shouldAcceptMouse = inSatellite || layout.containsInteractivePoint(pointer)
        } else {
            shouldAcceptMouse = true
        }
        if panel.ignoresMouseEvents == shouldAcceptMouse {
            panel.ignoresMouseEvents = !shouldAcceptMouse
            if !shouldAcceptMouse {
                JadeTooltipPresenter.shared.hideImmediate()
            }
        }
    }

    // MARK: - Pointer & Drag Magnet Pipeline (ADR-016 / ADR-018)

    func handlePointerSnapshot(_ snapshot: PointerSnapshot) {
        latestPointerLocation = snapshot.location

        if isOutboundDragActive {
            updatePanelMousePassthrough(pointer: snapshot.location)
            return
        }
        if isWeftOutboundDragActive?() == true {
            onPointerSampledForWeft?(snapshot.location, false)
            return
        }

        // Follow the cursor across connected displays in dormant state when displayPolicy == .followActivePointer.
        if islandPreferences.displayPolicy == .followActivePointer,
           livePreviewMode == .off,
           context.state == .dormant,
           !isWeftVisible,
           !context.isDragMagnetActive,
           !pendingDropEnd,
           !layout.screenFrame.contains(snapshot.location),
           let pointerScreen = NSScreen.screens.first(where: { $0.frame.contains(snapshot.location) }) {
            let screenID = (pointerScreen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
            if screenID != currentDisplayID {
                wasNearTopForGoldRim = false
                recomputeLayout(for: pointerScreen, animation: nil)
                refreshFullScreenStateIfStale(force: true, screen: pointerScreen)
                syncGoldRimAmbientState()
            }
        }

        let dragSignals = dragDetector.process(
            DragSample(
                time: snapshot.time,
                primaryButtonDown: snapshot.primaryButtonDown,
                pointer: snapshot.location,
                pasteboardChangeCount: snapshot.dragPasteboardChangeCount
            ),
            screenFrame: layout.screenFrame,
            horizontalRange: layout.magnetHorizontalRange,
            hasFileURL: { [weak self] in
                self?.dragPasteboardHasFileURL(changeCount: snapshot.dragPasteboardChangeCount) ?? false
            }
        )

        if snapshot.primaryButtonDown && pendingDropEnd {
            finalizeDragEnd(at: snapshot.time)
        }

        for signal in dragSignals {
            handleDragSignal(signal, now: snapshot.time)
        }

        if !snapshot.primaryButtonDown && !pendingDropEnd {
            droppedInCurrentPress = false
            enteredDropInCurrentPress = false
        }

        if snapshot.primaryButtonDown {
            pouchDismissTimer?.invalidate()
            pouchDismissTimer = nil
            let dragHasFiles = dragDetector.phase == .draggingFiles
            if islandPreferences.cursorShakePouchEnabled,
               dragHasFiles,
               !isWeftVisible,
               !context.isDragMagnetActive,
               shakeDetector.ingest(CursorShakeDetector.Sample(point: snapshot.location, timestamp: snapshot.time)) {
                let targetScreen = NSScreen.screens.first(where: { $0.frame.contains(snapshot.location) }) ?? activeScreen()
                floatingPouch.present(near: snapshot.location, on: targetScreen, presentsWindow: liveMonitoringEnabled)
                isFloatingPouchVisible = floatingPouch.isVisible
            }
        } else {
            shakeDetector.reset()
            if isFloatingPouchVisible && pouchDismissTimer == nil {
                scheduleFloatingPouchDismiss()
            }
        }

        // Dormant golden silk approach shimmer (`ADR-021`, `CLP-12`).
        let nearGoldBand = (layout.screenFrame.maxY - snapshot.location.y) <= 80
            && abs(snapshot.location.x - layout.islandScreenRect.midX) <= 180
        if nearGoldBand && !wasNearTopForGoldRim && context.state == .dormant && !isWeftVisible {
            triggerGoldRimPulse()
            if showsResidentWukong && !mistEnabled && motion.wukongOverrideTemperament == nil {
                triggerTemporaryWukongTemperament(.curiousBlink, duration: 1.5)
            }
        }
        wasNearTopForGoldRim = nearGoldBand

        // Hover wake & leave (suppressed while holding primary button down, stretching vertically,
        // or interacting with an overlay anchored to Island's own panel so moving into a dropdown never collapses Island;
        // overlays anchored to other windows such as menu-bar popovers/menus or Hub dropdowns must NEVER fabricate
        // a dormant hover-enter or let a pending hover-wake timer fire Golden Weft).
        var insideHover = context.pointerInside
        let hasActiveOverlay = JadePopoverPresenter.shared.isVisible || JadeMenuPresenter.shared.isVisible
        let hasIslandOverlay = JadePopoverPresenter.shared.isAnchored(to: panel)
            || JadeMenuPresenter.shared.isAnchored(to: panel)
        if hasActiveOverlay && !hasIslandOverlay {
            cancelPendingHoverWake()
        }
        if !snapshot.primaryButtonDown && !context.isDragMagnetActive && !isVerticalGestureActive {
            if hasIslandOverlay {
                insideHover = true
            } else if hasActiveOverlay {
                insideHover = false
            } else {
                insideHover = layout.containsInHoverZone(snapshot.location, currentlyInside: context.pointerInside)
            }
            if isWeftVisible && context.state == .dormant {
                // While Golden Weft is already revealed, never re-arm `hoverWakeTimer` when brushing the notch rim;
                // still forward `insideHover` to Weft so hovering the notch keeps Weft alive.
                if context.pointerInside != insideHover {
                    context.pointerInside = insideHover
                }
            } else if insideHover != context.pointerInside {
                dispatch(insideHover ? .pointerEntered : .pointerLeft)
            } else if !isWeftVisible, context.state == .dormant, !insideHover, !context.pointerInside, livePreviewMode == .off {
                if !dormantLayoutMatchesExpected() {
                    recomputeLayout(
                        for: activeScreen(),
                        animation: WeaveMotion.hoverWake.animation(reduceMotion: reduceMotion)
                    )
                }
            }
        }

        // If the cursor retreated out of both the magnet band and the Drop Dock hit rect while dragging,
        // collapse directly before turning `ignoresMouseEvents = true` so fast downward retreats can never
        // strand `isDropHovered == true` waiting for an AppKit `draggingExited` that won't arrive (`ISL-MT-14`).
        if context.isDragMagnetActive,
           !dragDetector.isNear,
           !pendingDropEnd,
           !layout.dropHitScreenRect.contains(snapshot.location) {
            dispatch(.dragRetreated)
        }

        // Exact per-point mouse passthrough outside the visible island silhouette.
        updatePanelMousePassthrough(pointer: snapshot.location)

        // Interactive jade specular rim highlight (`青玉拂光`) strictly while open & hovered (0 idle cost).
        if islandPreferences.cursorSpecularEnabled, !reduceMotion, context.state != .dormant, !isWeftVisible, layout.containsInteractivePoint(snapshot.location) {
            let rect = layout.islandScreenRect
            if rect.width > 1 {
                let normalized = min(1, max(0, (snapshot.location.x - rect.minX) / rect.width))
                if let current = motion.cursorSpecularX {
                    if abs(current - normalized) > 0.008 {
                        motion.cursorSpecularX = normalized
                    }
                } else {
                    motion.cursorSpecularX = normalized
                }
            }
        } else if motion.cursorSpecularX != nil {
            motion.cursorSpecularX = nil
        }

        if isWeftVisible {
            let forwardInside = (layout.mode == .detachedCapsule && context.state == .dormant) ? false : insideHover
            onPointerSampledForWeft?(snapshot.location, forwardInside)
        }

        updateWukongPointerGazeAndShake(
            screenPoint: snapshot.location,
            timestamp: snapshot.time,
            primaryButtonDown: snapshot.primaryButtonDown
        )

        let nearTop = (layout.screenFrame.maxY - snapshot.location.y) <= 100
        pointerSampler.updateActivity(
            nearTopEdge: nearTop,
            islandVisible: context.state != .dormant || isWeftVisible || activeTransientPulse != nil,
            primaryButtonDown: snapshot.primaryButtonDown,
            dragChangedDuringPress: dragDetector.phase == .draggingFiles || context.isDragMagnetActive
        )
        syncDormantScrollMonitors()
    }

    func handleDragSignal(_ signal: DragMagnetSignal, now: TimeInterval) {
        if case .approached = signal, !islandPreferences.dragMagnetEnabled {
            return
        }
        if isWeftVisible && !context.isDragMagnetActive && !pendingDropEnd {
            // While Golden Weft is already open, yield top-edge external file drops to Weft
            // instead of activating Island's Dual-Zone Drop Dock and dismissing Weft mid-drag (`MT-18`, `CLP-15`).
            return
        }
        switch signal {
        case .approached:
            dismissFloatingPouch()
            let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
            let selfPID = getpid()
            // Avoid switching the process to `.prohibited` while WeavePivot already has a visible
            // regular/activating window (Hub, Settings, Annotation, Permission) open in the background (`ISL-MT-13`):
            // WindowServer drag routing for our process's panels breaks under `.prohibited` when
            // a regular window is visible; immediate Remedy B (`orderBack` + `yieldActivation`)
            // handles focus restoration cleanly instead.
            let hasVisibleStandardWindow = visibleStandardBackgroundWindows().isEmpty == false
            if dragGuard.beginApproachedDrag(frontmostPID: frontPID, selfPID: selfPID),
               !hasVisibleStandardWindow {
                setPolicyProhibited(true)
            }
            droppedInCurrentPress = false
            enteredDropInCurrentPress = false
            dispatch(.dragApproached)
            if liveMonitoringEnabled {
                panel?.orderFrontRegardless()
            }

        case .retreated:
            if !context.isDropHovered {
                dispatch(.dragRetreated)
            }

        case .ended(let wasFileDrag):
            guard wasFileDrag else { return }
            if context.isDropHovered && !droppedInCurrentPress {
                pendingDropEnd = true
                dropGraceTimer?.invalidate()
                dropGraceTimer = Timer(timeInterval: DragActivationGuard.dropGraceWindow, repeats: false) { [weak self] _ in
                    MainActor.assumeIsolated {
                        self?.finalizeDragEnd(at: ProcessInfo.processInfo.systemUptime)
                    }
                }
                if let dropGraceTimer {
                    RunLoop.main.add(dropGraceTimer, forMode: .common)
                }
            } else {
                finalizeDragEnd(at: now)
            }
        }
    }

    func finalizeDragEnd(at time: TimeInterval) {
        pendingDropEnd = false
        dropGraceTimer?.invalidate()
        dropGraceTimer = nil

        let touched = enteredDropInCurrentPress || droppedInCurrentPress
        if !droppedInCurrentPress {
            dispatch(.dragEnded)
        }
        droppedInCurrentPress = false
        enteredDropInCurrentPress = false

        if let handBackPID = dragGuard.finishDrag(at: time, touchedTarget: touched), NSApp?.isActive == true {
            scheduleHandBack(to: handBackPID)
        }
        schedulePolicyRestore()
    }

    func visibleStandardBackgroundWindows() -> [NSWindow] {
        (NSApp?.windows ?? []).filter { window in
            window.isVisible
                && window !== panel
                && !(window is IslandPanel)
                && !(window is WeaveWeftPanel)
                && !window.styleMask.contains(.nonactivatingPanel)
        }
    }

    func immediateHandBack(to pid: pid_t) {
        for window in visibleStandardBackgroundWindows() {
            window.orderBack(nil)
        }
        if let target = NSRunningApplication(processIdentifier: pid) {
            NSApp?.yieldActivation(to: target)
            _ = target.activate(from: NSRunningApplication.current, options: [])
        }
        // Keep a short fallback confirmation in case WindowServer re-activates on the next turn.
        scheduleHandBack(to: pid)
    }

    func setPolicyProhibited(_ prohibited: Bool) {
        guard dragGuard.policyProhibited != prohibited else { return }
        _ = dragGuard.setPolicyProhibited(prohibited)
        if NSApp?.setActivationPolicy(prohibited ? .prohibited : restingActivationPolicy) != true {
            _ = dragGuard.setPolicyProhibited(!prohibited)
        }
    }

    func schedulePolicyRestore() {
        guard dragGuard.policyProhibited else { return }
        let generation = dragGuard.policyGeneration
        policyRestoreTimer?.invalidate()
        policyRestoreTimer = Timer(timeInterval: DragActivationGuard.policyRestoreDelay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.dragGuard.policyGeneration == generation else { return }
                self.setPolicyProhibited(false)
            }
        }
        if let policyRestoreTimer {
            RunLoop.main.add(policyRestoreTimer, forMode: .common)
        }
    }

    func scheduleHandBack(to pid: pid_t) {
        handBackTimer?.invalidate()
        let timer = Timer(timeInterval: 0.05, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.handBackTimer = nil
                guard NSApp?.isActive == true, let target = NSRunningApplication(processIdentifier: pid) else { return }
                NSApp?.yieldActivation(to: target)
                _ = target.activate(from: NSRunningApplication.current, options: [])
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        handBackTimer = timer
    }

}
