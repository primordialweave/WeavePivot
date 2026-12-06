import AppKit
import CoreGraphics
import CoreImage
import CoreText
import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers
#if canImport(WeaveDesignSystem)
import WeaveDesignSystem
#endif


enum CaptureCanvasDragInteraction: Equatable {
    case none
    case cropping(CaptureCropDragMode)
    case inspectingPrecision
    case creatingFoldCut(CaptureFoldAxis)
    case resizingHandle(UUID, CaptureAnnotationHandle)
    case resizingComposite(UUID, CaptureAnnotationHandle)
    case movingItem(UUID)
    case movingComposite(UUID)
    case creatingAnnotation(CaptureAnnotationTool)
}

@MainActor
enum CapturePenCursorGuard {
    private static let invisibleCursor: NSCursor = {
        let img = NSImage(size: NSSize(width: 1, height: 1))
        return NSCursor(image: img, hotSpot: .zero)
    }()
    private static var isHidden = false

    static func update(hideSystemArrow: Bool) {
        if hideSystemArrow {
            invisibleCursor.set()
            isHidden = true
        } else if isHidden {
            NSCursor.arrow.set()
            isHidden = false
        }
    }
}

/// Hover-scoped scroll-wheel brush size controller (attached strictly while hovering over canvas with a brush/eraser tool, 0% idle cost).
@MainActor
final class CaptureCanvasScrollWheelController {
    private var monitor: Any?
    var onDelta: ((CGFloat) -> Void)?

    isolated deinit {
        stop()
    }

    func setActive(_ active: Bool) {
        if active {
            guard monitor == nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                guard let onDelta = self?.onDelta, let delta = Self.brushDelta(for: event) else { return event }
                onDelta(delta)
                return nil
            }
        } else {
            stop()
        }
    }

    static func brushDelta(for event: NSEvent) -> CGFloat? {
        guard !event.modifierFlags.contains(.control), event.momentumPhase.isEmpty,
              !event.hasPreciseScrollingDeltas || event.modifierFlags.contains(.option) else { return nil }
        let dy = event.scrollingDeltaY
        guard abs(dy) > 0.0001, abs(dy) >= abs(event.scrollingDeltaX) * 0.5 else { return nil }
        let delta = dy * (event.hasPreciseScrollingDeltas ? 0.006 : 0.06)
        return abs(delta) > 0.0001 ? delta : nil
    }

    func stop() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }
}

public struct CapturePretransformedBaseImage: Sendable, Equatable {
    public let baseImageID: ObjectIdentifier
    public let transform: CaptureCanvasTransform
    public let image: CGImage

    public init(baseImageID: ObjectIdentifier, transform: CaptureCanvasTransform, image: CGImage) {
        self.baseImageID = baseImageID
        self.transform = transform
        self.image = image
    }

    public static func == (lhs: CapturePretransformedBaseImage, rhs: CapturePretransformedBaseImage) -> Bool {
        lhs.baseImageID == rhs.baseImageID
            && lhs.transform == rhs.transform
            && ObjectIdentifier(lhs.image) == ObjectIdentifier(rhs.image)
    }
}

