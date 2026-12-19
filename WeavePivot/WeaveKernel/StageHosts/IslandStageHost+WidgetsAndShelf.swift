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

/// Lightweight recent item rendered inside the expanded Weave Island Shelf compartment.

/// Grouping of Island Hub widgets under their owning plugin for the below-Island two-tier widget gallery.
struct IslandWidgetPluginGroup: Identifiable, Equatable {
    let pluginID: String
    let displayName: String
    let iconName: String
    let widgets: [IslandWidgetDescriptor]

    var id: String { pluginID }
}

/// One `(widget, size)` showcase page rendered at exact 1:1 real Bento scale in Row 2 of the below-Island gallery.
struct IslandGalleryShowcaseItem: Identifiable, Equatable {
    let widget: IslandWidgetDescriptor
    let size: IslandWidgetSize

    var id: String { "\(widget.id)::\(size.rawValue)" }
}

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

    /// Plugins that expose at least one Hub Bento widget, led by WeavePivot built-in system capabilities.
    var islandWidgetPluginGroups: [IslandWidgetPluginGroup] {
        var groups: [IslandWidgetPluginGroup] = []
        let systemWidgets = IslandSystemWidgetID.allDescriptors.sorted { $0.order < $1.order }
        if !systemWidgets.isEmpty {
            let systemName = resolvePluginDisplayName?("builtin.system") ?? text("island.widget.plugin.system")
            groups.append(
                IslandWidgetPluginGroup(
                    pluginID: "builtin.system",
                    displayName: systemName,
                    iconName: "weaveIsland",
                    widgets: systemWidgets
                )
            )
        }

        let pluginHubWidgets = registeredIslandWidgets
            .filter { $0.placement.allowsHubGrid }
            .sorted { lhs, rhs in
                if lhs.order != rhs.order { return lhs.order < rhs.order }
                return lhs.id < rhs.id
            }
        var groupedByPluginID: [String: [IslandWidgetDescriptor]] = [:]
        var orderedPluginIDs: [String] = []
        for desc in pluginHubWidgets {
            if groupedByPluginID[desc.pluginID] == nil {
                orderedPluginIDs.append(desc.pluginID)
            }
            groupedByPluginID[desc.pluginID, default: []].append(desc)
        }
        for pluginID in orderedPluginIDs {
            guard let widgets = groupedByPluginID[pluginID], let first = widgets.first else { continue }
            let pluginTitle = resolvePluginDisplayName?(pluginID)
                ?? text(first.displayNameKey, pluginID: pluginID)
            groups.append(
                IslandWidgetPluginGroup(
                    pluginID: pluginID,
                    displayName: pluginTitle,
                    iconName: first.iconName,
                    widgets: widgets
                )
            )
        }
        return groups
    }

    var activeGalleryPluginGroup: IslandWidgetPluginGroup? {
        let groups = islandWidgetPluginGroups
        return groups.first(where: { $0.pluginID == selectedGalleryPluginID }) ?? groups.first
    }

    /// Ordered `(widget, size)` showcase entries for the active plugin group in Row 2.
    var activeGalleryShowcaseItems: [IslandGalleryShowcaseItem] {
        guard let group = activeGalleryPluginGroup else { return [] }
        return group.widgets.flatMap { widget in
            let sizes = widget.supportedSizes.isEmpty ? [widget.defaultSize] : widget.supportedSizes
            return sizes.map { IslandGalleryShowcaseItem(widget: widget, size: $0) }
        }
    }

    var activeGalleryShowcaseIndex: Int {
        let items = activeGalleryShowcaseItems
        guard !items.isEmpty, let groupID = activeGalleryPluginGroup?.id else { return 0 }
        let raw = galleryShowcaseIndexByPluginID[groupID] ?? 0
        return min(max(0, raw), items.count - 1)
    }

    var activeGalleryShowcaseItem: IslandGalleryShowcaseItem? {
        let items = activeGalleryShowcaseItems
        guard !items.isEmpty else { return nil }
        return items[activeGalleryShowcaseIndex]
    }

    func stepGalleryShowcase(delta: Int) {
        let items = activeGalleryShowcaseItems
        guard items.count > 1, delta != 0, let groupID = activeGalleryPluginGroup?.id else { return }
        let nextIndex = (activeGalleryShowcaseIndex + delta % items.count + items.count) % items.count
        selectGalleryShowcase(index: nextIndex, inPluginID: groupID)
    }

    func selectGalleryShowcase(index: Int, inPluginID pluginID: String? = nil) {
        let items = activeGalleryShowcaseItems
        guard !items.isEmpty, let groupID = pluginID ?? activeGalleryPluginGroup?.id else { return }
        let clamped = min(max(0, index), items.count - 1)
        galleryShowcaseIndexByPluginID[groupID] = clamped
        let item = items[clamped]
        gallerySelectedSizeByWidgetID[item.widget.id] = item.size
        performHaptic(.alignment)
        if IslandSystemWidgetID(rawValue: item.widget.id) == nil {
            refreshSingleGalleryPreviewSnapshot(descriptor: item.widget, size: item.size)
        }
    }

    func selectGalleryShowcase(widgetID: String, size: IslandWidgetSize) {
        let items = activeGalleryShowcaseItems
        guard let targetIdx = items.firstIndex(where: { $0.widget.id == widgetID && $0.size == size }) else {
            selectGalleryWidgetSize(widgetID, size: size)
            return
        }
        selectGalleryShowcase(index: targetIdx)
    }

    func selectedGallerySize(for desc: IslandWidgetDescriptor) -> IslandWidgetSize {
        if let picked = gallerySelectedSizeByWidgetID[desc.id], desc.supportedSizes.contains(picked) {
            return picked
        }
        if let mountedSlot = effectiveBentoSlots.first(where: { $0.stackWidgetIDs.contains(desc.id) }),
           desc.supportedSizes.contains(mountedSlot.size) {
            return mountedSlot.size
        }
        return desc.defaultSize
    }

    func selectGalleryPlugin(_ pluginID: String) {
        guard islandWidgetPluginGroups.contains(where: { $0.pluginID == pluginID }) else { return }
        if selectedGalleryPluginID != pluginID {
            withAnimation(IslandMotion.compartmentSwitch(
                reduceMotion: reduceMotion,
                rhythm: appearance.motionRhythm,
                style: islandPreferences.motionStyle
            )) {
                selectedGalleryPluginID = pluginID
            }
            performHaptic(.alignment)
        }
        refreshGalleryPreviewSnapshots(for: pluginID)
    }

    func selectGalleryWidgetSize(_ widgetID: String, size: IslandWidgetSize) {
        guard let desc = anyBentoDescriptor(forWidgetID: widgetID),
              desc.supportedSizes.contains(size) else { return }
        gallerySelectedSizeByWidgetID[widgetID] = size
        if let groupID = activeGalleryPluginGroup?.id,
           let targetIdx = activeGalleryShowcaseItems.firstIndex(where: { $0.widget.id == widgetID && $0.size == size }) {
            galleryShowcaseIndexByPluginID[groupID] = targetIdx
        }
        performHaptic(.alignment)
        if IslandSystemWidgetID(rawValue: widgetID) == nil {
            refreshSingleGalleryPreviewSnapshot(descriptor: desc, size: size)
        }
    }

    func setBentoEditing(_ editing: Bool) {
        guard isBentoEditing != editing else { return }
        if !editing {
            motion.galleryDrag = nil
        }
        if editing {
            motion.cancelWukongBackflip()
            let groups = islandWidgetPluginGroups
            if !groups.contains(where: { $0.pluginID == selectedGalleryPluginID }),
               let firstGroup = groups.first {
                selectedGalleryPluginID = firstGroup.pluginID
            }
        }
        withAnimation(IslandMotion.compartmentSwitch(
            reduceMotion: reduceMotion,
            rhythm: appearance.motionRhythm,
            style: islandPreferences.motionStyle
        )) {
            isBentoEditing = editing
        }
        performHaptic(.alignment)
        if editing {
            refreshGalleryPreviewSnapshots(for: selectedGalleryPluginID)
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

    func toggleBentoEditing() {
        if context.state != .expanded {
            selectCompartment(.hub)
        }
        setBentoEditing(!isBentoEditing)
    }

    @discardableResult
    func focusSearch() -> Bool {
        guard showsSearchField else { return false }
        if isBentoEditing { setBentoEditing(false) }
        if !context.holdsKey {
            context.holdsKey = true
            syncPanelWindowState(previousHoldsKey: false)
        }
        focusToken &+= 1
        triggerTemporaryWukongTemperament(.fieryGolden, duration: 1.1)
        return true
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

    func mountBentoWidget(_ widgetID: String, size explicitSize: IslandWidgetSize? = nil) {
        let desc = anyBentoDescriptor(forWidgetID: widgetID)
        let preferredSize: IslandWidgetSize = {
            if let explicitSize, desc?.supportedSizes.contains(explicitSize) ?? true {
                return explicitSize
            }
            if let desc {
                return selectedGallerySize(for: desc)
            }
            return .small1x1
        }()
        performHaptic(.confirmation)
        triggerTemporaryWukongTemperament(.joyCrescent, duration: 1.25)
        commitBentoSlotsMutation { slots in
            IslandBentoDeckReducer.mountWidget(
                slots: slots,
                widgetID: widgetID,
                preferredSize: preferredSize,
                updateExistingSize: explicitSize != nil
            )
        }
        if IslandSystemWidgetID(rawValue: widgetID) == nil {
            refreshActiveIslandWidgetSnapshots()
        }
    }

    func dropGalleryWidget(
        _ widgetID: String,
        size: IslandWidgetSize,
        targetSlotID: String?,
        insertAfter: Bool,
        mergeIntoTargetSlot: Bool
    ) {
        let desc = anyBentoDescriptor(forWidgetID: widgetID)
        let effectiveSize = (desc?.supportedSizes.contains(size) ?? true) ? size : (desc?.defaultSize ?? size)
        performHaptic(.confirmation)
        triggerTemporaryWukongTemperament(.joyCrescent, duration: 1.25)
        commitBentoSlotsMutation { slots in
            IslandBentoDeckReducer.mountWidgetAtTarget(
                slots: slots,
                widgetID: widgetID,
                preferredSize: effectiveSize,
                targetSlotID: targetSlotID,
                insertAfter: insertAfter,
                mergeIntoTargetSlot: mergeIntoTargetSlot
            )
        }
        if IslandSystemWidgetID(rawValue: widgetID) == nil {
            refreshActiveIslandWidgetSnapshots()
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
        refreshActiveIslandWidgetSnapshots()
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

    func snapshotKey(
        widgetID: String,
        size: IslandWidgetSize,
        mode: IslandWidgetRenderMode = .live,
        isCompartment: Bool
    ) -> String {
        "\(widgetID)::\(size.rawValue)::\(isCompartment ? "compartment" : "hub")::\(mode.rawValue)"
    }

    func activeConfiguredSize(forWidgetID widgetID: String, isCompartment: Bool) -> IslandWidgetSize {
        if !isCompartment,
           let slot = effectiveBentoSlots.first(where: { $0.stackWidgetIDs.contains(widgetID) }) {
            if let desc = descriptor(forWidgetID: widgetID), !desc.supportedSizes.contains(slot.size) {
                return desc.defaultSize
            }
            return slot.size
        }
        if let placement = islandPreferences.widgetPlacements.first(where: { $0.widgetID == widgetID }) {
            return placement.size
        }
        return anyBentoDescriptor(forWidgetID: widgetID)?.defaultSize ?? .wide2x1
    }

    func widgetSnapshot(
        widgetID: String,
        size: IslandWidgetSize,
        mode: IslandWidgetRenderMode = .live,
        isCompartment: Bool
    ) -> JadeDeclarativeViewSnapshot? {
        islandWidgetSnapshots[snapshotKey(widgetID: widgetID, size: size, mode: mode, isCompartment: isCompartment)]
    }

    func widgetSnapshot(widgetID: String, isCompartment: Bool) -> JadeDeclarativeViewSnapshot? {
        let size = activeConfiguredSize(forWidgetID: widgetID, isCompartment: isCompartment)
        return widgetSnapshot(widgetID: widgetID, size: size, mode: .live, isCompartment: isCompartment)
    }

    func refreshActiveIslandWidgetSnapshots() {
        Task { @MainActor [weak self] in
            await self?.refreshActiveIslandWidgetSnapshotsNow()
        }
    }

    /// Invalidates cached snapshots for `pluginID` across inactive surfaces (other sizes,
    /// hub vs compartment, and Bento drawer previews) while refreshing the currently visible
    /// surface in-place so visible cards never flash blank.
    func invalidateAndRefreshWidgetSnapshots(forPluginID pluginID: String) async {
        let pluginWidgetIDs = Set(
            registeredIslandWidgets
                .filter { $0.pluginID == pluginID }
                .map(\.id)
        )
        if !pluginWidgetIDs.isEmpty {
            let staleKeys = Set(
                islandWidgetSnapshots.keys.filter { key in
                    pluginWidgetIDs.contains(where: { key.hasPrefix($0 + "::") })
                }
            )
            var preservedKeys: Set<String> = []
            if let activePluginID = context.activePluginCompartmentID,
               pluginWidgetIDs.contains(activePluginID),
               let desc = descriptor(forWidgetID: activePluginID) {
                let size = islandPreferences.widgetPlacements.first(where: { $0.widgetID == desc.id })?.size ?? desc.defaultSize
                preservedKeys.insert(snapshotKey(widgetID: desc.id, size: size, mode: .live, isCompartment: true))
            } else if context.activeCompartment == .hub {
                for placed in bentoDeckSolution.placedSlots {
                    for widgetID in placed.slot.stackWidgetIDs where pluginWidgetIDs.contains(widgetID) {
                        guard let desc = descriptor(forWidgetID: widgetID) else { continue }
                        let effectiveSize = desc.supportedSizes.contains(placed.slot.size) ? placed.slot.size : desc.defaultSize
                        preservedKeys.insert(snapshotKey(widgetID: widgetID, size: effectiveSize, mode: .live, isCompartment: false))
                    }
                }
                for placement in activeHubWidgets where pluginWidgetIDs.contains(placement.widgetID) {
                    preservedKeys.insert(snapshotKey(widgetID: placement.widgetID, size: placement.size, mode: .live, isCompartment: false))
                }
            }
            for key in staleKeys where !preservedKeys.contains(key) {
                islandWidgetSnapshots.removeValue(forKey: key)
            }
        }
        await refreshActiveIslandWidgetSnapshotsNow()
        if !pluginWidgetIDs.isEmpty && isBentoEditing {
            await refreshGalleryPreviewSnapshotsNow(for: pluginID)
        }
    }

    func refreshGalleryPreviewSnapshots(for pluginID: String) {
        guard pluginID != "builtin.system" else { return }
        Task { @MainActor [weak self] in
            await self?.refreshGalleryPreviewSnapshotsNow(for: pluginID)
        }
    }

    func refreshGalleryPreviewSnapshotsNow(for pluginID: String) async {
        guard let renderer = onRenderIslandWidget,
              let group = islandWidgetPluginGroups.first(where: { $0.pluginID == pluginID }) else { return }
        let generation = widgetSnapshotGeneration
        let masked = mistEnabled
        for desc in group.widgets where IslandSystemWidgetID(rawValue: desc.id) == nil {
            let sizes = desc.supportedSizes.isEmpty ? [desc.defaultSize] : desc.supportedSizes
            for size in sizes {
                let key = snapshotKey(widgetID: desc.id, size: size, mode: .preview, isCompartment: false)
                if let snapshot = await renderer(desc.pluginID, desc.id, size, .preview, false) {
                    guard widgetSnapshotGeneration == generation, mistEnabled == masked else { return }
                    islandWidgetSnapshots[key] = snapshot
                }
            }
        }
    }

    func refreshSingleGalleryPreviewSnapshot(descriptor desc: IslandWidgetDescriptor, size: IslandWidgetSize) {
        let generation = widgetSnapshotGeneration
        let masked = mistEnabled
        Task { @MainActor [weak self] in
            guard let self, let renderer = self.onRenderIslandWidget else { return }
            let key = self.snapshotKey(widgetID: desc.id, size: size, mode: .preview, isCompartment: false)
            if let snapshot = await renderer(desc.pluginID, desc.id, size, .preview, false) {
                guard self.widgetSnapshotGeneration == generation, self.mistEnabled == masked else { return }
                self.islandWidgetSnapshots[key] = snapshot
            }
        }
    }

    func refreshActiveIslandWidgetSnapshotsNow() async {
        guard let renderer = onRenderIslandWidget else { return }
        let generation = widgetSnapshotGeneration
        let masked = mistEnabled
        if let activePluginID = context.activePluginCompartmentID,
           let desc = descriptor(forWidgetID: activePluginID) {
            let size = islandPreferences.widgetPlacements.first(where: { $0.widgetID == desc.id })?.size ?? desc.defaultSize
            let key = snapshotKey(widgetID: desc.id, size: size, mode: .live, isCompartment: true)
            if let snapshot = await renderer(desc.pluginID, desc.id, size, .live, true) {
                guard widgetSnapshotGeneration == generation, mistEnabled == masked else { return }
                islandWidgetSnapshots[key] = snapshot
                recomputeLayoutIfActivePluginCompartmentResized(for: desc.id)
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
                          let desc = descriptor(forWidgetID: widgetID) else { continue }
                    let effectiveSize = desc.supportedSizes.contains(placed.slot.size) ? placed.slot.size : desc.defaultSize
                    let dedupeKey = "\(widgetID)::\(effectiveSize.rawValue)"
                    guard seenKeys.insert(dedupeKey).inserted else { continue }
                    requestedPairs.append((desc.pluginID, widgetID, effectiveSize))
                }
            }
            for placement in activeHubWidgets {
                let dedupeKey = "\(placement.widgetID)::\(placement.size.rawValue)"
                guard seenKeys.insert(dedupeKey).inserted else { continue }
                requestedPairs.append((placement.pluginID, placement.widgetID, placement.size))
            }
            for req in requestedPairs {
                let key = snapshotKey(widgetID: req.widgetID, size: req.size, mode: .live, isCompartment: false)
                if let snapshot = await renderer(req.pluginID, req.widgetID, req.size, .live, false) {
                    guard widgetSnapshotGeneration == generation, mistEnabled == masked else { return }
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

    func commitDormantLiveWingChange(
        nextActiveWing: IslandWidgetLiveWingSnapshot?,
        nextMediaPlaying: Bool,
        transientPulseMutation: IslandTransientPulse?? = nil,
        shouldRecomputeDormantLayout: Bool
    ) {
        let shouldAnimate = liveMonitoringEnabled && panel != nil && panel?.isVisible == true
        let animation = shouldAnimate
            ? WeaveMotion.hoverWake.animation(reduceMotion: reduceMotion)
            : nil
        let effectivePulse = transientPulseMutation ?? activeTransientPulse
        if shouldRecomputeDormantLayout && context.state == .dormant {
            let screen = activeScreen()
            let nextHasLiveWings = islandPreferences.showsDormantLiveWings
                && !isWeftVisible
                && (context.activeTasks > 0
                    || hasPendingPasteQueueItems
                    || effectivePulse != nil
                    || (!mistEnabled && nextActiveWing != nil))
            let previousExternalCompanion = layout.externalCompanionRect
            let nextLayout = Self.resolveLayout(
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
                    activeWingOverride: .some(nextActiveWing),
                    transientPulseOverride: .some(effectivePulse)
                ),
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
                } else if previousExternalCompanion == nil && nextLayout.externalCompanionRect != nil {
                    motion.triggerWukongWingVault(enteringWing: false, reduceMotion: reduceMotion)
                }
            }
            if let animation {
                withAnimation(animation) {
                    hasMediaPlaybackLiveWing = nextMediaPlaying
                    activeWidgetLiveWing = nextActiveWing
                    if let transientPulseMutation {
                        activeTransientPulse = transientPulseMutation
                    }
                    layout = nextLayout
                }
            } else {
                hasMediaPlaybackLiveWing = nextMediaPlaying
                activeWidgetLiveWing = nextActiveWing
                if let transientPulseMutation {
                    activeTransientPulse = transientPulseMutation
                }
                layout = nextLayout
            }
            applyResolvedLayoutToPanel(nextLayout, screen: screen)
        } else {
            hasMediaPlaybackLiveWing = nextMediaPlaying
            activeWidgetLiveWing = nextActiveWing
            if let transientPulseMutation {
                activeTransientPulse = transientPulseMutation
            }
            syncSatelliteHitRect()
        }
    }

    private func performIslandLiveWingsRefresh() async {
        guard !Task.isCancelled else { return }
        liveWingRefreshGeneration &+= 1
        let generation = liveWingRefreshGeneration
        let previousLive = hasLiveDormantWings
        let previousWing = activeWidgetLiveWing
        let previousMode = activeDormantTransientPulseMode
        let previousMediaPlaying = isMediaPlaybackActive
        guard !mistEnabled,
              let fetcher = onFetchIslandLiveWingSnapshots else {
            let nextLive = islandPreferences.showsDormantLiveWings
                && !isWeftVisible
                && (context.activeTasks > 0 || hasPendingPasteQueueItems || activeTransientPulse != nil)
            let nextMode = dormantTransientPulseMode(for: context, activeWingOverride: .some(nil))
            let layoutStale = !dormantLayoutMatchesExpected(activeWingOverride: .some(nil))
            commitDormantLiveWingChange(
                nextActiveWing: nil,
                nextMediaPlaying: false,
                shouldRecomputeDormantLayout: previousLive != nextLive || previousWing != nil || previousMode != nextMode || layoutStale
            )
            if previousMediaPlaying != isMediaPlaybackActive {
                syncGoldRimAmbientState()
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
              !mistEnabled else {
            return
        }
        let mediaPlayingNow = snapshots.contains {
            $0.widgetID.localizedCaseInsensitiveContains("media")
        }
        let winner: IslandWidgetLiveWingSnapshot? = if islandPreferences.showsDormantLiveWings {
            snapshots
                .filter { enabledWidgetIDs.contains($0.widgetID) || $0.widgetID == "builtin.zhiwei.live" }
                .sorted { lhs, rhs in
                    if lhs.priority != rhs.priority { return lhs.priority > rhs.priority }
                    return lhs.widgetID < rhs.widgetID
                }
                .first
        } else {
            nil
        }

        let nextLive = islandPreferences.showsDormantLiveWings
            && !isWeftVisible
            && (context.activeTasks > 0
                || hasPendingPasteQueueItems
                || activeTransientPulse != nil
                || (!mistEnabled && winner != nil))
        let nextMode = dormantTransientPulseMode(for: context, activeWingOverride: .some(winner))
        let wingsChanged = previousLive != nextLive || previousWing != winner || previousMode != nextMode
        let layoutStale = !dormantLayoutMatchesExpected(activeWingOverride: .some(winner))
        commitDormantLiveWingChange(
            nextActiveWing: winner,
            nextMediaPlaying: mediaPlayingNow,
            shouldRecomputeDormantLayout: previousLive != nextLive || previousMode != nextMode || layoutStale
        )
        if wingsChanged {
            syncWukongWakeMicroIdleLoop()
            syncGoldRimAmbientState()
        } else if previousMediaPlaying != isMediaPlaybackActive {
            syncGoldRimAmbientState()
        }
    }

    func dispatchIslandWidgetAction(
        _ event: JadeDeclarativeActionEvent,
        widgetID: String,
        size: IslandWidgetSize,
        isCompartment: Bool
    ) {
        guard let handler = onHandleIslandWidgetAction else { return }
        let key = snapshotKey(widgetID: widgetID, size: size, mode: .live, isCompartment: isCompartment)
        let generation = widgetSnapshotGeneration
        let masked = mistEnabled
        Task { @MainActor [weak self] in
            guard let self else { return }
            if let updated = await handler(event, widgetID, size, isCompartment) {
                if self.widgetSnapshotGeneration == generation, self.mistEnabled == masked {
                    // Evict stale `.live` sibling snapshots of the same widget (e.g. Bento vs Compartment
                    // or another footprint size) so authorization or calendar navigation stays in sync.
                    let siblingPrefix = "\(widgetID)::"
                    self.islandWidgetSnapshots = self.islandWidgetSnapshots.filter { existingKey, _ in
                        existingKey == key || !existingKey.hasPrefix(siblingPrefix) || !existingKey.hasSuffix("::live")
                    }
                    self.islandWidgetSnapshots[key] = updated
                    if isCompartment {
                        self.recomputeLayoutIfActivePluginCompartmentResized(for: widgetID)
                    }
                } else if self.mistEnabled == masked {
                    await self.refreshActiveIslandWidgetSnapshotsNow()
                }
            }
            await self.refreshIslandLiveWingsNow()
        }
    }

    func selectCompartment(_ compartment: IslandCompartment) {
        let target = availableCompartments.contains(compartment) ? compartment : islandPreferences.defaultCompartment
        guard context.activePluginCompartmentID != nil || context.activeCompartment != target
            || context.state != .expanded || !queryText.isEmpty else { return }
        if !queryText.isEmpty {
            queryText = ""
            searchHits = []
            searchSelection = 0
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
        guard context.activePluginCompartmentID != widgetID || context.state != .expanded || !queryText.isEmpty else { return }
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
        if isBentoEditing {
            isBentoEditing = false
        }
        dispatch(.pluginCompartmentSelected(widgetID: widgetID, direction: direction))
        refreshActiveIslandWidgetSnapshots()
    }

    func currentSwipeEdgeAvailability() -> (canStepPrevious: Bool, canStepNext: Bool) {
        enum TabSlot: Equatable {
            case builtIn(IslandCompartment)
            case plugin(String)
        }
        let allTabs: [TabSlot] = availableCompartments.map { .builtIn($0) }
            + activePluginCompartmentDescriptors.map { .plugin($0.id) }
        guard allTabs.count > 1 else {
            return (canStepPrevious: false, canStepNext: false)
        }
        let current: TabSlot = if let activePluginID = context.activePluginCompartmentID {
            .plugin(activePluginID)
        } else {
            .builtIn(context.activeCompartment)
        }
        guard let idx = allTabs.firstIndex(of: current) else {
            return (canStepPrevious: true, canStepNext: true)
        }
        return (canStepPrevious: idx > 0, canStepNext: idx + 1 < allTabs.count)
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
            cancelSwipeScrub(releaseVelocityPtPerSec: releaseVelocity)
            return
        }
        pendingCompartmentReleaseVelocityPtPerSec = abs(releaseVelocity)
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
        JadeTransitionActivity.shared.markTransition(duration: 1.50)
        shakeDetector.reset()
        dismissFloatingPouch()
        // Release keyboard focus without ordering out the panel so the drag session stays alive.
        panel?.holdsKey = false
    }

    func endOutboundShelfDrag() {
        isOutboundDragActive = false
        JadeTransitionActivity.shared.markTransition(duration: 0.45)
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
        JadeTransitionActivity.shared.markTransition(duration: 0.80)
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
        let primaryType: UTType = if let filePath = item.filePath, !filePath.isEmpty {
            UTType(filenameExtension: URL(fileURLWithPath: filePath).pathExtension) ?? .item
        } else {
            switch item.kind {
            case .image: .image
            case .link: .url
            case .text: .plainText
            case .file: .item
            }
        }
        let scale = sourceView.window?.backingScaleFactor ?? 2.0
        let thumbnail = shelfThumbnails[item.id]
        let fallbackIcon: NSImage? = thumbnail == nil ? JadeFileIconCache.icon(for: primaryType) : nil
        let plaque = JadeDragPlaqueRenderer.render(
            JadeDragPlaqueSpec(
                title: item.title,
                thumbnail: thumbnail,
                icon: fallbackIcon,
                itemCount: 1,
                palette: .obsidianGold,
                isDark: true
            ),
            scale: scale
        )
        let anchorPoint: NSPoint = if let window = sourceView.window {
            sourceView.convert(window.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)
        } else {
            NSPoint(x: sourceView.bounds.midX, y: sourceView.bounds.midY)
        }
        let frame = JadeDragPhysicsSpec.draggingFrame(around: anchorPoint, plaqueSize: plaque.size)
        draggingItem.setDraggingFrame(frame, contents: plaque.image)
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
            let nextLayout = Self.resolveLayout(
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
            let nextLayout = Self.resolveLayout(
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
