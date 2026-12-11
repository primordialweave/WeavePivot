import AppKit
import Observation
import SwiftUI
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveFlowEngine
import WeaveDesignSystem
import WeaveMediaUI

/// Lightweight recent item rendered inside the expanded Weave Island Shelf compartment.

@MainActor
extension IslandStageHost {
    var effectiveIslandOptics: IslandAccentOptics {
        islandPreferences.rimPalette == .goldenWeft
            ? .obsidianGold
            : IslandAccentOptics.resolve(for: accentMaterial)
    }

    func descriptor(forWidgetID id: String) -> IslandWidgetDescriptor? {
        registeredIslandWidgets.first { $0.id == id }
    }

    func anyBentoDescriptor(forWidgetID id: String) -> IslandWidgetDescriptor? {
        if let sys = IslandSystemWidgetID(rawValue: id) {
            return sys.descriptor
        }
        return descriptor(forWidgetID: id)
    }

    var allBentoWidgetDescriptors: [IslandWidgetDescriptor] {
        let pluginHubWidgets = registeredIslandWidgets
            .filter { $0.placement.allowsHubGrid }
            .sorted { lhs, rhs in
                if lhs.order != rhs.order { return lhs.order < rhs.order }
                return lhs.id < rhs.id
            }
        return pluginHubWidgets + IslandSystemWidgetID.allDescriptors
    }

    func setBentoEditing(_ editing: Bool) {
        guard isBentoEditing != editing else { return }
        if editing {
            motion.cancelWukongBackflip()
        }
        if editing && isExpandedSearchRevealed && queryText.isEmpty {
            isExpandedSearchRevealed = false
        }
        withAnimation(IslandMotion.compartmentSwitch(
            reduceMotion: reduceMotion,
            rhythm: appearance.motionRhythm,
            style: islandPreferences.motionStyle
        )) {
            isBentoEditing = editing
        }
        performHaptic(.alignment)
        if context.state == .expanded {
            recomputeLayout(
                for: activeScreen(),
                animation: IslandMotion.compartmentSwitch(
                    reduceMotion: reduceMotion,
                    rhythm: appearance.motionRhythm,
                    style: islandPreferences.motionStyle
                )
            )
        }
    }

    func toggleBentoEditing() {
        if context.state != .expanded {
            selectCompartment(.hub)
        }
        setBentoEditing(!isBentoEditing)
    }

    func setExpandedSearchRevealed(_ revealed: Bool) {
        guard isExpandedSearchRevealed != revealed else { return }
        if revealed && isBentoEditing {
            isBentoEditing = false
        }
        withAnimation(IslandMotion.compartmentSwitch(
            reduceMotion: reduceMotion,
            rhythm: appearance.motionRhythm,
            style: islandPreferences.motionStyle
        )) {
            isExpandedSearchRevealed = revealed
        }
        if !revealed && !queryText.isEmpty {
            queryText = ""
            searchHits = []
            searchSelection = 0
        }
        if revealed {
            if !context.holdsKey {
                context.holdsKey = true
                syncPanelWindowState(previousHoldsKey: false)
            }
            focusToken &+= 1
            triggerTemporaryWukongTemperament(.fieryGolden, duration: 1.1)
        }
        if context.state == .expanded {
            recomputeLayout(
                for: activeScreen(),
                animation: IslandMotion.compartmentSwitch(
                    reduceMotion: reduceMotion,
                    rhythm: appearance.motionRhythm,
                    style: islandPreferences.motionStyle
                )
            )
        }
    }

    func toggleExpandedSearch() {
        if context.state != .expanded {
            selectCompartment(.hub)
            setExpandedSearchRevealed(true)
            return
        }
        setExpandedSearchRevealed(!isExpandedSearchRevealed)
    }

    // MARK: - V4.2 Interactive Bento Slot & Smart Stack Mutations (`ADR-030`)

    private func commitBentoSlotsMutation(_ mutateSlots: @escaping ([IslandBentoSlotConfig]) -> [IslandBentoSlotConfig]) {
        let baseSlots = effectiveBentoSlots
        let updatedSlots = IslandBentoDeckReducer.sanitizeDeck(mutateSlots(baseSlots))
        mutateIslandPreferences { prefs in
            prefs.bentoSlots = updatedSlots
            // Preserve dedicated top-wing compartment flags while letting `bentoSlots` own Hub layout.
            prefs.widgetPlacements = prefs.widgetPlacements.compactMap { item in
                guard item.showAsCompartment else { return nil }
                var copy = item
                copy.showInHub = false
                return copy
            }
        }
    }