/// Interactive 120Hz non-destructive vector annotation canvas shared between `CaptureHubView`,
/// `CaptureAnnotationWindow`, and the in-place freeze-frame overlay (`CAP-P0-03`, `CAP-P0-04`, `CAP-P1-03`, `CAP-P1-04`, `CAP-P1-05`).
public struct CaptureVectorAnnotationCanvas: View {
    public let baseImage: CGImage
    public var pretransformedBaseImage: CapturePretransformedBaseImage? = nil
    public var awaitsExternalPretransformedBase: Bool = false
    @Binding public var document: CaptureAnnotationDocument
    /// `nil` means Select / Move / Resize mode; non-nil draws a new annotation of that tool.
    @Binding public var activeTool: CaptureAnnotationTool?
    @Binding public var selectedItemID: UUID?
    public let activeColorHex: UInt32
    public let activeLineWidthScale: CGFloat
    public var activeArrowStyle: CaptureArrowStyle = .classic
    public var activeFillStyle: CaptureShapeFillStyle = .stroke
    public var activeHandDrawn: Bool = false
    /// Circular brush smear (default) vs rectangular marquee for `.mosaic` & `.blur`.
    public var redactBrushShape: CaptureRedactBrushShape = .brush
    public let defaultText: String
    public let zoomScale: CGFloat
    /// When `true`, maps `0...1` directly to the container bounds without outer chrome (used for in-place freeze-frame annotation).
    public var fitsDirectlyToBounds: Bool = false
    /// The containing scroll view already sizes the canvas to the transformed image.
    public var usesImageSizedViewport: Bool = false
    /// When `true`, dragging draws a non-destructive Fold Cut band along `foldCutAxis` instead of an annotation.
    public var foldCutAxis: CaptureFoldAxis? = nil
    public var foldCutSeamStyle: CaptureFoldSeamStyle = .jadeWave
    /// When `true`, displays interactive 8-handle crop overlay and intercepts canvas drags for cropping (`CAP-P1-05`).
    public var isCropping: Bool = false
    /// Live normalized (`0...1`) draft crop rectangle bound from the hosting toolbar/editor.
    public var cropDraftRect: Binding<CGRect>? = nil
    /// Optional precision-instrument click interceptor (`CAP-P2-06`: Eyedropper / 4-Way Pixel Ruler).
    public var onInspectNormalizedPoint: ((CGPoint) -> Void)? = nil
    /// When `true`, renders the slanted Eyedropper pipette cursor with live sampled color preview (`CAP-P2-06`).
    public var isEyedropperActive: Bool = false
    /// Optional live 4-way pixel ruler measurement overlay (`CAP-P2-06`).
    public var activeRulerMeasurement: CapturePixelRulerMeasurement? = nil
    /// Optional scroll-wheel brush diameter adjuster for studio canvas hosts (`CaptureHubView`).
    public var onAdjustBrushScale: ((CGFloat) -> Void)? = nil
    /// Optional hook fired when in-place canvas text editing activates (lets floating NSPanel become key immediately for typing).
    public var onBeginInlineTextEditing: (@MainActor () -> Void)? = nil
    public let localize: (String) -> String

    public init(
        baseImage: CGImage,
        pretransformedBaseImage: CapturePretransformedBaseImage? = nil,
        awaitsExternalPretransformedBase: Bool = false,
        document: Binding<CaptureAnnotationDocument>,
        activeTool: Binding<CaptureAnnotationTool?>,
        selectedItemID: Binding<UUID?>,
        activeColorHex: UInt32,
        activeLineWidthScale: CGFloat,
        activeArrowStyle: CaptureArrowStyle = .classic,
        activeFillStyle: CaptureShapeFillStyle = .stroke,
        activeHandDrawn: Bool = false,
        redactBrushShape: CaptureRedactBrushShape = .brush,
        defaultText: String,
        zoomScale: CGFloat,
        fitsDirectlyToBounds: Bool = false,
        usesImageSizedViewport: Bool = false,
        foldCutAxis: CaptureFoldAxis? = nil,
        foldCutSeamStyle: CaptureFoldSeamStyle = .jadeWave,
        isCropping: Bool = false,
        cropDraftRect: Binding<CGRect>? = nil,
        onInspectNormalizedPoint: ((CGPoint) -> Void)? = nil,
        isEyedropperActive: Bool = false,
        activeRulerMeasurement: CapturePixelRulerMeasurement? = nil,
        onAdjustBrushScale: ((CGFloat) -> Void)? = nil,
        onBeginInlineTextEditing: (@MainActor () -> Void)? = nil,
        localize: @escaping (String) -> String
    ) {
        self.baseImage = baseImage
        self.pretransformedBaseImage = pretransformedBaseImage
        self.awaitsExternalPretransformedBase = awaitsExternalPretransformedBase
        self._document = document
        self._activeTool = activeTool
        self._selectedItemID = selectedItemID
        self.activeColorHex = activeColorHex
        self.activeLineWidthScale = activeLineWidthScale
        self.activeArrowStyle = activeArrowStyle
        self.activeFillStyle = activeFillStyle
        self.activeHandDrawn = activeHandDrawn
        self.redactBrushShape = redactBrushShape
        self.defaultText = defaultText
        self.zoomScale = zoomScale
        self.fitsDirectlyToBounds = fitsDirectlyToBounds
        self.usesImageSizedViewport = usesImageSizedViewport
        self.foldCutAxis = foldCutAxis
        self.foldCutSeamStyle = foldCutSeamStyle
        self.isCropping = isCropping
        self.cropDraftRect = cropDraftRect
        self.onInspectNormalizedPoint = onInspectNormalizedPoint
        self.isEyedropperActive = isEyedropperActive
        self.activeRulerMeasurement = activeRulerMeasurement
        self.onAdjustBrushScale = onAdjustBrushScale
        self.onBeginInlineTextEditing = onBeginInlineTextEditing
        self.localize = localize
    }

