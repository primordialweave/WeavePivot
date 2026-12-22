import AppKit
import Observation
import SwiftUI
import UniformTypeIdentifiers
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveFlowEngine
import WeaveDesignSystem
import WeaveMediaUI

@MainActor
extension IslandStageHost {
    func updateTasks(_ models: [TaskProgressDisplayModel]) {
        let previousLive = hasLiveDormantWings
        let previousCount = activeTaskModels.count
        activeTaskModels = models
        context.activeTasks = models.filter { !$0.state.isTerminal }.count
        if previousLive != hasLiveDormantWings && context.state == .dormant {
            recomputeLayout(for: activeScreen(), animation: IslandMotion.peek(reduceMotion: reduceMotion, rhythm: appearance.motionRhythm))
        } else if previousCount != models.count && context.state == .expanded && context.activeCompartment == .activity && queryText.isEmpty {
            recomputeLayout(for: activeScreen(), animation: IslandMotion.compartmentSwitch(reduceMotion: reduceMotion, rhythm: appearance.motionRhythm))
        } else {
            syncSatelliteHitRect()
        }
    }

    func updatePasteQueue(active: Bool, count: Int, mode: PasteQueueMode) {
        let previousLive = hasLiveDormantWings
        let previousMode = activeDormantTransientPulseMode
        pasteQueueActive = active
        pasteQueueCount = max(0, count)
        pasteQueueMode = mode
        if context.state == .dormant
            && (previousLive != hasLiveDormantWings
                || previousMode != activeDormantTransientPulseMode
                || !dormantLayoutMatchesExpected()) {
            recomputeLayout(for: activeScreen(), animation: WeaveMotion.hoverWake.animation(reduceMotion: reduceMotion))
        } else {
            syncSatelliteHitRect()
        }
    }

    func cancelTask(id: UUID) {
        Task { @MainActor [weak self] in
            await self?.onCancelTask?(id)
        }
    }

    func togglePasteQueue() {
        onTogglePasteQueueRequested?()
    }

    func clearPasteQueue() {
        onClearPasteQueueRequested?()
    }

    func popPasteQueueNext() {
        triggerShortcut(.pasteQueueNext)
    }

    func togglePinShelfItem(_ item: IslandShelfItem) {
        guard let uuid = item.assetUUID else { return }
        Task { @MainActor [weak self] in
            await self?.onShelfTogglePin?(uuid, item.assetScope)
        }
    }

    func removeShelfItem(_ item: IslandShelfItem) {
        guard let uuid = item.assetUUID else { return }
        Task { @MainActor [weak self] in
            await self?.onShelfRemove?(uuid, item.assetScope)
        }
    }

    func promoteShelfItemToDesk(_ item: IslandShelfItem) {
        guard let uuid = item.assetUUID else { return }
        Task { @MainActor [weak self] in
            await self?.onShelfPromoteToDesk?(uuid, item.assetScope)
        }
    }

    func quickLookShelfItem(_ item: IslandShelfItem) {
        guard let uuid = item.assetUUID else { return }
        Task { @MainActor [weak self] in
            await self?.onShelfQuickLook?(uuid, item.assetScope)
        }
    }

    func copyLatestResult() {
        guard let uuid = latestResultPreview?.assetUUID else { return }
        Task { @MainActor [weak self] in
            await self?.onShelfCopy?(uuid, .deskResident)
        }
    }

    func togglePinLatestResult() {
        guard let preview = latestResultPreview, let uuid = preview.assetUUID else { return }
        latestResultPreview = IslandResultPreview(
            assetUUID: preview.assetUUID,
            kind: preview.kind,
            summary: preview.summary,
            isPinned: !preview.isPinned,
            destination: preview.destination
        )
        Task { @MainActor [weak self] in
            await self?.onShelfTogglePin?(uuid, .deskResident)
        }
    }

