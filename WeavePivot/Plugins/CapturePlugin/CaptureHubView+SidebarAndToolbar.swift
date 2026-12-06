import AppKit
import SwiftUI
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveDesignSystem
import WeaveMediaUI

extension CaptureHubView {
    // MARK: - Leading Recent Captures & Quick Capture Rail

    var recentCapturesRail: some View {
        VStack(alignment: .leading, spacing: 9) {
            // Fixed capture trigger controls & section header outside ScrollView (`JADE_UI_STANDARD` §2.3)
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 4) {
                    JadeIconButton(
                        icon: .capture,
                        title: localize("shortcut.action.captureRegion"),
                        selected: true,
                        size: 34,
                        standAlone: false,
                        shortcut: "⇧⌘6",
                        tooltipPlacement: .bottom,
                        action: onStartCapture
                    )
                    .frame(maxWidth: .infinity)

                    JadeIconButton(
                        icon: .scrollCapture,
                        title: localize("capture.scroll.short"),
                        size: 34,
                        standAlone: false,
                        tooltipPlacement: .bottom,
                        action: onStartScrollingCapture
                    )
                    .frame(maxWidth: .infinity)

                    JadeIconButton(
                        icon: .screenRecord,
                        title: localize("shortcut.action.captureQuickRecord"),
                        size: 34,
                        standAlone: false,
                        tooltipPlacement: .bottom
                    ) {
                        onStartQuickRecording(
                            CaptureRecordingOptions(
                                format: recordingFormatDraft,
                                capturesSystemAudio: recordingAudioDraft
                            )
                        )
                    }
                    .frame(maxWidth: .infinity)

                    JadeIconButton(
                        icon: .pinOnScreen,
                        title: localize("capture.pin.reopenLast"),
                        size: 34,
                        standAlone: false,
                        tooltipPlacement: .bottom,
                        action: onReopenLastPin
                    )
                    .frame(maxWidth: .infinity)
                }
                .padding(4)
                .jadeSurface(.inset, radius: 13)

                JadeDivider(opacity: 0.22)
                    .padding(.vertical, 1)

                HStack(spacing: 6) {
                    Text(localize("capture.filmstrip.title"))
                        .font(JadeTypography.control)
                        .foregroundStyle(JadePalette.ink)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    JadeBadge(count: filteredCaptures.count, style: .subtle, compact: true)
                }
                .padding(.horizontal, 2)
            }