    func reorderBentoSlot(movingSlotID: String, targetSlotID: String, insertAfter: Bool) {
        guard movingSlotID != targetSlotID else { return }
        performHaptic(.alignment)
        commitBentoSlotsMutation { slots in
            IslandBentoDeckReducer.reorder(
                slots: slots,
                movingSlotID: movingSlotID,
                targetSlotID: targetSlotID,
                insertAfter: insertAfter
            )
        }
    }

    func mergeBentoSmartStack(sourceSlotID: String, targetSlotID: String) {
        guard sourceSlotID != targetSlotID else { return }
        performHaptic(.confirmation)
        triggerTemporaryWukongTemperament(.joyCrescent, duration: 1.25)
        commitBentoSlotsMutation { slots in
            IslandBentoDeckReducer.mergeSmartStack(
                slots: slots,
                sourceSlotID: sourceSlotID,
                targetSlotID: targetSlotID
            )
        }
    }

    func stepBentoSmartStack(slotID: String, delta: Int) {
        guard delta != 0 else { return }
        bentoStackFlipDirection[slotID] = delta > 0 ? 1 : -1
        bentoStackFlipRevision[slotID, default: 0] &+= 1
        performHaptic(.alignment)
        commitBentoSlotsMutation { slots in
            IslandBentoDeckReducer.stepStack(slots: slots, slotID: slotID, delta: delta)
        }
    }

    func selectBentoSmartStackIndex(slotID: String, index: Int) {
        let current = effectiveBentoSlots.first(where: { $0.id == slotID })?.activeStackIndex ?? 0
        guard current != index else { return }
        bentoStackFlipDirection[slotID] = index > current ? 1 : -1
        bentoStackFlipRevision[slotID, default: 0] &+= 1
        performHaptic(.alignment)
        commitBentoSlotsMutation { slots in
            IslandBentoDeckReducer.selectStackIndex(slots: slots, slotID: slotID, index: index)
        }
    }

    func cycleBentoSlotSize(slotID: String) {
        guard let slot = effectiveBentoSlots.first(where: { $0.id == slotID }) else { return }
        let allowed: [IslandWidgetSize] = {
            if let activeID = slot.activeWidgetID,
               let desc = anyBentoDescriptor(forWidgetID: activeID) {
                let ring = IslandBentoDeckReducer.interactiveCycleSizes.filter { desc.supportedSizes.contains($0) }
                return ring.isEmpty ? desc.supportedSizes : ring
            }
            return IslandBentoDeckReducer.interactiveCycleSizes
        }()
        guard allowed.count > 1 else { return }
        performHaptic(.alignment)
        commitBentoSlotsMutation { slots in
            IslandBentoDeckReducer.cycleSize(slots: slots, slotID: slotID, allowedSizes: allowed)
        }
    }

    func removeBentoSlotOrActiveWidget(slotID: String) {
        performHaptic(.alignment)
        commitBentoSlotsMutation { slots in
            IslandBentoDeckReducer.removeActiveOrSlot(slots: slots, slotID: slotID)
        }
    }

    func mountBentoWidget(_ widgetID: String) {
        let preferredSize = anyBentoDescriptor(forWidgetID: widgetID)?.defaultSize ?? .small1x1
        performHaptic(.confirmation)
        triggerTemporaryWukongTemperament(.joyCrescent, duration: 1.25)
        commitBentoSlotsMutation { slots in
            IslandBentoDeckReducer.mountWidget(slots: slots, widgetID: widgetID, preferredSize: preferredSize)
        }
    }

    func resetBentoToDefaultBlackGold() {
        performHaptic(.confirmation)
        triggerTemporaryWukongTemperament(.joyCrescent, duration: 1.25)
        mutateIslandPreferences { prefs in
            prefs.bentoSlots = IslandBentoSlotConfig.defaultBlackGoldLayout
            prefs.widgetPlacements = prefs.widgetPlacements.compactMap { item in
                guard item.showAsCompartment else { return nil }
                var copy = item
                copy.showInHub = false
                return copy
            }
        }
    }

