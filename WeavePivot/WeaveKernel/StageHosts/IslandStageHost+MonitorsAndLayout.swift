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
    func installDormantClickMonitorIfNeeded() {
        if dormantClickMonitor == nil {
            // Single persistent zero-TCC global click monitor (eliminates repeated ~9.5 ms WindowServer Mach IPC
            // when expanding/collapsing Island) serving three purposes:
            // 1. Click-outside dismissal when Island is `.compact` or `.expanded`.
            // 2. Latches `dragPasteboard.changeCount` synchronously on every external `.leftMouseDown`
            //    so the 8 Hz idle poll never misses a Finder drag's pre-drag baseline (`ISL-MT-13`).
            // 3. Fallback click handler when a click on the dormant notch/live wing routes to a foreign
            //    menu bar process before WindowServer commits `panel.ignoresMouseEvents = false` (`ISL-MT-03`).
            dormantClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
                MainActor.assumeIsolated {
                    guard let self, self.liveMonitoringEnabled else { return }
                    if !self.isOutboundDragActive && self.context.state.isInteractive
                        && (self.context.state == .compact || self.context.state == .expanded) {
                        if !JadeMenuPresenter.shared.isVisible {
                            let point = NSEvent.mouseLocation
                            if !self.layout.containsInteractivePoint(point) {
                                self.dispatch(.outsideClicked)
                            }
                        }
                        return
                    }
                    guard event.type == .leftMouseDown else {
                        if self.context.state == .dormant && self.hoverWakeTimer != nil {
                            self.cancelPendingHoverWake()
                        }
                        return
                    }
                    if self.context.state == .dormant && self.hoverWakeTimer != nil {
                        self.cancelPendingHoverWake()
                    }
                    let dragCount = self.dragPasteboard.changeCount
                    self.dragDetector.noteMouseDown(pasteboardChangeCount: dragCount)
                    self.pointerSampler.notePrimaryMouseDown(dragPasteboardChangeCount: dragCount)
                    guard self.isDormantOrAwakeClickEligible,
                          !JadeMenuPresenter.shared.isVisible,
                          !JadePopoverPresenter.shared.isVisible,
                          self.dragDetector.phase != .draggingFiles,
                          !self.context.isDragMagnetActive,
                          !self.pendingDropEnd else { return }
                    let relevantMods = event.modifierFlags.intersection([.command, .control, .option])
                    guard relevantMods.isEmpty else { return }
                    let point = NSEvent.mouseLocation
                    self.latestPointerLocation = point
                    self.retargetToPointerScreenIfAllowed(point: point)
                    if self.containsDormantOrAwakeClickPoint(point) {
                        self.handleIslandTap()
                    }
                }
            }
        }
        if dormantLocalClickMonitor == nil {
            // Complementary local observer for when WeavePivot itself owns the left menu bar (e.g., right
            // after interacting with Settings or Hub) and a fast left-wing click lands before WindowServer
            // commits `ignoresMouseEvents = false` (`ISL-MT-03`).
            // Never swallows clicks targeting higher-level overlays (`JadeMenu`/`JadePopover`) or
            // WeavePivot's own regular windows (`ShellWindow`) below the menu bar.
            dormantLocalClickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown]) { [weak self] event in
                guard let self, self.liveMonitoringEnabled else { return event }
                if self.context.state == .dormant && self.hoverWakeTimer != nil {
                    self.cancelPendingHoverWake()
                }
                let dragCount = self.dragPasteboard.changeCount
                self.dragDetector.noteMouseDown(pasteboardChangeCount: dragCount)
                self.pointerSampler.notePrimaryMouseDown(dragPasteboardChangeCount: dragCount)
                guard event.window !== self.panel,
                      self.isDormantOrAwakeClickEligible,
                      !JadeMenuPresenter.shared.isVisible,
                      !JadePopoverPresenter.shared.isVisible,
                      self.dragDetector.phase != .draggingFiles,
                      !self.context.isDragMagnetActive,
                      !self.pendingDropEnd else {
                    return event
                }
                let relevantMods = event.modifierFlags.intersection([.command, .control, .option])
                guard relevantMods.isEmpty else { return event }
                // Only intercept menu-bar clicks (`event.window == nil`) — never steal clicks addressed
                // to our own windows (ShellWindow, JadeMenu, JadePopover, WeaveWeftPanel).
                guard event.window == nil else { return event }
                let point = NSEvent.mouseLocation
                self.latestPointerLocation = point
                self.retargetToPointerScreenIfAllowed(point: point)
                if self.containsDormantOrAwakeClickPoint(point) {
                    self.handleIslandTap()
                    return nil
                }
                return event
            }
        }
        syncDormantScrollMonitors()
    }

    var shouldMonitorDormantScroll: Bool {
        guard liveMonitoringEnabled else { return false }
        if isVerticalGestureActive || context.pointerInside || isWeftVisible { return true }
        guard let pointer = latestPointerLocation else { return false }
        let nearTopEdge = (layout.screenFrame.maxY - pointer.y) <= 100
        return nearTopEdge || layout.containsDormantVerticalPullPoint(
            pointer,
            currentlyInsideHover: context.pointerInside,
            isWeftVisible: isWeftVisible
        )
    }

    func syncDormantScrollMonitors() {
        if shouldMonitorDormantScroll {
            if dormantScrollMonitor == nil {
                // Zero-TCC fallback scroll observer for dormant notch / bottom-rim / detached-capsule two-finger
                // pull-down when WindowServer delivers `.scrollWheel` outside `IslandPanel` (for example, when the
                // user parks the visible cursor tip on the notch bottom rim after hover-revealing Golden Weft, or
                // before WindowServer commits `ignoresMouseEvents = false`). Never sees events delivered to our own
                // `IslandPanel` or `WeaveWeftPanel`.
                dormantScrollMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.scrollWheel]) { [weak self] event in
                    MainActor.assumeIsolated {
                        _ = self?.handleFallbackDormantScroll(event)
                    }
                }
            }
            if dormantLocalScrollMonitor == nil {
                // Complementary local observer when WeavePivot is active and a dormant notch pull lands on the menu
                // bar (`event.window == nil`) or top edge outside `IslandPanel`. Never intercepts `WeaveWeftPanel`
                // card scrolling or `IslandPanel` itself (handled directly in `IslandPanel.sendEvent`).
                dormantLocalScrollMonitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel]) { [weak self] event in
                    guard let self else { return event }
                    guard event.window !== self.panel, !(event.window is WeaveWeftPanel) else {
                        return event
                    }
                    return self.handleFallbackDormantScroll(event) ? nil : event
                }
            }
        } else {
            removeDormantScrollMonitors()
        }
    }

    private func removeDormantScrollMonitors() {
        if let dormantScrollMonitor {
            NSEvent.removeMonitor(dormantScrollMonitor)
            self.dormantScrollMonitor = nil
        }
        if let dormantLocalScrollMonitor {
            NSEvent.removeMonitor(dormantLocalScrollMonitor)
            self.dormantLocalScrollMonitor = nil
        }
    }

    func handleFallbackDormantScroll(_ event: NSEvent) -> Bool {
        guard liveMonitoringEnabled,
              !JadeMenuPresenter.shared.isVisible,
              !JadePopoverPresenter.shared.isVisible,
              dragDetector.phase != .draggingFiles,
              !context.isDragMagnetActive,
              !pendingDropEnd,
              context.state != .error else {
            return false
        }

        let isCollapsed = context.state == .dormant || context.state == .awake
        if !isVerticalGestureActive {
            guard isCollapsed else { return false }
            let point = NSEvent.mouseLocation
            latestPointerLocation = point
            retargetToPointerScreenIfAllowed(point: point)
            guard layout.containsDormantVerticalPullPoint(
                point,
                currentlyInsideHover: context.pointerInside,
                isWeftVisible: isWeftVisible
            ) else {
                if event.phase == .ended || event.phase == .cancelled {
                    verticalPullRecognizer.reset()
                }
                return false
            }
        }

        let sample = IslandVerticalPullRecognizer.EventSample(
            isBeganOrMayBegin: event.phase == .began || event.phase == .mayBegin,
            isEndedOrCancelled: event.phase == .ended || event.phase == .cancelled,
            isMomentum: !event.momentumPhase.isEmpty,
            hasPreciseDeltas: event.hasPreciseScrollingDeltas,
            deltaX: event.scrollingDeltaX,
            deltaY: event.scrollingDeltaY,
            isDirectionInverted: event.isDirectionInvertedFromDevice,
            isInsideVerticalScrollable: false,
            timestamp: event.timestamp
        )
        return handleVerticalScrollSample(sample)
    }

    func removeDormantClickMonitor() {
        if let dormantClickMonitor {
            NSEvent.removeMonitor(dormantClickMonitor)
            self.dormantClickMonitor = nil
        }
        if let dormantLocalClickMonitor {
            NSEvent.removeMonitor(dormantLocalClickMonitor)
            self.dormantLocalClickMonitor = nil
        }
        removeDormantScrollMonitors()
    }

    func cancelAllTimers() {
        hoverWakeTimer?.invalidate()
        hoverWakeTimer = nil
        completionHoldTimer?.invalidate()
        completionHoldTimer = nil
        pointerExitCollapseTimer?.invalidate()
        pointerExitCollapseTimer = nil
        dropGraceTimer?.invalidate()
        dropGraceTimer = nil
        policyRestoreTimer?.invalidate()
        policyRestoreTimer = nil
        pouchDismissTimer?.invalidate()
        pouchDismissTimer = nil
        swallowResetTask?.cancel()
        swallowResetTask = nil
        wukongTemperamentResetTask?.cancel()
        wukongTemperamentResetTask = nil
        wukongMicroIdleTask?.cancel()
        wukongMicroIdleTask = nil
        motion.swallowWidthDelta = 0
        motion.wukongRakeLockTargetInPanel = nil
        handBackTimer?.invalidate()
        handBackTimer = nil
        goldRimAmbientActive = false
        pendingGoldRimPulse = false
    }

    func scheduleFloatingPouchDismiss() {
        pouchDismissTimer?.invalidate()
        pouchDismissTimer = Timer(timeInterval: 0.22, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.dismissFloatingPouch()
            }
        }
        if let pouchDismissTimer {
            RunLoop.main.add(pouchDismissTimer, forMode: .common)
        }
    }

    func dismissFloatingPouch() {
        pouchDismissTimer?.invalidate()
        pouchDismissTimer = nil
        shakeDetector.reset()
        floatingPouch.dismiss()
        isFloatingPouchVisible = false
    }

    func refreshAccessibilityFlags() {
        reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        reduceTransparency = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        syncGoldRimAmbientState()
    }

    /// Pure policy gate verifying whether dormant pointer clicks/scrolls on another display
    /// are permitted to migrate the Island window (`P2-19`).
    nonisolated static func allowsPointerDisplayRetargeting(
        policy: IslandDisplayPolicy,
        isLivePreviewActive: Bool
    ) -> Bool {
        policy == .followActivePointer && !isLivePreviewActive
    }

    func retargetToPointerScreenIfAllowed(point: CGPoint) {
        guard Self.allowsPointerDisplayRetargeting(
            policy: islandPreferences.displayPolicy,
            isLivePreviewActive: livePreviewMode != .off
        ),
              !layout.screenFrame.contains(point),
              let pointerScreen = NSScreen.screens.first(where: { $0.frame.contains(point) }) else {
            return
        }
        recomputeLayout(for: pointerScreen, animation: nil)
    }

    func activeScreen() -> NSScreen? {
        switch islandPreferences.displayPolicy {
        case .followActivePointer:
            let pointer = NSEvent.mouseLocation
            return NSScreen.screens.first { $0.frame.contains(pointer) } ?? NSScreen.main ?? NSScreen.screens.first
        case .builtInNotchOnly:
            return NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main ?? NSScreen.screens.first
        case .primaryDisplayOnly:
            return NSScreen.screens.first ?? NSScreen.main
        }
    }

    func recomputeLayout(for screen: NSScreen?, animation: Animation? = nil) {
        let previousExternalCompanion = layout.externalCompanionRect
        let nextLayout = resolveLayout(
            state: context.state,
            screen: screen,
            isDragMagnetActive: context.isDragMagnetActive,
            hasLiveDormantWings: hasLiveDormantWings,
            hasResidentCompanion: showsResidentWukong,
            usesWukongSymmetricWings: isWukongVisorEnabled,
            isPointerHoveringDormant: isHoveringDormantIsland,
            isWeftVisible: isWeftVisible,
            transientPulseMode: activeDormantTransientPulseMode,
            hasFlowDropSlots: !pinnedDropFlows.isEmpty,
            detachedPosition: islandPreferences.detachedPosition,
            expandedContent: expandedContentMetrics(for: context),
            resultPresentation: context.resultPresentation,
            cornerSoftness: appearance.cornerSoftness,
            sizePreset: islandPreferences.sizePreset,
            detachedStyle: islandPreferences.detachedStyle
        )
        if animation != nil && showsResidentWukong {
            if previousExternalCompanion != nil && nextLayout.externalCompanionRect == nil {
                motion.triggerWukongWingVault(enteringWing: true, reduceMotion: reduceMotion)
            } else if previousExternalCompanion == nil && nextLayout.externalCompanionRect != nil && context.state == .dormant {
                motion.triggerWukongWingVault(enteringWing: false, reduceMotion: reduceMotion)
            }
        }
        if let animation {
            JadeTransitionActivity.shared.markTransition(duration: 0.35)
            withAnimation(animation) {
                layout = nextLayout
            }
        } else {
            layout = nextLayout
        }
        applyResolvedLayoutToPanel(nextLayout, screen: screen)
    }

    /// Resolves target geometry for warm-layer pre-mounting while dormant without mutating live stage state.
    func prewarmLayout(for targetState: IslandDisplayState) -> IslandLayout {
        var previewContext = context
        previewContext.state = targetState
        return resolveLayout(
            state: targetState,
            screen: activeScreen(),
            isDragMagnetActive: false,
            hasLiveDormantWings: false,
            hasResidentCompanion: residentWukongActive(for: previewContext),
            usesWukongSymmetricWings: isWukongVisorEnabled,
            isPointerHoveringDormant: false,
            isWeftVisible: false,
            transientPulseMode: .none,
            hasFlowDropSlots: !pinnedDropFlows.isEmpty,
            detachedPosition: islandPreferences.detachedPosition,
            expandedContent: expandedContentMetrics(for: previewContext),
            resultPresentation: previewContext.resultPresentation,
            cornerSoftness: appearance.cornerSoftness,
            sizePreset: islandPreferences.sizePreset,
            detachedStyle: islandPreferences.detachedStyle
        )
    }

    func applyResolvedLayoutToPanel(_ nextLayout: IslandLayout, screen: NSScreen?) {
        if let screen, let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber {
            currentDisplayID = number.uint32Value
        }
        if let panel, panel.frame != nextLayout.panelFrame {
            panel.setFrame(nextLayout.panelFrame, display: false)
        }
        let previousIslandRect = panel?.activeHitCanvasRect ?? .zero
        panel?.activeHitCanvasRect = nextLayout.islandRect
        if previousIslandRect != nextLayout.islandRect {
            containerView?.invalidateHostingLayout()
        }
        panel?.companionHitCanvasRect = nextLayout.externalCompanionRect ?? .zero
        panel?.satelliteHitCanvasRect = nextLayout.satelliteOrbRect(
            hasBadge: activeSatelliteBadge != nil,
            isDragMagnetActive: context.isDragMagnetActive
        ) ?? .zero
        panel?.accessoryHitCanvasRect = nextLayout.belowAccessoryRect ?? .zero
        panel?.activeHitEarRadius = context.state == .dormant
            ? (nextLayout.mode == .notchFused ? 1.5 : 2)
            : nextLayout.earRadius
        panel?.activeHitBottomPadding = context.state == .dormant
            ? (isWeftVisible ? 0 : (nextLayout.mode == .notchFused ? 1.5 : 2))
            : 2
        if liveMonitoringEnabled {
            latestPointerLocation = NSEvent.mouseLocation
        }
        updatePanelMousePassthrough(pointer: latestPointerLocation)
    }

    func resolveLayout(
        state: IslandDisplayState,
        screen: NSScreen?,
        isDragMagnetActive: Bool = false,
        hasLiveDormantWings: Bool = false,
        hasResidentCompanion: Bool = false,
        usesWukongSymmetricWings: Bool? = nil,
        isPointerHoveringDormant: Bool = false,
        isWeftVisible: Bool = false,
        transientPulseMode: IslandDormantTransientPulseMode = .none,
        hasFlowDropSlots: Bool = false,
        detachedPosition: DetachedCapsulePosition = .center,
        expandedContent: IslandExpandedContentMetrics = .standard,
        resultPresentation: IslandResultPresentation = .expandedActionStrip,
        cornerSoftness: CornerSoftness = .warm,
        sizePreset: IslandSizePreset = .standard,
        detachedStyle: DetachedIslandStyle = .floatingPill
    ) -> IslandLayout {
        Self.resolveLayout(
            state: state,
            screen: screen,
            screenOverride: screenTopOverride,
            isDragMagnetActive: isDragMagnetActive,
            hasLiveDormantWings: hasLiveDormantWings,
            hasResidentCompanion: hasResidentCompanion,
            usesWukongSymmetricWings: usesWukongSymmetricWings,
            isPointerHoveringDormant: isPointerHoveringDormant,
            isWeftVisible: isWeftVisible,
            transientPulseMode: transientPulseMode,
            hasFlowDropSlots: hasFlowDropSlots,
            detachedPosition: detachedPosition,
            expandedContent: expandedContent,
            resultPresentation: resultPresentation,
            cornerSoftness: cornerSoftness,
            sizePreset: sizePreset,
            detachedStyle: detachedStyle
        )
    }

    static func resolveLayout(
        state: IslandDisplayState,
        screen: NSScreen?,
        screenOverride: IslandScreenTop? = nil,
        isDragMagnetActive: Bool = false,
        hasLiveDormantWings: Bool = false,
        hasResidentCompanion: Bool = false,
        usesWukongSymmetricWings: Bool? = nil,
        isPointerHoveringDormant: Bool = false,
        isWeftVisible: Bool = false,
        transientPulseMode: IslandDormantTransientPulseMode = .none,
        hasFlowDropSlots: Bool = false,
        detachedPosition: DetachedCapsulePosition = .center,
        expandedContent: IslandExpandedContentMetrics = .standard,
        resultPresentation: IslandResultPresentation = .expandedActionStrip,
        cornerSoftness: CornerSoftness = .warm,
        sizePreset: IslandSizePreset = .standard,
        detachedStyle: DetachedIslandStyle = .floatingPill
    ) -> IslandLayout {
        if let screenOverride,
           let computed = IslandLayoutEngine.layout(
               state: state,
               on: screenOverride,
               isDragMagnetActive: isDragMagnetActive,
               hasLiveDormantWings: hasLiveDormantWings,
               hasResidentCompanion: hasResidentCompanion,
               usesWukongSymmetricWings: usesWukongSymmetricWings,
               isPointerHoveringDormant: isPointerHoveringDormant,
               isWeftVisible: isWeftVisible,
               transientPulseMode: transientPulseMode,
               hasFlowDropSlots: hasFlowDropSlots,
               detachedPosition: detachedPosition,
               expandedContent: expandedContent,
               resultPresentation: resultPresentation,
               cornerSoftness: cornerSoftness,
               sizePreset: sizePreset,
               detachedStyle: detachedStyle
           ) {
            return computed
        }
        if let screen {
            let screenID = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
            let model = IslandScreenTop(
                displayID: screenID,
                screenFrame: screen.frame,
                visibleFrame: screen.visibleFrame,
                safeAreaTop: screen.safeAreaInsets.top,
                auxLeft: screen.auxiliaryTopLeftArea,
                auxRight: screen.auxiliaryTopRightArea,
                backingScale: screen.backingScaleFactor
            )
            if let computed = IslandLayoutEngine.layout(
                state: state,
                on: model,
                isDragMagnetActive: isDragMagnetActive,
                hasLiveDormantWings: hasLiveDormantWings,
                hasResidentCompanion: hasResidentCompanion,
                usesWukongSymmetricWings: usesWukongSymmetricWings,
                isPointerHoveringDormant: isPointerHoveringDormant,
                isWeftVisible: isWeftVisible,
                transientPulseMode: transientPulseMode,
                hasFlowDropSlots: hasFlowDropSlots,
                detachedPosition: detachedPosition,
                expandedContent: expandedContent,
                resultPresentation: resultPresentation,
                cornerSoftness: cornerSoftness,
                sizePreset: sizePreset,
                detachedStyle: detachedStyle
            ) {
                return computed
            }
        }

        let fallbackScreen = IslandScreenTop(
            displayID: 0,
            screenFrame: CGRect(x: 0, y: 0, width: 1440, height: 900),
            visibleFrame: CGRect(x: 0, y: 0, width: 1440, height: 875),
            safeAreaTop: 0,
            auxLeft: nil,
            auxRight: nil,
            backingScale: 2.0
        )
        return IslandLayoutEngine.layout(
            state: state,
            on: fallbackScreen,
            isDragMagnetActive: isDragMagnetActive,
            hasLiveDormantWings: hasLiveDormantWings,
            hasResidentCompanion: hasResidentCompanion,
            usesWukongSymmetricWings: usesWukongSymmetricWings,
            isPointerHoveringDormant: isPointerHoveringDormant,
            isWeftVisible: isWeftVisible,
            transientPulseMode: transientPulseMode,
            hasFlowDropSlots: hasFlowDropSlots,
            detachedPosition: detachedPosition,
            expandedContent: expandedContent,
            resultPresentation: resultPresentation,
            cornerSoftness: cornerSoftness,
            sizePreset: sizePreset,
            detachedStyle: detachedStyle
        )!
    }
}

@MainActor
final class NoOpShortcutRegistrar: GlobalShortcutRegistrar {
    private var nextID: UInt32 = 1

    func register(
        combination: KeyCombination,
        handler: @escaping @MainActor () -> Void
    ) -> GlobalShortcutRegistrationResult {
        _ = combination
        _ = handler
        let token = GlobalShortcutRegistrationToken(id: nextID)
        nextID &+= 1
        return .registered(token)
    }

    func unregister(token: GlobalShortcutRegistrationToken) {
        _ = token
    }

    func unregisterAll() {}
}