            ScrollView(.vertical) {
                if filteredCaptures.isEmpty {
                    let isSearching = !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    VStack(spacing: 8) {
                        JadeIcon(name: isSearching ? .search : .image, size: 26, style: .duoJade)
                        Text(localize(isSearching ? "component.results.none" : "capture.empty.title"))
                            .font(JadeTypography.caption)
                            .foregroundStyle(JadePalette.muted)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 36)
                    .padding(.horizontal, 8)
                } else {
                    LazyVStack(spacing: 8) {
                        ForEach(filteredCaptures) { asset in
                            let isSelected = selectedCapture?.id == asset.id
                            let sourceInfo = SourceAppMetadataResolver.shared.resolve(
                                bundleID: asset.sourceBundleID,
                                fallbackName: asset.preferredDisplayTitle
                            )
                            CaptureHistoryRailTile(
                                title: asset.preferredDisplayTitle,
                                sourceName: deskStore.mistEnabled ? MistShieldMask.fixedPlaceholder : sourceInfo.displayName,
                                sourceIcon: deskStore.mistEnabled ? nil : sourceInfo.icon,
                                timeLabel: WeaveAssetFormatting.relativeTimeLabel(for: asset.updatedAt, localize: localize),
                                thumbnail: deskStore.thumbnails[asset.id],
                                mistEnabled: deskStore.mistEnabled,
                                isSelected: isSelected
                            ) {
                                withAnimation(JadeMotion.resolve(JadeMotion.page, reduceMotion: reduceMotion)) {
                                    selectedCaptureID = asset.id
                                }
                            }
                            .task(id: "\(asset.id.uuidString)|\(asset.payloadLocation.ownedBlobID?.uuidString ?? "")") {
                                deskStore.ensureThumbnail(for: asset)
                            }
                            .onDrag { deskStore.dragItemProvider(for: asset) }
                            .jadeContextMenu { captureContextMenuEntries(for: asset) }
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled(false)
            .clipped()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.horizontal, 9)
        .padding(.top, 11)
        .padding(.bottom, 10)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .jadeSurface(.shell, radius: 21)
    }

    // MARK: - Center Canvas & Bottom Horizontal Annotation Studio (`.infinity`)

    var showsBottomStyleBar: Bool {
        selectedCapture != nil && !deskStore.mistEnabled && (cropSession.isActive || activeTool != nil || selectedAnnotationID != nil)
    }

    @ViewBuilder
    var canvasHistoryControls: some View {
        if selectedCapture != nil, !deskStore.mistEnabled {
            JadeIconGroup {
                JadeIconButton(
                    icon: .undo,
                    title: localize("gallery.asset.annotation.undo"),
                    size: 30,
                    standAlone: false,
                    shortcut: "⌘Z"
                ) {
                    _ = workingDocument.undo()
                    if let id = selectedAnnotationID, workingDocument.item(for: id) == nil {
                        selectedAnnotationID = nil
                    }
                }
                .disabled(!workingDocument.canUndo)
                .keyboardShortcut("z", modifiers: .command)

                JadeIconButton(
                    icon: .redo,
                    title: localize("gallery.asset.annotation.redo"),
                    size: 30,
                    standAlone: false,
                    shortcut: "⇧⌘Z"
                ) {
                    _ = workingDocument.redo()
                }
                .disabled(!workingDocument.canRedo)
                .keyboardShortcut("z", modifiers: [.shift, .command])
            }
        }
    }

    var canvasZoomControls: some View {
        HStack(spacing: 6) {
            canvasHistoryControls

            AssetZoomPercentDropdown(
                label: localize("capture.sidebar.title"),
                zoomModel: zoomModel
            ) { percent in
                requestCanvasZoom(percent)
            }

            JadeIconButton(icon: .actualSize, title: "100%", size: 32) {
                resetCanvasZoom()
            }

            if let asset = selectedCapture,
               !deskStore.mistEnabled,
               hasUnsavedChanges || hasAnyEdits {
                JadeIconButton(
                    icon: .revertOriginal,
                    title: localize("capture.studio.revertOriginal"),
                    size: 32
                ) {
                    revertToOriginal(for: asset)
                }
                .disabled(isSavingProject)
            }

            if workingDocument.galleryFrame?.isEnabled == true,
               selectedCapture != nil,
               !deskStore.mistEnabled {
                JadeIconButton(
                    icon: .galleryFrame,
                    title: localize(previewFramedOutput ? "capture.frame.editLayers" : "capture.frame.previewFramed"),
                    selected: previewFramedOutput,
                    size: 32
                ) {
                    previewFramedOutput.toggle()
                    if previewFramedOutput {
                        cropSession.cancel()
                        precisionMode = nil
                        foldCutAxis = nil
                    }
                }
            }
        }
    }

    var canvasTransformAndPrecisionControls: some View {
        HStack(spacing: 2) {
            JadeIconButton(
                icon: .crop,
                title: localize("capture.transform.crop"),
                selected: cropSession.isActive,
                size: 28,
                standAlone: false
            ) {
                withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion)) {
                    if cropSession.isActive {
                        cropSession.cancel()
                    } else {
                        previewFramedOutput = false
                        precisionMode = nil
                        foldCutAxis = nil
                        activeTool = nil
                        selectedAnnotationID = nil
                        cropSession.begin()
                    }
                }
            }
            .jadeHoverTrigger()
            JadeIconButton(icon: .rotateClockwise, title: localize("capture.transform.rotate90"), size: 28, standAlone: false) {
                cropSession.cancel()
                workingDocument.rotateClockwise90()
            }
            JadeIconButton(icon: .flipHorizontal, title: localize("capture.transform.flipH"), selected: workingDocument.transform.flipHorizontal, size: 28, standAlone: false) {
                cropSession.cancel()
                workingDocument.toggleFlipHorizontal()
            }
            JadeIconButton(icon: .flipVertical, title: localize("capture.transform.flipV"), selected: workingDocument.transform.flipVertical, size: 28, standAlone: false) {
                cropSession.cancel()
                workingDocument.toggleFlipVertical()
            }
            JadeIconButton(icon: .foldCutHorizontal, title: localize("capture.transform.foldHorizontal"), selected: foldCutAxis == .horizontal, size: 28, standAlone: false) {
                cropSession.cancel()
                previewFramedOutput = false
                precisionMode = nil
                foldCutAxis = (foldCutAxis == .horizontal) ? nil : .horizontal
                if foldCutAxis != nil { activeTool = nil }
            }
            JadeIconButton(icon: .foldCutVertical, title: localize("capture.transform.foldVertical"), selected: foldCutAxis == .vertical, size: 28, standAlone: false) {
                cropSession.cancel()
                previewFramedOutput = false
                precisionMode = nil
                foldCutAxis = (foldCutAxis == .vertical) ? nil : .vertical
                if foldCutAxis != nil { activeTool = nil }
            }
            JadeIconButton(
                icon: .eyedropper,
                title: localize("capture.instrument.eyedropper"),
                selected: precisionMode == .eyedropper,
                size: 28,
                standAlone: false
            ) {
                cropSession.cancel()
                previewFramedOutput = false
                foldCutAxis = nil
                activeTool = nil
                precisionMode = (precisionMode == .eyedropper) ? nil : .eyedropper
            }
            JadeIconButton(
                icon: .pixelRuler,
                title: localize("capture.instrument.pixelRuler"),
                selected: precisionMode == .pixelRuler,
                size: 28,
                standAlone: false
            ) {
                cropSession.cancel()
                previewFramedOutput = false
                foldCutAxis = nil
                activeTool = nil
                precisionMode = (precisionMode == .pixelRuler) ? nil : .pixelRuler
            }
            if !workingDocument.transform.isIdentity {
                JadeIconButton(icon: .resetTransform, title: localize("capture.transform.reset"), size: 28, standAlone: false) {
                    cropSession.cancel()
                    workingDocument.resetTransforms()
                }
            }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 3)
        .jadeSurface(.inset, radius: 13)
    }