    func setMistEnabled(_ enabled: Bool) {
        guard mistEnabled != enabled else { return }
        widgetSnapshotGeneration &+= 1
        islandWidgetSnapshots.removeAll()
        if enabled { searchResetToken &+= 1 }
        if enabled && !queryText.isEmpty {
            queryText = ""
            searchHits = []
            searchSelection = 0
        }
        if enabled {
            liveWingRefreshGeneration &+= 1
            liveWingRefreshTask?.cancel()
            liveWingRefreshTask = nil
        }
        if context.state == .dormant {
            let screen = activeScreen()
            let nextActiveWing = enabled ? nil : activeWidgetLiveWing
            let nextMediaPlaying = enabled ? false : hasMediaPlaybackLiveWing
            let nextHasLiveWings = islandPreferences.showsDormantLiveWings
                && !isWeftVisible
                && (context.activeTasks > 0
                    || hasPendingPasteQueueItems
                    || activeTransientPulse != nil
                    || (!enabled && nextActiveWing != nil))
            let nextLayout = resolveLayout(
                state: context.state,
                screen: screen,
                isDragMagnetActive: context.isDragMagnetActive,
                hasLiveDormantWings: nextHasLiveWings,
                hasResidentCompanion: showsResidentWukong,
                usesWukongSymmetricWings: isWukongVisorEnabled,
                isPointerHoveringDormant: isHoveringDormantIsland,
                isWeftVisible: isWeftVisible,
                transientPulseMode: dormantTransientPulseMode(
                    for: context,
                    mistOverride: enabled,
                    activeWingOverride: .some(nextActiveWing)
                ),
                hasFlowDropSlots: !pinnedDropFlows.isEmpty,
                detachedPosition: islandPreferences.detachedPosition,
                expandedContent: expandedContentMetrics(for: context),
                resultPresentation: context.resultPresentation,
                cornerSoftness: appearance.cornerSoftness,
                sizePreset: islandPreferences.sizePreset,
                detachedStyle: islandPreferences.detachedStyle
            )
            let animation = WeaveMotion.hoverWake.animation(reduceMotion: reduceMotion)
            withAnimation(animation) {
                mistEnabled = enabled
                activeWidgetLiveWing = nextActiveWing
                hasMediaPlaybackLiveWing = nextMediaPlaying
                layout = nextLayout
            }
            applyResolvedLayoutToPanel(nextLayout, screen: screen)
        } else {
            mistEnabled = enabled
            if enabled {
                activeWidgetLiveWing = nil
                hasMediaPlaybackLiveWing = false
            }
            syncSatelliteHitRect()
        }
        refreshSearchHits()
        syncGoldRimAmbientState()
        if context.state == .expanded || context.activePluginCompartmentID != nil {
            refreshActiveIslandWidgetSnapshots()
            if isBentoEditing && !selectedGalleryPluginID.isEmpty {
                refreshGalleryPreviewSnapshots(for: selectedGalleryPluginID)
            }
        }
        if !enabled {
            refreshIslandLiveWings()
        }
    }

    /// Synchronizes active task badge count orthogonally without forcing dormant/awake expansion (SIG-07).
    func setActiveTaskCount(_ count: Int) {
        let clamped = max(0, count)
        let previousLive = hasLiveDormantWings
        let previousMode = activeDormantTransientPulseMode
        var nextTaskContext = context
        nextTaskContext.activeTasks = clamped
        let nextLive = islandPreferences.showsDormantLiveWings
            && !isWeftVisible
            && (clamped > 0
                || hasPendingPasteQueueItems
                || activeTransientPulse != nil
                || (!mistEnabled && activeWidgetLiveWing != nil))
        let nextMode = dormantTransientPulseMode(for: nextTaskContext)
        let layoutStale = !dormantLayoutMatchesExpected(for: nextTaskContext)
        if context.state == .dormant && (previousLive != nextLive || previousMode != nextMode || layoutStale) {
            let screen = activeScreen()
            let nextLayout = resolveLayout(
                state: context.state,
                screen: screen,
                isDragMagnetActive: context.isDragMagnetActive,
                hasLiveDormantWings: nextLive,
                hasResidentCompanion: showsResidentWukong,
                usesWukongSymmetricWings: isWukongVisorEnabled,
                isPointerHoveringDormant: isHoveringDormantIsland,
                isWeftVisible: isWeftVisible,
                transientPulseMode: nextMode,
                hasFlowDropSlots: !pinnedDropFlows.isEmpty,
                detachedPosition: islandPreferences.detachedPosition,
                expandedContent: expandedContentMetrics(for: context),
                resultPresentation: context.resultPresentation,
                cornerSoftness: appearance.cornerSoftness,
                sizePreset: islandPreferences.sizePreset,
                detachedStyle: islandPreferences.detachedStyle
            )
            withAnimation(WeaveMotion.hoverWake.animation(reduceMotion: reduceMotion)) {
                context.activeTasks = clamped
                layout = nextLayout
            }
            applyResolvedLayoutToPanel(nextLayout, screen: screen)
        } else {
            context.activeTasks = clamped
            syncSatelliteHitRect()
        }
    }

