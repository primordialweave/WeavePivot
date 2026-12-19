import AppKit
import Observation
import QuickLookUI
import SwiftUI
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveDesignSystem
import WeaveMediaUI

/// Offscreen 1×1 invisible non-activating panel used as a key-window sink so visible non-activating

@MainActor
extension WeaveWeftHost {
    // MARK: - Pointer & Hit-Test Pass-Through (`CLP-13`)

    public func handlePointerSample(location: CGPoint, insideIslandZone: Bool) {
        guard isRevealed, liveMonitoring, let panel else { return }
        isPointerInsideIslandZone = insideIslandZone
        if isDraggingCard {
            releaseGapScrollCapture(syncMouseEvents: false)
            panel.ignoresMouseEvents = dropHostView?.hasActiveDragSession == true
            return
        }
        if sharingSession != nil { return }
        if isQuickLookPanelVisible {
            hoverLeaveTimer?.invalidate()
            hoverLeaveTimer = nil
            let inWindow = CGPoint(x: location.x - panel.frame.minX, y: panel.frame.maxY - location.y)
            if isGapScrollCaptureActive && !isPointInCardScrollTrack(inWindow: inWindow) {
                releaseGapScrollCapture(syncMouseEvents: false)
            }
            let overCard = resolvedCardHit(atWindowPoint: inWindow) != nil
            let overSearch = isSearchActive && !searchHitRectInWindow.isEmpty && searchHitRectInWindow.contains(inWindow)
            panel.ignoresMouseEvents = !(overCard || overSearch || isGapScrollCaptureActive)
            return
        }
        if isInlineEditorVisible || isContextMenuOpen || JadeMenuPresenter.shared.isAnchored(to: panel) {
            releaseGapScrollCapture(syncMouseEvents: false)
            panel.ignoresMouseEvents = false
            hoverLeaveTimer?.invalidate()
            hoverLeaveTimer = nil
            return
        }

        let inWindow = CGPoint(x: location.x - panel.frame.minX, y: panel.frame.maxY - location.y)
        if isGapScrollCaptureActive && !isPointInCardScrollTrack(inWindow: inWindow) {
            releaseGapScrollCapture(syncMouseEvents: false)
        }
        let hitCardEntry = resolvedCardHit(atWindowPoint: inWindow)
        let overCard = hitCardEntry != nil
        let overSearch = isSearchActive && !searchHitRectInWindow.isEmpty && searchHitRectInWindow.contains(inWindow)
        let externalFileDrag = isExternalFileDragActive
        let nearDropZone = externalFileDrag && panel.frame.insetBy(dx: -16, dy: -28).contains(location)
        let shouldAcceptMouse = overCard || overSearch || nearDropZone || isExternalDropHovered || isGapScrollCaptureActive

        if panel.ignoresMouseEvents == shouldAcceptMouse {
            panel.ignoresMouseEvents = !shouldAcceptMouse
        }

        // Keep hoveredAssetID & non-activating key ownership synchronized even when pointer enters via polling
        // before SwiftUI's NSTrackingArea delivers `.onHover`, so passive hover `Space` / `⌫` works (`MT-17`).
        let nowUptime = ProcessInfo.processInfo.systemUptime
        let pointerVx: CGFloat = {
            defer {
                lastBrushPointerX = location.x
                lastBrushPointerUptime = nowUptime
            }
            guard let prevX = lastBrushPointerX, lastBrushPointerUptime > 0 else { return 0 }
            let dt = nowUptime - lastBrushPointerUptime
            guard dt >= 0.003 && dt <= 0.16 else { return 0 }
            return (location.x - prevX) / CGFloat(dt)
        }()

        if let matchedID = hitCardEntry?.key {
            if retainsKeyForPendingUndo {
                retainsKeyForPendingUndo = false
            }
            if !reduceMotion {
                applyCoupledWindBrush(primaryID: matchedID, horizontalVelocityPtPerSec: pointerVx, timestamp: nowUptime)
            }
            if hoveredAssetID != matchedID {
                hoveredAssetID = matchedID
                dismissZoomPreview()
                if hoverZoomEnabled && !mistEnabled,
                   let asset = displayedItems.first(where: { $0.id == matchedID }) {
                    scheduleZoomPreview(for: asset)
                }
                syncPanelKeyboardOwnership()
            }
        } else if !overCard, hoveredAssetID != nil {
            hoveredAssetID = nil
            dismissZoomPreview()
            syncPanelKeyboardOwnership()
        }

        let keepAliveMinY = WeaveWeftHost.keepAliveMinScreenY(
            panelFrame: panel.frame,
            cardHitRectsInWindow: effectiveCardHitRects(),
            weftSize: weftSize,
            isEmpty: displayedItems.isEmpty
        )
        let topBandKeepAlive = location.y >= keepAliveMinY
            && location.y <= activeScreenFrame.maxY + 2
            && location.x >= panel.frame.minX - 8
            && location.x <= panel.frame.maxX + 8
        let keepOpen = insideIslandZone
            || overCard
            || overSearch
            || isSearchActive
            || !selectedIDs.isEmpty
            || topBandKeepAlive
            || externalFileDrag

        if !keepOpen && retainsKeyForPendingUndo {
            retainsKeyForPendingUndo = false
            syncPanelKeyboardOwnership()
        }

        if keepOpen {
            hoverLeaveTimer?.invalidate()
            hoverLeaveTimer = nil
        } else if hoverLeaveTimer == nil {
            hoverLeaveTimer = Timer(timeInterval: 0.16, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.dismiss()
                }
            }
            if let hoverLeaveTimer {
                RunLoop.main.add(hoverLeaveTimer, forMode: .common)
            }
        }
    }

    func handleExternalDropHoverChanged(_ hovered: Bool) {
        isExternalDropHovered = hovered
        if hovered {
            hoverLeaveTimer?.invalidate()
            hoverLeaveTimer = nil
            panel?.ignoresMouseEvents = false
        }
    }

    /// Computes the minimum screen-Y keep-alive threshold tightly hugging the lowest visible card
    /// (+12 pt exit buffer) rather than the full 208+ pt panel bottom, ignoring transient off-top/collapsed
    /// hit rects (`<= 40 pt`) during the first frame of reveal.
    static func keepAliveMinScreenY(
        panelFrame: CGRect,
        cardHitRectsInWindow: [UUID: CGRect],
        weftSize: WeaveWeftSize,
        isEmpty: Bool = false
    ) -> CGFloat {
        let lowestCardBottomInWindow: CGFloat = {
            if isEmpty {
                return WeaveWeftLayout.ropeTop
                    + WeaveWeftLayout.sag(width: panelFrame.width)
                    + 58
            }
            if let maxCardY = cardHitRectsInWindow.values.map(\.maxY).filter({ $0 > 40 }).max() {
                return maxCardY
            }
            return WeaveWeftLayout.ropeTop
                + WeaveWeftLayout.sag(width: panelFrame.width)
                + WeaveWeftLayout.photoMaxHeight(size: weftSize)
                + WeaveWeftLayout.cardFrameInset * 2
                + 18
        }()
        return panelFrame.maxY - (lowestCardBottomInWindow + 12)
    }

    func effectiveCardHitRects() -> [UUID: CGRect] {
        if !cardHitRectsInWindow.isEmpty {
            return cardHitRectsInWindow
        }
        guard !displayedItems.isEmpty else { return [:] }
        let width = panel?.frame.width ?? panelWidth
        guard width > 1 else { return [:] }
        let layout = trackLayout(width: width)
        var rects: [UUID: CGRect] = [:]
        for index in layout.retainedIndices(in: scrollPosition.windowStep) {
            let asset = displayedItems[index]
            if let rect = analyticalCardHitRect(at: index, asset: asset, layout: layout) {
                rects[asset.id] = rect
            }
        }
        return rects
    }

    private func analyticalCardHitRect(at index: Int, asset: WeaveAsset, layout: WeftTrackLayout) -> CGRect? {
        let baseX = layout.unscrolledCenterX(at: index)
        let travel = layout.movesWithScroll(index) ? scrollPosition.offset : 0
        let x = baseX + travel
        let clipX = index >= layout.pinnedCount ? layout.scrollBounds : nil
        let edgeFade = min(1, max(0, min(x, layout.width - x) / 86))
        let boundFade: CGFloat = {
            guard let clipX else { return 1 }
            let halfWidth = layout.cardWidth / 2
            let leftOverflow = clipX.lowerBound - (x - halfWidth)
            if leftOverflow > 0 {
                return max(0, 1 - leftOverflow / (layout.cardWidth * 0.65))
            }
            return x + halfWidth > clipX.upperBound ? 0.32 : 1
        }()
        let opacity = Double(edgeFade * boundFade)
        let isFullyVisible = clipX.map {
            WeaveWeftLayout.isCardFullyVisible(centerX: x, in: $0, size: layout.size)
        } ?? true
        guard isFullyVisible, opacity > 0.08 else { return nil }

        let naturalSize: CGSize = {
            let icon = JadeIconName.forAsset(asset)
            if !mistEnabled,
               SourceCodeLanguage.infer(for: asset) == nil,
               !asset.isMultiFileBundle,
               (asset.kind == .image || icon == .image || icon == .video),
               let thumb = thumbnailProvider?(asset.id) {
                return thumb.size
            }
            return CGSize(width: 148, height: 102)
        }()
        let contentSize = WeaveWeftLayout.fittedContentSize(for: naturalSize, size: layout.size)
        let inset = WeaveWeftLayout.cardFrameInset
        let frameW = contentSize.width + inset * 2
        let frameH = contentSize.height + inset * 2
        let ropeY = WeaveWeftLayout.ropeY(x: x, width: layout.width, flat: layout.isFlat)
        // JadeClaspView height is 26 pt with VStack(spacing: -12), placing the card top 14 pt below pin top.
        let cardTopY = ropeY - WeaveWeftLayout.pinAbove + 14
        let rawRect = CGRect(x: x - frameW / 2, y: cardTopY, width: frameW, height: frameH)
        guard let clipX else { return rawRect }
        let minX = max(rawRect.minX, clipX.lowerBound)
        let maxX = min(rawRect.maxX, clipX.upperBound)
        guard maxX - minX > 2 else { return nil }
        return CGRect(x: minX, y: rawRect.minY, width: maxX - minX, height: rawRect.height)
    }

    func resolvedCardHit(atWindowPoint inWindow: CGPoint) -> (key: UUID, value: CGRect)? {
        let rects = effectiveCardHitRects()
        // Apply asymmetric exit hysteresis matching `.scaleEffect(1.035, anchor: .top)` overhang
        // (top 0 pt, left/right 3 pt, bottom 4 pt) ONLY for the already-hovered card,
        // while keeping entry strict at 0 pt so transparent regions stay 100% click-through (`MT-15`).
        if let currentID = hoveredAssetID,
           let currentRect = rects[currentID],
           expandedHoverExitRect(for: currentRect).contains(inWindow) {
            return (key: currentID, value: currentRect)
        }
        return rects.first { $0.value.contains(inWindow) }
    }

    func expandedHoverExitRect(for rect: CGRect) -> CGRect {
        CGRect(
            x: rect.minX - 3,
            y: rect.minY,
            width: rect.width + 6,
            height: rect.height + 4
        )
    }

    public func updateCardHitRects(_ rects: [UUID: CGRect]) {
        cardHitRectsInWindow = rects
    }

    func updateCardHitRect(for id: UUID, _ rect: CGRect?) {
        cardHitRectsInWindow[id] = rect
    }

    /// Resolves the live AppKit screen-space rectangle of a hanging Golden Weft card for Cross-Window Portal
    /// and QuickLook zoom transitions (`nil` when Golden Weft is hidden or the card is scrolled off-track).
    public func cardScreenRect(for assetID: UUID) -> CGRect? {
        guard isRevealed,
              let panel,
              panel.isVisible,
              panel.alphaValue > 0.05,
              let rect = effectiveCardHitRects()[assetID],
              rect.width >= 6,
              rect.height >= 6 else {
            return nil
        }
        return CGRect(
            x: panel.frame.minX + rect.minX,
            y: panel.frame.maxY - rect.maxY,
            width: rect.width,
            height: rect.height
        )
    }

    public func updateSearchHitRect(_ rect: CGRect) {
        searchHitRectInWindow = rect
    }

    func clearWindBrushState() {
        lastCardBrushUptime.removeAll()
        lastBrushPointerX = nil
        lastBrushPointerUptime = 0
    }

    /// Injects a velocity-proportional wind-brush angular impulse into the auto-sleeping 120Hz `WeftPendulumPhysics`
    /// for `primaryID` and propagates `28%` (`WukongWeftPendulumBank.neighborCoupling`) to adjacent hanging cards,
    /// deduplicated by a `180 ms` per-card cooldown (`ADR-029`, `MOTION_STANDARD V2.0`).
    func applyCoupledWindBrush(primaryID: UUID, horizontalVelocityPtPerSec: CGFloat, timestamp: TimeInterval) {
        guard !reduceMotion, horizontalVelocityPtPerSec.isFinite else { return }
        if let prev = lastCardBrushUptime[primaryID], timestamp - prev < WukongWeftPendulumBank.brushCooldownSeconds {
            return
        }
        let gain = CGFloat(companionLiveliness.motionGain)
        let rad = min(
            WukongWeftPendulumBank.maxBrushImpulse,
            max(-WukongWeftPendulumBank.maxBrushImpulse, horizontalVelocityPtPerSec * WukongWeftPendulumBank.velocityToImpulseScale * gain)
        )
        guard abs(rad) >= 0.015 else { return }
        lastCardBrushUptime[primaryID] = timestamp

        // Convert peak angular target into angular velocity impulse (deg/s) for `WeftPendulumSolver.silkCard` (`omega ~ 14.5 rad/s`).
        let primaryAngularVelocity = min(165.0, max(-165.0, Double(rad * 180.0 / .pi) * 12.5))
        let verticalNudge = min(8.5, abs(primaryAngularVelocity) * 0.05)
        pendulumPhysics.nudge(
            cardID: primaryID,
            angularVelocityDelta: primaryAngularVelocity,
            verticalVelocityDelta: verticalNudge,
            reduceMotion: reduceMotion,
            window: panel
        )

        if let index = displayedItems.firstIndex(where: { $0.id == primaryID }) {
            let coupledVelocity = primaryAngularVelocity * Double(WukongWeftPendulumBank.neighborCoupling)
            let coupledVertical = verticalNudge * Double(WukongWeftPendulumBank.neighborCoupling)
            if index > 0 {
                pendulumPhysics.nudge(
                    cardID: displayedItems[index - 1].id,
                    angularVelocityDelta: coupledVelocity,
                    verticalVelocityDelta: coupledVertical,
                    reduceMotion: reduceMotion,
                    window: panel
                )
            }
            if index + 1 < displayedItems.count {
                pendulumPhysics.nudge(
                    cardID: displayedItems[index + 1].id,
                    angularVelocityDelta: coupledVelocity,
                    verticalVelocityDelta: coupledVertical,
                    reduceMotion: reduceMotion,
                    window: panel
                )
            }
        }
    }


    // MARK: - Scroll & Keyboard Events

    func trackLayout(width: CGFloat) -> WeftTrackLayout {
        WeftTrackLayout(
            count: displayedItems.count,
            width: width,
            size: weftSize,
            pinnedCount: isSearchActive ? 0 : pinnedCount,
            isFlat: layoutStyle == .flat,
            isSearchActive: isSearchActive
        )
    }

    func nearbyCards() -> [(index: Int, id: UUID)] {
        trackLayout(width: panelWidth).nearbyIndices(at: scrollOffset).map { ($0, displayedItems[$0].id) }
    }

    var maximumScrollOffset: CGFloat {
        WeaveWeftLayout.maxScrollOffset(
            count: displayedItems.count, width: panelWidth, size: weftSize,
            pinnedCount: isSearchActive ? 0 : pinnedCount
        )
    }

    /// Window-space bounding corridor spanning all visible hanging cards (including inter-card gaps
    /// and the Weave Knot gap), clamped strictly below the top `0...8 pt` Island vertical pull-down rim.
    static func cardTrackScrollRect(
        cardHitRectsInWindow: [UUID: CGRect],
        panelWidth: CGFloat,
        edgePadding: CGFloat = 0
    ) -> CGRect? {
        var minX = CGFloat.greatestFiniteMagnitude
        var maxX = -CGFloat.greatestFiniteMagnitude
        var minY = CGFloat.greatestFiniteMagnitude
        var maxY = -CGFloat.greatestFiniteMagnitude
        var found = false
        for rect in cardHitRectsInWindow.values where rect.width > 2 && rect.height > 2 {
            minX = min(minX, rect.minX)
            maxX = max(maxX, rect.maxX)
            minY = min(minY, rect.minY)
            maxY = max(maxY, rect.maxY)
            found = true
        }
        guard found else { return nil }
        let clampedMinX = max(0, minX - edgePadding)
        let clampedMaxX = min(max(clampedMinX, panelWidth), maxX + edgePadding)
        let clampedMinY = max(10, minY - 4)
        guard clampedMaxX > clampedMinX, maxY > clampedMinY else { return nil }
        return CGRect(
            x: clampedMinX,
            y: clampedMinY,
            width: clampedMaxX - clampedMinX,
            height: maxY - clampedMinY
        )
    }

    func isPointInCardScrollTrack(inWindow point: CGPoint) -> Bool {
        guard let panel else { return false }
        let gapPadding: CGFloat = maximumScrollOffset > 0
            ? max(0, WeaveWeftLayout.spacing(size: weftSize) - WeaveWeftLayout.cardWidth(size: weftSize))
            : 0
        guard let trackRect = Self.cardTrackScrollRect(
            cardHitRectsInWindow: effectiveCardHitRects(),
            panelWidth: panel.frame.width,
            edgePadding: gapPadding
        ) else { return false }
        return trackRect.contains(point)
    }

    func handlePanelScrollWheel(_ event: NSEvent) {
        if maximumScrollOffset > 0 {
            updateGapScrollCapture(for: event)
        } else if isGapScrollCaptureActive {
            releaseGapScrollCapture(syncMouseEvents: true)
        }
        handleScrollWheel(event)
    }

    /// Fallback `.scrollWheel` handler when `WeaveWeftPanel` is click-through in a gap between cards
    /// (`CLP-13` / `MT-15`). Preserves 100% transparent click-through at rest while enabling smooth
    /// horizontal scrolling anywhere across the visible card corridor and temporarily holding panel
    /// mouse ownership during an active scroll gesture so underlying windows do not scroll alongside.
    @discardableResult
    func handleFallbackScrollWheel(_ event: NSEvent, location: CGPoint) -> Bool {
        guard isRevealed,
              liveMonitoring,
              !isInlineEditorVisible,
              !isDraggingCard,
              sharingSession == nil,
              !isContextMenuOpen,
              !JadeMenuPresenter.shared.isVisible,
              !JadePopoverPresenter.shared.isVisible,
              let panel,
              maximumScrollOffset > 0 else {
            return false
        }
        if isQuickLookPanelVisible,
           let qlFrame = QLPreviewPanel.shared()?.frame,
           qlFrame.contains(location) {
            return false
        }
        let inWindow = CGPoint(x: location.x - panel.frame.minX, y: panel.frame.maxY - location.y)
        guard isPointInCardScrollTrack(inWindow: inWindow) else {
            if isGapScrollCaptureActive {
                releaseGapScrollCapture(syncMouseEvents: true)
            }
            return false
        }
        if isPointerInsideIslandZone {
            guard abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) else {
                return false
            }
        }
        updateGapScrollCapture(for: event)
        handleScrollWheel(event)
        return true
    }

    func updateGapScrollCapture(for event: NSEvent) {
        let phase = event.phase
        let momentum = event.momentumPhase

        if phase == .cancelled || momentum == .ended || momentum == .cancelled {
            releaseGapScrollCapture(syncMouseEvents: true)
            return
        }

        let timeout: TimeInterval
        if phase == .mayBegin {
            timeout = 0.25
        } else if phase == .ended {
            timeout = 0.06
        } else {
            timeout = 0.22
        }

        isGapScrollCaptureActive = true
        if let panel, panel.ignoresMouseEvents {
            panel.ignoresMouseEvents = false
        }
        scheduleGapScrollRelease(after: timeout)
    }

    private func scheduleGapScrollRelease(after delay: TimeInterval) {
        gapScrollReleaseTimer?.invalidate()
        gapScrollReleaseTimer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.releaseGapScrollCapture(syncMouseEvents: true)
            }
        }
        if let gapScrollReleaseTimer {
            RunLoop.main.add(gapScrollReleaseTimer, forMode: .common)
        }
    }

    func releaseGapScrollCapture(syncMouseEvents: Bool) {
        gapScrollReleaseTimer?.invalidate()
        gapScrollReleaseTimer = nil
        let wasActive = isGapScrollCaptureActive
        isGapScrollCaptureActive = false
        guard syncMouseEvents, wasActive, isRevealed, let panel else { return }
        guard !isDraggingCard,
              sharingSession == nil,
              !isInlineEditorVisible,
              !isContextMenuOpen,
              !JadeMenuPresenter.shared.isAnchored(to: panel) else { return }
        let location = NSEvent.mouseLocation
        let inWindow = CGPoint(x: location.x - panel.frame.minX, y: panel.frame.maxY - location.y)
        let overCard = resolvedCardHit(atWindowPoint: inWindow) != nil
        let overSearch = isSearchActive && !searchHitRectInWindow.isEmpty && searchHitRectInWindow.contains(inWindow)
        let nearDropZone = isExternalFileDragActive && panel.frame.insetBy(dx: -16, dy: -28).contains(location)
        let shouldAcceptMouse = overCard || overSearch || nearDropZone || isExternalDropHovered
        if panel.ignoresMouseEvents == shouldAcceptMouse {
            panel.ignoresMouseEvents = !shouldAcceptMouse
        }
    }

    func handleScrollWheel(_ event: NSEvent) {
        let delta = abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY)
            ? event.scrollingDeltaX
            : event.scrollingDeltaY
        guard delta.isFinite, delta != 0 else { return }
        var frame = pendingWheelFrame ?? WeftWheelFrame(offset: scrollOffset)
        let nextTarget = min(maximumScrollOffset, max(0, frame.offset + delta))
        guard nextTarget != frame.offset else { return }
        let needsFrame = pendingWheelFrame == nil
        frame.move(to: nextTarget, reduceMotion: reduceMotion)
        pendingWheelFrame = frame
        guard needsFrame else { return }
        if let panel, pendulumPhysics.isAwake {
            pendulumPhysics.scheduleScrollFrame(in: panel) { [weak self] in
                self?.commitWheelScroll()
            }
        } else {
            // Commit the first wheel gesture frame immediately for zero-frame start latency;
            // subsequent events arriving while the display link is active coalesce per frame.
            commitWheelScroll()
        }
    }

    private func commitWheelScroll() {
        guard let frame = pendingWheelFrame else { return }
        pendingWheelFrame = nil
        let nextOffset = min(maximumScrollOffset, frame.offset)
        scrollPosition.set(nextOffset, spacing: WeaveWeftLayout.spacing(size: weftSize))
        if !reduceMotion && frame.verticalImpulse > 0 {
            pendulumPhysics.applyScrollImpulse(frame, cardIDs: nearbyCards(), window: panel)
        }
    }

    func handleKeyEvent(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if event.keyCode == 53 { // Esc
            handleEscape()
            return true
        }
        if modifiers.contains(.command), event.charactersIgnoringModifiers?.lowercased() == "z" {
            return undoLastAction()
        }
        if modifiers.contains(.command), event.charactersIgnoringModifiers?.lowercased() == "c", !selectedIDs.isEmpty {
            copySelectedItemsMerged()
            return true
        }
        if modifiers.contains(.command),
           let ch = event.charactersIgnoringModifiers,
           let rank = Int(ch),
           (1...9).contains(rank), rank <= displayedItems.count {
            if event.isARepeat { return true }
            return performShortcut(rank: rank, plainTextOnly: modifiers.contains(.shift))
        }
        if !isInlineEditorVisible, !mistEnabled, !pinboards.isEmpty, event.keyCode == 48 { // Tab cycles Pinboards
            cycleSelectedBoard(forward: !modifiers.contains(.shift))
            return true
        }
        if !isSearchActive && !isInlineEditorVisible {
            if event.keyCode == 49, !mistEnabled, let hoveredID = hoveredAssetID,
               let asset = displayedItems.first(where: { $0.id == hoveredID }) { // Space -> QuickLook
                requestQuickLook(for: asset)
                return true
            }
            if event.keyCode == 51, let hoveredID = hoveredAssetID,
               let asset = displayedItems.first(where: { $0.id == hoveredID }) { // Backspace -> Take down
                takeDown(asset)
                return true
            }
            if event.charactersIgnoringModifiers == "/" {
                toggleSearchMode()
                return true
            }
        } else if isSearchActive && !isInlineEditorVisible && (event.keyCode == 36 || event.keyCode == 76) {
            if !event.isARepeat { submitSearchMatch(plainTextOnly: modifiers.contains(.shift)) }
            return true
        }
        return false
    }

    // MARK: - Private Helpers

    func requestQuickLook(for asset: WeaveAsset) {
        guard !mistEnabled else { return }
        dismissZoomPreview()
        if liveMonitoring, NSApp?.isActive == false {
            NSApp?.activate()
        }
        Task { [weak self] in
            guard let self, !self.mistEnabled else { return }
            await self.onQuickLook?(asset)
        }
    }

    func refreshRetainedSearch(resetResults: Bool = false) {
        retainedSearchTask?.cancel()
        retainedSearchTask = nil
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let masked = mistEnabled
        if resetResults || query.isEmpty {
            retainedSearchResults = []
            retainedSearchQuery = nil
        }
        recomputeDisplayedItems()
        guard isSearchActive, !query.isEmpty, let onSearchRetainedAssets else { return }
        retainedSearchTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            let results = await onSearchRetainedAssets(query, masked)
            guard let self, !Task.isCancelled, self.isSearchActive, self.mistEnabled == masked,
                  self.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines) == query else { return }
            self.retainedSearchResults = results
            self.retainedSearchQuery = query
            self.recomputeDisplayedItems()
            for item in self.displayedItems where ThumbnailService.supportsThumbnail(for: item) {
                self.requestThumbnail?(item)
            }
        }
    }

    func recomputeDisplayedItems() {
        let trimmedQuery = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let useRetainedResults = isSearchActive
            && onSearchRetainedAssets != nil
            && !trimmedQuery.isEmpty
            && retainedSearchQuery == trimmedQuery
        let result = WeaveWeftCatalog.orderedItems(
            from: useRetainedResults ? retainedSearchResults : allAssets,
            hiddenIDs: hiddenFromWeftIDs,
            searchQuery: isSearchActive && !useRetainedResults ? searchQuery : "",
            mistEnabled: mistEnabled,
            isSearchActive: isSearchActive,
            selectedBoardID: mistEnabled ? nil : selectedBoardID
        )
        if pinnedCount != result.pinnedCount {
            pinnedCount = result.pinnedCount
        }
        if displayedItems != result.items {
            let orderChanged = displayedItems.count != result.items.count
                || zip(displayedItems, result.items).contains { $0.id != $1.id }
            let previousIDs = orderChanged && isRevealed && !reduceMotion ? Set(displayedItems.map(\.id)) : []
            displayedItems = result.items
            if orderChanged {
                itemsOrderGeneration &+= 1
                if isRevealed && !reduceMotion {
                    let retained = trackLayout(width: panelWidth).retainedIndices(in: scrollPosition.windowStep)
                    for index in retained where !previousIDs.contains(displayedItems[index].id) {
                        arrivingCardIDs.insert(displayedItems[index].id)
                    }
                }
            }
        }
        let activeIDs = Set(displayedItems.map(\.id))
        arrivingCardIDs.formIntersection(activeIDs)
        if cachedBaseFormsByID.count > activeIDs.count {
            cachedBaseFormsByID = cachedBaseFormsByID.filter { activeIDs.contains($0.key) }
        }
        for asset in displayedItems where cachedBaseFormsByID[asset.id] == nil {
            cachedBaseFormsByID[asset.id] = WeftArtifactClassifier.classify(asset)
        }
        pendulumPhysics.retainOnly(activeIDs)
        if activeIDs.isEmpty {
            if !cardHitRectsInWindow.isEmpty {
                cardHitRectsInWindow.removeAll()
            }
        } else {
            cardHitRectsInWindow = cardHitRectsInWindow.filter { activeIDs.contains($0.key) }
        }
        if let hovered = hoveredAssetID, !activeIDs.contains(hovered) {
            hoveredAssetID = nil
            dismissZoomPreview()
        }
        let clampedOffset = min(scrollOffset, maximumScrollOffset)
        if scrollOffset != clampedOffset {
            scrollOffset = clampedOffset
        }
    }

    func cachedArtifactForm(for asset: WeaveAsset, hasThumbnail: Bool) -> WeftArtifactForm {
        if hasThumbnail,
           asset.kind == .file,
           !asset.isMultiFileBundle,
           asset.sourceAvailability != .missingExternalFile {
            let ext = WeftArtifactClassifier.resolvedFileExtension(for: asset)
            if JadeInspectorArtifactPreviewCard.imageFileExtensions.contains(ext) {
                return .scrollPainting(isScreenshot: WeftArtifactClassifier.isLikelyScreenshot(asset))
            }
        }
        if let cached = cachedBaseFormsByID[asset.id] {
            return cached
        }
        let form = WeftArtifactClassifier.classify(asset)
        cachedBaseFormsByID[asset.id] = form
        return form
    }

    static func qrWebURL(for payload: String) -> URL? {
        guard let url = URL(string: payload),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host, !host.isEmpty else {
            return nil
        }
        return url
    }

    func flashCopied(assetID: UUID, key: String) {
        copiedFlashTasks[assetID]?.cancel()
        copiedIDs.insert(assetID)
        copiedFeedbackByID[assetID] = key
        copiedFlashTasks[assetID] = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_150_000_000)
            guard !Task.isCancelled else { return }
            self?.copiedIDs.remove(assetID)
            self?.copiedFeedbackByID.removeValue(forKey: assetID)
            self?.copiedFlashTasks.removeValue(forKey: assetID)
        }
    }

    func repositionPanel(on screen: NSScreen?) {
        guard let screen = screen ?? screenUnderPointer() else { return }
        activeScreenFrame = screen.frame
        let visible = screen.visibleFrame
        panelWidth = visible.width
        let clampedOffset = min(scrollOffset, maximumScrollOffset)
        if scrollOffset != clampedOffset {
            scrollOffset = clampedOffset
        }
        let height = WeaveWeftLayout.panelHeight(size: weftSize, searchVisible: isSearchActive)
        // Hang flush beneath the menu bar / notch bottom collar.
        let topY = screen.safeAreaInsets.top > 0
            ? (screen.frame.maxY - screen.safeAreaInsets.top)
            : visible.maxY
        let targetFrame = NSRect(x: visible.minX, y: topY - height, width: visible.width, height: height)
        if let panel, panel.frame != targetFrame {
            panel.setFrame(targetFrame, display: false)
        }
    }

    func screenUnderPointer() -> NSScreen? {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) }
            ?? NSScreen.main
            ?? NSScreen.screens.first
    }

    func scheduleZoomPreview(for asset: WeaveAsset) {
        hoverZoomTimer?.invalidate()
        hoverZoomTimer = Timer(timeInterval: 0.35, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.showZoomPreview(for: asset)
            }
        }
        if let hoverZoomTimer {
            RunLoop.main.add(hoverZoomTimer, forMode: .common)
        }
    }

    func showZoomPreview(for asset: WeaveAsset) {
        guard liveMonitoring, isRevealed, hoveredAssetID == asset.id, !mistEnabled, !isQuickLookPanelVisible else { return }
        if ThumbnailService.supportsThumbnail(for: asset) {
            requestThumbnail?(asset)
        }
        let zoom = zoomPanel ?? WeaveWeftZoomPanel()
        zoomPanel = zoom
        let wasVisible = zoom.isVisible
        let pad: CGFloat = 24
        let contentSize = NSSize(width: 440, height: 320)
        let paddedSize = NSSize(width: contentSize.width + pad * 2, height: contentSize.height + pad * 2)
        let preview = JadeFloatingSurfaceContainer(motion: zoomSurfaceMotion) {
            WeaveWeftZoomPreviewView(
                asset: asset,
                host: self,
                accentMaterial: accentMaterial
            )
            .frame(width: contentSize.width, height: contentSize.height)
            .shadow(color: Color.black.opacity(0.50), radius: 14, y: 6)
            .padding(pad)
        }
        zoom.contentView = NSHostingView(rootView: preview)
        if let screen = screenUnderPointer() {
            let origin = NSPoint(
                x: screen.visibleFrame.midX - paddedSize.width / 2,
                y: screen.visibleFrame.midY - paddedSize.height / 2
            )
            zoom.setFrame(NSRect(origin: origin, size: paddedSize), display: true)
        }
        zoomSurfaceMotion.present(
            on: zoom,
            anchor: .center,
            hiddenOffset: CGSize(width: 0, height: -8),
            hiddenScale: 0.94,
            enterAnimation: JadeMotion.enter,
            isRetargetingVisiblePanel: wasVisible,
            reduceMotion: reduceMotion
        )
    }

    func dismissZoomPreview(immediate: Bool = false) {
        hoverZoomTimer?.invalidate()
        hoverZoomTimer = nil
        guard let zoom = zoomPanel else { return }
        if immediate || !zoom.isVisible || reduceMotion {
            zoomSurfaceMotion.snapHidden(panel: zoom)
            zoom.contentView = nil
            return
        }
        zoomSurfaceMotion.dismiss(
            panel: zoom,
            exitAnimation: JadeMotion.exit,
            reduceMotion: reduceMotion
        ) { [weak zoom] in
            zoom?.contentView = nil
        }
    }

    /// Returns whether `window` is one of this Golden Weft host's floating panels.
    public func isHostingWindow(_ window: NSWindow?) -> Bool {
        guard let window else { return false }
        return window === panel || window === freeFallPanel
    }

    func dismissIfClickedOutside(at screenPoint: CGPoint) {
        guard isRevealed,
              !isDraggingCard,
              sharingSession == nil,
              !isContextMenuOpen,
              !JadeMenuPresenter.shared.isAnchored(to: panel),
              !isInlineEditorVisible,
              !isExternalDropHovered,
              let panel else { return }
        if isQuickLookPanelVisible,
           let qlFrame = QLPreviewPanel.shared()?.frame,
           qlFrame.contains(screenPoint) {
            return
        }
        // Clicking the system menu bar or anywhere outside active cards dismisses cleanly.
        if screenPoint.y > panel.frame.maxY {
            dismiss()
            return
        }
        let inWindow = CGPoint(x: screenPoint.x - panel.frame.minX, y: panel.frame.maxY - screenPoint.y)
        let hitCard = resolvedCardHit(atWindowPoint: inWindow) != nil
        let hitSearch = isSearchActive && searchHitRectInWindow.contains(inWindow)
        if !hitCard && !hitSearch {
            dismiss()
        }
    }

    func installMonitorsIfNeeded() {
        if clickOutsideMonitor == nil {
            clickOutsideMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.dismissIfClickedOutside(at: NSEvent.mouseLocation)
                }
            }
        }
        if localClickOutsideMonitor == nil {
            localClickOutsideMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
                guard let self else { return event }
                self.dismissIfClickedOutside(at: NSEvent.mouseLocation)
                return event
            }
        }
        if scrollMonitor == nil {
            scrollMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.scrollWheel]) { [weak self] event in
                MainActor.assumeIsolated {
                    _ = self?.handleFallbackScrollWheel(event, location: NSEvent.mouseLocation)
                }
            }
        }
        if localScrollMonitor == nil {
            localScrollMonitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel]) { [weak self] event in
                guard let self, self.isRevealed, event.window !== self.panel else { return event }
                return self.handleFallbackScrollWheel(event, location: NSEvent.mouseLocation) ? nil : event
            }
        }
        if keyMonitor == nil {
            keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, self.isRevealed else { return event }
                return self.panel?.routeKeyEvent(event) == true ? nil : event
            }
        }
    }

    func removeMonitors() {
        if let clickOutsideMonitor {
            NSEvent.removeMonitor(clickOutsideMonitor)
            self.clickOutsideMonitor = nil
        }
        if let localClickOutsideMonitor {
            NSEvent.removeMonitor(localClickOutsideMonitor)
            self.localClickOutsideMonitor = nil
        }
        if let scrollMonitor {
            NSEvent.removeMonitor(scrollMonitor)
            self.scrollMonitor = nil
        }
        if let localScrollMonitor {
            NSEvent.removeMonitor(localScrollMonitor)
            self.localScrollMonitor = nil
        }
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
    }

    func cancelTimers() {
        hoverLeaveTimer?.invalidate()
        hoverLeaveTimer = nil
        hoverZoomTimer?.invalidate()
        hoverZoomTimer = nil
        gapScrollReleaseTimer?.invalidate()
        gapScrollReleaseTimer = nil
        for task in copiedFlashTasks.values {
            task.cancel()
        }
        copiedFlashTasks.removeAll()
        copiedIDs.removeAll()
        copiedFeedbackByID.removeAll()
    }
}