    @ViewBuilder
    var canvasExportControls: some View {
        if let asset = selectedCapture, !deskStore.mistEnabled, !isRecording(asset) {
            HStack(spacing: 6) {
                if hasUnsavedChanges {
                    JadeIconButton(
                        icon: .save,
                        title: localize("capture.studio.saveEdits"),
                        selected: true,
                        size: 32,
                        shortcut: "⌘S"
                    ) {
                        savePendingEdits(for: asset)
                    }
                    .disabled(isSavingProject)
                    .keyboardShortcut("s", modifiers: .command)
                }

                JadeIconButton(
                    icon: .export,
                    title: localize("capture.action.save"),
                    size: 32
                ) {
                    exportCurrentCapture(for: asset)
                }
            }
        }
    }

    var canvasTopBar: some View {
        CaptureStudioTopBar(
            showsTransforms: selectedCapture != nil && !isSelectedCaptureRecording && !deskStore.mistEnabled,
            zoom: {
                if !isSelectedCaptureRecording { canvasZoomControls }
            },
            transforms: { canvasTransformAndPrecisionControls },
            export: { canvasExportControls }
        )
    }

    var bottomAnnotationDock: some View {
        CaptureStudioAnnotationDock(
            activeTool: activeTool,
            selectsTool: !cropSession.isActive && precisionMode == nil && foldCutAxis == nil,
            localize: localize,
            onSelectTool: { tool in
                cropSession.cancel()
                previewFramedOutput = false
                precisionMode = nil
                foldCutAxis = nil
                if tool != nil {
                    selectedAnnotationID = nil
                }
                activeTool = tool
            }
        ) {
            if showsBottomStyleBar {
                CaptureStudioStyleStrip(
                    workingDocument: $workingDocument,
                    cropSession: $cropSession,
                    selectedAnnotationID: selectedAnnotationID,
                    activeTool: activeTool,
                    activeColorHex: $activeColorHex,
                    activeLineWidthScale: $activeLineWidthScale,
                    activeArrowStyle: $activeArrowStyle,
                    activeFillStyle: $activeFillStyle,
                    activeHandDrawn: $activeHandDrawn,
                    activeRedactBrushShape: $activeRedactBrushShape,
                    baseImage: loadedProject?.originalImage,
                    localize: localize,
                    deleteSelectedAnnotation: deleteSelectedAnnotation
                )
            }
        }
    }

