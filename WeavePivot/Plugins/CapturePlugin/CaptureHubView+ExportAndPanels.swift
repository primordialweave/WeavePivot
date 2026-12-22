import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveDesignSystem
import WeaveMediaUI

extension CaptureHubView {
    // MARK: - Trailing Inspector (`26.4%`)

    var inspectorColumn: some View {
        VStack(alignment: .leading, spacing: 10) {
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 11) {
                    HStack(spacing: 8) {
                        JadeGlyph(.capture, size: 36)
                        Text(localize("capture.sidebar.title"))
                            .font(.system(size: 18, weight: .semibold))
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }

                    if let asset = selectedCapture {
                        let mist = deskStore.mistEnabled
                        let sourceInfo = SourceAppMetadataResolver.shared.resolve(
                            bundleID: asset.sourceBundleID,
                            fallbackName: localize("desk.preview.managedCopy")
                        )
                        let dimensionLabel: String = {
                            if mist { return MistShieldMask.fixedPlaceholder }
                            if isRecording(asset), case .managedBlob(_, let ext) = asset.payloadLocation {
                                return ext.uppercased()
                            }
                            if let project = loadedProject, project.assetID == asset.id {
                                return "\(project.originalImage.width) × \(project.originalImage.height) · \(project.currentFormat.displayName)"
                            }
                            return localize("clipboard.filter.image")
                        }()

                        JadeSectionHeader(localize("detail.section.info"), showsRule: true)

                        VStack(spacing: 0) {
                            JadeDetailRow(
                                title: localize("detail.field.name"),
                                value: mist ? MistShieldMask.fixedPlaceholder : asset.preferredDisplayTitle,
                                jadeIcon: .document
                            )
                            JadeDetailRow(
                                title: localize("detail.field.type"),
                                value: dimensionLabel,
                                jadeIcon: .image
                            )
                            JadeDetailRow(
                                title: localize("detail.field.size"),
                                value: mist ? MistShieldMask.fixedPlaceholder : WeaveAssetFormatting.formattedByteCount(asset.byteCount),
                                jadeIcon: .fileSize
                            )
                            JadeDetailRow(
                                title: localize("detail.field.source"),
                                value: mist ? MistShieldMask.fixedPlaceholder : sourceInfo.displayName,
                                jadeIcon: .sourceApp,
                                valueImage: mist ? nil : sourceInfo.icon
                            )
                            JadeDetailRow(
                                title: localize("detail.field.time"),
                                value: WeaveAssetFormatting.relativeTimeLabel(for: asset.updatedAt, localize: localize),
                                jadeIcon: .clock
                            )
                        }
                        .id(asset.id)
                        .transition(JadeStageChoreography.inspectorSwapTransition(reduceMotion: reduceMotion))
                        .animation(
                            JadeMotion.resolve(JadeMotion.interactive, reduceMotion: reduceMotion),
                            value: asset.id
                        )

                        if !mist && !isRecording(asset) && !workingDocument.isEmpty {
                            HStack(spacing: 6) {
                                JadeTagPill(
                                    title: String(format: localize("capture.studio.layerCount"), workingDocument.items.count),
                                    material: hasUnsavedChanges ? .amberHoney : .celadonJade
                                )
                                if hasUnsavedChanges {
                                    JadeTagPill(title: localize("capture.studio.unsavedBadge"), material: .amberHoney)
                                }
                            }
                        }

                        if !mist {
                            if let project = loadedProject, project.assetID == asset.id {
                                if sampledForeground != nil || activeRulerMeasurement != nil {
                                    precisionInstrumentReadoutCard
                                }
                                smartRedactDisclosure(for: project.originalImage)
                                galleryFrameDisclosure
                                visionIntelligenceDisclosure(for: asset, image: project.originalImage)
                                composeAndRecordDisclosure(for: asset, originalImage: project.originalImage)
                            } else {
                                composeAndRecordDisclosure(for: asset, originalImage: nil)
                            }
                        }
                    } else {
                        VStack(spacing: 8) {
                            JadeIcon(name: .image, size: 34, style: .relief)
                            Text(localize("capture.empty.title"))
                                .font(JadeTypography.label)
                                .foregroundStyle(JadePalette.muted)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity, minHeight: 220)
                    }
                }
            }
            .scrollIndicators(.hidden)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            if let asset = selectedCapture {
                let mist = deskStore.mistEnabled
                let copied = copiedAssetID == asset.id
                let inDesk = asset.scopes.contains(.deskResident)
                // Unified circular icon-only carved jade inspector action dock (matches Clipboard & Desk)
                JadeInspectorActionDock {
                    if !mist {
                        JadeCaptionAction(
                            icon: copied ? .check : .copy,
                            title: localize(copied ? "clipboard.copied" : "capture.action.copy"),
                            height: 36,
                            selected: copied,
                            showsTitle: false,
                            circular: true
                        ) {
                            copyCapture(asset)
                        }

                        JadeCaptionAction(
                            icon: .saveToDesk,
                            title: localize(inDesk ? "island.result.collected" : "capture.action.collect"),
                            height: 36,
                            selected: inDesk,
                            showsTitle: false,
                            circular: true
                        ) {
                            collectCaptureToDesk(asset)
                        }

                        if !isRecording(asset) {
                            JadeCaptionAction(
                                icon: .pinOnScreen,
                                title: localize("capture.action.pin"),
                                height: 36,
                                showsTitle: false,
                                circular: true
                            ) {
                                commitThenRun(for: asset) { updated in onPinAsset(updated) }
                            }

                            JadeCaptionAction(
                                icon: .ocr,
                                title: localize("capture.action.ocr"),
                                height: 36,
                                showsTitle: false,
                                circular: true
                            ) {
                                commitThenRun(for: asset) { updated in onExtractText(updated) }
                            }
                        }

                        if let onSendToFlow {
                            JadeCaptionAction(
                                icon: .flow,
                                title: localize("desk.batch.sendToFlow"),
                                height: 36,
                                showsTitle: false,
                                circular: true
                            ) {
                                commitThenRun(for: asset) { updated in onSendToFlow(updated) }
                            }
                        }
                    }

                    JadeCaptionAction(
                        icon: .trash,
                        title: localize("component.asset.removeReference"),
                        height: 36,
                        showsTitle: false,
                        circular: true
                    ) {
                        pendingRemovalIDs = [asset.id]
                    }
                }
            }
        }
        .padding(13)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .background {
            Color.clear.jadeSurface(.shell, radius: 21)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .animation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion), value: selectedCapture?.id)
    }

    var precisionInstrumentReadoutCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let fg = sampledForeground {
                let hex = AssetContextDetector.hexColorString(for: fg)
                let oklch = AssetContextDetector.oklchColorString(for: fg)
                HStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(Color(.sRGB, red: Double(fg.red) / 255, green: Double(fg.green) / 255, blue: Double(fg.blue) / 255))
                        .frame(width: 18, height: 18)
                        .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(.white.opacity(0.6), lineWidth: 1))
                    Text(hex)
                        .font(JadeTypography.code)
                    Spacer(minLength: 0)
                    JadePill("HEX", emphasis: .soft, height: 22, horizontalPadding: 7) {
                        CaptureCoordinator.defaultTextPasteboardWrite(hex)
                        JadeToastPresenter.shared.show(hex, tone: .success)
                    }
                    JadePill("OKLCH", emphasis: .soft, height: 22, horizontalPadding: 7) {
                        CaptureCoordinator.defaultTextPasteboardWrite(oklch)
                        JadeToastPresenter.shared.show(oklch, tone: .success)
                    }
                }
                Text(oklch)
                    .font(JadeTypography.caption)
                    .foregroundStyle(JadePalette.secondaryInk)
                    .lineLimit(1)

                if let bg = sampledBackground {
                    let report = CaptureContrastAnalyzer.analyze(foreground: fg, background: bg)
                    HStack(spacing: 6) {
                        JadeTagPill(
                            title: report.wcagSummary,
                            material: report.wcagGrade == .fail ? .cinnabarRed : .imperialEmerald,
                            emphasis: .soft
                        )
                        JadeTagPill(
                            title: report.apcaSummary,
                            material: report.passesAPCABodyText ? .celadonJade : .amberHoney,
                            emphasis: .soft
                        )
                    }
                }
            }

            if let ruler = activeRulerMeasurement {
                HStack(spacing: 6) {
                    JadeTagPill(title: ruler.label, icon: .pixelRuler, material: .cinnabarRed, emphasis: .soft)
                    Spacer(minLength: 0)
                    JadePill(localize("capture.instrument.stampRuler"), emphasis: .soft, height: 24, horizontalPadding: 8) {
                        stampRulerIntoAnnotations(ruler)
                    }
                }
            }
        }
        .padding(9)
        .jadeSurface(.inset, radius: 13)
    }

    func smartRedactDisclosure(for originalImage: CGImage) -> some View {
        JadeFoundationDisclosure(
            title: localize("capture.redact.sectionTitle"),
            icon: .textRedact,
            expanded: $redactSectionExpanded,
            expandedLabel: localize("gallery.base.expanded"),
            collapsedLabel: localize("gallery.base.collapsed")
        ) {
            VStack(alignment: .leading, spacing: 8) {
                JadePill(
                    localize(isScanningRedact ? "capture.redact.scanning" : "capture.redact.scanAction"),
                    icon: .search,
                    selected: redactCandidates.isEmpty,
                    height: 30,
                    fullWidth: true
                ) {
                    runSmartRedactScan(on: originalImage)
                }
                .disabled(isScanningRedact)

                JadeUniformGridLayout(.fixed(2), columnSpacing: 4, rowSpacing: 4) {
                    ForEach(CaptureRedactionStyle.allCases, id: \.self) { style in
                        JadePill(
                            redactStyleLabel(style),
                            selected: selectedRedactStyle == style,
                            height: 26,
                            horizontalPadding: 6,
                            fullWidth: true
                        ) {
                            selectedRedactStyle = style
                        }
                    }
                }

                if !redactCandidates.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(redactCandidates.indices, id: \.self) { idx in
                            Toggle(isOn: $redactCandidates[idx].isEnabled) {
                                Text(redactCandidates[idx].label)
                                    .font(JadeTypography.caption)
                                    .lineLimit(1)
                            }
                            .toggleStyle(.jadeCheckbox)
                        }
                    }

                    JadePill(
                        localize("capture.redact.applyAll"),
                        icon: .textRedact,
                        emphasis: .prominent,
                        height: 30,
                        fullWidth: true
                    ) {
                        let applied = CaptureSmartRedactEngine.applyCandidates(
                            redactCandidates,
                            style: selectedRedactStyle,
                            to: &workingDocument
                        )
                        if applied > 0 {
                            redactCandidates.removeAll()
                            JadeToastPresenter.shared.show(localize("capture.redact.appliedToast"), tone: .success)
                        }
                    }
                }
            }
        }
    }

    var galleryFrameDisclosure: some View {
        JadeFoundationDisclosure(
            title: localize("capture.frame.sectionTitle"),
            icon: .galleryFrame,
            expanded: $frameSectionExpanded,
            expandedLabel: localize("gallery.base.expanded"),
            collapsedLabel: localize("gallery.base.collapsed")
        ) {
            VStack(alignment: .leading, spacing: 8) {
                Toggle(isOn: Binding(
                    get: { frameDraftConfig.isEnabled },
                    set: { enabled in
                        frameDraftConfig.isEnabled = enabled
                        workingDocument.setGalleryFrame(enabled ? frameDraftConfig : nil)
                        previewFramedOutput = enabled
                    }
                )) {
                    Text(localize("capture.frame.enableToggle"))
                        .font(JadeTypography.captionMedium)
                }
                .toggleStyle(.jadeSwitch)

                if frameDraftConfig.isEnabled {
                    JadeUniformGridLayout(.fixed(2), columnSpacing: 4, rowSpacing: 4) {
                        ForEach(CaptureFrameBackdrop.allCases) { backdrop in
                            JadePill(
                                localize(backdrop.localizationKey),
                                selected: frameDraftConfig.backdrop == backdrop,
                                height: 25,
                                horizontalPadding: 6,
                                fullWidth: true
                            ) {
                                frameDraftConfig.backdrop = backdrop
                                workingDocument.setGalleryFrame(frameDraftConfig)
                                previewFramedOutput = true
                            }
                        }
                    }

                    JadeUniformGridLayout(.fixed(3), columnSpacing: 4, rowSpacing: 4) {
                        ForEach(CaptureFrameAspectPreset.allCases) { preset in
                            JadePill(
                                preset.badgeLabel,
                                selected: frameDraftConfig.aspectPreset == preset,
                                height: 24,
                                horizontalPadding: 5,
                                fullWidth: true
                            ) {
                                frameDraftConfig.aspectPreset = preset
                                workingDocument.setGalleryFrame(frameDraftConfig)
                                previewFramedOutput = true
                            }
                        }
                    }

                    HStack(spacing: 4) {
                        ForEach(CaptureFrameWindowChrome.allCases, id: \.self) { chrome in
                            JadePill(
                                chromeLabel(chrome),
                                selected: frameDraftConfig.windowChrome == chrome,
                                height: 24,
                                horizontalPadding: 6,
                                fullWidth: true
                            ) {
                                frameDraftConfig.windowChrome = chrome
                                workingDocument.setGalleryFrame(frameDraftConfig)
                                previewFramedOutput = true
                            }
                        }
                    }

                    Toggle(isOn: Binding(
                        get: { frameDraftConfig.autoBalancePadding },
                        set: { val in
                            frameDraftConfig.autoBalancePadding = val
                            workingDocument.setGalleryFrame(frameDraftConfig)
                        }
                    )) {
                        Text(localize("capture.frame.autoBalance"))
                            .font(JadeTypography.caption)
                    }
                    .toggleStyle(.jadeCheckbox)

                    Toggle(isOn: Binding(
                        get: { frameDraftConfig.showsVermilionSeal },
                        set: { val in
                            frameDraftConfig.showsVermilionSeal = val
                            workingDocument.setGalleryFrame(frameDraftConfig)
                        }
                    )) {
                        Text(localize("capture.frame.vermilionSeal"))
                            .font(JadeTypography.caption)
                    }
                    .toggleStyle(.jadeCheckbox)
                }
            }
        }
    }

    func visionIntelligenceDisclosure(for asset: WeaveAsset, image: CGImage) -> some View {
        JadeFoundationDisclosure(
            title: localize("capture.vision.sectionTitle"),
            icon: .ocr,
            expanded: $intelligenceSectionExpanded,
            expandedLabel: localize("gallery.base.expanded"),
            collapsedLabel: localize("gallery.base.collapsed")
        ) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    JadePill(
                        localize(isAnalyzingVision ? "capture.vision.analyzing" : "capture.vision.analyzeAction"),
                        icon: .ocr,
                        emphasis: .soft,
                        height: 28,
                        fullWidth: true
                    ) {
                        runVisionAnalysis(on: image)
                    }
                    .disabled(isAnalyzingVision)

                    JadePill(
                        localize(isExtractingForeground ? "capture.vision.cuttingOut" : "capture.vision.cutoutAction"),
                        icon: .subjectCutout,
                        emphasis: .soft,
                        height: 28,
                        fullWidth: true
                    ) {
                        runForegroundCutout(from: image, sourceBundleID: asset.sourceBundleID)
                    }
                    .disabled(isExtractingForeground)
                }

                HStack(spacing: 5) {
                    JadePill(
                        localize(
                            isTranslatingInPlace
                                ? "capture.vision.translating"
                                : (showsInPlaceTranslationOverlay ? "capture.vision.inPlace.showOriginal" : "capture.vision.inPlaceTranslate")
                        ),
                        icon: .translateText,
                        emphasis: showsInPlaceTranslationOverlay ? .prominent : .soft,
                        height: 28,
                        fullWidth: true
                    ) {
                        runInPlaceImageTranslation(for: image)
                    }
                    .disabled(isTranslatingInPlace)

                    JadeTranslationEngineMenu(
                        selection: $selectedTranslationEngineID,
                        height: 28,
                        iconOnly: true,
                        localize: localize
                    ) { picked in
                        retranslateActiveCapture(using: picked)
                    }
                }

                if visionResult == nil, let outcome = offlineTranslationOutcome {
                    offlineTranslationOutcomeCard(outcome, sourceText: outcome.translatedText ?? "")
                }

                if let result = visionResult {
                    if !result.cleanedFullText.isEmpty {
                        HStack(spacing: 5) {
                            JadePill(localize("capture.vision.copyCleaned"), icon: .copy, emphasis: .regular, height: 26, fullWidth: true) {
                                CaptureCoordinator.defaultTextPasteboardWrite(result.cleanedFullText)
                                JadeToastPresenter.shared.show(localize("clipboard.copied"), tone: .success)
                            }
                            JadePill(
                                localize(isTranslatingOffline ? "capture.vision.translating" : "capture.vision.translate"),
                                icon: .translateText,
                                emphasis: .soft,
                                height: 26,
                                fullWidth: true
                            ) {
                                runOfflineTranslation(for: result.cleanedFullText)
                            }
                            .disabled(isTranslatingOffline)
                        }

                        if let outcome = offlineTranslationOutcome {
                            offlineTranslationOutcomeCard(outcome, sourceText: result.cleanedFullText)
                        }
                    }

                    if let tsv = result.tableTSV {
                        JadePill(localize("capture.vision.copyTable"), icon: .fileSpreadsheet, emphasis: .soft, height: 26, fullWidth: true) {
                            CaptureCoordinator.defaultTextPasteboardWrite(tsv)
                            JadeToastPresenter.shared.show(localize("capture.vision.tableCopied"), tone: .success)
                        }
                    }

                    ForEach(result.barcodes) { barcode in
                        JadePill(barcode.payload, icon: .qrCode, emphasis: .regular, height: 26, fullWidth: true) {
                            if case .webURL(let url) = barcode.actionKind {
                                NSWorkspace.shared.open(url)
                            } else {
                                CaptureCoordinator.defaultTextPasteboardWrite(barcode.payload)
                                JadeToastPresenter.shared.show(localize("clipboard.copied"), tone: .success)
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Phase 3 Multi-Image Compose, Diff Curtain & Quick Record (`CAP-P3-01`, `CAP-P3-04`)

    func composeAndRecordDisclosure(for asset: WeaveAsset, originalImage: CGImage?) -> some View {
        JadeFoundationDisclosure(
            title: localize("capture.phase3.sectionTitle"),
            icon: .overlayLayers,
            expanded: $composeRecordSectionExpanded,
            expandedLabel: localize("gallery.base.expanded"),
            collapsedLabel: localize("gallery.base.collapsed")
        ) {
            VStack(alignment: .leading, spacing: 8) {
                if let originalImage {
                    HStack(spacing: 5) {
                        JadePill(
                            localize("capture.compose.pasteLayer"),
                            icon: .clipboard,
                            emphasis: .soft,
                            height: 28,
                            horizontalPadding: 8,
                            fullWidth: true
                        ) {
                            appendImageFromPasteboard()
                        }
                        JadePill(
                            localize("capture.compose.addFile"),
                            icon: .folderOpen,
                            emphasis: .regular,
                            height: 28,
                            horizontalPadding: 8,
                            fullWidth: true
                        ) {
                            appendImageFromFilePicker()
                        }
                    }

                    if !workingDocument.compositeImages.isEmpty {
                        JadeTagPill(
                            title: String(format: localize("capture.compose.layerCount"), workingDocument.compositeImages.count),
                            material: .celadonJade,
                            emphasis: .soft
                        )
                    }

                    JadeDivider()

                    HStack(spacing: 5) {
                        JadePill(
                            localize("capture.diff.openPin"),
                            icon: .layoutSplit,
                            emphasis: .soft,
                            height: 28,
                            horizontalPadding: 8,
                            fullWidth: true
                        ) {
                            let afterImage = workingDocument.render(onto: originalImage) ?? originalImage
                            onPinDiffComparison?(originalImage, afterImage)
                        }
                        JadePill(
                            localize("capture.diff.exportGIF"),
                            icon: .export,
                            emphasis: .regular,
                            height: 28,
                            horizontalPadding: 8,
                            fullWidth: true
                        ) {
                            guard !isExportingDiffGIF, let onExportDiffGIF else { return }
                            isExportingDiffGIF = true
                            let afterImage = workingDocument.render(onto: originalImage) ?? originalImage
                            Task { @MainActor in
                                let saved = await onExportDiffGIF(originalImage, afterImage, .curtainWipe)
                                isExportingDiffGIF = false
                                if saved != nil {
                                    JadeToastPresenter.shared.show(localize("capture.diff.exportedToast"), tone: .success)
                                }
                            }
                        }
                        .disabled(isExportingDiffGIF)
                    }

                    JadeDivider()
                }

                HStack(spacing: 6) {
                    JadeSegmentedControl(
                        titles: ["MP4", "GIF"],
                        selection: Binding(
                            get: { recordingFormatDraft == .mp4 ? 0 : 1 },
                            set: { recordingFormatDraft = $0 == 0 ? .mp4 : .gif }
                        ),
                        style: .gem,
                        height: 26,
                        fontSize: 12
                    )
                    .frame(width: 112)

                    Spacer(minLength: 0)

                    JadePill(
                        localize("capture.record.startShort"),
                        icon: .screenRecord,
                        emphasis: .prominent,
                        height: 26,
                        horizontalPadding: 9
                    ) {
                        onStartQuickRecording(recordingOptions)
                    }
                    .jadeTooltip(localize("capture.record.startShort"), icon: .screenRecord, shortcut: quickRecordingShortcut)
                }

                if recordingFormatDraft == .mp4 {
                    Toggle(localize("capture.record.systemAudio"), isOn: $recordingAudioDraft)
                        .toggleStyle(.jadeCheckbox)
                        .font(JadeTypography.caption)
                }

                Toggle(localize("capture.record.keystrokes"), isOn: $recordingKeystrokesDraft)
                    .toggleStyle(.jadeCheckbox)
                    .font(JadeTypography.caption)

                if let recording = lastRecordingResult,
                   recording.format == .gif || onTrimRecordingVideo == nil,
                   let onTrimLastRecording {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("\(recording.format.displayLabel) · \(String(format: "%.1fs", recording.durationSeconds))")
                            .font(JadeTypography.caption.monospacedDigit())
                            .foregroundStyle(JadePalette.secondaryInk)
                        JadeSlider(
                            label: localize("capture.record.trimStart"),
                            value: Binding(
                                get: { trimStartFraction * 100.0 },
                                set: { trimStartFraction = min($0 / 100.0, trimEndFraction - 0.05) }
                            ),
                            range: 0...90,
                            step: 5,
                            display: "\(Int((trimStartFraction * 100).rounded()))%",
                            readoutWidth: 42
                        )
                        JadeSlider(
                            label: localize("capture.record.trimEnd"),
                            value: Binding(
                                get: { trimEndFraction * 100.0 },
                                set: { trimEndFraction = max($0 / 100.0, trimStartFraction + 0.05) }
                            ),
                            range: 10...100,
                            step: 5,
                            display: "\(Int((trimEndFraction * 100).rounded()))%",
                            readoutWidth: 42
                        )
                        JadePill(
                            localize("capture.record.trimSave"),
                            icon: .videoTrim,
                            emphasis: .soft,
                            height: 28,
                            fullWidth: true
                        ) {
                            guard !isTrimmingRecording else { return }
                            isTrimmingRecording = true
                            let range = CaptureRecordingTrimRange(startFraction: trimStartFraction, endFraction: trimEndFraction)
                            Task { @MainActor in
                                let saved = await onTrimLastRecording(range)
                                isTrimmingRecording = false
                                if saved != nil {
                                    trimStartFraction = 0.0
                                    trimEndFraction = 1.0
                                    JadeToastPresenter.shared.show(localize("capture.record.trimmedToast"), tone: .success)
                                }
                            }
                        }
                        .disabled(isTrimmingRecording)
                    }
                    .padding(8)
                    .jadeSurface(.inset, radius: 11)
                }
            }
        }
    }

    func appendImageFromPasteboard() {
        guard let nsImage = NSImage(pasteboard: .general),
              let cgImage = nsImage.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let layer = CaptureCompositeImageLayer.make(from: cgImage) else {
            JadeToastPresenter.shared.show(localize("capture.compose.noClipboardImage"), tone: .info)
            return
        }
        workingDocument.appendCompositeImage(layer)
        selectedAnnotationID = layer.id
    }

    func appendImageFromFilePicker() {
        Task { @MainActor in
            guard let url = await JadeFileDialog.open(types: [.image]).first else { return }
            let layer: CaptureCompositeImageLayer? = await Task.detached(priority: .userInitiated) {
                guard let data = try? Data(contentsOf: url),
                      let src = CGImageSourceCreateWithData(data as CFData, nil),
                      let cgImage = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
                    return nil
                }
                return CaptureCompositeImageLayer.make(from: cgImage)
            }.value
            guard let layer else { return }
            workingDocument.appendCompositeImage(layer)
            selectedAnnotationID = layer.id
        }
    }

    func savePendingEdits(for asset: WeaveAsset) {
        guard let project = loadedProject,
              project.assetID == asset.id,
              let onSaveProject else {
            return
        }
        if cropSession.isActive {
            if cropSession.canApply {
                _ = cropSession.confirm(applyingTo: &workingDocument)
            } else {
                cropSession.cancel()
            }
        }
        isSavingProject = true
        let docSnapshot = workingDocument
        Task { @MainActor in
            let updated = await onSaveProject(asset, project.originalImage, docSnapshot)
            isSavingProject = false
            guard loadedProject?.assetID == asset.id else { return }
            if updated != nil {
                savedDocument = docSnapshot
                loadedProject = CaptureLoadedProject(
                    assetID: project.assetID,
                    originalImage: project.originalImage,
                    document: docSnapshot,
                    hasSavedEdits: !docSnapshot.isEmpty,
                    currentFormat: project.currentFormat
                )
                JadeToastPresenter.shared.show(localize("capture.studio.savedToast"), tone: .success)
            } else {
                JadeToastPresenter.shared.show(localize("desk.task.status.failed"), tone: .error)
            }
        }
    }

    func revertToOriginal(for asset: WeaveAsset) {
        guard let project = loadedProject, project.assetID == asset.id else { return }
        selectedAnnotationID = nil
        cropSession.cancel()
        foldCutAxis = nil
        activeRulerMeasurement = nil
        if let onRevertProject, project.hasSavedEdits {
            isSavingProject = true
            Task { @MainActor in
                let reverted = await onRevertProject(asset)
                isSavingProject = false
                guard loadedProject?.assetID == asset.id else { return }
                if reverted != nil {
                    let empty = CaptureAnnotationDocument()
                    workingDocument = empty
                    savedDocument = empty
                    frameDraftConfig = CaptureGalleryFrameConfig(isEnabled: false)
                    previewFramedOutput = false
                    loadedProject = CaptureLoadedProject(
                        assetID: project.assetID,
                        originalImage: project.originalImage,
                        document: empty,
                        hasSavedEdits: false,
                        currentFormat: project.currentFormat
                    )
                    JadeToastPresenter.shared.show(localize("capture.studio.revertedToast"), tone: .info)
                }
            }
        } else {
            workingDocument.clearAll()
            frameDraftConfig = CaptureGalleryFrameConfig(isEnabled: false)
            previewFramedOutput = false
            JadeToastPresenter.shared.show(localize("capture.studio.revertedToast"), tone: .info)
        }
    }

    func exportCurrentCapture(for asset: WeaveAsset) {
        guard !deskStore.mistEnabled, !isRecording(asset), let onExportProject else { return }
        if let project = loadedProject, project.assetID == asset.id {
            if cropSession.isActive {
                if cropSession.canApply {
                    _ = cropSession.confirm(applyingTo: &workingDocument)
                } else {
                    cropSession.cancel()
                }
            }
            let docSnapshot = workingDocument
            Task { @MainActor in
                guard !deskStore.mistEnabled else { return }
                if await onExportProject(asset, project.originalImage, docSnapshot) {
                    JadeToastPresenter.shared.show(localize("capture.studio.exportedToast"), tone: .success)
                }
            }
            return
        }
        guard let onLoadProject else { return }
        Task { @MainActor in
            guard !deskStore.mistEnabled, let loaded = await onLoadProject(asset), !deskStore.mistEnabled else { return }
            if await onExportProject(asset, loaded.originalImage, loaded.document) {
                JadeToastPresenter.shared.show(localize("capture.studio.exportedToast"), tone: .success)
            }
        }
    }

    func commitThenRun(
        for asset: WeaveAsset,
        action: @escaping @MainActor (WeaveAsset) -> Void
    ) {
        guard !deskStore.mistEnabled else { return }
        if hasUnsavedChanges,
           let project = loadedProject,
           project.assetID == asset.id,
           let onSaveProject {
            isSavingProject = true
            let docSnapshot = workingDocument
            Task { @MainActor in
                let updated = await onSaveProject(asset, project.originalImage, docSnapshot)
                isSavingProject = false
                guard let updated else {
                    JadeToastPresenter.shared.show(localize("desk.task.status.failed"), tone: .error)
                    return
                }
                if loadedProject?.assetID == asset.id {
                    savedDocument = docSnapshot
                    loadedProject = CaptureLoadedProject(
                        assetID: project.assetID,
                        originalImage: project.originalImage,
                        document: docSnapshot,
                        hasSavedEdits: !docSnapshot.isEmpty,
                        currentFormat: project.currentFormat
                    )
                }
                guard !deskStore.mistEnabled else { return }
                action(updated)
            }
        } else {
            action(asset)
        }
    }

    func copyCapture(_ asset: WeaveAsset) {
        guard !deskStore.mistEnabled else { return }
        commitThenRun(for: asset) { updated in
            Task { @MainActor in
                guard !deskStore.mistEnabled else { return }
                guard await deskStore.copyToPasteboard(updated) else { return }
                copiedAssetID = updated.id
                try? await Task.sleep(for: .seconds(0.9))
                if copiedAssetID == updated.id { copiedAssetID = nil }
            }
        }
    }

    func collectCaptureToDesk(_ asset: WeaveAsset) {
        guard !deskStore.mistEnabled else { return }
        commitThenRun(for: asset) { updated in
            Task { @MainActor in
                guard !deskStore.mistEnabled else { return }
                let promoted: WeaveAsset?
                if let onCollectToDesk {
                    promoted = await onCollectToDesk(updated)
                } else {
                    promoted = await deskStore.promoteCaptureToDesk(updated)
                }
                if promoted != nil {
                    JadeToastPresenter.shared.show(localize("island.result.collected"), tone: .success)
                }
            }
        }
    }
}