    func copyBentoItemWithGoldBead(_ item: IslandShelfItem, originInIsland: CGPoint = CGPoint(x: 200, y: 120)) {
        selectShelfItem(item)
        motion.triggerFlyingCopyBead(origin: originInIsland, reduceMotion: reduceMotion)
        if islandPreferences.jadeRippleEnabled && JadeRippleSpec.isEnabled(reduceMotion: reduceMotion) {
            motion.rippleToken &+= 1
        }
        triggerTemporaryWukongTemperament(.joyCrescent, duration: 1.35)
        performHaptic(.confirmation)
    }

    func setShelfKindFilter(_ filter: IslandShelfKindFilter) {
        guard shelfKindFilter != filter else { return }
        shelfKindFilter = filter
        if context.state == .expanded && context.activePluginCompartmentID == nil && context.activeCompartment == .shelf && queryText.isEmpty {
            recomputeLayout(
                for: activeScreen(),
                animation: IslandMotion.compartmentSwitch(
                    reduceMotion: reduceMotion,
                    rhythm: appearance.motionRhythm,
                    style: islandPreferences.motionStyle
                )
            )
        }
    }

    func updateRegisteredIslandWidgets(_ descriptors: [IslandWidgetDescriptor]) {
        guard registeredIslandWidgets != descriptors else { return }
        registeredIslandWidgets = descriptors
        let validIDs = Set(descriptors.map(\.id))
        islandWidgetSnapshots = islandWidgetSnapshots.filter { key, _ in
            validIDs.contains(where: { key.hasPrefix($0 + "::") })
        }
        if let activeID = context.activePluginCompartmentID,
           !activePluginCompartmentDescriptors.contains(where: { $0.id == activeID }) {
            context.activePluginCompartmentID = nil
        }
        if context.state == .expanded {
            recomputeLayout(
                for: activeScreen(),
                animation: IslandMotion.compartmentSwitch(
                    reduceMotion: reduceMotion,
                    rhythm: appearance.motionRhythm,
                    style: islandPreferences.motionStyle
                )
            )
            refreshActiveIslandWidgetSnapshots()
        }
    }

    func snapshotKey(widgetID: String, isCompartment: Bool) -> String {
        "\(widgetID)::\(isCompartment ? "compartment" : "hub")"
    }

    func widgetSnapshot(widgetID: String, isCompartment: Bool) -> JadeDeclarativeViewSnapshot? {
        islandWidgetSnapshots[snapshotKey(widgetID: widgetID, isCompartment: isCompartment)]
    }

    func refreshActiveIslandWidgetSnapshots() {
        Task { @MainActor [weak self] in
            await self?.refreshActiveIslandWidgetSnapshotsNow()
        }
    }

    func refreshActiveIslandWidgetSnapshotsNow() async {
        guard let renderer = onRenderIslandWidget else { return }
        if let activePluginID = context.activePluginCompartmentID,
           let desc = descriptor(forWidgetID: activePluginID) {
            let key = snapshotKey(widgetID: desc.id, isCompartment: true)
            let size = islandPreferences.widgetPlacements.first(where: { $0.widgetID == desc.id })?.size ?? desc.defaultSize
            if let snapshot = await renderer(desc.pluginID, desc.id, size, true) {
                islandWidgetSnapshots[key] = snapshot
            }
            return
        }
        if context.activeCompartment == .hub {
            // Render declarative snapshots for all plugin widgets mounted across the Bento Smart Stacks
            // so Smart Stack 3D flips reveal the back card instantaneously with zero async blank frame.
            var requestedPairs: [(pluginID: String, widgetID: String, size: IslandWidgetSize)] = []
            var seenKeys: Set<String> = []
            for placed in bentoDeckSolution.placedSlots {
                for widgetID in placed.slot.stackWidgetIDs {
                    guard IslandSystemWidgetID(rawValue: widgetID) == nil,
                          let desc = descriptor(forWidgetID: widgetID),
                          seenKeys.insert(widgetID).inserted else { continue }
                    let effectiveSize = desc.supportedSizes.contains(placed.slot.size) ? placed.slot.size : desc.defaultSize
                    requestedPairs.append((desc.pluginID, widgetID, effectiveSize))
                }
            }
            for placement in activeHubWidgets where seenKeys.insert(placement.widgetID).inserted {
                requestedPairs.append((placement.pluginID, placement.widgetID, placement.size))
            }
            for req in requestedPairs {
                let key = snapshotKey(widgetID: req.widgetID, isCompartment: false)
                if let snapshot = await renderer(req.pluginID, req.widgetID, req.size, false) {
                    islandWidgetSnapshots[key] = snapshot
                }
            }
        }
    }