    @Environment(\.accessibilityReduceTransparency) var reduceTransparency
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @State var mosaicBackdrop: CGImage?
    @State var cachedPixelSignature: [CaptureAnnotationItem] = []
    @State var cachedCompositeSignature: [CaptureCompositeImageLayer] = []
    @State var cachedTransform: CaptureCanvasTransform = CaptureCanvasTransform()
    @State var cachedBaseIdentity: ObjectIdentifier?
    @State var cachedPretransformedIdentity: ObjectIdentifier?
    @State var backdropRenderTask: Task<Void, Never>?
    @State var backdropRenderGeneration: UInt64 = 0
    @State var liveMosaicOverlayImage: CGImage?
    @State var liveBlurOverlayImage: CGImage?
    @State var liveBlurSigmaKey: Int = 0
    @State var liveErasePatchImage: CGImage?
    @State var liveErasePatchNormalizedRect: CGRect = .zero
    @State var scrollWheelController = CaptureCanvasScrollWheelController()
    @State var dragInteraction: CaptureCanvasDragInteraction = .none
    @State var cropDragInitialRect: CGRect?
    @State var draftStart: CGPoint?
    @State var draftCurrent: CGPoint?
    @State var draftPoints: [CGPoint] = []
    @State var dragSnapshot: [CaptureAnnotationItem]?
    @State var dragOriginalItem: CaptureAnnotationItem?
    @State var dragCompositeSnapshot: [CaptureCompositeImageLayer]?
    @State var dragOriginalComposite: CaptureCompositeImageLayer?
    @State var activeHandle: CaptureAnnotationHandle?
    @State var alignmentGuideX: CGFloat?
    @State var alignmentGuideY: CGFloat?
    @State var hoverCanvasPoint: CGPoint?
    @State var inlineEditingTextID: UUID?
    @State var inlineEditingTextDraft: String = ""
    @State var inlineEditingUndoSnapshot: [CaptureAnnotationItem]?

    private var matchingPretransformedImage: CGImage? {
        guard let pretransformedBaseImage,
              pretransformedBaseImage.baseImageID == ObjectIdentifier(baseImage),
              pretransformedBaseImage.transform == document.transform else {
            return nil
        }
        return pretransformedBaseImage.image
    }

    var effectiveBackdrop: CGImage {
        mosaicBackdrop ?? matchingPretransformedImage ?? baseImage
    }

    var isActivePaintingBrush: Bool {
        guard let tool = activeTool else { return false }
        return tool.isFreehandPath || tool.usesCircularBrush(redactShape: redactBrushShape)
    }

    var shouldHideSystemCursorOnImage: Bool {
        guard !isCropping, foldCutAxis == nil else { return false }
        if isEyedropperActive { return true }
        guard onInspectNormalizedPoint == nil else { return false }
        return activeTool == .brush || activeTool == .highlighter || activeTool == .seamlessErase
    }

    var isScrollResizeEligible: Bool {
        onAdjustBrushScale != nil
            && !isCropping
            && foldCutAxis == nil
            && onInspectNormalizedPoint == nil
            && isActivePaintingBrush
    }

