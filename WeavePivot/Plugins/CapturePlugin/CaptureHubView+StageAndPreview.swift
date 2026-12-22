import AppKit
import SwiftUI
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveDesignSystem
import WeaveMediaUI

extension CaptureHubView {
    var canvasColumn: some View {
        VStack(spacing: 9) {
            canvasTopBar

            if permissionState == .denied || permissionState == .revoked {
                permissionNotice
            }

            if let asset = selectedCapture,
               !deskStore.mistEnabled,
               asset.isCaptureHistoryMP4,
               let onLoadRecordingVideo,
               let onTrimRecordingVideo {
                CaptureVideoEditor(
                    localize: localize,
                    loadURL: { await onLoadRecordingVideo(asset.id) },
                    onSave: { await onTrimRecordingVideo(asset.id, $0) },
                    onQuickLook: { openRecordingPreview(asset) }
                )
                .id(asset.id)
                .jadeWindowPortalAnchor(id: "captures.stage.\(asset.id.uuidString)", cornerRadius: 16)
                .jadeContextMenu { captureContextMenuEntries(for: asset) }
            } else {
                imageCanvas
                    .background {
                        if let asset = selectedCapture {
                            Color.clear
                                .jadeWindowPortalAnchor(id: "captures.stage.\(asset.id.uuidString)", cornerRadius: 16)
                                .allowsHitTesting(false)
                        }
                    }
                if !isSelectedCaptureRecording { bottomAnnotationDock }
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 9)
        .frame(maxHeight: .infinity)
        .background {
            Color.clear.jadeSurface(.shell, radius: 21)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    private var imageCanvas: some View {
        Group {
            ZStack {
                if let asset = selectedCapture {
                    if deskStore.mistEnabled {
                        VStack(spacing: 8) {
                            JadeIcon(name: .mistVeil, size: 38, style: .relief)
                            Text(MistShieldMask.fixedPlaceholder)
                                .font(JadeTypography.label)
                                .foregroundStyle(JadePalette.muted)
                        }
                    } else if isRecording(asset) {
                        recordingPreview(for: asset)
                    } else if let activeProject = (loadedProject?.assetID == asset.id ? loadedProject : nil),
                              let framedImage = framedPreview == nil ? nil : framedCanvasImage {
                        captureViewport(
                            image: framedImage,
                            contentToken: canvasContentToken(for: activeProject, framedImage: framedImage)
                        ) {
                            Image(decorative: framedImage, scale: 1)
                                .resizable()
                        }
                        .jadeContextMenu { captureContextMenuEntries(for: asset) }
                    } else if let viewportImage = resolvedCanvasDisplayImage(for: asset) {
                        let activeProject = (loadedProject?.assetID == asset.id) ? loadedProject : nil
                        let token: AssetViewportContentToken = activeProject.map {
                            canvasContentToken(for: $0, framedImage: nil)
                        } ?? AssetViewportContentToken(ObjectIdentifier(viewportImage))
                        captureViewport(
                            image: viewportImage,
                            contentToken: token
                        ) {
                            ZStack {
                                if let activeProject {
                                    annotationCanvas(for: activeProject)
                                } else {
                                    Image(decorative: viewportImage, scale: 1)
                                        .resizable()
                                        .onDrag { deskStore.dragItemProvider(for: asset) }
                                }
                                if showsInPlaceTranslationOverlay,
                                   !inPlaceTranslatedBlocks.isEmpty,
                                   !deskStore.mistEnabled {
                                    JadeImageTranslationOverlayView(
                                        blocks: inPlaceTranslatedBlocks
                                    ) { block in
                                        CaptureCoordinator.defaultTextPasteboardWrite(block.translatedText)
                                        JadeToastPresenter.shared.show(localize("plugin.translation.copied"), tone: .success)
                                    }
                                }
                            }
                        }
                        .jadeContextMenu { captureContextMenuEntries(for: asset) }
                    } else {
                        ZStack {
                            JadeSkeleton(height: 210, cornerRadius: 12)
                            JadeSpinner(size: 22, lineWidth: 2.2)
                        }
                        .padding(12)
                        .onAppear { deskStore.ensureThumbnail(for: asset) }
                    }
                } else {
                    VStack(spacing: 12) {
                        JadeIcon(name: .capture, size: 44, style: .relief)
                        Text(localize("capture.empty.title"))
                            .font(JadeTypography.sectionHeader)
                            .foregroundStyle(JadePalette.secondaryInk)
                        Text(localize("capture.empty.subtitle"))
                            .font(JadeTypography.caption)
                            .foregroundStyle(JadePalette.muted)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 320)
                        JadePill(localize("shortcut.action.captureRegion"), icon: .capture, emphasis: .prominent, height: 38) {
                            onStartCapture()
                        }
                    }
                    .padding(20)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .bottom) {
                VStack(spacing: 6) {
                    if !inPlaceTranslatedBlocks.isEmpty,
                       !previewFramedOutput,
                       !deskStore.mistEnabled {
                        inPlaceTranslationCanvasBar
                    }
                    if precisionMode != nil,
                       !previewFramedOutput,
                       !deskStore.mistEnabled,
                       sampledForeground != nil || activeRulerMeasurement != nil {
                        precisionCanvasReadoutBar
                    }
                    if selectedCapture != nil,
                       !deskStore.mistEnabled,
                       !isSelectedCaptureRecording {
                        CaptureFloatingStyleStripHost(
                            toolState: toolState,
                            workingDocument: $workingDocument,
                            cropSession: $cropSession,
                            selectedAnnotationID: selectedAnnotationID,
                            baseImage: loadedProject?.originalImage,
                            localize: localize,
                            deleteSelectedAnnotation: deleteSelectedAnnotation
                        )
                    }
                }
                .padding(.bottom, 10)
                .padding(.horizontal, 12)
            }
            .clipShape(.rect(cornerRadius: 18))
            .jadeSurface(.inset, radius: 18)
            .task(id: framedPreview) {
                guard let preview = framedPreview else {
                    framedCanvasImage = nil
                    return
                }
                let rendered = await Task.detached(priority: .userInitiated) {
                    preview.document.render(onto: preview.image)
                }.value
                guard !Task.isCancelled else { return }
                framedCanvasImage = rendered
            }
        }
    }

    private func resolvedCanvasDisplayImage(for asset: WeaveAsset) -> CGImage? {
        if let project = loadedProject, project.assetID == asset.id {
            return matchingTransformedImage(for: project) ?? project.originalImage
        }
        return deskStore.thumbnails[asset.id]?.cgImage(forProposedRect: nil, context: nil, hints: nil)
    }

    func recordingPreview(for asset: WeaveAsset) -> some View {
        Button {
            openRecordingPreview(asset)
        } label: {
            ZStack {
                if let poster = deskStore.thumbnails[asset.id] {
                    Image(nsImage: poster)
                        .resizable()
                        .scaledToFit()
                        .clipShape(.rect(cornerRadius: 12))
                }
                JadeGlyph(.play, size: 48)
            }
            .padding(18)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(JadePressableStyle(scale: 0.98))
        .jadeHoverTrigger()
        .jadeContextMenu { captureContextMenuEntries(for: asset) }
        .onAppear { deskStore.ensureThumbnail(for: asset) }
        .accessibilityLabel(localize("desk.action.preview"))
        .accessibilityIdentifier("capture.studio.recordingPreview")
    }

    func openRecordingPreview(_ asset: WeaveAsset) {
        guard !deskStore.mistEnabled else { return }
        Task { @MainActor in
            _ = await deskStore.previewWithQuickLook(asset)
        }
    }

    var transformTaskKey: CaptureTransformTaskKey {
        let activeProject = (loadedProject?.assetID == selectedCapture?.id) ? loadedProject : nil
        return CaptureTransformTaskKey(
            assetID: activeProject?.assetID,
            imageID: activeProject.map { ObjectIdentifier($0.originalImage) },
            transform: workingDocument.transform
        )
    }

    func matchingTransformedImage(for project: CaptureLoadedProject) -> CGImage? {
        matchingTransformedImage(forBaseImage: project.originalImage)
    }

    func matchingTransformedImage(forBaseImage baseImage: CGImage) -> CGImage? {
        guard let transformedCanvasBase,
              transformedCanvasBase.baseImageID == ObjectIdentifier(baseImage),
              transformedCanvasBase.transform == workingDocument.transform else {
            return nil
        }
        return transformedCanvasBase.image
    }

    func canvasContentToken(for project: CaptureLoadedProject, framedImage: CGImage?) -> AssetViewportContentToken {
        if let framedImage {
            return AssetViewportContentToken(ObjectIdentifier(framedImage))
        }
        return AssetViewportContentToken(CaptureCanvasContentState(
            assetID: project.assetID,
            baseImageID: ObjectIdentifier(project.originalImage),
            transformedImageID: matchingTransformedImage(for: project).map(ObjectIdentifier.init),
            document: workingDocument,
            selectedAnnotationID: selectedAnnotationID,
            textAnnotationInput: textAnnotationInput,
            foldCutAxis: foldCutAxis,
            cropSession: cropSession,
            precisionMode: precisionMode,
            activeRulerMeasurement: activeRulerMeasurement,
            showsInPlaceTranslationOverlay: showsInPlaceTranslationOverlay,
            inPlaceTranslatedBlocks: inPlaceTranslatedBlocks
        ))
    }

    func captureViewport<Content: View>(
        image: CGImage,
        contentToken: AssetViewportContentToken? = nil,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        AssetImageViewport(
            image: image,
            textSelectionEnabled: false,
            fitRequest: fitRequest,
            zoomRequest: zoomRequest,
            contentToken: contentToken,
            onMagnificationChanged: { scale in
                zoomModel.percent = Int((scale * 100).rounded())
            },
            zoomRelativeToFit: true,
            showsMounting: false,
            showsScrollers: false,
            onCopyText: { _ in },
            editingContent: content
        )
        .accessibilityIdentifier("capture.studio.viewport")
    }

    func annotationCanvas(for project: CaptureLoadedProject) -> some View {
        CaptureCanvasAnnotationHost(
            toolState: toolState,
            baseImage: project.originalImage,
            pretransformedBaseImage: transformedCanvasBase,
            document: $workingDocument,
            selectedItemID: $selectedAnnotationID,
            defaultText: textAnnotationInput,
            foldCutAxis: foldCutAxis,
            isCropping: cropSession.isActive,
            cropDraftRect: $cropSession.draftRect,
            onInspectNormalizedPoint: precisionMode != nil
                ? { point in handlePrecisionInspect(at: point, baseImage: project.originalImage) }
                : nil,
            isEyedropperActive: precisionMode == .eyedropper,
            activeRulerMeasurement: activeRulerMeasurement,
            localize: localize
        )
    }

    func requestCanvasZoom(_ percent: Int) {
        if percent == 100 {
            resetCanvasZoom()
        } else {
            zoomRequest = AssetImageZoomRequest(scale: CGFloat(percent) / 100, revision: (zoomRequest?.revision ?? 0) + 1)
        }
    }

    func resetCanvasZoom() {
        zoomRequest = nil
        fitRequest += 1
        zoomModel.percent = 100
    }

    var framedPreview: CaptureFramedPreview? {
        guard previewFramedOutput, !deskStore.mistEnabled,
              workingDocument.galleryFrame?.isEnabled == true,
              let project = loadedProject, project.assetID == selectedCapture?.id else { return nil }
        return CaptureFramedPreview(image: project.originalImage, document: workingDocument)
    }

    var inPlaceTranslationCanvasBar: some View {
        HStack(spacing: 6) {
            if let pair = inPlaceTranslationPair {
                JadeTagPill(title: pair, icon: .translateText, material: .celadonJade, emphasis: .soft)
            }
            JadeTranslationEngineMenu(
                selection: $selectedTranslationEngineID,
                height: 24,
                localize: localize
            ) { picked in
                retranslateActiveCapture(using: picked)
            }
            JadePill(
                localize(showsInPlaceTranslationOverlay ? "capture.vision.inPlace.showOriginal" : "capture.vision.inPlace.showTranslated"),
                icon: showsInPlaceTranslationOverlay ? .eye : .translateText,
                emphasis: showsInPlaceTranslationOverlay ? .prominent : .soft,
                height: 24,
                horizontalPadding: 9
            ) {
                showsInPlaceTranslationOverlay.toggle()
            }
            JadeIconButton(icon: .copy, title: localize("capture.action.copy"), size: 24, standAlone: false) {
                let all = inPlaceTranslatedBlocks.map(\.translatedText).joined(separator: "\n")
                guard !all.isEmpty else { return }
                CaptureCoordinator.defaultTextPasteboardWrite(all)
                JadeToastPresenter.shared.show(localize("plugin.translation.copied"), tone: .success)
            }
            JadeIconButton(icon: .xmark, title: localize("component.action.close"), size: 24, standAlone: false) {
                inPlaceTranslatedBlocks = []
                inPlaceTranslationPair = nil
                showsInPlaceTranslationOverlay = false
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .nativeJadeGlass(in: Capsule(), tint: nil, interactive: true)
    }

    var precisionCanvasReadoutBar: some View {
        HStack(spacing: 8) {
            if precisionMode == .eyedropper, let fg = sampledForeground {
                let hex = AssetContextDetector.hexColorString(for: fg)
                let oklch = AssetContextDetector.oklchColorString(for: fg)
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(Color(.sRGB, red: Double(fg.red) / 255, green: Double(fg.green) / 255, blue: Double(fg.blue) / 255))
                    .frame(width: 15, height: 15)
                    .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(.white.opacity(0.65), lineWidth: 1))
                Text(hex)
                    .font(JadeTypography.code)
                Text(oklch)
                    .font(JadeTypography.caption)
                    .foregroundStyle(JadePalette.secondaryInk)
                    .lineLimit(1)
                if let bg = sampledBackground {
                    let report = CaptureContrastAnalyzer.analyze(foreground: fg, background: bg)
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
            } else if precisionMode == .pixelRuler, let ruler = activeRulerMeasurement {
                JadeTagPill(title: ruler.label, icon: .pixelRuler, material: .cinnabarRed, emphasis: .soft)
                JadePill(localize("capture.instrument.stampRuler"), emphasis: .soft, height: 24, horizontalPadding: 8) {
                    stampRulerIntoAnnotations(ruler)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .jadeSurface(.floatingGlass, radius: 14)
    }

    var permissionNotice: some View {
        HStack(spacing: 10) {
            JadeIcon(name: .warning, size: 20, style: .relief, material: .amberHoney)
            Text(localize("capture.permission.status.denied"))
                .font(JadeTypography.caption)
                .foregroundStyle(JadePalette.ink)
            Spacer()
            JadePill(
                localize("component.permission.openSettings"),
                emphasis: .soft,
                height: 30,
                horizontalPadding: 11,
                action: onOpenPermissionSettings
            )
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .jadeSurface(.card, radius: 13)
    }

    // MARK: - Studio Actions

    func loadProjectForAsset(_ asset: WeaveAsset) {
        loadGeneration &+= 1
        let generation = loadGeneration
        selectedAnnotationID = nil
        cropSession.cancel()
        textAnnotationInput = ""
        isLoadingProject = false
        isScanningRedact = false
        isAnalyzingVision = false
        isExtractingForeground = false
        guard !isRecording(asset), let onLoadProject else {
            loadedProject = nil
            workingDocument = CaptureAnnotationDocument()
            savedDocument = CaptureAnnotationDocument()
            redactCandidates = []
            visionResult = nil
            return
        }
        isLoadingProject = true
        Task { @MainActor in
            let loaded = await onLoadProject(asset)
            guard loadGeneration == generation else { return }
            isLoadingProject = false
            loadedProject = loaded
            workingDocument = loaded?.document ?? CaptureAnnotationDocument()
            savedDocument = workingDocument
            frameDraftConfig = workingDocument.galleryFrame ?? CaptureGalleryFrameConfig(isEnabled: false)
            previewFramedOutput = frameDraftConfig.isEnabled
            redactCandidates = []
            visionResult = nil
            resetTranslation()
            sampledForeground = nil
            sampledBackground = nil
            activeRulerMeasurement = nil
        }
    }

    func resetProjectState() {
        loadGeneration &+= 1
        loadedProject = nil
        transformedCanvasBase = nil
        workingDocument = CaptureAnnotationDocument()
        savedDocument = CaptureAnnotationDocument()
        selectedAnnotationID = nil
        cropSession.cancel()
        textAnnotationInput = ""
        isLoadingProject = false
        isScanningRedact = false
        isAnalyzingVision = false
        isExtractingForeground = false
        frameDraftConfig = CaptureGalleryFrameConfig(isEnabled: false)
        previewFramedOutput = false
        redactCandidates = []
        visionResult = nil
        offlineTranslationOutcome = nil
        isTranslatingOffline = false
        sampledForeground = nil
        sampledBackground = nil
        activeRulerMeasurement = nil
    }

    // MARK: - Phase 2 Helper Actions

    func handlePrecisionInspect(at normalizedPoint: CGPoint, baseImage: CGImage) {
        let effective = matchingTransformedImage(forBaseImage: baseImage) ?? workingDocument.transformedBaseImage(from: baseImage)
        switch precisionMode {
        case .eyedropper:
            let preferDarkest = NSEvent.modifierFlags.contains(.shift)
            guard let rgba = CapturePrecisionInstrumentEngine.sampleRGBA(
                in: effective,
                normalizedPoint: normalizedPoint,
                preferDarkestTextPixel: preferDarkest
            ) else { return }
            if let existing = sampledForeground {
                sampledBackground = existing
            }
            sampledForeground = rgba
            let hex = AssetContextDetector.hexColorString(for: rgba)
            CaptureCoordinator.defaultTextPasteboardWrite(hex)
            JadeToastPresenter.shared.show(hex, tone: .info)

        case .pixelRuler:
            activeRulerMeasurement = CapturePrecisionInstrumentEngine.measureFourWayRuler(
                in: effective,
                normalizedSeed: normalizedPoint
            )

        case nil:
            break
        }
    }

    func stampRulerIntoAnnotations(_ ruler: CapturePixelRulerMeasurement) {
        let rect = ruler.normalizedRect
        workingDocument.append(
            CaptureAnnotationItem(
                tool: .rectangle,
                startNormalized: rect.origin,
                endNormalized: CGPoint(x: rect.maxX, y: rect.maxY),
                strokeHex: 0xD94F3D,
                lineWidthScale: 0.75
            )
        )
        workingDocument.append(
            CaptureAnnotationItem(
                tool: .text,
                startNormalized: CGPoint(x: rect.minX, y: max(0.02, rect.minY - 0.04)),
                endNormalized: CGPoint(x: rect.minX, y: max(0.02, rect.minY - 0.04)),
                text: ruler.label,
                strokeHex: 0xFFFFFF,
                lineWidthScale: 0.85,
                fillStyle: .filled
            )
        )
        activeRulerMeasurement = nil
        precisionMode = nil
    }

    func runSmartRedactScan(on image: CGImage) {
        guard !deskStore.mistEnabled else { return }
        isScanningRedact = true
        let expectedGeneration = loadGeneration
        let targetAssetID = loadedProject?.assetID
        let cachedTransformed = matchingTransformedImage(forBaseImage: image)
        let docSnapshot = workingDocument
        Task { @MainActor in
            let target: CGImage
            if let cachedTransformed {
                target = cachedTransformed
            } else {
                target = await Task.detached(priority: .userInitiated) {
                    docSnapshot.transformedBaseImage(from: image)
                }.value
            }
            guard loadGeneration == expectedGeneration,
                  loadedProject?.assetID == targetAssetID,
                  !deskStore.mistEnabled else { return }
            let results: [CaptureRedactionCandidate]
            if let onSmartRedactScan {
                results = await onSmartRedactScan(target)
            } else {
                results = await CaptureSmartRedactEngine.detectCandidates(in: target)
            }
            guard loadGeneration == expectedGeneration,
                  loadedProject?.assetID == targetAssetID,
                  !deskStore.mistEnabled else { return }
            isScanningRedact = false
            redactCandidates = results
            if results.isEmpty {
                JadeToastPresenter.shared.show(localize("capture.redact.noneFound"), tone: .info)
            }
        }
    }

    func runVisionAnalysis(on image: CGImage) {
        guard !deskStore.mistEnabled else { return }
        isAnalyzingVision = true
        resetTranslation()
        let expectedGeneration = loadGeneration
        let targetAssetID = loadedProject?.assetID
        let docSnapshot = workingDocument
        Task { @MainActor in
            let target = await Task.detached(priority: .userInitiated) {
                docSnapshot.render(onto: image) ?? image
            }.value
            guard loadGeneration == expectedGeneration,
                  loadedProject?.assetID == targetAssetID,
                  !deskStore.mistEnabled else { return }
            let result: CaptureVisionAnalysisResult
            if let onAnalyzeVision {
                result = await onAnalyzeVision(target)
            } else {
                result = await CaptureVisionIntelligenceEngine.analyze(image: target)
            }
            guard loadGeneration == expectedGeneration,
                  loadedProject?.assetID == targetAssetID,
                  !deskStore.mistEnabled else { return }
            isAnalyzingVision = false
            visionResult = result
            if result.cleanedFullText.isEmpty && result.barcodes.isEmpty {
                JadeToastPresenter.shared.show(localize("capture.vision.empty"), tone: .info)
            }
        }
    }

    func runOfflineTranslation(for text: String, engineOverride: TranslationEngineID? = nil) {
        guard !isTranslatingOffline, !deskStore.mistEnabled else { return }
        let chosenEngine = engineOverride ?? selectedTranslationEngineID
        isTranslatingOffline = true
        offlineTranslationGeneration &+= 1
        let generation = offlineTranslationGeneration
        Task { @MainActor in
            let outcome = await CaptureOfflineTranslationEngine.translateStrictlyOffline(
                text,
                targetCode: OfflineTranslationPreferences.preferredTargetCode,
                engineOverride: chosenEngine
            )
            if offlineTranslationGeneration == generation {
                isTranslatingOffline = false
            }
            guard offlineTranslationGeneration == generation, !deskStore.mistEnabled else { return }
            offlineTranslationOutcome = outcome
        }
    }

    func runInPlaceImageTranslation(
        for image: CGImage,
        engineOverride: TranslationEngineID? = nil,
        forceRetranslate: Bool = false
    ) {
        guard !isTranslatingInPlace, !deskStore.mistEnabled else { return }
        if !forceRetranslate && !inPlaceTranslatedBlocks.isEmpty {
            showsInPlaceTranslationOverlay.toggle()
            return
        }
        let chosenEngine = engineOverride ?? selectedTranslationEngineID
        let cachedOCRBlocks: [ImageOCRTextBlock] = forceRetranslate
            ? inPlaceTranslatedBlocks.map {
                ImageOCRTextBlock(
                    id: $0.id,
                    text: $0.sourceText,
                    normalizedRect: $0.normalizedRect,
                    backgroundRGBA: $0.backgroundRGBA,
                    isDarkBackground: $0.isDarkBackground
                )
            }
            : []
        isTranslatingInPlace = true
        inPlaceTranslationGeneration &+= 1
        let generation = inPlaceTranslationGeneration
        let targetAssetID = loadedProject?.assetID
        let cachedTransformed = matchingTransformedImage(forBaseImage: image)
        let docSnapshot = workingDocument
        let preferredTarget = OfflineTranslationPreferences.preferredTargetCode
        Task { @MainActor in
            let outcome: ImageBlockTranslationOutcome
            if !cachedOCRBlocks.isEmpty {
                outcome = await ImageBlockTranslationEngine.translateBlocks(
                    cachedOCRBlocks,
                    sourceCode: nil,
                    targetCode: preferredTarget,
                    engineOverride: chosenEngine
                )
            } else {
                let target: CGImage
                if let cachedTransformed {
                    target = cachedTransformed
                } else {
                    target = await Task.detached(priority: .userInitiated) {
                        docSnapshot.transformedBaseImage(from: image)
                    }.value
                }
                outcome = await ImageBlockTranslationEngine.translateImage(
                    target,
                    sourceCode: nil,
                    targetCode: preferredTarget,
                    engineOverride: chosenEngine
                )
            }
            if inPlaceTranslationGeneration == generation {
                isTranslatingInPlace = false
            }
            guard inPlaceTranslationGeneration == generation,
                  loadedProject?.assetID == targetAssetID,
                  !deskStore.mistEnabled else { return }
            switch outcome {
            case .translated(let blocks, let src, let dst):
                inPlaceTranslatedBlocks = blocks
                inPlaceTranslationPair = OfflineTranslationFormatter.pairDisplayLabel(
                    source: src,
                    target: dst,
                    localize: localize
                )
                showsInPlaceTranslationOverlay = true
                previewFramedOutput = false
                if let joined = outcome.combinedTranslatedText {
                    offlineTranslationOutcome = .translated(text: joined, sourceCode: src, targetCode: dst)
                }
            case .noTextDetected:
                JadeToastPresenter.shared.show(localize("capture.vision.empty"), tone: .info)
            case .languagePackNotInstalled(let src, let dst):
                offlineTranslationOutcome = .languagePackNotInstalled(sourceCode: src, targetCode: dst)
                JadeToastPresenter.shared.show(localize("capture.vision.translation.packMissing"), tone: .warning)
            case .unsupportedLanguagePair(let src, let dst):
                offlineTranslationOutcome = .unsupportedLanguagePair(sourceCode: src, targetCode: dst)
                JadeToastPresenter.shared.show(localize("capture.vision.translation.unsupported"), tone: .warning)
            case .failed(let msg):
                offlineTranslationOutcome = .failed(msg)
                JadeToastPresenter.shared.show(msg.isEmpty ? localize("capture.vision.translation.failed") : msg, tone: .warning)
            }
        }
    }

    func retranslateActiveCapture(using engine: TranslationEngineID) {
        selectedTranslationEngineID = engine
        guard !deskStore.mistEnabled else { return }
        if !inPlaceTranslatedBlocks.isEmpty, let image = loadedProject?.originalImage {
            runInPlaceImageTranslation(for: image, engineOverride: engine, forceRetranslate: true)
        } else if offlineTranslationOutcome != nil, let text = visionResult?.cleanedFullText, !text.isEmpty {
            runOfflineTranslation(for: text, engineOverride: engine)
        }
    }

    func resetTranslation() {
        offlineTranslationGeneration &+= 1
        inPlaceTranslationGeneration &+= 1
        showingTranslationSheet = false
        translationSourceText = ""
        isTranslatingOffline = false
        isTranslatingInPlace = false
        offlineTranslationOutcome = nil
        inPlaceTranslatedBlocks = []
        inPlaceTranslationPair = nil
        showsInPlaceTranslationOverlay = false
    }

    @ViewBuilder
    func offlineTranslationOutcomeCard(
        _ outcome: CaptureOfflineTranslationOutcome,
        sourceText: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            switch outcome {
            case .translated(let translated, let src, let dst):
                HStack(spacing: 5) {
                    JadeTagPill(
                        title: OfflineTranslationFormatter.pairDisplayLabel(source: src, target: dst, localize: localize),
                        material: .celadonJade,
                        emphasis: .soft
                    )
                    Spacer(minLength: 0)
                    JadeIconButton(
                        icon: .saveToDesk,
                        title: localize("capture.action.collect"),
                        size: 22,
                        standAlone: false
                    ) {
                        Task { @MainActor in
                            if await deskStore.saveTextToDesk(translated, title: localize("capture.vision.translate")) != nil {
                                JadeToastPresenter.shared.show(localize("island.result.collected"), tone: .success)
                            }
                        }
                    }
                    JadeIconButton(
                        icon: .translateText,
                        title: localize("capture.vision.translation.chooseLanguage"),
                        size: 22,
                        standAlone: false
                    ) {
                        guard !deskStore.mistEnabled else { return }
                        translationSourceText = sourceText
                        showingTranslationSheet = true
                    }
                    JadePill(localize("capture.action.copy"), icon: .copy, emphasis: .soft, height: 22, horizontalPadding: 7) {
                        CaptureCoordinator.defaultTextPasteboardWrite(translated)
                        JadeToastPresenter.shared.show(localize("clipboard.copied"), tone: .success)
                    }
                }
                Text(translated)
                    .font(JadeTypography.caption)
                    .foregroundStyle(JadePalette.ink)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)

            case .languagePackNotInstalled(let src, let dst):
                HStack(alignment: .top, spacing: 6) {
                    JadeIcon(name: .warning, size: 14, style: .relief, material: .amberHoney)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(localize("capture.vision.translation.packMissing"))
                            .font(JadeTypography.caption)
                            .foregroundStyle(JadePalette.ink)
                        JadeTagPill(
                            title: OfflineTranslationFormatter.pairDisplayLabel(source: src, target: dst, localize: localize),
                            material: .amberHoney,
                            emphasis: .soft
                        )
                    }
                }
                HStack(spacing: 5) {
                    JadePill(localize("capture.vision.translation.openSettings"), emphasis: .soft, height: 24, horizontalPadding: 6, fullWidth: true) {
                        CaptureTranslationDialog.openLanguageSettings()
                    }
                    translationLanguageAction(sourceText)
                }

            case .unsupportedLanguagePair(let src, let dst):
                HStack(spacing: 6) {
                    JadeIcon(name: .warning, size: 14, style: .relief, material: .amberHoney)
                    Text(localize("capture.vision.translation.unsupported"))
                        .font(JadeTypography.caption)
                        .foregroundStyle(JadePalette.secondaryInk)
                    Spacer(minLength: 0)
                    JadeTagPill(
                        title: OfflineTranslationFormatter.pairDisplayLabel(source: src, target: dst, localize: localize),
                        material: .amberHoney,
                        emphasis: .soft
                    )
                }
                translationLanguageAction(sourceText)

            case .failed:
                Text(localize("capture.vision.translation.failed"))
                    .font(JadeTypography.caption)
                    .foregroundStyle(JadePalette.secondaryInk)
            }
        }
        .padding(8)
        .jadeSurface(.inset, radius: 11)
    }

    private func translationLanguageAction(_ text: String) -> some View {
        JadePill(localize("capture.vision.translation.chooseLanguage"), emphasis: .regular, height: 24, horizontalPadding: 6, fullWidth: true) {
            guard !deskStore.mistEnabled else { return }
            translationSourceText = text
            showingTranslationSheet = true
        }
    }

    func runForegroundCutout(from image: CGImage, sourceBundleID: String?) {
        guard !deskStore.mistEnabled, let onForegroundCutout else { return }
        isExtractingForeground = true
        let expectedGeneration = loadGeneration
        let targetAssetID = loadedProject?.assetID
        let cachedTransformed = matchingTransformedImage(forBaseImage: image)
        let docSnapshot = workingDocument
        Task { @MainActor in
            let target: CGImage
            if let cachedTransformed {
                target = cachedTransformed
            } else {
                target = await Task.detached(priority: .userInitiated) {
                    docSnapshot.transformedBaseImage(from: image)
                }.value
            }
            guard loadGeneration == expectedGeneration,
                  loadedProject?.assetID == targetAssetID,
                  !deskStore.mistEnabled else { return }
            let created = await onForegroundCutout(target, sourceBundleID)
            guard loadGeneration == expectedGeneration,
                  loadedProject?.assetID == targetAssetID,
                  !deskStore.mistEnabled else { return }
            isExtractingForeground = false
            if created != nil {
                JadeToastPresenter.shared.show(localize("capture.vision.cutoutSuccess"), tone: .success)
            } else {
                JadeToastPresenter.shared.show(localize("capture.vision.cutoutFailed"), tone: .warning)
            }
        }
    }

    func redactStyleLabel(_ style: CaptureRedactionStyle) -> String {
        switch style {
        case .solidObsidian: localize("capture.redact.style.solid")
        case .secureMosaic: localize("capture.redact.style.mosaic")
        case .gaussianBlur: localize("capture.redact.style.blur")
        case .seamlessErase: localize("capture.redact.style.erase")
        }
    }

    func chromeLabel(_ chrome: CaptureFrameWindowChrome) -> String {
        switch chrome {
        case .none: localize("capture.frame.chrome.none")
        case .minimalMacOS: "macOS"
        case .jadeBezel: localize("capture.frame.chrome.jade")
        }
    }

    func deleteSelectedAnnotation() {
        guard let id = selectedAnnotationID else { return }
        if workingDocument.removeItem(id: id) || workingDocument.removeCompositeImage(id: id) {
            selectedAnnotationID = nil
        }
    }
}

/// Hosts `CaptureVectorAnnotationCanvas` inside `AssetImageViewport`'s `NSHostingView`
/// and observes `CaptureStudioToolState` directly so tool/style switches update the canvas
/// in place without replacing `NSHostingView.rootView` or invalidating `CaptureHubView`.
private struct CaptureCanvasAnnotationHost: View {
    @Bindable var toolState: CaptureStudioToolState
    let baseImage: CGImage
    let pretransformedBaseImage: CapturePretransformedBaseImage?
    @Binding var document: CaptureAnnotationDocument
    @Binding var selectedItemID: UUID?
    let defaultText: String
    let foldCutAxis: CaptureFoldAxis?
    let isCropping: Bool
    @Binding var cropDraftRect: CGRect
    let onInspectNormalizedPoint: ((CGPoint) -> Void)?
    let isEyedropperActive: Bool
    let activeRulerMeasurement: CapturePixelRulerMeasurement?
    let localize: (String) -> String

    var body: some View {
        CaptureVectorAnnotationCanvas(
            baseImage: baseImage,
            pretransformedBaseImage: pretransformedBaseImage,
            awaitsExternalPretransformedBase: true,
            document: $document,
            activeTool: $toolState.activeTool,
            selectedItemID: $selectedItemID,
            activeColorHex: toolState.activeColorHex,
            activeLineWidthScale: toolState.activeLineWidthScale,
            activeArrowStyle: toolState.activeArrowStyle,
            activeFillStyle: toolState.activeFillStyle,
            activeHandDrawn: toolState.activeHandDrawn,
            redactBrushShape: toolState.activeRedactBrushShape,
            defaultText: defaultText,
            zoomScale: 1,
            usesImageSizedViewport: true,
            foldCutAxis: foldCutAxis,
            isCropping: isCropping,
            cropDraftRect: $cropDraftRect,
            onInspectNormalizedPoint: onInspectNormalizedPoint,
            isEyedropperActive: isEyedropperActive,
            activeRulerMeasurement: activeRulerMeasurement,
            onAdjustBrushScale: { delta in
                toolState.activeLineWidthScale = min(3.0, max(0.5, toolState.activeLineWidthScale + delta))
            },
            localize: localize
        )
    }
}

/// Floating bottom-overlay style strip that observes `CaptureStudioToolState` locally so
/// switching tools never shifts `imageCanvas` height or resizes `AssetImageViewport`.
private struct CaptureFloatingStyleStripHost: View {
    @Bindable var toolState: CaptureStudioToolState
    @Binding var workingDocument: CaptureAnnotationDocument
    @Binding var cropSession: CaptureCropSessionState
    let selectedAnnotationID: UUID?
    let baseImage: CGImage?
    let localize: (String) -> String
    let deleteSelectedAnnotation: () -> Void

    var body: some View {
        if cropSession.isActive || toolState.activeTool != nil || selectedAnnotationID != nil {
            CaptureStudioStyleStrip(
                workingDocument: $workingDocument,
                cropSession: $cropSession,
                selectedAnnotationID: selectedAnnotationID,
                activeTool: toolState.activeTool,
                activeColorHex: $toolState.activeColorHex,
                activeLineWidthScale: $toolState.activeLineWidthScale,
                activeArrowStyle: $toolState.activeArrowStyle,
                activeFillStyle: $toolState.activeFillStyle,
                activeHandDrawn: $toolState.activeHandDrawn,
                activeRedactBrushShape: $toolState.activeRedactBrushShape,
                baseImage: baseImage,
                localize: localize,
                deleteSelectedAnnotation: deleteSelectedAnnotation
            )
        }
    }
}
