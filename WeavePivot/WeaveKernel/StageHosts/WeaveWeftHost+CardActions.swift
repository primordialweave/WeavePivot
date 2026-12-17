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
    // MARK: - Card Gestures & Actions (`CLP-15`, `CLP-16`, `CLP-17`)

    public func handleCardClick(_ asset: WeaveAsset, shiftHeld: Bool) {
        if shiftHeld {
            if selectedIDs.contains(asset.id) {
                selectedIDs.remove(asset.id)
            } else {
                selectedIDs.insert(asset.id)
            }
            syncPanelKeyboardOwnership()
            return
        }
        if !selectedIDs.isEmpty {
            selectedIDs.removeAll()
            syncPanelKeyboardOwnership()
        }
        triggerCopy(for: asset, autoDismiss: isSearchActive)
    }

    public func handleCardPlainTextCopy(_ asset: WeaveAsset) {
        triggerCopy(for: asset, plainTextOnly: true, autoDismiss: isSearchActive)
    }

    public func handleCardDoubleClick(_ asset: WeaveAsset) {
        guard !mistEnabled else { return }
        switch asset.kind {
        case .link:
            if let raw = asset.readableText,
               let url = AssetContextDetector.allowedExternalWebURL(from: raw) {
                openExternalURL(url)
                dismiss()
                return
            }
        case .file:
            if case .externalReference(let bookmark, let path) = asset.payloadLocation,
               let url = ClipboardDragProviderFactory.resolveExternalURL(bookmarkData: bookmark, lastKnownPath: path) {
                NSWorkspace.shared.activateFileViewerSelecting([url])
                let finderURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.finder")
                    ?? URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app")
                let config = NSWorkspace.OpenConfiguration()
                config.activates = true
                config.hidesOthers = false
                NSWorkspace.shared.openApplication(at: finderURL, configuration: config, completionHandler: nil)
                dismiss()
                return
            }
        case .image:
            requestQuickLook(for: asset)
            return
        case .text:
            break
        }
        onOpenInHub?(asset)
        dismiss()
    }

    public func handleCardLongPress(_ asset: WeaveAsset) {
        haptics.perform(.alignment, reduceMotion: reduceMotion)
        if let text = asset.readableText, !mistEnabled {
            if editingAsset?.id != asset.id ||
                editingAsset?.scopes.contains(.deskResident) != asset.scopes.contains(.deskResident) {
                resetDraftSourceCheck()
                editingDraftText = text
                editingAsset = asset
            }
            panel?.ignoresMouseEvents = false
            panel?.holdsKey = true
            panel?.makeKeyAndOrderFront(nil)
        } else if asset.kind == .image, !mistEnabled {
            runOCR(for: asset)
        }
    }

    public func commitInlineEdit() {
        guard isInlineEditorVisible, let asset = editingAsset else { return }
        let next = editingDraftText
        resetDraftSourceCheck()
        editingAsset = nil
        editingDraftText = ""
        if !isSearchActive {
            panel?.releaseKeyboard()
        }
        guard !next.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        Task {
            await onUpdateText?(asset, next)
        }
    }

    public func cancelInlineEdit() {
        resetDraftSourceCheck()
        editingAsset = nil
        editingDraftText = ""
        if !isSearchActive {
            panel?.releaseKeyboard()
        }
    }

    func verifyDraftSource() {
        guard let draft = editingAsset, let isInlineEditSourceAvailable, draftSourceCheck == nil else { return }
        // Overlay snapshots are bounded. Confirm with the source repository before discarding the draft.
        isCheckingDraftSource = true
        draftSourceCheck = Task { [weak self] in
            let available = try? await isInlineEditSourceAvailable(draft)
            guard let self, !Task.isCancelled, self.editingAsset == draft else { return }
            self.draftSourceCheck = nil
            switch available {
            case .some(true):
                self.isCheckingDraftSource = false
                self.syncPanelKeyboardOwnership()
            case .some(false):
                self.cancelInlineEdit()
            case nil:
                // A temporary lookup failure keeps the draft hidden until a later refresh can verify it.
                break
            }
        }
    }

    func resetDraftSourceCheck() {
        draftSourceCheck?.cancel()
        draftSourceCheck = nil
        isCheckingDraftSource = false
    }

    public func triggerCopy(
        for asset: WeaveAsset,
        plainTextOnly: Bool? = nil,
        autoDismiss: Bool = false,
        allowDirectPaste: Bool = true
    ) {
        let targetAppWantsPlain: Bool = {
            guard plainTextOnly == nil, !plainTextBundleIDs.isEmpty,
                  let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
                  front != Bundle.main.bundleIdentifier else { return false }
            return plainTextBundleIDs.contains { $0.caseInsensitiveCompare(front) == .orderedSame }
        }()
        let asPlainText = asset.usesPlainTextForClipboardCopy(
            defaultPreference: prefersPlainText || targetAppWantsPlain,
            override: plainTextOnly
        )
        // Release non-activating panel keyboard focus before Auto-Paste posts ⌘V so the receiving app gets it cleanly,
        // and prevent `syncPanelKeyboardOwnership()` from re-acquiring key during the 90 ms Auto-Paste settle window.
        activeCopyCount += 1
        if !isSearchActive || autoDismiss {
            panel?.releaseKeyboard()
        }
        Task {
            var willDismiss = false
            defer {
                activeCopyCount = max(0, activeCopyCount - 1)
                if !willDismiss && isRevealed && activeCopyCount == 0 {
                    syncPanelKeyboardOwnership()
                }
            }
            let outcome: DirectPasteOutcome = if allowDirectPaste {
                await onCopyAsset?(asset, asPlainText, autoDismiss) ?? .copyFailed
            } else {
                await onCopyAssetWithoutPaste?(asset, asPlainText) ?? .copyFailed
            }
            if let failure = outcome.failureMessageKey {
                JadeToastPresenter.shared.show(text(failure), tone: .error, in: panel)
                return
            }
            guard let feedbackKey = outcome.successMessageKey(plainTextOnly: asPlainText) else { return }
            haptics.perform(.confirmation, reduceMotion: reduceMotion)
            flashCopied(assetID: asset.id, key: feedbackKey)
            if autoDismiss {
                willDismiss = true
                try? await Task.sleep(nanoseconds: 140_000_000)
                dismiss()
            }
        }
    }

    public func triggerCopyRawTemplate(for asset: WeaveAsset) {
        guard !mistEnabled else { return }
        Task {
            let outcome = await onCopyRawTemplate?(asset) ?? .copyFailed
            if let failure = outcome.failureMessageKey {
                JadeToastPresenter.shared.show(text(failure), tone: .error, in: panel)
                return
            }
            haptics.perform(.confirmation, reduceMotion: reduceMotion)
            flashCopied(assetID: asset.id, key: "clipboard.copied")
        }
    }

    public func cycleSelectedBoard(forward: Bool = true) {
        guard !mistEnabled, !pinboards.isEmpty else { return }
        let choices: [UUID?] = [nil] + pinboards.map { Optional($0.id) }
        let currentIndex = choices.firstIndex(where: { $0 == selectedBoardID }) ?? 0
        let nextIndex = (currentIndex + (forward ? 1 : choices.count - 1)) % choices.count
        selectedBoardID = choices[nextIndex]
    }

    public func copySelectedItemsMerged(separator: String = "\n") {
        let targets = displayedItems.filter { selectedIDs.contains($0.id) }
        guard !targets.isEmpty else { return }
        if targets.count == 1, let single = targets.first {
            triggerCopy(for: single, allowDirectPaste: false)
            return
        }
        if let joined = ClipboardBatchMerger.mergeText(from: targets, separator: separator) {
            if onCopyText?(joined) == true {
                haptics.perform(.confirmation, reduceMotion: reduceMotion)
                for item in targets {
                    flashCopied(assetID: item.id, key: "clipboard.copied")
                }
            }
        } else if let first = targets.first {
            triggerCopy(for: first, allowDirectPaste: false)
        }
    }

    public func togglePin(_ asset: WeaveAsset) {
        undoStack.append(.toggledPin(assetID: asset.id, previousPinned: asset.isPinnedInClipboard))
        retainsKeyForPendingUndo = true
        syncPanelKeyboardOwnership()
        haptics.perform(.alignment, reduceMotion: reduceMotion)
        Task {
            await onTogglePin?(asset)
        }
    }

    public func takeDown(_ asset: WeaveAsset) {
        if asset.isPinnedInClipboard {
            togglePin(asset)
            return
        }
        let wasSelectedSet = selectedIDs
        let targets: [WeaveAsset] = selectedIDs.contains(asset.id)
            ? displayedItems.filter { selectedIDs.contains($0.id) }
            : [asset]
        selectedIDs.removeAll()
        // Taking an item down changes only its visibility on the Golden Weft.
        let idSet = Set(targets.map(\.id).filter { !hiddenFromWeftIDs.contains($0) })
        let ids = targets.map(\.id).filter { idSet.contains($0) }
        if !ids.isEmpty {
            let layout = trackLayout(width: max(1, panelWidth))
            let currentScroll = scrollPosition.offset
            let sag = WeaveWeftLayout.sag(width: layout.width)
            let fallStageFrame = resolveFreeFallStageFrame()
            let displayLinkWindow: NSWindow? = ensureFreeFallPanel(frame: fallStageFrame) ?? panel

            var neighborRecoils: [(id: UUID, direction: Double)] = []
            var spawned: [WeftFreeFallCardSnapshot] = []
            for (index, item) in displayedItems.enumerated() where idSet.contains(item.id) {
                let baseX = layout.unscrolledCenterX(at: index)
                let travel = layout.movesWithScroll(index) ? currentScroll : 0
                let liveX = baseX + travel
                let ropeY = WeaveWeftLayout.ropeY(x: liveX, width: layout.width, flat: layout.isFlat)
                let cardTopY = ropeY - WeaveWeftLayout.pinAbove + 14
                let dropDistance = Double(max(240, fallStageFrame.height - cardTopY + 16))
                let plumbRadians = WukongWeftPendulumBank.catenaryPlumbAngleRadians(
                    x: liveX,
                    width: layout.width,
                    sag: sag,
                    flat: layout.isFlat
                )
                let seedSign: Double = index.isMultiple(of: 2) ? 1.0 : -1.0
                let channel = pendulumPhysics.startFreeFall(
                    assetID: item.id,
                    plumbAngleDegrees: Double(plumbRadians * 180.0 / .pi),
                    seedSign: seedSign,
                    dropDistance: dropDistance,
                    reduceMotion: reduceMotion,
                    window: displayLinkWindow
                )
                spawned.append(
                    WeftFreeFallCardSnapshot(
                        id: item.id,
                        asset: item,
                        startX: liveX,
                        ropeY: ropeY,
                        cardWidth: layout.cardWidth,
                        sizePreset: weftSize,
                        wasSelected: wasSelectedSet.contains(item.id),
                        channel: channel
                    )
                )
                if index > 0 {
                    let leftID = displayedItems[index - 1].id
                    if !idSet.contains(leftID) {
                        neighborRecoils.append((leftID, -1.0))
                    }
                }
                if index + 1 < displayedItems.count {
                    let rightID = displayedItems[index + 1].id
                    if !idSet.contains(rightID) {
                        neighborRecoils.append((rightID, 1.0))
                    }
                }
            }

            if !spawned.isEmpty {
                fallingCards.removeAll { idSet.contains($0.id) }
                fallingCards.append(contentsOf: spawned)
                syncFreeFallOverlayPanel()
            }

            hiddenFromWeftIDs.formUnion(ids)
            undoStack.append(.hiddenFromWeft(assetIDs: ids))
            // Keep non-activating key ownership across last-card removal so an immediate `⌘Z`
            // restores the card instead of falling through to the background application (`MT-17`).
            retainsKeyForPendingUndo = true
            recomputeDisplayedItems()

            if !reduceMotion {
                for recoil in neighborRecoils {
                    pendulumPhysics.nudge(
                        cardID: recoil.id,
                        angularVelocityDelta: recoil.direction * 22.0,
                        verticalVelocityDelta: -11.0,
                        reduceMotion: false,
                        window: panel
                    )
                }
            }
            haptics.perform(.alignment, reduceMotion: reduceMotion)
        }
        syncPanelKeyboardOwnership()
    }

    @discardableResult
    public func undoLastAction() -> Bool {
        guard let last = undoStack.popLast() else { return false }
        if undoStack.isEmpty {
            retainsKeyForPendingUndo = false
        }
        switch last {
        case .toggledPin(let assetID, let previousPinned):
            if let item = allAssets.first(where: { $0.id == assetID }), item.isPinnedInClipboard != previousPinned {
                Task { await onTogglePin?(item) }
            }
        case .hiddenFromWeft(let ids):
            let restored = Set(ids)
            fallingCards.removeAll { restored.contains($0.id) }
            pendulumPhysics.cancelFreeFalls(ids: restored)
            syncFreeFallOverlayPanel()
            hiddenFromWeftIDs.subtract(ids)
            recomputeDisplayedItems()
        }
        syncPanelKeyboardOwnership()
        haptics.perform(.alignment, reduceMotion: reduceMotion)
        return true
    }

    public func holdOnScreen(_ asset: WeaveAsset) {
        guard !mistEnabled else { return }
        Task {
            await onHoldOnScreen?(asset)
        }
    }

    public func runOCR(for asset: WeaveAsset) {
        Task {
            if await onExtractOCR?(asset) != nil {
                haptics.perform(.confirmation, reduceMotion: reduceMotion)
                flashCopied(assetID: asset.id, key: "capture.ocr.copied")
            }
        }
    }

    public func applyTransform(_ kind: TextTransformKind, to asset: WeaveAsset) {
        Task {
            if await onApplyTransform?(kind, asset) != nil {
                haptics.perform(.confirmation, reduceMotion: reduceMotion)
                flashCopied(assetID: asset.id, key: "clipboard.copied")
            }
        }
    }

    public func applyPluginTransform(_ descriptor: PluginAssetTransformDescriptor, to asset: WeaveAsset) {
        Task {
            if await onApplyPluginTransform?(descriptor.pluginID, descriptor.id, asset) != nil {
                haptics.perform(.confirmation, reduceMotion: reduceMotion)
                flashCopied(assetID: asset.id, key: "clipboard.copied")
            }
        }
    }

    public func copyPath(for asset: WeaveAsset) {
        guard !mistEnabled else { return }
        let paths: [String]
        if asset.isMultiFileBundle {
            paths = asset.allExternalFilePaths
        } else if case .externalReference(let bookmark, let lastPath) = asset.payloadLocation {
            let resolved = ClipboardDragProviderFactory.resolveExternalURL(bookmarkData: bookmark, lastKnownPath: lastPath)?.path ?? lastPath
            paths = [resolved]
        } else {
            return
        }
        guard !paths.isEmpty else { return }
        if onCopyText?(paths.joined(separator: "\n")) == true {
            flashCopied(assetID: asset.id, key: "clipboard.copied")
        }
    }

    public func shareAsset(_ asset: WeaveAsset) {
        guard isRevealed, !mistEnabled, let panel, panel.isVisible, let contentView = panel.contentView else { return }
        if case .managedBlob = asset.payloadLocation,
           asset.kind == .image || asset.kind == .file,
           let resolveManagedShareItems {
            closeSharingPicker()
            sharePreparationTask = Task { @MainActor [weak self] in
                let items = await resolveManagedShareItems(asset)
                guard let self,
                      !Task.isCancelled,
                      self.isRevealed,
                      !self.mistEnabled,
                      let currentPanel = self.panel,
                      currentPanel.isVisible,
                      let currentContentView = currentPanel.contentView else { return }
                self.sharePreparationTask = nil
                guard !items.isEmpty else { return }
                self.presentSharingPicker(items: items, in: currentContentView)
            }
            return
        }
        let items = sharingItems(for: asset)
        guard !items.isEmpty else { return }
        presentSharingPicker(items: items, in: contentView)
    }

    private func presentSharingPicker(items: [Any], in contentView: NSView) {
        closeSharingPicker()
        hoverLeaveTimer?.invalidate()
        hoverLeaveTimer = nil
        dismissZoomPreview()

        let session = WeaveWeftSharingSession(items: items, canShare: { [weak self] session in
            guard let self else { return false }
            return self.sharingSession === session && self.isRevealed
                && !self.mistEnabled && self.panel?.isVisible == true
        }) { [weak self] session in
            guard let self, self.sharingSession === session else { return }
            self.sharingSession = nil
            self.syncPanelKeyboardOwnership()
            if self.isRevealed {
                self.handlePointerSample(location: NSEvent.mouseLocation, insideIslandZone: false)
            }
        }
        sharingSession = session
        let anchor = NSRect(x: contentView.bounds.midX - 10, y: 12, width: 20, height: 20)
        session.show(
            relativeTo: anchor,
            of: contentView,
            title: text("weft.share.title"),
            emptyMessage: text("weft.share.noServices")
        )
    }

    func closeSharingPicker() {
        sharePreparationTask?.cancel()
        sharePreparationTask = nil
        let session = sharingSession
        sharingSession = nil
        session?.close()
    }

    func sharingItems(for asset: WeaveAsset) -> [Any] {
        guard !mistEnabled else { return [] }
        if asset.isMultiFileBundle {
            return asset.allExternalFilePaths.compactMap { path in
                guard path.hasPrefix("/"), FileManager.default.fileExists(atPath: path) else { return nil }
                return URL(fileURLWithPath: path)
            }
        }
        if case .externalReference(let bookmark, let lastPath) = asset.payloadLocation {
            guard let url = ClipboardDragProviderFactory.resolveExternalURL(bookmarkData: bookmark, lastKnownPath: lastPath),
                  url.isFileURL, FileManager.default.fileExists(atPath: url.path) else { return [] }
            return [url]
        }
        if let text = asset.readableText { return [text] }
        if let thumbnail = thumbnailProvider?(asset.id) { return [thumbnail] }
        return []
    }

    public func submitSearchMatch(plainTextOnly: Bool) {
        guard isSearchActive else { return }
        _ = performShortcut(rank: 1, plainTextOnly: plainTextOnly)
    }

    func itemForShortcut(rank: Int) -> WeaveAsset? {
        guard (1...9).contains(rank), rank <= displayedItems.count else { return nil }
        let index = displayedItems.count - rank
        if isSearchActive, !WeaveWeftLayout.isCardFullyVisible(
            centerX: searchItemX(at: index), in: 0...panelWidth, size: weftSize
        ) {
            return nil
        }
        return displayedItems[index]
    }

    @discardableResult
    func performShortcut(rank: Int, plainTextOnly: Bool) -> Bool {
        guard (1...9).contains(rank), rank <= displayedItems.count else { return false }
        if let item = itemForShortcut(rank: rank) {
            let formatOverride: Bool? = plainTextOnly ? !prefersPlainText : nil
            triggerCopy(for: item, plainTextOnly: formatOverride, autoDismiss: isSearchActive)
        } else if isSearchActive {
            // A hidden shortcut target is revealed before allowing a later keystroke to copy it.
            let x = searchItemX(at: displayedItems.count - rank)
            scrollOffset = min(maximumScrollOffset, max(0, scrollOffset + panelWidth / 2 - x))
        }
        return true
    }

    func searchItemX(at index: Int) -> CGFloat {
        WeaveWeftLayout.itemX(
            index: index, count: displayedItems.count, width: panelWidth, size: weftSize,
            scrollOffset: scrollOffset, pinnedCount: 0
        )
    }

    public func setCardHovering(_ asset: WeaveAsset, hovering: Bool) {
        guard !isDraggingCard, sharingSession == nil else { return }
        if hovering {
            if hoveredAssetID != asset.id {
                hoveredAssetID = asset.id
                syncPanelKeyboardOwnership()
            }
            if hoverZoomEnabled && !mistEnabled {
                scheduleZoomPreview(for: asset)
            }
        } else if hoveredAssetID == asset.id {
            // Avoid fighting the 60 Hz pointer hit-test when SwiftUI `.onHover` fires a transient
            // false during spring/scale/ignoresMouseEvents transitions while the cursor is still inside the card.
            if let panel, panel.isVisible, !panel.ignoresMouseEvents {
                let mouse = NSEvent.mouseLocation
                let inWindow = CGPoint(x: mouse.x - panel.frame.minX, y: panel.frame.maxY - mouse.y)
                if let rect = effectiveCardHitRects()[asset.id], expandedHoverExitRect(for: rect).contains(inWindow) {
                    return
                }
            }
            hoveredAssetID = nil
            dismissZoomPreview()
            syncPanelKeyboardOwnership()
        }
    }

    func outboundDrag(at windowPoint: CGPoint) -> WeaveWeftDropHostView.OutboundDrag? {
        guard isRevealed, !mistEnabled, !isInlineEditorVisible, !isContextMenuOpen, let panel else { return nil }
        let point = CGPoint(x: windowPoint.x, y: panel.frame.height - windowPoint.y)
        guard let hit = resolvedCardHit(atWindowPoint: point),
              let asset = displayedItems.first(where: { $0.id == hit.key }),
              !heldAssetIDs.contains(asset.id) else { return nil }
        let assets = selectedIDs.contains(asset.id)
            ? displayedItems.filter { selectedIDs.contains($0.id) && !heldAssetIDs.contains($0.id) }
            : [asset]
        return .init(assets: assets, thumbnail: thumbnailProvider?(asset.id))
    }

    func setDragging(_ dragging: Bool) {
        isDraggingCard = dragging
        if dragging {
            hoverLeaveTimer?.invalidate()
            hoverLeaveTimer = nil
            dismissZoomPreview()
        } else if isRevealed, let panel {
            let pointer = NSEvent.mouseLocation
            let windowPoint = panel.convertPoint(fromScreen: pointer)
            let point = CGPoint(x: windowPoint.x, y: panel.frame.height - windowPoint.y)
            if resolvedCardHit(atWindowPoint: point) == nil {
                hoveredAssetID = nil
            }
            syncPanelKeyboardOwnership()
            handlePointerSample(location: pointer, insideIslandZone: false)
        }
    }

    public func setContextMenuOpen(_ open: Bool) {
        isContextMenuOpen = open
        if !open {
            syncPanelKeyboardOwnership()
        }
    }

    /// Acquires non-activating key status while pointer hovers a hanging card or holds selection,
    /// enabling passive hover `Space` (Quick Look), `⌫` (Take down), `⌘C`, and `⌘Z` without activating the app (`MT-17`).
    /// Never re-acquires key while a copy/Auto-Paste settle window is in flight (`activeCopyCount > 0`).
    func syncPanelKeyboardOwnership() {
        guard let panel else { return }
        if activeCopyCount > 0 || isQuickLookPanelVisible || isDraggingCard || sharingSession != nil {
            return
        }
        let wantsKey = isRevealed && (
            isSearchActive
            || isInlineEditorVisible
            || hoveredAssetID != nil
            || !selectedIDs.isEmpty
            || (retainsKeyForPendingUndo && !undoStack.isEmpty)
        )
        if wantsKey {
            panel.holdsKey = true
            if panel.isVisible && !panel.isKeyWindow {
                panel.makeKey()
            }
        } else if !isContextMenuOpen && !JadeMenuPresenter.shared.isVisible {
            panel.releaseKeyboard()
        }
    }

    /// Fallback right-click handler on `WeaveWeftPanel` so right-clicking a card from an inactive external app
    /// always opens the sculpted `JadeMenu` even before SwiftUI `.onHover` registers (`MT-20`).
    func handlePanelRightClick(_ event: NSEvent) -> Bool {
        guard isRevealed, let panel else { return false }
        let windowPt = event.locationInWindow
        let inWindow = CGPoint(x: windowPt.x, y: panel.frame.height - windowPt.y)
        let targetID = resolvedCardHit(atWindowPoint: inWindow)?.key ?? hoveredAssetID
        guard let targetID, let asset = displayedItems.first(where: { $0.id == targetID }) else {
            return false
        }
        let entries = contextMenuEntries(for: asset)
        guard !entries.isEmpty else { return false }
        isContextMenuOpen = true
        JadeMenuPresenter.shared.presentContextMenu(
            at: NSEvent.mouseLocation,
            in: panel,
            entries: entries,
            accentMaterial: .obsidianGold,
            surfacePalette: .obsidianGold,
            onDismiss: { [weak self] in
                self?.setContextMenuOpen(false)
            }
        )
        return true
    }

    @JadeMenuBuilder
    func contextMenuEntries(for asset: WeaveAsset) -> [JadeMenuEntry] {
        JadeMenuEntry.item(text("capture.action.copy"), icon: .copy) { [weak self] in
            guard let self else { return }
            if self.selectedIDs.count > 1 && self.selectedIDs.contains(asset.id) {
                self.copySelectedItemsMerged()
            } else {
                self.triggerCopy(for: asset, allowDirectPaste: false)
            }
        }
        if !mistEnabled, prefersPlainText, asset.isRichText || asset.kind == .link {
            JadeMenuEntry.item(text("clipboard.action.copyOriginalFormat"), icon: .copyRichFormat) { [weak self] in
                self?.triggerCopy(for: asset, plainTextOnly: false, allowDirectPaste: false)
            }
        }
        if selectedIDs.count > 1 && selectedIDs.contains(asset.id) {
            JadeMenuEntry.submenu(text("clipboard.merge.menu"), icon: .merge) {
                JadeMenuEntry.item(text("clipboard.merge.newline"), icon: .merge) { [weak self] in
                    self?.copySelectedItemsMerged(separator: "\n")
                }
                JadeMenuEntry.item(text("clipboard.merge.comma"), icon: .mergeComma) { [weak self] in
                    self?.copySelectedItemsMerged(separator: ", ")
                }
                JadeMenuEntry.item(text("clipboard.merge.space"), icon: .mergeSpace) { [weak self] in
                    self?.copySelectedItemsMerged(separator: " ")
                }
            }
        }
        if let readable = asset.readableText, !mistEnabled {
            JadeMenuEntry.item(text("clipboard.action.copyPlainText"), icon: .text) { [weak self] in
                self?.triggerCopy(for: asset, plainTextOnly: true, allowDirectPaste: false)
            }
            if ClipboardSnippetTemplateEngine.hasTemplateVariables(in: readable) {
                JadeMenuEntry.item(text("clipboard.action.copyRawTemplate"), icon: .code) { [weak self] in
                    self?.triggerCopyRawTemplate(for: asset)
                }
            }
            JadeMenuEntry.item(text("clipboard.action.edit"), icon: .pencil) { [weak self] in
                self?.handleCardLongPress(asset)
            }
            let transforms = AssetContextDetector.applicableTransforms(for: readable)
            if !transforms.isEmpty {
                JadeMenuEntry.submenu(
                    text("clipboard.action.transform"),
                    icon: .textClean,
                    items: transforms.map { kind in
                        JadeMenuEntry.item(
                            text(kind.localizationKey),
                            id: "weft.transform.\(kind.id)",
                            icon: JadeIconName.resolve(kind.iconName, fallback: .textClean)
                        ) { [weak self] in
                            self?.applyTransform(kind, to: asset)
                        }
                    }
                )
            }
        }
        if asset.kind == .image, !mistEnabled {
            JadeMenuEntry.item(text("clipboard.action.extractOCR"), icon: .ocr) { [weak self] in
                self?.runOCR(for: asset)
            }
        }
        if !mistEnabled, !asset.detectedQRPayloads.isEmpty {
            if asset.detectedQRPayloads.count == 1, let payload = asset.detectedQRPayloads.first {
                if let url = Self.qrWebURL(for: payload) {
                    JadeMenuEntry.submenu(text("clipboard.qr.menu"), icon: .qrCode) {
                        JadeMenuEntry.item(text("clipboard.action.openQR"), icon: .openExternal) { [weak self] in
                            self?.openExternalURL(url)
                        }
                        JadeMenuEntry.item(text("clipboard.action.copyQR"), icon: .copy) { [weak self] in
                            if self?.onCopyText?(payload) == true {
                                self?.flashCopied(assetID: asset.id, key: "clipboard.toast.qrCopied")
                            }
                        }
                    }
                } else {
                    JadeMenuEntry.item(text("clipboard.action.copyQR"), icon: .qrCode) { [weak self] in
                        if self?.onCopyText?(payload) == true {
                            self?.flashCopied(assetID: asset.id, key: "clipboard.toast.qrCopied")
                        }
                    }
                }
            } else {
                JadeMenuEntry.submenu(
                    text("clipboard.qr.menu"),
                    icon: .qrCode,
                    items: Array(asset.detectedQRPayloads.prefix(6).enumerated()).map { idx, payload in
                        let singleLine = payload.replacingOccurrences(of: "\n", with: " ")
                        let label = singleLine.count > 44 ? String(singleLine.prefix(43)) + "…" : singleLine
                        if let url = Self.qrWebURL(for: payload) {
                            return JadeMenuEntry.item(label, id: "weft.qr.\(asset.id).\(idx)", icon: .openExternal) { [weak self] in
                                self?.openExternalURL(url)
                            }
                        }
                        return JadeMenuEntry.item(label, id: "weft.qr.\(asset.id).\(idx)", icon: .copy) { [weak self] in
                            if self?.onCopyText?(payload) == true {
                                self?.flashCopied(assetID: asset.id, key: "clipboard.toast.qrCopied")
                            }
                        }
                    }
                )
            }
        }
        if !mistEnabled, let pluginTransforms = pluginTransformsProvider?(asset), !pluginTransforms.isEmpty {
            JadeMenuEntry.submenu(
                text("weft.action.pluginTransforms"),
                icon: .plugins,
                items: pluginTransforms.map { desc in
                    let icon = JadeIconName.resolve(desc.iconName, fallback: .plugins)
                    return JadeMenuEntry.item(
                        text(desc.titleKey),
                        id: "weft.plugin.transform.\(desc.pluginID).\(desc.id)",
                        icon: icon
                    ) { [weak self] in
                        self?.applyPluginTransform(desc, to: asset)
                    }
                }
            )
        }
        if !mistEnabled, onRunFlowForAssets != nil || onOpenAssetsInFlowStudio != nil {
            let flowTargets: [WeaveAsset] = (selectedIDs.count > 1 && selectedIDs.contains(asset.id))
                ? displayedItems.filter { selectedIDs.contains($0.id) }
                : [asset]
            let flows = matchingFlowsProvider?(flowTargets) ?? []
            if !flows.isEmpty, let onRunFlowForAssets {
                JadeMenuEntry.submenu(
                    text("desk.batch.sendToFlow"),
                    icon: .flow,
                    items: flows.prefix(6).map { flow in
                        JadeMenuEntry.item(
                            flow.name,
                            id: "weft.flow.run.\(flow.id.uuidString)",
                            icon: JadeIconName.resolve(flow.iconName, fallback: .flow)
                        ) { [weak self] in
                            self?.dismiss()
                            onRunFlowForAssets(flow.id, flowTargets)
                        }
                    } + (onOpenAssetsInFlowStudio.map { openStudio in
                        [
                            JadeMenuEntry.divider(id: "weft.flow.div.\(asset.id)"),
                            JadeMenuEntry.item(
                                text("flow.action.openInStudio"),
                                id: "weft.flow.open.\(asset.id)",
                                icon: .openExternal
                            ) { [weak self] in
                                self?.dismiss()
                                openStudio(flowTargets)
                            }
                        ]
                    } ?? [])
                )
            } else if let openStudio = onOpenAssetsInFlowStudio {
                JadeMenuEntry.item(text("desk.batch.sendToFlow"), icon: .flow) { [weak self] in
                    self?.dismiss()
                    openStudio(flowTargets)
                }
            }
        }
        JadeMenuEntry.divider(id: "weft.ctx.1.\(asset.id)")
        JadeMenuEntry.item(
            text(asset.isPinnedInClipboard ? "component.asset.unpin" : "weft.action.pin"),
            icon: asset.isPinnedInClipboard ? .pinFilled : .pin
        ) { [weak self] in
            self?.togglePin(asset)
        }
        if !mistEnabled && !pinboards.isEmpty {
            JadeMenuEntry.submenu(
                text("clipboard.boards.assignMenu"),
                icon: .bookmark,
                items: pinboards.map { board in
                    let isMember = asset.boardIDs.contains(board.id)
                    let boardIcon = isMember ? JadeIconName.check : JadeIconName.resolve(board.iconName, fallback: .bookmark)
                    return JadeMenuEntry.item(board.name, id: "weft.board.\(board.id.uuidString)", icon: boardIcon) { [weak self] in
                        Task { await self?.onToggleBoardMembership?(asset, board.id) }
                    }
                }
            )
        }
        if !mistEnabled {
            JadeMenuEntry.item(text("weft.action.hold"), icon: .pinOnScreen) { [weak self] in
                self?.holdOnScreen(asset)
            }
            JadeMenuEntry.item(text("desk.action.preview"), icon: .eye) { [weak self] in
                self?.requestQuickLook(for: asset)
            }
        }
        JadeMenuEntry.item(text("capture.action.collect"), icon: .saveToDesk) { [weak self] in
            Task { await self?.onPromoteToDesk?(asset) }
        }
        if !mistEnabled {
            if case .externalReference = asset.payloadLocation {
                JadeMenuEntry.item(text("weft.action.copyPath"), icon: .copyPath) { [weak self] in
                    self?.copyPath(for: asset)
                }
            }
            JadeMenuEntry.item(text("weft.action.share"), icon: .export) { [weak self] in
                self?.shareAsset(asset)
            }
        }
        JadeMenuEntry.divider(id: "weft.ctx.2.\(asset.id)")
        JadeMenuEntry.item(text("weft.action.takedown"), icon: .xmark, role: .destructive) { [weak self] in
            self?.takeDown(asset)
        }
    }

}
