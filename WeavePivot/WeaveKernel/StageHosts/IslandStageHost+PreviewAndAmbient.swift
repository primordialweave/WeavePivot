import AppKit
import Observation
import SwiftUI
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveDesignSystem
import WeaveMediaUI

/// Lightweight recent item rendered inside the expanded Weave Island Shelf compartment.

@MainActor
extension IslandStageHost {
    /// Locks or releases the real top-edge `IslandPanel` for WYSIWYG live preview in Settings → Weave Island (`ADR-024`).
    /// Never takes keyboard focus away from the Settings window (`holdsKey = false`).
    func setLivePreviewMode(_ mode: IslandLivePreviewMode) {
        guard livePreviewMode != mode else { return }
        livePreviewMode = mode
        if mode == .off {
            previewTaskBeamTask?.cancel()
            previewTaskBeamTask = nil
            previewTaskBeamActive = false
            if latestResultPreview?.assetUUID == nil && latestResultPreview?.summary == text("settings.island.preview.sampleResult") {
                latestResultPreview = nil
            }
            if context.state != .dormant {
                dispatch(.escapePressed)
            } else {
                recomputeLayout(for: activeScreen(), animation: IslandMotion.collapse(
                    reduceMotion: reduceMotion,
                    rhythm: appearance.motionRhythm,
                    style: islandPreferences.motionStyle
                ))
            }
            syncFullScreenVisibility()
            syncGoldRimAmbientState()
            return
        }

        if isWeftVisible {
            onWeftDismissRequested?()
        }
        applyLivePreviewPresentation(mode, animate: true)
    }

    /// Triggers a live 120 Hz Metal jade ripple directly on the top-edge island from Settings preview controls.
    func previewTriggerRipple() {
        if livePreviewMode == .off {
            setLivePreviewMode(.compact)
        }
        if JadeRippleSpec.isEnabled(reduceMotion: reduceMotion) {
            motion.rippleToken &+= 1
        }
        performHaptic(.confirmation)
    }

    /// Triggers a live return-flight thumbnail & Liquid Swallow impulse into the top-edge island from Settings.
    func previewTriggerReturnFlight() {
        if livePreviewMode != .off && livePreviewMode != .sneakPeek {
            setLivePreviewMode(.sneakPeek)
        }
        let screenFrame = layout.screenFrame
        let source = CGPoint(x: screenFrame.midX, y: screenFrame.midY + 40)
        let target = CGPoint(x: layout.islandScreenRect.midX, y: layout.islandScreenRect.minY + 4)
        let optics = effectiveIslandOptics
        let useWukongRake = islandPreferences.companionMode.usesRuyiStaffProps
        if liveMonitoringEnabled {
            if useWukongRake && !reduceMotion {
                motion.clearWukongDizzyAndIdleForRake()
                let targetInPanel = screenPointToPanelCanvas(source)
                motion.wukongRakeLockTargetInPanel = targetInPanel
            }
            flightController.present(
                from: source,
                to: target,
                screenFrame: screenFrame,
                sourceScreenID: currentDisplayID,
                islandScreenID: currentDisplayID,
                reduceMotion: reduceMotion,
                useWukongRake: useWukongRake,
                thumbnail: nil,
                kind: .image,
                accentColor: optics.body,
                accentHighlight: optics.crown,
                onNearArrival: { [weak self] in
                    self?.triggerSwallowReceptiveDip()
                },
                onArrived: { [weak self] in
                    self?.motion.wukongRakeLockTargetInPanel = nil
                    self?.triggerSwallowSettle()
                    if let self, JadeRippleSpec.isEnabled(reduceMotion: self.reduceMotion) {
                        self.motion.rippleToken &+= 1
                    }
                }
            )
        }
        performHaptic(.confirmation)
    }

