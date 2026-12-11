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
    /// Priority: running tasks > active paste queue > Mist Shield (gated by `showsDormantLiveWings` when dormant).
    var activeSatelliteBadge: IslandSatelliteBadgeModel? {
        if isWeftVisible || context.isDragMagnetActive || context.state == .expanded || context.state == .error {
            return nil
        }
        if context.state == .dormant && !islandPreferences.showsDormantLiveWings && !previewTaskBeamActive {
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

    /// Canvas-local bounds of the trailing satellite pearl when visible, else `nil`.
    var activeSatelliteCanvasRect: CGRect? {
        layout.satelliteOrbRect(
            hasBadge: activeSatelliteBadge != nil,
            isDragMagnetActive: context.isDragMagnetActive
        )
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
        let nextLayout = Self.resolveLayout(
            state: nextContext.state,
            screen: screen,
            isDragMagnetActive: nextContext.isDragMagnetActive,
            hasLiveDormantWings: liveDormantWingsActive(for: nextContext),
            hasResidentCompanion: residentWukongActive(for: nextContext),
            isPointerHoveringDormant: dormantHoverBloomActive(for: nextContext),
            isWeftVisible: isWeftVisible,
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
            existingPanel.releaseKeyboard()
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
        isWeftVisible = visible
        if visible {
            pendingGoldRimPulse = false
            // Cancel any pending dormant hover wake so re-entering the notch while Weft is open never retriggers reveal.
            hoverWakeTimer?.invalidate()
            hoverWakeTimer = nil
        } else if context.state == .dormant {
            let screen = activeScreen()
            if let pointer = liveMonitoringEnabled ? NSEvent.mouseLocation : latestPointerLocation {
                let winglessProbe = Self.resolveLayout(
                    state: .dormant,
                    screen: screen,
                    isDragMagnetActive: false,
                    hasLiveDormantWings: hasLiveDormantWings,
                    hasResidentCompanion: showsResidentWukong,
                    isPointerHoveringDormant: false,
                    isWeftVisible: false,
                    hasFlowDropSlots: !pinnedDropFlows.isEmpty,
                    detachedPosition: islandPreferences.detachedPosition,
                    expandedContent: expandedContentMetrics(for: context),
                    resultPresentation: context.resultPresentation,
                    cornerSoftness: appearance.cornerSoftness,
                    sizePreset: islandPreferences.sizePreset,
                    detachedStyle: islandPreferences.detachedStyle
                )
                context.pointerInside = winglessProbe.containsInHoverZone(pointer, currentlyInside: false)
            } else {
                context.pointerInside = false
            }
            if !context.pointerInside && motion.wukongRakeLockTargetInPanel == nil {
                wukongTemperamentResetTask?.cancel()
                wukongPokeTracker.reset()
                wukongShakeDetector.reset()
                motion.snapWukongToDormantRest()
            }
        }
        if !visible && context.state == .awake && !context.isDragMagnetActive && !isVerticalGestureActive {
            dispatch(.pointerLeft)
        }
        // Weft and ordinary hover use different collar heights even when both show wings.
        if context.state == .dormant {
            recomputeLayout(
                for: activeScreen(),
                animation: WeaveMotion.hoverWake.animation(reduceMotion: reduceMotion)
            )
        } else {
            updatePanelMousePassthrough(pointer: latestPointerLocation)
        }
        syncGoldRimAmbientState()
        syncDormantScrollMonitors()
    }

    /// Plays a one-shot 1.2s GPU-composited shimmering silk sweep along the dormant gold rim (`ADR-021`, `CLP-12`).
    /// Uses `DormantGoldRimNSView` CoreAnimation layers (`ISL-MT-23`): 0 timers and ~0% idle CPU.
    /// If the island is currently showing a transient `.result` strip (e.g., right after screenshot capture),
    /// defers the pulse until it returns to `.dormant` so the golden sweep is never silently dropped.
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
        guard context.state == .dormant, !isWeftVisible else {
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
        if pendingGoldRimPulse && context.state == .dormant && !isWeftVisible {
            pendingGoldRimPulse = false
            // Defer token bump onto the next main runloop turn so SwiftUI mounts `DormantGoldRimNSView`
            // for `.dormant` first, ensuring the deferred pulse plays cleanly on the fresh view.
            DispatchQueue.main.async { [weak self] in
                self?.triggerGoldRimPulse()
            }
        }
        let allowInFullScreen = islandPreferences.fullScreenPolicy == .keepActive || livePreviewMode == .dormantRim
        let shouldRunAmbient = liveMonitoringEnabled
            && goldRimStyle == .ambientFlow
            && context.state == .dormant
            && !isWeftVisible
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
        dispatch(.outsideClicked)
        onOpenHub()
    }

    func openSettingsFromIsland() {
        dispatch(.outsideClicked)
        if let onOpenIslandSettings {
            onOpenIslandSettings()
        } else {
            onOpenSettings()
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

    func dormantHoverBloomActive(for targetContext: IslandContext) -> Bool {
        guard targetContext.state == .dormant, livePreviewMode == .off else { return false }
        if isWeftVisible {
            if let screen = activeScreen() {
                return screen.safeAreaInsets.top > 0
                    && screen.auxiliaryTopLeftArea != nil
                    && screen.auxiliaryTopRightArea != nil
            }
            return layout.mode == .notchFused
        }
        return targetContext.pointerInside
    }

    func liveDormantWingsActive(for targetContext: IslandContext) -> Bool {
        islandPreferences.showsDormantLiveWings
            && !isWeftVisible
            && (targetContext.activeTasks > 0 || hasPendingPasteQueueItems || (!mistEnabled && activeWidgetLiveWing != nil))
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
        for placement in islandPreferences.widgetPlacements where placement.enabled && placement.showAsCompartment {
            guard let desc = descriptorByID[placement.widgetID],
                  desc.placement.allowsDedicatedCompartment else { continue }
            ordered.append(desc)
            if ordered.count >= 4 { break }
        }
        return ordered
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
    var bentoDeckSolution: IslandBentoDeckSolution {
        let screenMaxWidth: Double = {
            if let screen = activeScreen() {
                return Double(min(IslandLayoutEngine.maxElasticBodyWidth, floor(screen.frame.width * 0.56)))
            }
            return Double(IslandLayoutEngine.maxElasticBodyWidth)
        }()
        let systemIDs = Set(IslandSystemWidgetID.allCases.map(\.rawValue))
        let availableIDs: Set<String>? = registeredIslandWidgets.isEmpty
            ? nil
            : systemIDs.union(registeredIslandWidgets.filter { $0.placement.allowsHubGrid }.map(\.id))
        return IslandBentoDeckReducer.solve(
            slots: effectiveBentoSlots,
            availableWidgetIDs: availableIDs,
            maxCanvasWidth: screenMaxWidth
        )
    }
}