    public var body: some View {
        GeometryReader { geo in
            let fitted = fittedImageRect(in: geo.size)
            let strokeScale = max(1.0, min(fitted.width, fitted.height) / 600.0)
            ZStack(alignment: .topLeading) {
                if fitsDirectlyToBounds {
                    if !document.transform.isIdentity {
                        Path { p in
                            p.addRect(CGRect(origin: .zero, size: geo.size))
                            p.addRect(fitted)
                        }
                        .fill(
                            Color.black.opacity(reduceTransparency ? 0.78 : 0.56),
                            style: FillStyle(eoFill: true)
                        )
                        .allowsHitTesting(false)
                    }
                    if !document.mosaicSignature.isEmpty || !document.compositeImages.isEmpty || !document.transform.isIdentity {
                        Image(decorative: effectiveBackdrop, scale: 1.0)
                            .resizable()
                            .frame(width: fitted.width, height: fitted.height)
                            .overlay {
                                if !document.transform.isIdentity && !isCropping {
                                    Rectangle()
                                        .strokeBorder(JadePalette.gemMid.opacity(0.92), lineWidth: 1.4)
                                }
                            }
                            .position(x: fitted.midX, y: fitted.midY)
                            .allowsHitTesting(false)
                    }
                } else if usesImageSizedViewport {
                    Image(decorative: effectiveBackdrop, scale: 1.0)
                        .resizable()
                        .frame(width: fitted.width, height: fitted.height)
                } else {
                    Image(decorative: effectiveBackdrop, scale: 1.0)
                        .resizable()
                        .frame(width: fitted.width, height: fitted.height)
                        .clipShape(.rect(cornerRadius: 10))
                        .overlay {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(.white.opacity(0.72), lineWidth: 1)
                        }
                        .shadow(color: JadePalette.deep.opacity(0.14), radius: 10, y: 4)
                        .position(x: fitted.midX, y: fitted.midY)
                }

                // Live 120fps circular brush painting preview for Mosaic, Gaussian Blur & Seamless Erase
                if case .creatingAnnotation(let tool) = dragInteraction,
                   tool.usesCircularBrush(redactShape: redactBrushShape),
                   !draftPoints.isEmpty {
                    liveBrushRedactionOverlay(tool: tool, normalizedPoints: draftPoints, in: fitted)
                }

                // Non-destructive live vector annotations layer
                ForEach(document.items) { item in
                    if inlineEditingTextID != item.id {
                        annotationOverlayView(for: item, in: fitted, scale: strokeScale)
                    }
                }

                // Live creation draft preview (annotation or fold cut band)
                if case .creatingFoldCut(let axis) = dragInteraction,
                   let start = draftStart,
                   let current = draftCurrent {
                    foldCutDraftOverlay(axis: axis, start: start, current: current, in: fitted)
                } else if case .creatingAnnotation(let tool) = dragInteraction,
                          !tool.usesCircularBrush(redactShape: redactBrushShape),
                          tool != .text,
                          let start = draftStart,
                          let current = draftCurrent {
                    let previewItem = CaptureAnnotationItem(
                        tool: tool,
                        startNormalized: start,
                        endNormalized: current,
                        text: defaultText.isEmpty ? localize("capture.annotate.defaultText") : defaultText,
                        strokeHex: activeColorHex,
                        lineWidthScale: activeLineWidthScale,
                        points: tool.isFreehandPath ? draftPoints : [],
                        arrowStyle: activeArrowStyle,
                        fillStyle: activeFillStyle,
                        stepNumber: document.nextStepNumber,
                        isHandDrawn: activeHandDrawn
                    )
                    annotationOverlayView(for: previewItem, in: fitted, scale: strokeScale, isDraft: true)
                }

                // Alignment snap guides during drag (`CAP-P1-04`)
                if let gx = alignmentGuideX {
                    let x = fitted.minX + gx * fitted.width
                    Path { p in
                        p.move(to: CGPoint(x: x, y: fitted.minY))
                        p.addLine(to: CGPoint(x: x, y: fitted.maxY))
                    }
                    .stroke(JadePalette.gemMid.opacity(0.85), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    .allowsHitTesting(false)
                }
                if let gy = alignmentGuideY {
                    let y = fitted.minY + gy * fitted.height
                    Path { p in
                        p.move(to: CGPoint(x: fitted.minX, y: y))
                        p.addLine(to: CGPoint(x: fitted.maxX, y: y))
                    }
                    .stroke(JadePalette.gemMid.opacity(0.85), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    .allowsHitTesting(false)
                }

                // Selection bounding outline & interactive resize/curve handles
                if !isCropping, let selectedID = selectedItemID, inlineEditingTextID != selectedID {
                    if let selected = document.item(for: selectedID) {
                        selectionChrome(for: selected, in: fitted)
                    } else if let selectedLayer = document.compositeImage(for: selectedID) {
                        compositeLayerSelectionChrome(for: selectedLayer, in: fitted)
                    }
                }

                // In-place live text editing field directly on the canvas at the exact annotation origin
                if !isCropping,
                   let editID = inlineEditingTextID,
                   let editingItem = document.item(for: editID),
                   editingItem.tool == .text {
                    inlineCanvasTextEditor(for: editingItem, in: fitted, scale: strokeScale)
                }

                // Interactive 8-handle crop overlay (`CAP-P1-05`)
                if isCropping, let cropBinding = cropDraftRect {
                    cropInteractiveOverlay(draftRect: cropBinding.wrappedValue, in: fitted)
                }

                // Live circular brush / pen nib / eraser preview following cursor
                if !isCropping,
                   isActivePaintingBrush,
                   foldCutAxis == nil,
                   onInspectNormalizedPoint == nil,
                   let cursorPt = hoverCanvasPoint,
                   fitted.contains(cursorPt) {
                    liveBrushCursorRing(at: cursorPt, in: fitted, scale: strokeScale)
                }

                // Live slanted Eyedropper pipette cursor with real-time sampled color chamber (`CAP-P2-06`)
                if !isCropping,
                   isEyedropperActive,
                   foldCutAxis == nil,
                   let cursorPt = hoverCanvasPoint,
                   fitted.contains(cursorPt) {
                    liveEyedropperCursor(at: cursorPt, in: fitted)
                }

                // Live 4-way pixel ruler overlay (`CAP-P2-06`)
                if let ruler = activeRulerMeasurement {
                    let norm = ruler.normalizedRect
                    let rect = CGRect(
                        x: fitted.minX + norm.minX * fitted.width,
                        y: fitted.minY + norm.minY * fitted.height,
                        width: norm.width * fitted.width,
                        height: norm.height * fitted.height
                    )
                    Path { p in
                        p.addRect(rect)
                        p.move(to: CGPoint(x: rect.minX, y: rect.midY))
                        p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
                        p.move(to: CGPoint(x: rect.midX, y: rect.minY))
                        p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
                    }
                    .stroke(JadePalette.pdfRed, style: StrokeStyle(lineWidth: 1.4, dash: [4, 3]))
                    .allowsHitTesting(false)

                    Text(ruler.label)
                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(JadePalette.pdfRed.opacity(0.92)))
                        .position(x: rect.midX, y: max(fitted.minY + 14, rect.minY - 12))
                        .allowsHitTesting(false)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let location):
                    hoverCanvasPoint = location
                    let insideImage = fitted.contains(location)
                    CapturePenCursorGuard.update(hideSystemArrow: shouldHideSystemCursorOnImage && insideImage)
                    scrollWheelController.onDelta = onAdjustBrushScale
                    scrollWheelController.setActive(isScrollResizeEligible && insideImage)
                case .ended:
                    hoverCanvasPoint = nil
                    CapturePenCursorGuard.update(hideSystemArrow: false)
                    scrollWheelController.setActive(false)
                }
            }
            .gesture(canvasDragGesture(in: fitted))
        }
        .onAppear { syncBackdropIfNeeded(force: true) }
        .onDisappear {
            CapturePenCursorGuard.update(hideSystemArrow: false)
            scrollWheelController.stop()
            backdropRenderTask?.cancel()
            backdropRenderTask = nil
        }
        .onChange(of: document.mosaicSignature) { _, _ in syncBackdropIfNeeded(force: false) }
        .onChange(of: document.compositeImages) { _, _ in syncBackdropIfNeeded(force: false) }
        .onChange(of: document.transform) { _, _ in syncBackdropIfNeeded(force: false) }
        .onChange(of: ObjectIdentifier(baseImage)) { _, _ in syncBackdropIfNeeded(force: true) }
        .onChange(of: pretransformedBaseImage) { _, _ in syncBackdropIfNeeded(force: false) }
        .onChange(of: shouldHideSystemCursorOnImage) { _, shouldHide in
            if !shouldHide {
                CapturePenCursorGuard.update(hideSystemArrow: false)
            }
        }
        .onChange(of: isScrollResizeEligible) { _, eligible in
            scrollWheelController.onDelta = onAdjustBrushScale
            if !eligible {
                scrollWheelController.setActive(false)
            }
        }
        .onChange(of: isCropping) { _, cropping in
            if cropping {
                CapturePenCursorGuard.update(hideSystemArrow: false)
                scrollWheelController.setActive(false)
                if inlineEditingTextID != nil {
                    commitInlineTextEdit()
                }
            }
            dragInteraction = .none
            cropDragInitialRect = nil
        }
        .onChange(of: activeTool) { _, newTool in
            if newTool != .text, inlineEditingTextID != nil {
                commitInlineTextEdit()
            }
            if let newTool, newTool.supportsBrushSmear, redactBrushShape == .brush {
                prepareLiveRedactionCacheIfNeeded(for: newTool)
            }
        }
        .onChange(of: activeColorHex) { _, newHex in
            if let editID = inlineEditingTextID, var live = document.item(for: editID) {
                live.strokeHex = newHex
                _ = document.setItemLive(live)
            }
        }
        .onChange(of: activeFillStyle) { _, newFill in
            if let editID = inlineEditingTextID, var live = document.item(for: editID) {
                live.fillStyle = newFill
                _ = document.setItemLive(live)
            }
        }
        .onChange(of: activeLineWidthScale) { _, newScale in
            if let editID = inlineEditingTextID, var live = document.item(for: editID) {
                live.lineWidthScale = newScale
                _ = document.setItemLive(live)
            }
            if activeTool == .blur, redactBrushShape == .brush {
                prepareLiveRedactionCacheIfNeeded(for: .blur)
            }
        }
        .onChange(of: selectedItemID) { _, newID in
            if let editID = inlineEditingTextID, newID != editID {
                commitInlineTextEdit()
            }
        }
    }

