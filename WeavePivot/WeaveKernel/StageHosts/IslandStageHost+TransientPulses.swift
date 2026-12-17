import AppKit
import Observation
import SwiftUI
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveDesignSystem

@MainActor
extension IslandStageHost {
    // MARK: - Transient Live Activity Pulses (`ADR-034`, Zero Focus Steal)

    /// Presents a brief, non-focus-stealing Live Activity pulse on the Island wing without taking key focus.
    /// Automatically collapses after `pulse.durationSeconds` (pausing while the pointer hovers the Island).
    func presentTransientPulse(_ pulse: IslandTransientPulse) {
        guard islandPreferences.showsDormantLiveWings else { return }
        if isFrontmostFullScreen && islandPreferences.fullScreenPolicy != .keepActive {
            return
        }
        if let existing = activeTransientPulse,
           existing.id != pulse.id,
           existing.priority > pulse.priority {
            return
        }
        transientPulseTask?.cancel()
        transientPulseGeneration &+= 1
        let generation = transientPulseGeneration
        transientPulseDeferredDismiss = false

        let previousLive = hasLiveDormantWings
        let previousMode = activeDormantTransientPulseMode
        let nextLive = islandPreferences.showsDormantLiveWings && !isWeftVisible
        let nextMode = dormantTransientPulseMode(for: context, transientPulseOverride: .some(pulse))
        if nextMode == .actionBanner || nextMode == .headsetCard || nextMode == .agentCard {
            hoverWakeTimer?.invalidate()
            hoverWakeTimer = nil
        }
        let layoutStale = !dormantLayoutMatchesExpected(transientPulseOverride: .some(pulse))
        if context.state == .dormant && (previousLive != nextLive || previousMode != nextMode || layoutStale) {
            commitDormantLiveWingChange(
                nextActiveWing: activeWidgetLiveWing,
                nextMediaPlaying: hasMediaPlaybackLiveWing,
                transientPulseMutation: .some(pulse),
                shouldRecomputeDormantLayout: true
            )
            syncWukongWakeMicroIdleLoop()
            syncGoldRimAmbientState()
        } else {
            activeTransientPulse = pulse
            syncSatelliteHitRect()
            triggerGoldRimPulse()
        }
        if liveMonitoringEnabled {
            pointerSampler.updateActivity(
                nearTopEdge: true,
                islandVisible: true,
                primaryButtonDown: false,
                dragChangedDuringPress: false
            )
        }

        let duration = pulse.durationSeconds
        transientPulseTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(duration))
            guard let self, !Task.isCancelled, self.transientPulseGeneration == generation else { return }
            if self.context.pointerInside {
                self.transientPulseDeferredDismiss = true
                return
            }
            self.dismissTransientPulse(id: pulse.id)
        }
    }

    func dismissTransientPulse(id: String? = nil) {
        guard let current = activeTransientPulse else { return }
        if let id, current.id != id { return }
        transientPulseTask?.cancel()
        transientPulseTask = nil
        transientPulseGeneration &+= 1
        transientPulseDeferredDismiss = false
        let previousLive = hasLiveDormantWings
        let previousMode = activeDormantTransientPulseMode
        let nextLive = islandPreferences.showsDormantLiveWings
            && !isWeftVisible
            && (context.activeTasks > 0
                || hasPendingPasteQueueItems
                || (!mistEnabled && activeWidgetLiveWing != nil))
        let nextMode = dormantTransientPulseMode(for: context, transientPulseOverride: .some(nil))
        let layoutStale = !dormantLayoutMatchesExpected(transientPulseOverride: .some(nil))
        if context.state == .dormant && (previousLive != nextLive || previousMode != nextMode || layoutStale) {
            commitDormantLiveWingChange(
                nextActiveWing: activeWidgetLiveWing,
                nextMediaPlaying: hasMediaPlaybackLiveWing,
                transientPulseMutation: .some(nil),
                shouldRecomputeDormantLayout: true
            )
            syncWukongWakeMicroIdleLoop()
            syncGoldRimAmbientState()
        } else {
            activeTransientPulse = nil
            syncSatelliteHitRect()
        }
        if liveMonitoringEnabled && context.state == .dormant && !isWeftVisible {
            let nearTop = latestPointerLocation.map { (layout.screenFrame.maxY - $0.y) <= 100 } ?? false
            pointerSampler.updateActivity(
                nearTopEdge: nearTop,
                islandVisible: false,
                primaryButtonDown: false,
                dragChangedDuringPress: false
            )
        }
    }

    /// Only strictly non-revealing rejection / close actions may execute on a Mist Shield-redacted sensitive pulse.
    static let mistSafeSensitivePulseActionIDs: Set<String> = ["deny", "dismiss"]

    func triggerTransientPulseAction(_ action: IslandTransientPulseAction) {
        guard let pulse = activeTransientPulse else { return }
        // Fail-closed under Mist Shield: block approve, focus, open, eject, reveal, collect, etc. on sensitive pulses.
        if mistEnabled && pulse.isSensitive && !Self.mistSafeSensitivePulseActionIDs.contains(action.id) {
            return
        }
        performHaptic(.confirmation)
        dismissTransientPulse(id: pulse.id)
        guard let handler = onHandleTransientPulseAction else { return }
        Task { @MainActor in
            await handler(pulse, action)
        }
    }

    func dismissTransientPulses(forPluginID pluginID: String) {
        guard activeTransientPulse?.pluginID == pluginID else { return }
        dismissTransientPulse()
    }

    func dismissTransientPulses(forPluginID pluginID: String, idPrefix: String) {
        guard let pulse = activeTransientPulse,
              pulse.pluginID == pluginID,
              pulse.id.hasPrefix(idPrefix) else { return }
        dismissTransientPulse(id: pulse.id)
    }

    func resumeDeferredTransientPulseDismissIfNeeded() {
        guard transientPulseDeferredDismiss, let pulse = activeTransientPulse else { return }
        transientPulseDeferredDismiss = false
        transientPulseTask?.cancel()
        transientPulseGeneration &+= 1
        let generation = transientPulseGeneration
        transientPulseTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(0.85))
            guard let self, !Task.isCancelled, self.transientPulseGeneration == generation else { return }
            if self.context.pointerInside {
                self.transientPulseDeferredDismiss = true
                return
            }
            self.dismissTransientPulse(id: pulse.id)
        }
    }

    func registerSearchItems(_ pluginItems: [IslandSearchItem]) {
        let baseCommands = searchCatalog.filter { $0.group == .command }
        searchCatalog = baseCommands + pluginItems
        refreshSearchHits()
    }

    /// Registers dynamic plugin commands (e.g. V0.3 custom workflows) into `SIG-03` search catalog.
    func registerPluginCommands(_ commands: [IslandSearchItem]) {
        pluginCommandItems = commands
        rebuildCommandSearchCatalog()
        refreshSearchHits()
    }

    func updateShelf(
        items: [IslandShelfItem],
        clipboardItems: [IslandShelfItem]? = nil,
        thumbnails: [String: NSImage],
        sourceIcons: [String: NSImage] = [:],
        clipboardCount: Int,
        deskCount: Int
    ) {
        let wasEmpty = recentShelfItems.isEmpty
        let previousThumbKeys = Set(shelfThumbnails.keys)
        recentShelfItems = Array(items.prefix(16))
        if let clipboardItems {
            recentClipboardItems = Array(clipboardItems.prefix(8))
        }
        shelfThumbnails = thumbnails
        if Set(thumbnails.keys) != previousThumbKeys || !thumbnails.isEmpty {
            shelfThumbnailRevision &+= 1
        }
        shelfSourceIcons = sourceIcons
        clipboardTotalCount = max(0, clipboardCount)
        deskTotalCount = max(0, deskCount)
        if wasEmpty != recentShelfItems.isEmpty && context.state == .expanded && queryText.isEmpty
            && context.activePluginCompartmentID == nil && context.activeCompartment == .shelf {
            recomputeLayout(for: activeScreen(), animation: IslandMotion.compartmentSwitch(reduceMotion: reduceMotion, rhythm: appearance.motionRhythm))
        }
    }

    func updatePinnedDropFlows(_ slots: [IslandDropFlowSlot]) {
        let capped = Array(slots.prefix(3))
        guard pinnedDropFlows != capped else { return }
        pinnedDropFlows = capped
        if context.state == .awake && context.isDragMagnetActive {
            recomputeLayout(for: activeScreen(), animation: nil)
        }
    }

    func requestPasteToDesk() {
        onPasteToDeskRequested()
    }

    func selectShelfItem(_ item: IslandShelfItem) {
        onShelfItemClicked(item)
    }

    func transitionAnimation(
        from previous: IslandDisplayState,
        to next: IslandDisplayState,
        isSameStateResize: Bool = false,
        initialVelocityNormalized: Double = 0
    ) -> Animation? {
        let style = islandPreferences.motionStyle
        if previous == next {
            return isSameStateResize
                ? IslandMotion.compartmentSwitch(
                    reduceMotion: reduceMotion,
                    rhythm: appearance.motionRhythm,
                    style: style,
                    initialVelocityNormalized: initialVelocityNormalized
                )
                : nil
        }
        switch next {
        case .dormant:
            return IslandMotion.collapse(
                reduceMotion: reduceMotion,
                rhythm: appearance.motionRhythm,
                style: style,
                initialVelocityNormalized: initialVelocityNormalized
            )
        case .awake, .result:
            return IslandMotion.peek(reduceMotion: reduceMotion, rhythm: appearance.motionRhythm, style: style)
        case .compact, .error:
            return IslandMotion.expand(
                isFullExpand: false,
                reduceMotion: reduceMotion,
                rhythm: appearance.motionRhythm,
                style: style,
                initialVelocityNormalized: initialVelocityNormalized
            )
        case .expanded:
            return IslandMotion.expand(
                isFullExpand: true,
                reduceMotion: reduceMotion,
                rhythm: appearance.motionRhythm,
                style: style,
                initialVelocityNormalized: initialVelocityNormalized
            )
        }
    }

    func expandedContentMetrics(for targetContext: IslandContext) -> IslandExpandedContentMetrics {
        if targetContext.activePluginCompartmentID == nil,
           !queryText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .search(hitCount: searchHits.count)
        }
        if let activePluginID = targetContext.activePluginCompartmentID,
           let desc = descriptor(forWidgetID: activePluginID) {
            let measuredHeight = measuredPluginCompartment.flatMap { measurement in
                measurement.widgetID == activePluginID ? measurement.height : nil
            }
            return .plugin(
                preferredWidth: CGFloat(desc.preferredCompartmentWidth),
                preferredHeight: measuredHeight ?? CGFloat(desc.preferredCompartmentHeight)
            )
        }
        switch targetContext.activeCompartment {
        case .hub:
            return .modularBento(
                solution: bentoDeckSolution.gridSolution,
                hasWidgetDrawer: isBentoEditing
            )
        case .shelf:
            return .shelf(
                itemCount: filteredDeskShelfItems.count,
                hasFilterBar: !recentShelfItems.isEmpty
            )
        case .activity:
            return .activity(taskCount: activeTaskModels.count, hasActiveQueue: pasteQueueActive)
        }
    }

    func updatePluginCompartmentHeight(_ height: CGFloat, widgetID: String) {
        guard context.state == .expanded,
              context.activePluginCompartmentID == widgetID,
              queryText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              height.isFinite, height > 0 else { return }
        let snappedHeight = ceil(height)
        guard measuredPluginCompartment?.widgetID != widgetID
            || measuredPluginCompartment?.height != snappedHeight else { return }
        // Defer out of SwiftUI's active `.onGeometryChange` layout pass so `panel.setFrame` and
        // `layout` mutation never trigger re-entrant `NSHostingView` layout or AttributeGraph cycles.
        DispatchQueue.main.async { [weak self] in
            guard let self,
                  self.context.state == .expanded,
                  self.context.activePluginCompartmentID == widgetID,
                  self.queryText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            guard self.measuredPluginCompartment?.widgetID != widgetID
                || self.measuredPluginCompartment?.height != snappedHeight else { return }
            self.measuredPluginCompartment = (widgetID, snappedHeight)
            self.recomputeLayout(
                for: self.activeScreen(),
                animation: IslandMotion.compartmentSwitch(
                    reduceMotion: self.reduceMotion,
                    rhythm: self.appearance.motionRhythm,
                    style: self.islandPreferences.motionStyle
                )
            )
        }
    }

    func executeSearchHit(_ hit: IslandSearchHit) {
        switch hit.id {
        case "cmd.openHub":
            openHubFromIsland()
        case "cmd.openSettings":
            openSettingsFromIsland()
        case "cmd.toggleMist":
            let next = !mistEnabled
            setMistEnabled(next)
            onToggleMistRequested(next)
        default:
            // Hand keyboard focus back before the selected action can copy or paste.
            dispatch(.outsideClicked)
            onSearchHitExecuted(hit)
        }
    }

}