    @JadeMenuBuilder
    func captureContextMenuEntries(for asset: WeaveAsset) -> [JadeMenuEntry] {
        JadeMenuEntry.item(localize("capture.action.copy"), icon: .copy) {
            copyCapture(asset)
        }
        JadeMenuEntry.item(localize("capture.action.collect"), icon: .saveToDesk) {
            collectCaptureToDesk(asset)
        }
        if isRecording(asset) {
            JadeMenuEntry.item(localize("desk.action.preview"), icon: .play) {
                openRecordingPreview(asset)
            }
        } else {
            JadeMenuEntry.item(localize("capture.action.save"), icon: .export) {
                exportCurrentCapture(for: asset)
            }
            JadeMenuEntry.item(localize("capture.action.pin"), icon: .pinOnScreen) {
                commitThenRun(for: asset) { onPinAsset($0) }
            }
            JadeMenuEntry.item(localize("capture.action.ocr"), icon: .ocr) {
                commitThenRun(for: asset) { onExtractText($0) }
            }
        }
        if let onSendToFlow {
            let matchingFlows = deskStore.mistEnabled ? [] : (matchingFlowsForAsset?(asset) ?? [])
            if !matchingFlows.isEmpty, let onRunFlowForAsset {
                JadeMenuEntry.submenu(
                    localize("desk.batch.sendToFlow"),
                    icon: .flow,
                    items: matchingFlows.prefix(6).map { flow in
                        JadeMenuEntry.item(
                            flow.name,
                            id: "capture.flow.run.\(flow.id.uuidString)",
                            icon: JadeIconName.resolve(flow.iconName, fallback: .flow)
                        ) {
                            commitThenRun(for: asset) { onRunFlowForAsset(flow.id, $0) }
                        }
                    } + [
                        JadeMenuEntry.divider(id: "capture.flow.div.\(asset.id)"),
                        JadeMenuEntry.item(
                            localize("flow.action.openInStudio"),
                            id: "capture.flow.open.\(asset.id)",
                            icon: .openExternal
                        ) {
                            commitThenRun(for: asset) { onSendToFlow($0) }
                        }
                    ]
                )
            } else {
                JadeMenuEntry.item(localize("desk.batch.sendToFlow"), icon: .flow) {
                    commitThenRun(for: asset) { onSendToFlow($0) }
                }
            }
        }
        if hasAnyEdits, loadedProject?.assetID == asset.id {
            JadeMenuEntry.item(localize("capture.studio.revertOriginal"), icon: .revertOriginal) {
                revertToOriginal(for: asset)
            }
        }
        JadeMenuEntry.divider(id: "capture.ctx.\(asset.id)")
        JadeMenuEntry.item(localize("component.asset.removeReference"), icon: .trash, role: .destructive) {
            pendingRemovalIDs = [asset.id]
        }
    }
}

private struct CaptureHistoryRailTile: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    let title: String
    let sourceName: String
    let sourceIcon: NSImage?
    let timeLabel: String
    let thumbnail: NSImage?
    let mistEnabled: Bool
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 5) {
                Group {
                    if let thumb = thumbnail, !mistEnabled {
                        Color.clear
                            .overlay {
                                Image(nsImage: thumb)
                                    .resizable()
                                    .scaledToFill()
                                    .allowsHitTesting(false)
                            }
                    } else {
                        ZStack {
                            JadePalette.recessedWell
                            JadeIcon(name: mistEnabled ? .mistVeil : .image, size: 22, style: .relief)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 86)
                .clipShape(.rect(cornerRadius: 8))
                .overlay(alignment: .topTrailing) {
                    if isSelected {
                        JadeCheckBadge(selected: true, size: 19)
                            .padding(5)
                            .allowsHitTesting(false)
                            .transition(JadeMotion.scaleRevealTransition(reduceMotion: reduceMotion, scale: 0.72))
                    }
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(
                            isSelected ? JadePalette.gemMid.opacity(0.85) : .white.opacity(0.65),
                            lineWidth: isSelected ? 1.5 : 0.8
                        )
                        .allowsHitTesting(false)
                }

                HStack(spacing: 4) {
                    if let sourceIcon, !mistEnabled {
                        Image(nsImage: sourceIcon)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 12, height: 12)
                            .clipShape(.rect(cornerRadius: 2.5))
                    }
                    Text(sourceName)
                        .font(JadeTypography.micro)
                        .foregroundStyle(isSelected ? JadePalette.ink : JadePalette.secondaryInk)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 3)
                    Text(timeLabel)
                        .font(JadeTypography.micro.monospacedDigit())
                        .foregroundStyle(JadePalette.muted)
                        .lineLimit(1)
                }
                .padding(.horizontal, 1)
            }
            .padding(6)
            .jadeSurface(.card, radius: 13, selected: isSelected)
            .overlay {
                if isHovered && !isSelected {
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .strokeBorder(JadePalette.gemMid.opacity(0.45), lineWidth: 1.1)
                        .allowsHitTesting(false)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
            .scaleEffect(isHovered && !reduceMotion ? 1.015 : 1.0)
        }
        .buttonStyle(JadePressableStyle(scale: 0.98))
        .onHover { isHovered = $0 }
        .animation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion), value: isHovered)
        .animation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion), value: isSelected)
        .accessibilityLabel("\(title) · \(sourceName)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