    func syncBackdropIfNeeded(force: Bool) {
        let baseID = ObjectIdentifier(baseImage)
        let matchingPretransformed = matchingPretransformedImage
        let pretransformedID = matchingPretransformed.map(ObjectIdentifier.init)
        let signature = document.mosaicSignature
        let composites = document.compositeImages
        let transform = document.transform
        guard force
            || cachedBaseIdentity != baseID
            || cachedPretransformedIdentity != pretransformedID
            || cachedPixelSignature != signature
            || cachedCompositeSignature != composites
            || cachedTransform != transform else {
            return
        }
        cachedBaseIdentity = baseID
        cachedPretransformedIdentity = pretransformedID
        cachedPixelSignature = signature
        cachedCompositeSignature = composites
        cachedTransform = transform

        backdropRenderGeneration &+= 1
        let generation = backdropRenderGeneration
        backdropRenderTask?.cancel()
        backdropRenderTask = nil

        liveMosaicOverlayImage = nil
        liveBlurOverlayImage = nil
        liveBlurSigmaKey = 0
        liveErasePatchImage = nil
        liveErasePatchNormalizedRect = .zero

        if !transform.isIdentity && matchingPretransformed == nil && (awaitsExternalPretransformedBase || pretransformedBaseImage != nil) {
            return
        }

        if signature.isEmpty && composites.isEmpty {
            if transform.isIdentity {
                mosaicBackdrop = baseImage
                if let tool = activeTool, tool.supportsBrushSmear, redactBrushShape == .brush {
                    prepareLiveRedactionCacheIfNeeded(for: tool)
                }
                return
            }
            if let pretransformed = matchingPretransformed {
                mosaicBackdrop = pretransformed
                if let tool = activeTool, tool.supportsBrushSmear, redactBrushShape == .brush {
                    prepareLiveRedactionCacheIfNeeded(for: tool)
                }
                return
            }
        }

        let snapshot = document
        let source = baseImage
        let pretransformed = matchingPretransformed
        backdropRenderTask = Task { @MainActor in
            let worker = Task.detached(priority: .userInitiated) {
                if let pretransformed {
                    return snapshot.renderMosaicBackdrop(ontoTransformed: pretransformed)
                }
                return snapshot.renderMosaicBackdrop(onto: source)
            }
            let rendered = await withTaskCancellationHandler {
                await worker.value
            } onCancel: {
                worker.cancel()
            }
            guard !Task.isCancelled, backdropRenderGeneration == generation else { return }
            backdropRenderTask = nil
            mosaicBackdrop = rendered
            if let tool = activeTool, tool.supportsBrushSmear, redactBrushShape == .brush {
                prepareLiveRedactionCacheIfNeeded(for: tool)
            }
        }
    }