    func refreshIslandLiveWings() {
        liveWingRefreshTask?.cancel()
        liveWingRefreshTask = Task { @MainActor [weak self] in
            await self?.performIslandLiveWingsRefresh()
        }
    }

    /// Event-driven dormant live-wing & satellite status refresh (`ADR-025` Step 3, zero background timers).
    /// Cancels any queued unstructured `liveWingRefreshTask` before starting so a pending task cannot wake up
    /// during `await fetcher()` and bump `liveWingRefreshGeneration` past the direct caller's generation.
    func refreshIslandLiveWingsNow() async {
        liveWingRefreshTask?.cancel()
        liveWingRefreshTask = nil
        await performIslandLiveWingsRefresh()
    }

    private func performIslandLiveWingsRefresh() async {
        guard !Task.isCancelled else { return }
        liveWingRefreshGeneration &+= 1
        let generation = liveWingRefreshGeneration
        let previousLive = hasLiveDormantWings
        let previousWing = activeWidgetLiveWing
        guard !mistEnabled,
              islandPreferences.showsDormantLiveWings,
              let fetcher = onFetchIslandLiveWingSnapshots else {
            activeWidgetLiveWing = nil
            if (previousLive != hasLiveDormantWings || previousWing != nil) && context.state == .dormant {
                recomputeLayout(for: activeScreen(), animation: WeaveMotion.hoverWake.animation(reduceMotion: reduceMotion))
            } else {
                syncSatelliteHitRect()
            }
            return
        }

        let legacyEnabledIDs = islandPreferences.widgetPlacements
            .filter { $0.enabled && ($0.showInHub || $0.showAsCompartment) }
            .map(\.widgetID)
        let bentoMountedIDs = effectiveBentoSlots.flatMap(\.stackWidgetIDs)
        let enabledWidgetIDs = Set(legacyEnabledIDs + bentoMountedIDs)
        let snapshots = await fetcher()
        // Drop stale or Mist-superseded results if another refresh or Mist Shield activation happened during await (`P1-10`).
        guard !Task.isCancelled,
              generation == liveWingRefreshGeneration,
              !mistEnabled,
              islandPreferences.showsDormantLiveWings else {
            return
        }
        let winner = snapshots
            .filter { enabledWidgetIDs.contains($0.widgetID) }
            .sorted { lhs, rhs in
                if lhs.priority != rhs.priority { return lhs.priority > rhs.priority }
                return lhs.widgetID < rhs.widgetID
            }
            .first

        activeWidgetLiveWing = winner
        if (previousLive != hasLiveDormantWings || previousWing != winner) && context.state == .dormant {
            recomputeLayout(for: activeScreen(), animation: WeaveMotion.hoverWake.animation(reduceMotion: reduceMotion))
        } else {
            syncSatelliteHitRect()
        }
    }

    func dispatchIslandWidgetAction(
        _ event: JadeDeclarativeActionEvent,
        widgetID: String,
        size: IslandWidgetSize,
        isCompartment: Bool
    ) {
        guard let handler = onHandleIslandWidgetAction else { return }
        let key = snapshotKey(widgetID: widgetID, isCompartment: isCompartment)
        Task { @MainActor [weak self] in
            guard let self else { return }
            if let updated = await handler(event, widgetID, size, isCompartment) {
                self.islandWidgetSnapshots[key] = updated
            }
            await self.refreshIslandLiveWingsNow()
        }
    }

    func selectCompartment(_ compartment: IslandCompartment) {
        let target = availableCompartments.contains(compartment) ? compartment : islandPreferences.defaultCompartment
        guard context.activePluginCompartmentID != nil || context.activeCompartment != target || context.state != .expanded else { return }
        if !queryText.isEmpty || isExpandedSearchRevealed {
            queryText = ""
            searchHits = []
            searchSelection = 0
            isExpandedSearchRevealed = false
        }
        if target != .hub && isBentoEditing {
            isBentoEditing = false
        }
        dispatch(.compartmentSelected(target))
        if target == .hub {
            refreshActiveIslandWidgetSnapshots()
        }
    }