    func moveSearchSelection(delta: Int) {
        searchSession.moveSelection(delta: delta, hitCount: searchHits.count)
        searchSelection = searchSession.selectedIndex
        updateWukongSearchSelectionGaze()
    }

    func submitCurrentSearchSelection() {
        guard !searchHits.isEmpty else { return }
        let hit = searchHits[min(searchSelection, searchHits.count - 1)]
        executeSearchHit(hit)
    }

    /// Fast zero-I/O Tier-A quadratic Bézier arc flight (`260–340 ms`) + `Liquid Swallow` for routine
    /// screenshot & recording completions (`MOTION_STANDARD.md §8.2`), keeping Desk `latestResultPreview` untouched.
    func triggerQuickCaptureArrival(
        sourcePoint: CGPoint,
        sourceScreenID: UInt32?,
        thumbnail: NSImage?,
        aspectRatio: CGFloat?,
        kind: AssetKind = .image
    ) {
        guard islandPreferences.returnFlightEnabled else {
            triggerGoldRimPulse()
            performHaptic(.alignment)
            return
        }
        let canFlySameDisplay = ReturnFlightSpec.shouldAnimate(
            sourceScreenID: sourceScreenID,
            islandScreenID: currentDisplayID,
            reduceMotion: reduceMotion
        )
        guard liveMonitoringEnabled && canFlySameDisplay else {
            triggerGoldRimPulse()
            if islandPreferences.jadeRippleEnabled && JadeRippleSpec.isEnabled(reduceMotion: reduceMotion) {
                motion.rippleToken &+= 1
            }
            performHaptic(.alignment)
            return
        }
        let optics = effectiveIslandOptics
        let screenFrame = layout.screenFrame
        let targetPoint = CGPoint(x: layout.islandScreenRect.midX, y: layout.islandScreenRect.minY + 4)
        if isWukongVisorEnabled && !reduceMotion {
            let targetInPanel = screenPointToPanelCanvas(sourcePoint)
            let headOrigin = IslandWukongStageOverlay.wukongHeadCenter(
                liveIslandRect: layout.islandRect,
                layout: layout,
                state: context.state
            )
            motion.setWukongGazeTarget(
                WukongSphericalGaze.project(from: headOrigin, to: targetInPanel),
                reduceMotion: reduceMotion
            )
        }
        flightController.present(
            from: sourcePoint,
            to: targetPoint,
            screenFrame: screenFrame,
            sourceScreenID: sourceScreenID,
            islandScreenID: currentDisplayID,
            reduceMotion: reduceMotion,
            useWukongRake: false,
            useCaptureArrivalCurve: true,
            thumbnail: mistEnabled ? nil : thumbnail,
            aspectRatio: aspectRatio,
            kind: kind,
            accentColor: optics.body,
            accentHighlight: optics.crown,
            onNearArrival: { [weak self] in
                self?.triggerSwallowReceptiveDip()
            },
            onArrived: { [weak self] in
                guard let self else { return }
                self.triggerSwallowSettle()
                self.triggerGoldRimPulse()
                if self.islandPreferences.jadeRippleEnabled && JadeRippleSpec.isEnabled(reduceMotion: self.reduceMotion) {
                    self.motion.rippleToken &+= 1
                }
                self.triggerTemporaryWukongTemperament(.savorSmile, duration: 1.2)
                self.performHaptic(.alignment)
                self.playAcousticCue(.liquidSwallow)
            }
        )
    }