    func updateLiveSeamlessErasePreview(points: [CGPoint]) {
        guard !points.isEmpty else {
            liveErasePatchImage = nil
            liveErasePatchNormalizedRect = .zero
            return
        }
        if let rendered = CaptureAnnotationDocument.renderLiveBrushedSeamlessErasePatch(
            from: effectiveBackdrop,
            points: points,
            lineWidthScale: activeLineWidthScale
        ) {
            liveErasePatchImage = rendered.image
            liveErasePatchNormalizedRect = rendered.normalizedRect
        }
    }

    func prepareLiveRedactionCacheIfNeeded(for tool: CaptureAnnotationTool) {
        let backdrop = effectiveBackdrop
        let scale = max(1.0, CGFloat(min(backdrop.width, backdrop.height)) / 600.0)
        switch tool {
        case .mosaic:
            if liveMosaicOverlayImage == nil {
                liveMosaicOverlayImage = CaptureAnnotationDocument.makeFullMosaicImage(from: backdrop)
            }
        case .blur:
            let sigma = max(8.0, 14.0 * scale * max(0.75, min(2.0, activeLineWidthScale)))
            let key = Int(sigma.rounded())
            if liveBlurOverlayImage == nil || liveBlurSigmaKey != key {
                liveBlurOverlayImage = CaptureAnnotationDocument.makeFullBlurredImage(from: backdrop, sigma: sigma)
                liveBlurSigmaKey = key
            }
        default:
            break
        }
    }