    /// Triggers a 3.6 s live preview of the GPU `JadeBorderBeam` contour light and macOS 26
    /// `GlassEffectContainer` satellite pearl directly on the top-edge island (`ADR-024` Phase 3).
    /// Uses a cancellable Swift `Task` with generation token (`MOT-03` compliant, zero `Timer`).
    func previewTriggerTaskBeam() {
        if livePreviewMode == .off || livePreviewMode == .expanded || livePreviewMode == .dropDock {
            setLivePreviewMode(.compact)
        }
        previewTaskBeamTask?.cancel()
        previewTaskBeamGeneration &+= 1
        let token = previewTaskBeamGeneration
        previewTaskBeamActive = true
        syncSatelliteHitRect()
        performHaptic(.confirmation)
        previewTaskBeamTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(3.6))
            guard let self, self.previewTaskBeamGeneration == token else { return }
            self.previewTaskBeamActive = false
            self.previewTaskBeamTask = nil
            self.syncSatelliteHitRect()
        }
    }

    /// Active status badge shown inside the macOS 26 Liquid Glass satellite orb (`ADR-024` Phase 3).
    /// Priority: running tasks > active paste queue > Mist Shield (gated by `showsTrailingHairClone`, and by `showsDormantLiveWings` when dormant).
    var activeSatelliteBadge: IslandSatelliteBadgeModel? {
        guard islandPreferences.showsTrailingHairClone else { return nil }
        if isWeftVisible || context.isDragMagnetActive || context.state == .expanded || context.state == .error {
            return nil
        }
        if context.state == .dormant && !islandPreferences.showsDormantLiveWings && !previewTaskBeamActive {
            return nil
        }
        if context.state == .dormant && activeDormantTransientPulseMode != .none {
            return nil
        }
        if context.activeTasks > 0 {
            return .activeTask(count: context.activeTasks)
        }
        if previewTaskBeamActive {
            return .activeTask(count: 1)
        }
        if hasPendingPasteQueueItems {
            return .pasteQueue(count: pasteQueueCount)
        }
        if let pulse = activeTransientPulse {
            return .widget(
                widgetID: pulse.widgetID ?? pulse.pluginID,
                iconName: pulse.iconName,
                badgeText: nil,
                isUrgent: pulse.priority >= 25
            )
        }
        if mistEnabled && context.state != .dormant {
            return .mistActive
        }
        if !mistEnabled, let wing = activeWidgetLiveWing {
            let badgeText = wing.badgeCount.flatMap { $0 > 0 ? "\($0)" : nil }
            return .widget(
                widgetID: wing.widgetID,
                iconName: wing.iconName,
                badgeText: badgeText,
                isUrgent: wing.priority >= 20
            )
        }
        return nil
    }

    /// Localized VoiceOver label describing the trailing satellite button's live state and destination.
    func satelliteAccessibilityLabel(for badge: IslandSatelliteBadgeModel) -> String {
        switch badge {
        case .activeTask(let count):
            return "\(text("island.satellite.a11y.activeTasks")), \(count)"
        case .pasteQueue(let count):
            return "\(text("island.satellite.a11y.pasteQueue")), \(count)"
        case .mistActive:
            return text("island.satellite.a11y.mistActive")
        case .widget(let widgetID, _, let badgeText, _):
            let title: String
            if let desc = descriptor(forWidgetID: widgetID) {
                let pluginID = desc.pluginID == "builtin.system" ? nil : desc.pluginID
                title = text(desc.displayNameKey, pluginID: pluginID)
            } else {
                title = text("island.satellite.a11y.liveWidget")
            }
            if let badgeText, !badgeText.isEmpty {
                return "\(title), \(badgeText)"
            }
            return title
        }
    }

    /// Canvas-local bounds of the trailing satellite pearl when visible, else `nil`.
    var activeSatelliteCanvasRect: CGRect? {
        layout.satelliteOrbRect(
            hasBadge: activeSatelliteBadge != nil,
            isDragMagnetActive: context.isDragMagnetActive
        )
    }

    /// Single source of truth for whether audio playback is active and visible on Weave Island.
    /// Strictly `false` while Mist Shield is active; also honors direct `activeWidgetLiveWing` assignments.
    var isMediaPlaybackActive: Bool {
        guard !mistEnabled else { return false }
        return hasMediaPlaybackLiveWing
            || (activeWidgetLiveWing?.widgetID.localizedCaseInsensitiveContains("media") == true)
    }

    /// Cycle duration for the GPU dormant golden silk rim sweep: accelerates smoothly while audio plays.
    var goldRimAmbientCycleDuration: CFTimeInterval {
        isMediaPlaybackActive
            ? DormantGoldRimPalette.ambientMediaPlaybackDuration
            : DormantGoldRimPalette.ambientDefaultDuration
    }

    /// Whether the GPU CoreAnimation `JadeBorderBeam` contour light should actively orbit the island rim.
    var showsJadeBorderBeam: Bool {
        guard (context.activeTasks > 0 || previewTaskBeamActive),
              !isWeftVisible,
              !isScreenAsleep,
              !isSessionInactive,
              !isPanelOccluded else {
            return false
        }
        return true
    }

    /// Whether active audio playback drives an accelerated golden perimeter flow on open/hovered Island states.
    var showsMediaGoldRimBeam: Bool {
        guard isMediaPlaybackActive,
              (context.state != .dormant || isHoveringDormantIsland),
              goldRimStyle != .hidden,
              !isWeftVisible,
              !isScreenAsleep,
              !isSessionInactive,
              !isPanelOccluded,
              !ProcessInfo.processInfo.isLowPowerModeEnabled else {
            return false
        }
        return true
    }

    /// Cycle duration for the GPU perimeter comet beam: accelerates cleanly while audio plays.
    var borderBeamCycleDuration: CFTimeInterval {
        isMediaPlaybackActive
            ? IslandJadeBorderBeamLayerView.mediaPlaybackCycleDuration
            : IslandJadeBorderBeamLayerView.defaultCycleDuration
    }

    /// Handles a tap on the trailing Liquid Glass satellite pearl by expanding straight into the matching compartment.
    func handleSatelliteTap() {
        guard let badge = activeSatelliteBadge else { return }
        performHaptic(.confirmation)
        switch badge {
        case .activeTask:
            dispatch(.compartmentSelected(.activity))
        case .pasteQueue:
            dispatch(.compartmentSelected(.shelf))
        case .mistActive:
            dispatch(.compartmentSelected(.hub))
        case .widget(let widgetID, _, _, _):
            if activePluginCompartmentDescriptors.contains(where: { $0.id == widgetID }) {
                selectPluginCompartment(widgetID)
            } else {
                dispatch(.compartmentSelected(.hub))
                refreshActiveIslandWidgetSnapshots()
            }
        }
    }

    func syncSatelliteHitRect() {
        panel?.satelliteHitCanvasRect = activeSatelliteCanvasRect ?? .zero
        updatePanelMousePassthrough(pointer: latestPointerLocation)
    }

    func applyLivePreviewPresentation(_ mode: IslandLivePreviewMode, animate: Bool) {
        hoverWakeTimer?.invalidate()
        hoverWakeTimer = nil
        completionHoldTimer?.invalidate()
        completionHoldTimer = nil
        pointerExitCollapseTimer?.invalidate()
        pointerExitCollapseTimer = nil

        var nextContext = context
        nextContext.holdsKey = false
        nextContext.isDragMagnetActive = false
        nextContext.isDropHovered = false
        nextContext.hoveredDropZone = nil
        nextContext.errorMessage = nil

        switch mode {
        case .off:
            return
        case .dormantRim:
            nextContext.state = .dormant
        case .compact:
            nextContext.state = .compact
        case .expanded:
            nextContext.state = .expanded
            nextContext.activeCompartment = islandPreferences.defaultCompartment
        case .dropDock:
            nextContext.state = .awake
            nextContext.isDragMagnetActive = true
        case .sneakPeek:
            nextContext.state = .result
            nextContext.resultPresentation = islandPreferences.sneakPeekStyle == .inlineWings
                ? .inlineWings
                : .sneakPeekSlim
            if latestResultPreview == nil {
                latestResultPreview = IslandResultPreview(
                    assetUUID: nil,
                    kind: .image,
                    summary: text("settings.island.preview.sampleResult"),
                    isPinned: false,
                    destination: .desk
                )
            }
        }

        let screen = activeScreen()
        let nextLayout = resolveLayout(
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
        let anim = animate ? transitionAnimation(from: context.state, to: nextContext.state, isSameStateResize: true) : nil
        if let anim {
            withAnimation(anim) {
                context = nextContext
                layout = nextLayout
                motion.pullDeltaY = 0
                motion.pullWidthDelta = 0
            }
        } else {
            context = nextContext
            layout = nextLayout
            motion.pullDeltaY = 0
            motion.pullWidthDelta = 0
        }
        applyResolvedLayoutToPanel(nextLayout, screen: screen)
        panel?.alphaValue = 1
        panel?.releaseKeyboard()
        if liveMonitoringEnabled {
            panel?.orderFrontRegardless()
        }
        syncGoldRimAmbientState()
        if mode == .expanded {
            refreshActiveIslandWidgetSnapshots()
        }
        if mode == .dormantRim {
            goldRimPulseToken &+= 1
        }
    }

    func syncFullScreenVisibility() {
        guard let panel else { return }
        let shouldHide = liveMonitoringEnabled
            && livePreviewMode == .off
            && isFrontmostFullScreen
            && islandPreferences.fullScreenPolicy == .hideCompletely
            && context.state == .dormant
        let targetAlpha: CGFloat = shouldHide ? 0 : 1
        if abs(panel.alphaValue - targetAlpha) > 0.01 {
            panel.alphaValue = targetAlpha
        }
    }

    /// Synchronizes `NSWindow.sharingType` for screen-capture stealth (`ADR-024`).
    /// On macOS 26/27 AppKit treats `sharingType = .none` as a one-way latch on an existing `NSWindow`
    /// (writing `.readOnly` back is silently ignored). When restoring capture visibility, transparently
    /// rebuild the `IslandPanel` host and replace the old panel without flicker.
    func syncPanelSharingType(hidden: Bool) {
        guard let existingPanel = panel else { return }
        let targetSharing: NSWindow.SharingType = hidden ? .none : .readOnly
        guard existingPanel.sharingType != targetSharing else { return }
        existingPanel.sharingType = targetSharing
        guard existingPanel.sharingType != targetSharing, !hidden else { return }

        let rebuilt = IslandPanel(frame: layout.panelFrame)
        let freshContainer = IslandHostContainerView(
            rootView: AnyView(IslandStageView(host: self)),
            callbacks: panelCallbacks
        )
        rebuilt.contentView = freshContainer
        rebuilt.setFrame(layout.panelFrame, display: false)
        rebuilt.ignoresMouseEvents = existingPanel.ignoresMouseEvents
        rebuilt.holdsKey = existingPanel.holdsKey
        rebuilt.alphaValue = existingPanel.alphaValue
        rebuilt.activeHitCanvasRect = existingPanel.activeHitCanvasRect
        rebuilt.companionHitCanvasRect = existingPanel.companionHitCanvasRect
        rebuilt.satelliteHitCanvasRect = existingPanel.satelliteHitCanvasRect
        rebuilt.accessoryHitCanvasRect = existingPanel.accessoryHitCanvasRect
        rebuilt.activeHitEarRadius = existingPanel.activeHitEarRadius
        rebuilt.activeHitBottomPadding = existingPanel.activeHitBottomPadding
        rebuilt.horizontalScrollExclusionCanvasRect = existingPanel.horizontalScrollExclusionCanvasRect
        rebuilt.sharingType = .readOnly
        let shouldRestoreKey = existingPanel.isKeyWindow && rebuilt.holdsKey
        rebuilt.orderFrontRegardless()

        existingPanel.holdsKey = false
        self.panel = rebuilt
        self.containerView = freshContainer
        if shouldRestoreKey {
            rebuilt.makeKeyAndOrderFront(nil)
        } else {
            existingPanel.releaseKeyboard(immediate: true)
        }
        existingPanel.orderOut(nil)
        existingPanel.contentView = nil
        if liveMonitoringEnabled {
            installPanelOcclusionObserver(for: rebuilt)
        }
    }

    func installPanelOcclusionObserver(for panel: IslandPanel) {
        if let panelOcclusionObserver {
            NotificationCenter.default.removeObserver(panelOcclusionObserver)
            self.panelOcclusionObserver = nil
        }
        panelOcclusionObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeOcclusionStateNotification,
            object: panel,
            queue: .main
        ) { [weak self, weak panel] _ in
            MainActor.assumeIsolated {
                guard let self, let panel else { return }
                let occluded = !panel.isVisible || !panel.occlusionState.contains(.visible)
                if self.isPanelOccluded != occluded {
                    self.isPanelOccluded = occluded
                    self.syncGoldRimAmbientState()
                }
            }
        }
    }

    func setWeftVisible(_ visible: Bool) {
        guard isWeftVisible != visible else { return }
        // Cancel any pending dormant hover wake on both reveal and dismiss so a queued wake can never
        // re-fire immediately after Weft opens or closes.
        hoverWakeTimer?.invalidate()
        hoverWakeTimer = nil

        if visible {
            pendingGoldRimPulse = false
            if isWukongVisorEnabled && !mistEnabled {
                let gain = CGFloat(islandPreferences.companionLiveliness.motionGain)
                motion.applyWukongShellImpulse(
                    earVelocity: 6.4 * gain,
                    jellyVelocity: 5.6 * gain,
                    tailVelocity: 6.2 * gain,
                    reduceMotion: reduceMotion
                )
            }
            if context.state == .dormant {
                let screen = activeScreen()
                let nextLayout = resolveLayout(
                    state: context.state,
                    screen: screen,
                    isDragMagnetActive: context.isDragMagnetActive,
                    hasLiveDormantWings: liveDormantWingsActive(for: context, weftVisible: true),
                    hasResidentCompanion: showsResidentWukong,
                    usesWukongSymmetricWings: isWukongVisorEnabled,
                    isPointerHoveringDormant: dormantHoverBloomActive(for: context, weftVisible: true),
                    isWeftVisible: true,
                    transientPulseMode: .none,
                    hasFlowDropSlots: !pinnedDropFlows.isEmpty,
                    detachedPosition: islandPreferences.detachedPosition,
                    expandedContent: expandedContentMetrics(for: context),
                    resultPresentation: context.resultPresentation,
                    cornerSoftness: appearance.cornerSoftness,
                    sizePreset: islandPreferences.sizePreset,
                    detachedStyle: islandPreferences.detachedStyle
                )
                let animation = WeaveMotion.hoverWake.animation(reduceMotion: reduceMotion)
                if showsResidentWukong,
                   layout.externalCompanionRect != nil,
                   nextLayout.externalCompanionRect == nil {
                    motion.triggerWukongWingVault(enteringWing: true, reduceMotion: reduceMotion)
                }
                if let animation {
                    withAnimation(animation) {
                        isWeftVisible = true
                        layout = nextLayout
                    }
                } else {
                    isWeftVisible = true
                    layout = nextLayout
                }
                applyResolvedLayoutToPanel(nextLayout, screen: screen)
            } else {
                isWeftVisible = true
                updatePanelMousePassthrough(pointer: latestPointerLocation)
            }
        } else {
            if context.state == .dormant {
                let screen = activeScreen()
                let nextLiveDormantWings = liveDormantWingsActive(for: context, weftVisible: false)
                let nextPointerInside: Bool
                if let pointer = liveMonitoringEnabled ? NSEvent.mouseLocation : latestPointerLocation {
                    let winglessProbe = resolveLayout(
                        state: .dormant,
                        screen: screen,
                        isDragMagnetActive: false,
                        hasLiveDormantWings: nextLiveDormantWings,
                        hasResidentCompanion: showsResidentWukong,
                        usesWukongSymmetricWings: isWukongVisorEnabled,
                        isPointerHoveringDormant: false,
                        isWeftVisible: false,
                        transientPulseMode: dormantTransientPulseMode(for: context, weftVisible: false),
                        hasFlowDropSlots: !pinnedDropFlows.isEmpty,
                        detachedPosition: islandPreferences.detachedPosition,
                        expandedContent: expandedContentMetrics(for: context),
                        resultPresentation: context.resultPresentation,
                        cornerSoftness: appearance.cornerSoftness,
                        sizePreset: islandPreferences.sizePreset,
                        detachedStyle: islandPreferences.detachedStyle
                    )
                    nextPointerInside = winglessProbe.containsInHoverZone(pointer, currentlyInside: false)
                } else {
                    nextPointerInside = false
                }

                var nextContext = context
                nextContext.pointerInside = nextPointerInside
                let nextLayout = resolveLayout(
                    state: nextContext.state,
                    screen: screen,
                    isDragMagnetActive: nextContext.isDragMagnetActive,
                    hasLiveDormantWings: nextLiveDormantWings,
                    hasResidentCompanion: showsResidentWukong,
                    usesWukongSymmetricWings: isWukongVisorEnabled,
                    isPointerHoveringDormant: dormantHoverBloomActive(for: nextContext, weftVisible: false),
                    isWeftVisible: false,
                    transientPulseMode: dormantTransientPulseMode(for: nextContext, weftVisible: false),
                    hasFlowDropSlots: !pinnedDropFlows.isEmpty,
                    detachedPosition: islandPreferences.detachedPosition,
                    expandedContent: expandedContentMetrics(for: nextContext),
                    resultPresentation: nextContext.resultPresentation,
                    cornerSoftness: appearance.cornerSoftness,
                    sizePreset: islandPreferences.sizePreset,
                    detachedStyle: islandPreferences.detachedStyle
                )
                let animation = WeaveMotion.hoverWake.animation(reduceMotion: reduceMotion)
                if showsResidentWukong,
                   layout.externalCompanionRect == nil,
                   nextLayout.externalCompanionRect != nil {
                    motion.triggerWukongWingVault(enteringWing: false, reduceMotion: reduceMotion)
                }
                if !nextPointerInside && motion.wukongRakeLockTargetInPanel == nil {
                    wukongTemperamentResetTask?.cancel()
                    wukongPokeTracker.reset()
                    wukongShakeDetector.reset()
                    motion.snapWukongToDormantRest()
                }
                // Commit Weft visibility, pointer state, and resting layout atomically in ONE animation
                // transaction so the collar silhouette and dormant gold rim always retract cleanly together.
                if let animation {
                    withAnimation(animation) {
                        isWeftVisible = false
                        context.pointerInside = nextPointerInside
                        layout = nextLayout
                    }
                } else {
                    isWeftVisible = false
                    context.pointerInside = nextPointerInside
                    layout = nextLayout
                }
                applyResolvedLayoutToPanel(nextLayout, screen: screen)
                if !nextPointerInside {
                    resumeDeferredTransientPulseDismissIfNeeded()
                }
            } else {
                isWeftVisible = false
                if context.state == .awake && !context.isDragMagnetActive && !isVerticalGestureActive {
                    dispatch(.pointerLeft)
                }
                if !context.pointerInside {
                    resumeDeferredTransientPulseDismissIfNeeded()
                }
                if context.state == .dormant {
                    recomputeLayout(
                        for: activeScreen(),
                        animation: WeaveMotion.hoverWake.animation(reduceMotion: reduceMotion)
                    )
                } else {
                    updatePanelMousePassthrough(pointer: latestPointerLocation)
                }
            }
        }
        syncGoldRimAmbientState()
        syncDormantScrollMonitors()
        syncWukongWakeMicroIdleLoop()
    }

    /// True while `DormantGoldRimLayerView` is mounted on the Island shell (not hidden under Weft in `.dormant`
    /// and not replaced by a higher-priority task or media perimeter beam).
    private var isGoldRimVisibleInCurrentState: Bool {
        guard !showsJadeBorderBeam else { return false }
        if context.state != .dormant && showsMediaGoldRimBeam {
            return false
        }
        return context.state != .dormant || !isWeftVisible
    }

    /// Plays a one-shot 1.2s GPU-composited shimmering silk sweep along the Island gold rim (`ADR-021`, `CLP-12`).
    /// Uses `DormantGoldRimNSView` CoreAnimation layers (`ISL-MT-23`): 0 timers and ~0% idle CPU.
    /// If the gold rim is temporarily replaced (e.g., Weft hanging or task beam), defers `.result` pulses
    /// until the gold rim returns so the golden sweep is never silently dropped.
    func triggerGoldRimPulse() {
        guard liveMonitoringEnabled,
              goldRimStyle != .hidden,
              !reduceMotion,
              !isScreenAsleep,
              !isSessionInactive,
              !isPanelOccluded,
              !ProcessInfo.processInfo.isLowPowerModeEnabled else {
            pendingGoldRimPulse = false
            return
        }
        guard isGoldRimVisibleInCurrentState else {
            if context.state == .result {
                pendingGoldRimPulse = true
            }
            return
        }
        pendingGoldRimPulse = false
        let previousFullScreen = isFrontmostFullScreen
        refreshFullScreenStateIfStale(force: false)
        if previousFullScreen != isFrontmostFullScreen {
            syncGoldRimAmbientState()
        }
        if isFrontmostFullScreen && islandPreferences.fullScreenPolicy != .keepActive {
            return
        }
        goldRimPulseToken &+= 1
    }

    func refreshFullScreenStateIfStale(force: Bool, screen: NSScreen? = nil) {
        let now = ProcessInfo.processInfo.systemUptime
        guard force || (now - lastFullScreenCheckUptime) >= 1.0 else { return }
        lastFullScreenCheckUptime = now
        isFrontmostFullScreen = WeaveWeftFullScreenDetector.isFrontmostAppFullScreen(on: screen ?? activeScreen())
        syncFullScreenVisibility()
    }

    func syncGoldRimAmbientState() {
        if isScreenAsleep || isSessionInactive || isPanelOccluded || reduceMotion || goldRimStyle == .hidden || ProcessInfo.processInfo.isLowPowerModeEnabled {
            pendingGoldRimPulse = false
        }
        if pendingGoldRimPulse && isGoldRimVisibleInCurrentState {
            pendingGoldRimPulse = false
            // Defer token bump onto the next main runloop turn so SwiftUI mounts `DormantGoldRimNSView`
            // first, ensuring the deferred pulse plays cleanly on the fresh view.
            DispatchQueue.main.async { [weak self] in
                self?.triggerGoldRimPulse()
            }
        }
        let allowInFullScreen = islandPreferences.fullScreenPolicy == .keepActive || livePreviewMode == .dormantRim
        let wantsAmbientFlow = (goldRimStyle == .ambientFlow)
            || (isMediaPlaybackActive && goldRimStyle != .hidden)
        let shouldRunAmbient = liveMonitoringEnabled
            && wantsAmbientFlow
            && isGoldRimVisibleInCurrentState
            && !reduceMotion
            && !isScreenAsleep
            && !isSessionInactive
            && !isPanelOccluded
            && (!isFrontmostFullScreen || allowInFullScreen)
            && !ProcessInfo.processInfo.isLowPowerModeEnabled

        if goldRimAmbientActive != shouldRunAmbient {
            goldRimAmbientActive = shouldRunAmbient
        }
    }

    func openHubFromIsland() {
        // Launch Hub FIRST so `makeIslandLaunchSource()` captures the live Island anchor and
        // commits the 120 Hz GPU portal spring on Frame 0 before Island collapses.
        onOpenHub()
        scheduleIslandCollapseAfterWindowLaunch()
    }

    func openSettingsFromIsland() {
        if let onOpenIslandSettings {
            onOpenIslandSettings()
        } else {
            onOpenSettings()
        }
        scheduleIslandCollapseAfterWindowLaunch()
    }

    private func scheduleIslandCollapseAfterWindowLaunch() {
        if reduceMotion {
            dispatch(.outsideClicked)
            return
        }
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(48), tolerance: .milliseconds(12))
            self?.dispatch(.outsideClicked)
        }
    }

    var hasLiveDormantWings: Bool {
        liveDormantWingsActive(for: context)
    }

    /// True when Wukong resides as a standalone left-of-notch companion in wingless `.dormant`
    /// and vaults into the expanded left wing on hover / Weft / open states (`ADR-030` V4.4).
    var showsResidentWukong: Bool {
        residentWukongActive(for: context)
    }

    var isHoveringDormantIsland: Bool {
        dormantHoverBloomActive(for: context)
    }

    func residentWukongActive(for targetContext: IslandContext) -> Bool {
        _ = targetContext
        return islandPreferences.companionMode.showsWukongCharacter
    }

    func dormantHoverBloomActive(for targetContext: IslandContext, weftVisible: Bool? = nil) -> Bool {
        guard targetContext.state == .dormant, livePreviewMode == .off else { return false }
        if weftVisible ?? isWeftVisible {
            if let screen = activeScreen() {
                return screen.safeAreaInsets.top > 0
                    && screen.auxiliaryTopLeftArea != nil
                    && screen.auxiliaryTopRightArea != nil
            }
            return layout.mode == .notchFused
        }
        return targetContext.pointerInside
    }

    func liveDormantWingsActive(for targetContext: IslandContext, weftVisible: Bool? = nil) -> Bool {
        islandPreferences.showsDormantLiveWings
            && !(weftVisible ?? isWeftVisible)
            && (targetContext.activeTasks > 0
                || hasPendingPasteQueueItems
                || activeTransientPulse != nil
                || (!mistEnabled && activeWidgetLiveWing != nil))
    }

    var showsTransientPulseActionStrip: Bool {
        activeDormantTransientPulseMode == .actionBanner
            || activeDormantTransientPulseMode == .headsetCard
            || activeDormantTransientPulseMode == .agentCard
    }

    var activeDormantTransientPulseMode: IslandDormantTransientPulseMode {
        dormantTransientPulseMode(for: context)
    }

    func dormantTransientPulseMode(
        for targetContext: IslandContext,
        weftVisible: Bool? = nil,
        mistOverride: Bool? = nil,
        activeWingOverride: IslandWidgetLiveWingSnapshot?? = nil,
        transientPulseOverride: IslandTransientPulse?? = nil
    ) -> IslandDormantTransientPulseMode {
        guard targetContext.state == .dormant,
              islandPreferences.showsDormantLiveWings,
              !(weftVisible ?? isWeftVisible) else {
            return .none
        }
        let isMist = mistOverride ?? mistEnabled
        let pulse = transientPulseOverride ?? activeTransientPulse
        if targetContext.activeTasks == 0, let pulse {
            if pulse.headsetCard != nil {
                return .headsetCard
            }
            if pulse.agentCard != nil {
                return .agentCard
            }
            if !pulse.actions.isEmpty && !(isMist && pulse.isSensitive) {
                return .actionBanner
            }
            if pulse.progress != nil {
                return .wingHUD
            }
        }
        let wing = activeWingOverride ?? activeWidgetLiveWing
        if !isMist,
           targetContext.activeTasks == 0,
           !hasPendingPasteQueueItems,
           let wing,
           wing.progress != nil {
            return .wingHUD
        }
        return .none
    }

    /// Canonical single-source-of-truth invariant check verifying whether `layout` matches
    /// the resolved dormant width, height (notched & detached), and external Wukong perch (`ADR-034`).
    func dormantLayoutMatchesExpected(
        for targetContext: IslandContext? = nil,
        weftVisible: Bool? = nil,
        activeWingOverride: IslandWidgetLiveWingSnapshot?? = nil,
        mistOverride: Bool? = nil,
        transientPulseOverride: IslandTransientPulse?? = nil
    ) -> Bool {
        let ctx = targetContext ?? context
        guard ctx.state == .dormant else { return true }
        let effectiveWeft = weftVisible ?? isWeftVisible
        let effectiveMist = mistOverride ?? mistEnabled
        let effectivePulse = transientPulseOverride ?? activeTransientPulse
        let effectiveWing = activeWingOverride ?? activeWidgetLiveWing
        let hasLive = islandPreferences.showsDormantLiveWings
            && !effectiveWeft
            && (ctx.activeTasks > 0
                || hasPendingPasteQueueItems
                || effectivePulse != nil
                || (!effectiveMist && effectiveWing != nil))
        let pulseMode = dormantTransientPulseMode(
            for: ctx,
            weftVisible: effectiveWeft,
            mistOverride: effectiveMist,
            activeWingOverride: .some(effectiveWing),
            transientPulseOverride: .some(effectivePulse)
        )
        let isHovering = dormantHoverBloomActive(for: ctx, weftVisible: effectiveWeft)
        let expectedSpec = IslandSizeSpec.spec(
            for: .dormant,
            gapWidth: layout.cameraExclusionRect?.width ?? 185,
            mode: layout.mode,
            isDragMagnetActive: false,
            hasLiveDormantWings: hasLive,
            hasResidentCompanion: residentWukongActive(for: ctx),
            usesWukongSymmetricWings: true,
            isPointerHoveringDormant: isHovering,
            isWeftVisible: effectiveWeft,
            transientPulseMode: pulseMode,
            cornerSoftness: appearance.cornerSoftness,
            sizePreset: islandPreferences.sizePreset,
            detachedStyle: islandPreferences.detachedStyle
        )
        if abs(layout.islandRect.width - expectedSpec.width) > 0.5 {
            return false
        }
        let expectedHeight: CGFloat
        if layout.mode == .notchFused {
            expectedHeight = layout.safeAreaTop + expectedSpec.belowNeckHeight
        } else if !hasLive && !isHovering && pulseMode == .none {
            switch islandPreferences.detachedStyle {
            case .floatingPill: expectedHeight = 28
            case .autoHideThread: expectedHeight = 4
            case .topDockedNotch: expectedHeight = 24
            }
        } else {
            let minDetachedBarHeight: CGFloat = isHovering ? 32 : 28
            expectedHeight = max(minDetachedBarHeight, expectedSpec.belowNeckHeight + 12)
        }
        if abs(layout.islandRect.height - expectedHeight) > 0.5 {
            return false
        }
        let expectedExternal = residentWukongActive(for: ctx)
            && !isHovering
            && !hasLive
            && pulseMode == .none
            && !(layout.mode == .detachedCapsule && islandPreferences.detachedStyle == .autoHideThread)
        if (layout.externalCompanionRect != nil) != expectedExternal {
            return false
        }
        return true
    }

    var hasPendingPasteQueueItems: Bool {
        pasteQueueActive && pasteQueueCount > 0
    }

    var availableCompartments: [IslandCompartment] {
        islandPreferences.enabledCompartments
    }

    var shouldShowActivityBadge: Bool {
        context.activeTasks > 0 || pasteQueueActive
    }

    func setAccentMaterial(_ material: JadeMaterial) {
        accentMaterial = material
    }

    /// Pure Weave Desk items filtered by the active Shelf kind pill (`ADR-025`).
    var filteredDeskShelfItems: [IslandShelfItem] {
        recentShelfItems.filter { shelfKindFilter.matches($0.kind) }
    }

    /// Enabled Hub Bento widget placements whose contributing plugins are currently active (`ADR-025`).
    var activeHubWidgets: [IslandWidgetPlacementConfig] {
        let descriptorByID = Dictionary(uniqueKeysWithValues: registeredIslandWidgets.map { ($0.id, $0) })
        return islandPreferences.widgetPlacements.compactMap { placement -> IslandWidgetPlacementConfig? in
            guard placement.enabled, placement.showInHub,
                  let desc = descriptorByID[placement.widgetID],
                  desc.placement.allowsHubGrid else {
                return nil
            }
            var clamped = placement
            if !desc.supportedSizes.contains(clamped.size) {
                clamped.size = desc.defaultSize
            }
            return clamped
        }
    }

    /// Active dedicated top-wing plugin compartment descriptors (capped at 4 to keep top notch wings airy).
    var activePluginCompartmentDescriptors: [IslandWidgetDescriptor] {
        let descriptorByID = Dictionary(uniqueKeysWithValues: registeredIslandWidgets.map { ($0.id, $0) })
        var ordered: [IslandWidgetDescriptor] = []
        for placement in islandPreferences.widgetPlacements where placement.enabled {
            guard let desc = descriptorByID[placement.widgetID],
                  desc.placement.allowsDedicatedCompartment else { continue }
            let compartmentOnly = !desc.placement.allowsHubGrid
            guard placement.showAsCompartment || (compartmentOnly && placement.showInHub) else { continue }
            ordered.append(desc)
            if ordered.count >= 4 { break }
        }
        return ordered
    }

    /// Dedicated plugin compartments displayed in the expanded Island top bar:
    /// pinned compartments (`activePluginCompartmentDescriptors`) plus any registered
    /// compartment-capable plugin opened on demand via shortcut, quick command, or Deep Link.
    var displayedPluginCompartmentDescriptors: [IslandWidgetDescriptor] {
        var result = activePluginCompartmentDescriptors
        if let activeID = context.activePluginCompartmentID,
           !result.contains(where: { $0.id == activeID }),
           let desc = descriptor(forWidgetID: activeID),
           desc.placement.allowsDedicatedCompartment {
            result.append(desc)
        }
        return result
    }

    /// Deterministic Bento grid layout for currently enabled Hub widgets, bounded to the active screen's elastic ceiling.
    var hubBentoSolution: IslandBentoGridSolution {
        bentoDeckSolution.gridSolution
    }

    /// Unified V4.2 Bento Smart Stack slot list (`ADR-030`).
    /// Honors explicit legacy `widgetPlacements` overrides when `bentoSlots` is untouched,
    /// while defaulting out-of-the-box to `IslandBentoSlotConfig.defaultBlackGoldLayout`.
    var effectiveBentoSlots: [IslandBentoSlotConfig] {
        let legacyHubPlacements = activeHubWidgets
        if !legacyHubPlacements.isEmpty && islandPreferences.bentoSlots == IslandBentoSlotConfig.defaultBlackGoldLayout {
            return legacyHubPlacements.map { placement in
                IslandBentoSlotConfig(
                    id: "slot.\(placement.widgetID)",
                    size: placement.size,
                    stackWidgetIDs: [placement.widgetID]
                )
            }
        }
        return islandPreferences.bentoSlots
    }

    /// Resolved V4.2 `4 × 2` Bento Smart Stack deck solution bounded to the active display's elastic ceiling.
    /// Passes `islandPreferences.sizePreset` and available vertical height so `1 × 1` cells remain strictly 1:1 square.
    var bentoDeckSolution: IslandBentoDeckSolution {
        let resolvedScreenTop: IslandScreenTop? = {
            if let screenTopOverride {
                return screenTopOverride
            }
            if let screen = activeScreen() {
                let screenID = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
                return IslandScreenTop(
                    displayID: screenID,
                    screenFrame: screen.frame,
                    visibleFrame: screen.visibleFrame,
                    safeAreaTop: screen.safeAreaInsets.top,
                    auxLeft: screen.auxiliaryTopLeftArea,
                    auxRight: screen.auxiliaryTopRightArea,
                    backingScale: screen.backingScaleFactor
                )
            }
            return nil
        }()

        let screenMaxWidth: Double
        let screenMaxGridHeight: Double?
        if let screenTop = resolvedScreenTop, screenTop.isUsable {
            screenMaxWidth = Double(IslandLayoutEngine.maxElasticWidth(for: screenTop))
            let maxBelowNeck = IslandLayoutEngine.maxElasticBelowNeckHeight(for: screenTop)
            let fusionMode: IslandFusionMode = screenTop.usableNotchGap != nil ? .notchFused : .detachedCapsule
            let chrome = IslandExpandedContentMetrics.chromeHeight(for: fusionMode)
                + IslandExpandedContentMetrics.bentoTopGutter
                + IslandExpandedContentMetrics.bentoBottomGutter
            screenMaxGridHeight = Double(max(180, maxBelowNeck - chrome))
        } else {
            screenMaxWidth = Double(IslandLayoutEngine.maxElasticBodyWidth)
            screenMaxGridHeight = nil
        }

        let systemIDs = Set(IslandSystemWidgetID.allCases.map(\.rawValue))
        let availableIDs: Set<String>? = registeredIslandWidgets.isEmpty
            ? nil
            : systemIDs.union(registeredIslandWidgets.filter { $0.placement.allowsHubGrid }.map(\.id))
        return IslandBentoDeckReducer.solve(
            slots: effectiveBentoSlots,
            availableWidgetIDs: availableIDs,
            maxCanvasWidth: screenMaxWidth,
            sizePreset: islandPreferences.sizePreset,
            maxGridHeight: screenMaxGridHeight
        )
    }
}