    /// Deliberate user collect / screenshot arrival (`SIG-02`). Never called for passive clipboard writes.
    func triggerDeliberateCollect(
        summary: String,
        sourcePoint: CGPoint?,
        sourceScreenID: UInt32?,
        assetUUID: UUID? = nil,
        kind: AssetKind = .file,
        thumbnail: NSImage? = nil,
        aspectRatio: CGFloat? = nil,
        isPinned: Bool = false,
        destination: IslandDropZone = .desk
    ) {
        latestResultPreview = IslandResultPreview(
            assetUUID: assetUUID,
            kind: kind,
            summary: summary,
            isPinned: isPinned,
            destination: destination
        )
        latestResultThumbnail = thumbnail
        let optics = effectiveIslandOptics
        if let sourcePoint, islandPreferences.returnFlightEnabled {
            let screenFrame = layout.screenFrame
            let targetPoint = CGPoint(x: layout.islandScreenRect.midX, y: layout.islandScreenRect.minY + 4)
            let useWukongRake = islandPreferences.companionMode.usesRuyiStaffProps
            if useWukongRake && !reduceMotion {
                motion.clearWukongDizzyAndIdleForRake()
                let targetInPanel = screenPointToPanelCanvas(sourcePoint)
                motion.wukongRakeLockTargetInPanel = targetInPanel
                let headOrigin = IslandWukongStageOverlay.wukongHeadCenter(
                    liveIslandRect: layout.islandRect,
                    layout: layout,
                    state: context.state
                )
                motion.setWukongGazeTarget(
                    WukongSphericalGaze.project(from: headOrigin, to: targetInPanel),
                    reduceMotion: reduceMotion
                )
            }
            flightController.present(
                from: sourcePoint,
                to: targetPoint,
                screenFrame: screenFrame,
                sourceScreenID: sourceScreenID,
                islandScreenID: currentDisplayID,
                reduceMotion: reduceMotion,
                useWukongRake: useWukongRake,
                useCaptureArrivalCurve: !useWukongRake,
                thumbnail: mistEnabled ? nil : thumbnail,
                aspectRatio: aspectRatio,
                kind: kind,
                accentColor: optics.body,
                accentHighlight: optics.crown,
                onNearArrival: { [weak self] in
                    self?.triggerSwallowReceptiveDip()
                },
                onArrived: { [weak self] in
                    guard let self else { return }
                    self.motion.wukongRakeLockTargetInPanel = nil
                    self.triggerSwallowSettle()
                    self.triggerTemporaryWukongTemperament(.savorSmile, duration: 1.45)
                    self.performHaptic(.confirmation)
                    self.playAcousticCue(.liquidSwallow)
                }
            )
        } else {
            triggerTemporaryWukongTemperament(.savorSmile, duration: 1.25)
        }
        if islandPreferences.sneakPeekStyle == .off {
            triggerGoldRimPulse()
            if islandPreferences.jadeRippleEnabled && JadeRippleSpec.isEnabled(reduceMotion: reduceMotion) {
                motion.rippleToken &+= 1
            }
            performHaptic(.confirmation)
            return
        }
        dispatch(.deliberateCollect(summary: summary))
        if islandPreferences.sneakPeekStyle == .inlineWings && context.state == .result {
            context.resultPresentation = .inlineWings
            recomputeLayout(for: activeScreen(), animation: IslandMotion.peek(
                reduceMotion: reduceMotion,
                rhythm: appearance.motionRhythm,
                style: islandPreferences.motionStyle
            ))
        }
    }

    /// Backfills persisted `assetUUID` / thumbnail onto the active sneak-peek result after a Frame-0 deliberate collect flight.
    func updateLatestCollectResultMetadata(
        assetUUID: UUID,
        summary: String,
        kind: AssetKind,
        thumbnail: NSImage?,
        isPinned: Bool
    ) {
        let destination = latestResultPreview?.destination ?? .desk
        latestResultPreview = IslandResultPreview(
            assetUUID: assetUUID,
            kind: kind,
            summary: summary,
            isPinned: isPinned,
            destination: destination
        )
        if let thumbnail {
            latestResultThumbnail = thumbnail
        }
    }

    func submitWingClaim(_ claim: IslandWingClaim) {
        wingArbitrator.submit(claim)
        wingResult = wingArbitrator.resolve(at: ProcessInfo.processInfo.systemUptime)
    }

    func withdrawWingClaim(id: String) {
        wingArbitrator.withdraw(id: id)
        wingResult = wingArbitrator.resolve(at: ProcessInfo.processInfo.systemUptime)
    }

    func withdrawWingClaims(forPluginID pluginID: String) {
        wingArbitrator.withdrawAll(forPluginID: pluginID)
        wingResult = wingArbitrator.resolve(at: ProcessInfo.processInfo.systemUptime)
    }
}
