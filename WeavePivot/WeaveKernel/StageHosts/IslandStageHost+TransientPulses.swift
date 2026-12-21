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
            try? await Task.sleep(for: .milliseconds(850), tolerance: .milliseconds(40))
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

    /// Computes true content-adaptive compartment width directly from the live declarative deck model
    /// so built-in plugin compartments resize smoothly across states (e.g. 清音 Idle ↔ Playing ↔ Lyrics,
    /// 月令 empty day ↔ agenda spotlight, 敛星 permission ↔ grid) with zero Frame-0 bounce or view duplication.
    /// Returns `nil` for generic/external declarative plugins, which measure width via their live horizontal probe.
    static func idealPluginCompartmentWidth(for snapshot: JadeDeclarativeViewSnapshot?) -> CGFloat? {
        guard let snapshot, snapshot.nodes.count == 1 else { return nil }
        switch snapshot.nodes[0] {
        case .mediaDeck(_, let model):
            switch model.status {
            case .mistRedacted, .permissionNeeded:
                return 456
            case .idle:
                return 468
            case .playing, .paused:
                let hasCover = model.artworkBase64.map { !$0.isEmpty } ?? false
                let hasLyrics = !model.lyrics.isEmpty || !(model.currentLyric ?? "").isEmpty
                let isShowingLyrics = model.showsLyricsMode && hasLyrics
                if isShowingLyrics {
                    return hasCover ? 568 : 548
                }
                return hasCover ? 548 : 524
            }
        case .calendarDeck(_, let model):
            switch model.status {
            case .notDetermined, .denied, .mistRedacted:
                return 564
            case .authorized:
                let hasAgenda = (model.isViewingToday && model.spotlightEvent != nil) || !model.events.isEmpty
                return hasAgenda ? 620 : 568
            }
        case .menuBarDeck(_, let model):
            if model.status != .active {
                return 520
            }
            return model.items.count <= 1 ? 540 : 620
        case .weatherDeck(_, let model):
            if model.status == .mistRedacted {
                return 456
            }
            return model.cities.count >= 4 ? 632 : 616
        case .livePulseDeck(_, let model):
            if model.status == .mistRedacted {
                return 468
            }
            let hasRichConsole = !model.agentSessions.isEmpty || !model.downloads.isEmpty || !model.bluetoothDevices.isEmpty
            return hasRichConsole ? 648 : 596
        case .noteDeck(_, let model):
            if model.status == .mistRedacted {
                return 468
            }
            return model.items.isEmpty ? 504 : 568
        case .flowDeck(_, let model):
            if model.status == .mistRedacted {
                return 468
            }
            return model.items.count <= 1 ? 496 : 584
        case .translateDeck(_, let model):
            if model.status == .mistRedacted {
                return 468
            }
            return 576
        default:
            return nil
        }
    }

    func expandedContentMetrics(for targetContext: IslandContext) -> IslandExpandedContentMetrics {
        if targetContext.activePluginCompartmentID == nil,
           !queryText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .search(hitCount: searchHits.count)
        }
        if let activePluginID = targetContext.activePluginCompartmentID,
           let desc = descriptor(forWidgetID: activePluginID) {
            let liveSnapshot = widgetSnapshot(widgetID: activePluginID, isCompartment: true)
            let measuredHeight = measuredPluginCompartmentHeights[activePluginID]
                ?? measuredPluginCompartment.flatMap { measurement in
                    measurement.widgetID == activePluginID ? measurement.height : nil
                }
            let effectiveWidth: CGFloat
            if let deckIdealWidth = Self.idealPluginCompartmentWidth(for: liveSnapshot) {
                effectiveWidth = deckIdealWidth
            } else if let measuredWidth = measuredPluginCompartmentWidths[activePluginID] {
                effectiveWidth = measuredWidth
            } else {
                effectiveWidth = CGFloat(desc.preferredCompartmentWidth)
            }
            return .plugin(
                preferredWidth: effectiveWidth,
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

    func recomputeLayoutIfActivePluginCompartmentResized(for widgetID: String) {
        guard context.state == .expanded,
              context.activePluginCompartmentID == widgetID,
              queryText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        recomputeLayout(
            for: activeScreen(),
            animation: IslandMotion.compartmentSwitch(
                reduceMotion: reduceMotion,
                rhythm: appearance.motionRhythm,
                style: islandPreferences.motionStyle
            )
        )
    }

    func updatePluginCompartmentHeight(_ height: CGFloat, widgetID: String) {
        updatePluginCompartmentSize(CGSize(width: 0, height: height), widgetID: widgetID)
    }

    func updatePluginCompartmentSize(_ size: CGSize, widgetID: String) {
        guard context.state == .expanded,
              context.activePluginCompartmentID == widgetID,
              queryText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              size.height.isFinite, size.height > 0 else { return }
        let snappedHeight = ceil(size.height)
        let currentHeight = measuredPluginCompartmentHeights[widgetID] ?? measuredPluginCompartment?.height ?? 0
        guard measuredPluginCompartment?.widgetID != widgetID
            || abs(currentHeight - snappedHeight) > 0.5 else { return }
        // Defer out of SwiftUI's active `.onGeometryChange` layout pass so `panel.setFrame` and
        // `layout` mutation never trigger re-entrant `NSHostingView` layout or AttributeGraph cycles.
        DispatchQueue.main.async { [weak self] in
            guard let self,
                  self.context.state == .expanded,
                  self.context.activePluginCompartmentID == widgetID,
                  self.queryText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            let liveHeight = self.measuredPluginCompartmentHeights[widgetID] ?? self.measuredPluginCompartment?.height ?? 0
            guard self.measuredPluginCompartment?.widgetID != widgetID
                || abs(liveHeight - snappedHeight) > 0.5 else { return }
            self.measuredPluginCompartment = (widgetID, snappedHeight)
            self.measuredPluginCompartmentHeights[widgetID] = snappedHeight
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

    func updatePluginCompartmentIdealWidth(_ idealWidth: CGFloat, widgetID: String) {
        guard context.state == .expanded,
              context.activePluginCompartmentID == widgetID,
              queryText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              idealWidth.isFinite, idealWidth > 0 else { return }
        let snappedWidth = min(
            IslandLayoutEngine.maxElasticBodyWidth,
            max(IslandExpandedContentMetrics.minPluginCompartmentWidth, ceil(idealWidth))
        )
        let currentWidth = measuredPluginCompartmentWidths[widgetID]
            ?? CGFloat(descriptor(forWidgetID: widgetID)?.preferredCompartmentWidth ?? 0)
        guard abs(snappedWidth - currentWidth) > 1.5 else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self,
                  self.context.state == .expanded,
                  self.context.activePluginCompartmentID == widgetID,
                  self.queryText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            let liveCurrent = self.measuredPluginCompartmentWidths[widgetID]
                ?? CGFloat(self.descriptor(forWidgetID: widgetID)?.preferredCompartmentWidth ?? 0)
            guard abs(snappedWidth - liveCurrent) > 1.5 else { return }
            self.measuredPluginCompartmentWidths[widgetID] = snappedWidth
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