    func commitInlineTextEdit() {
        guard let editID = inlineEditingTextID else { return }
        let trimmed = inlineEditingTextDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        let snapshot = inlineEditingUndoSnapshot
        inlineEditingTextID = nil
        inlineEditingUndoSnapshot = nil
        if trimmed.isEmpty {
            let existedBeforeEdit = snapshot?.contains(where: { $0.id == editID }) ?? true
            if existedBeforeEdit {
                if let snapshot {
                    document.restoreItemsLive(document.items.filter { $0.id != editID })
                    document.commitUndoCheckpoint(from: snapshot)
                } else {
                    _ = document.removeItem(id: editID)
                }
            } else {
                // Brand-new accidental blank click: discard cleanly without polluting undo stack.
                if let snapshot {
                    document.restoreItemsLive(snapshot)
                } else {
                    _ = document.removeItem(id: editID)
                }
            }
            if selectedItemID == editID {
                selectedItemID = nil
            }
        } else {
            if var live = document.item(for: editID) {
                live.text = trimmed
                _ = document.setItemLive(live)
            }
            if let snapshot {
                document.commitUndoCheckpoint(from: snapshot)
            }
        }
    }

    func canvasRedactionBrushDiameter(in fitted: CGRect) -> CGFloat {
        let backdrop = effectiveBackdrop
        let imgMin = CGFloat(min(backdrop.width, backdrop.height))
        let diameterPx = CaptureAnnotationDocument.redactionBrushDiameter(
            lineWidthScale: activeLineWidthScale,
            canvasMinDimension: imgMin
        )
        let pxToPt = fitted.width / max(1, CGFloat(backdrop.width))
        return max(8.0, diameterPx * pxToPt)
    }