    func selectPluginCompartment(_ widgetID: String) {
        let plugins = activePluginCompartmentDescriptors
        guard let targetIdx = plugins.firstIndex(where: { $0.id == widgetID }) else { return }
        guard context.activePluginCompartmentID != widgetID || context.state != .expanded else { return }
        let direction: Int = {
            if let currentID = context.activePluginCompartmentID,
               let currentIdx = plugins.firstIndex(where: { $0.id == currentID }) {
                return targetIdx >= currentIdx ? 1 : -1
            }
            return 1
        }()
        if !queryText.isEmpty {
            queryText = ""
            searchHits = []
            searchSelection = 0
        }
        dispatch(.pluginCompartmentSelected(widgetID: widgetID, direction: direction))
        refreshActiveIslandWidgetSnapshots()
    }

    func stepCompartment(delta: Int, releaseVelocity: CGFloat = 0) {
        guard context.state == .expanded else { return }
        enum TabSlot: Equatable {
            case builtIn(IslandCompartment)
            case plugin(String)
        }
        let allTabs: [TabSlot] = availableCompartments.map { .builtIn($0) }
            + activePluginCompartmentDescriptors.map { .plugin($0.id) }
        let current: TabSlot = if let activePluginID = context.activePluginCompartmentID {
            .plugin(activePluginID)
        } else {
            .builtIn(context.activeCompartment)
        }
        guard let currentIndex = allTabs.firstIndex(of: current) else { return }
        let nextIndex = min(max(currentIndex + delta, 0), allTabs.count - 1)
        guard nextIndex != currentIndex else {
            cancelSwipeScrub()
            return
        }
        pendingReleaseVelocityPtPerSec = abs(releaseVelocity)
        performHaptic(.alignment)
        switch allTabs[nextIndex] {
        case .builtIn(let compartment):
            selectCompartment(compartment)
        case .plugin(let widgetID):
            selectPluginCompartment(widgetID)
        }
    }

    func collapseForExternalStage() {
        guard context.state != .dormant else { return }
        dispatch(.escapePressed)
    }

    func beginOutboundShelfDrag() {
        isOutboundDragActive = true
        shakeDetector.reset()
        dismissFloatingPouch()
        removeClickOutsideMonitor()
        // Release keyboard focus without ordering out the panel so the drag session stays alive.
        panel?.holdsKey = false
    }

    func endOutboundShelfDrag() {
        isOutboundDragActive = false
        _ = dragDetector.sessionEnded()
        let pointer = NSEvent.mouseLocation
        latestPointerLocation = pointer
        if context.state == .expanded && !layout.containsInteractivePoint(pointer) {
            dispatch(.outsideClicked)
        } else {
            syncPanelWindowState(previousHoldsKey: context.holdsKey)
        }
    }

    func makeDraggingItem(for item: IslandShelfItem, in sourceView: NSView) -> NSDraggingItem? {
        guard !mistEnabled else { return nil }
        let pasteboardItem = NSPasteboardItem()
        if let filePath = item.filePath, !filePath.isEmpty, FileManager.default.fileExists(atPath: filePath) {
            let fileURL = URL(fileURLWithPath: filePath)
            pasteboardItem.setString(fileURL.absoluteString, forType: .fileURL)
        } else if item.kind == .image, let thumb = shelfThumbnails[item.id] {
            var rect = CGRect(origin: .zero, size: thumb.size)
            if let cgImage = thumb.cgImage(forProposedRect: &rect, context: nil, hints: nil),
               let png = ThumbnailService.encodePNG(from: cgImage) {
                pasteboardItem.setData(png, forType: .png)
            } else {
                pasteboardItem.setString(item.title, forType: .string)
            }
        } else if let preview = item.previewText, !preview.isEmpty {
            pasteboardItem.setString(preview, forType: .string)
            if item.kind == .link, let url = URL(string: preview.trimmingCharacters(in: .whitespacesAndNewlines)) {
                pasteboardItem.setString(url.absoluteString, forType: .URL)
            }
        } else {
            pasteboardItem.setString(item.title, forType: .string)
        }

        let draggingItem = NSDraggingItem(pasteboardWriter: pasteboardItem)
        let image: NSImage
        if let thumb = shelfThumbnails[item.id] {
            image = thumb
        } else {
            let titleText = item.title
            image = NSImage(size: NSSize(width: 96, height: 48), flipped: false) { bounds in
                NSColor(calibratedRed: 0.05, green: 0.14, blue: 0.11, alpha: 0.92).setFill()
                NSBezierPath(roundedRect: bounds, xRadius: 10, yRadius: 10).fill()
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: NSFont.systemFont(ofSize: 11, weight: .semibold),
                    .foregroundColor: NSColor.white
                ]
                (titleText as NSString).draw(in: NSRect(x: 8, y: 15, width: 80, height: 18), withAttributes: attrs)
                return true
            }
        }
        let frame = NSRect(x: 0, y: 0, width: min(sourceView.bounds.width, 120), height: min(sourceView.bounds.height, 64))
        draggingItem.setDraggingFrame(frame, contents: image)
        return draggingItem
    }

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
        pasteQueueActive = active
        pasteQueueCount = max(0, count)
        pasteQueueMode = mode
        if previousLive != hasLiveDormantWings && context.state == .dormant {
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
        let previousLive = hasLiveDormantWings
        mistEnabled = enabled
        if enabled && !queryText.isEmpty {
            queryText = ""
            searchHits = []
            searchSelection = 0
        }
        refreshSearchHits()
        if enabled {
            liveWingRefreshGeneration &+= 1
            liveWingRefreshTask?.cancel()
            liveWingRefreshTask = nil
            activeWidgetLiveWing = nil
        }
        if previousLive != hasLiveDormantWings && context.state == .dormant {
            recomputeLayout(for: activeScreen(), animation: WeaveMotion.hoverWake.animation(reduceMotion: reduceMotion))
        } else {
            syncSatelliteHitRect()
        }
        if !enabled {
            refreshIslandLiveWings()
        }
    }

    /// Synchronizes active task badge count orthogonally without forcing dormant/awake expansion (SIG-07).
    func setActiveTaskCount(_ count: Int) {
        let previousLive = hasLiveDormantWings
        context.activeTasks = max(0, count)
        if previousLive != hasLiveDormantWings && context.state == .dormant {
            recomputeLayout(for: activeScreen(), animation: WeaveMotion.hoverWake.animation(reduceMotion: reduceMotion))
        } else {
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

    /// Deliberate user collect / screenshot arrival (`SIG-02`). Never called for passive clipboard writes.
    func triggerDeliberateCollect(
        summary: String,
        sourcePoint: CGPoint?,
        sourceScreenID: UInt32?,
        assetUUID: UUID? = nil,
        kind: AssetKind = .file,
        thumbnail: NSImage? = nil,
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
                thumbnail: mistEnabled ? nil : thumbnail,
                kind: kind,
                accentColor: optics.body,
                accentHighlight: optics.crown,
                onNearArrival: { [weak self] in
                    self?.triggerSwallowReceptiveDip()
                },
                onArrived: { [weak self] in
                    self?.motion.wukongRakeLockTargetInPanel = nil
                    self?.triggerSwallowSettle()
                    self?.triggerTemporaryWukongTemperament(.savorSmile, duration: 1.45)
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
        if !queryText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .search(hitCount: searchHits.count)
        }
        if let activePluginID = targetContext.activePluginCompartmentID,
           let desc = descriptor(forWidgetID: activePluginID) {
            return .plugin(
                preferredWidth: CGFloat(desc.preferredCompartmentWidth),
                preferredHeight: CGFloat(desc.preferredCompartmentHeight)
            )
        }
        switch targetContext.activeCompartment {
        case .hub:
            return .modularBento(
                solution: bentoDeckSolution.gridSolution,
                hasSearchBar: isExpandedSearchRevealed,
                hasWidgetDrawer: isBentoEditing
            )
        case .shelf:
            return .shelf(
                itemCount: filteredDeskShelfItems.count,
                hasFilterBar: !recentShelfItems.isEmpty || isExpandedSearchRevealed
            )
        case .activity:
            return .activity(taskCount: activeTaskModels.count, hasActiveQueue: pasteQueueActive)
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