    @ViewBuilder
    func inlineCanvasTextEditor(for item: CaptureAnnotationItem, in fitted: CGRect, scale: CGFloat) -> some View {
        let p1 = canvasPoint(item.startNormalized, in: fitted)
        let fontSize = max(14.0, 18.0 * scale * item.lineWidthScale)
        let padX: CGFloat = item.fillStyle == .filled ? 8 * scale : 4
        let padY: CGFloat = item.fillStyle == .filled ? 4 * scale : 2
        let textSwiftUIColor = CaptureAnnotationDocument.swiftUIColor(hex: item.strokeHex, alpha: item.opacity)
        let textNSColor = NSColor(
            srgbRed: CGFloat((item.strokeHex >> 16) & 0xFF) / 255.0,
            green: CGFloat((item.strokeHex >> 8) & 0xFF) / 255.0,
            blue: CGFloat(item.strokeHex & 0xFF) / 255.0,
            alpha: item.opacity
        )
        let maxAvailW = max(110, fitted.maxX - p1.x - 10)
        let minBoxW = min(maxAvailW, max(78, fontSize * 4.4))
        let sizingString = inlineEditingTextDraft.isEmpty ? " " : (inlineEditingTextDraft + " ")
        let clampedX = min(max(fitted.minX + 4, p1.x), max(fitted.minX + 4, fitted.maxX - minBoxW - 8))
        let clampedY = min(max(fitted.minY + 4, p1.y), max(fitted.minY + 4, fitted.maxY - fontSize - 18))

        ZStack(alignment: .topLeading) {
            // Hidden measurement text drives crisp auto-sizing of the dashed rectangle with zero input chrome
            Text(sizingString)
                .font(.system(size: fontSize, weight: .semibold))
                .fixedSize(horizontal: false, vertical: true)
                .frame(minWidth: minBoxW, maxWidth: maxAvailW, minHeight: fontSize * 1.28, alignment: .topLeading)
                .opacity(0)
                .allowsHitTesting(false)

            if inlineEditingTextDraft.isEmpty {
                Text(localize("capture.annotate.textPlaceholder"))
                    .font(.system(size: fontSize, weight: .semibold))
                    .foregroundStyle(textSwiftUIColor.opacity(0.42))
                    .lineLimit(1)
                    .allowsHitTesting(false)
            }

            JadeCanvasInlineTextEditor(
                text: $inlineEditingTextDraft,
                fontSize: fontSize,
                textColor: textNSColor,
                castsShadow: item.fillStyle != .filled,
                onCommit: { commitInlineTextEdit() },
                onCancelOrCommit: { commitInlineTextEdit() },
                onRequestWindowFocus: onBeginInlineTextEditing
            )
            .frame(minWidth: minBoxW, maxWidth: maxAvailW, minHeight: fontSize * 1.28)
        }
        .padding(.horizontal, padX)
        .padding(.vertical, padY)
        .background {
            if item.fillStyle == .filled {
                RoundedRectangle(cornerRadius: 6 * scale, style: .continuous)
                    .fill(Color.black.opacity(0.78))
            }
        }
        .overlay {
            ZStack {
                Rectangle()
                    .stroke(JadePalette.gemMid.opacity(0.92), style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
                GeometryReader { boxGeo in
                    let w = boxGeo.size.width
                    let h = boxGeo.size.height
                    ForEach(0..<4, id: \.self) { idx in
                        let cx: CGFloat = (idx == 0 || idx == 2) ? 0 : w
                        let cy: CGFloat = (idx < 2) ? 0 : h
                        Circle()
                            .fill(.white)
                            .overlay(Circle().strokeBorder(JadePalette.gemMid, lineWidth: 1.3))
                            .frame(width: 6, height: 6)
                            .position(x: cx, y: cy)
                    }
                }
                .allowsHitTesting(false)
            }
        }
        .fixedSize(horizontal: true, vertical: true)
        .offset(x: clampedX, y: clampedY)
        .onChange(of: inlineEditingTextDraft) { _, newValue in
            if var live = document.item(for: item.id), live.text != newValue {
                live.text = newValue
                _ = document.setItemLive(live)
            }
        }
    }

}
