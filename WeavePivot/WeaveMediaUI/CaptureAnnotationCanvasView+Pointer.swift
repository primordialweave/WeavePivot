import AppKit
import SwiftUI

enum CaptureAnnotationCanvasPointer {
    case standard(PointerStyle?)
    case painting
    case eyedropper

    @MainActor private static let transparent = PointerStyle.image(
        Image(nsImage: NSImage(size: CGSize(width: 1, height: 1), flipped: false) { _ in true }),
        hotSpot: .topLeading
    )

    @MainActor var style: PointerStyle? {
        switch self {
        case .standard(let style): style
        case .painting, .eyedropper: Self.transparent
        }
    }
}

extension CaptureVectorAnnotationCanvas {
    func canvasPointer(at point: CGPoint?, in fitted: CGRect) -> CaptureAnnotationCanvasPointer {
        guard let point else { return .standard(nil) }
        let insideImage = fitted.contains(point)

        switch dragInteraction {
        case .cropping(.resizing(let handle)): return .standard(handle.pointerStyle)
        case .resizingHandle(_, let handle), .resizingComposite(_, let handle):
            return .standard(handle.pointerStyle(dragging: true))
        case .cropping(.moving), .movingItem, .movingComposite: return .standard(.grabActive)
        case .cropping(.creating): return .standard(.rectSelection)
        case .creatingFoldCut(let axis): return .standard(axis.pointerStyle)
        case .inspectingPrecision:
            return isEyedropperActive && insideImage ? .eyedropper : .standard(.rectSelection)
        case .creatingAnnotation(let tool):
            return insideImage ? drawingPointer(for: tool) : .standard(nil)
        case .none: break
        }

        if isCropping, let cropDraftRect {
            switch cropDragMode(at: point, in: fitted, draft: cropDraftRect.wrappedValue) {
            case .resizing(let handle): return .standard(handle.pointerStyle)
            case .moving: return .standard(insideImage ? .grabIdle : nil)
            case .creating: return .standard(insideImage ? .rectSelection : nil)
            }
        }
        if onInspectNormalizedPoint != nil {
            guard insideImage else { return .standard(nil) }
            return isEyedropperActive ? .eyedropper : .standard(.rectSelection)
        }
        if let foldCutAxis {
            return .standard(insideImage ? foldCutAxis.pointerStyle : nil)
        }
        // Inline NSTextView supplies its own text pointer while editing.
        guard inlineEditingTextID == nil else { return .standard(nil) }
        if let selectedItemID {
            if let item = document.item(for: selectedItemID),
               let handle = hitTestHandle(of: item, atCanvasPoint: point, in: fitted) {
                return .standard(handle.pointerStyle(dragging: false))
            }
            if let layer = document.compositeImage(for: selectedItemID),
               let handle = hitTestCompositeHandle(of: layer, atCanvasPoint: point, in: fitted) {
                return .standard(handle.pointerStyle(dragging: false))
            }
        }

        guard insideImage else { return .standard(nil) }
        if !isActivePaintingBrush {
            let normalized = normalizedPoint(point, in: fitted)
            if document.hitTest(at: normalized) != nil || document.hitTestCompositeImage(at: normalized) != nil {
                return .standard(.grabIdle)
            }
        }
        return activeTool.map(drawingPointer(for:)) ?? .standard(nil)
    }

    func cropDragMode(at point: CGPoint, in fitted: CGRect, draft: CGRect) -> CaptureCropDragMode {
        let rect = CaptureCropGeometry.sanitized(draft)
        if let handle = hitTestCropHandle(for: rect, atCanvasPoint: point, in: fitted) {
            return .resizing(handle)
        }
        if !CaptureCropGeometry.isFullImage(rect), rect.contains(normalizedPoint(point, in: fitted)) {
            return .moving
        }
        return .creating
    }

    private func drawingPointer(for tool: CaptureAnnotationTool) -> CaptureAnnotationCanvasPointer {
        if tool.isFreehandPath || tool.usesCircularBrush(redactShape: redactBrushShape) {
            return .painting
        }
        switch tool {
        case .text: return .standard(.horizontalText)
        case .magnifier: return .standard(.zoomIn)
        default: return .standard(.rectSelection)
        }
    }
}

private extension CaptureFoldAxis {
    var pointerStyle: PointerStyle {
        self == .horizontal ? .rowResize : .columnResize
    }
}

private extension CaptureCropHandle {
    var pointerStyle: PointerStyle {
        let position: FrameResizePosition
        switch self {
        case .topLeft: position = .topLeading
        case .topCenter: position = .top
        case .topRight: position = .topTrailing
        case .middleLeft: position = .leading
        case .middleRight: position = .trailing
        case .bottomLeft: position = .bottomLeading
        case .bottomCenter: position = .bottom
        case .bottomRight: position = .bottomTrailing
        }
        return .frameResize(position: position)
    }
}

private extension CaptureAnnotationHandle {
    func pointerStyle(dragging: Bool) -> PointerStyle {
        switch self {
        case .topLeft: CaptureCropHandle.topLeft.pointerStyle
        case .topCenter: CaptureCropHandle.topCenter.pointerStyle
        case .topRight: CaptureCropHandle.topRight.pointerStyle
        case .middleLeft: CaptureCropHandle.middleLeft.pointerStyle
        case .middleRight: CaptureCropHandle.middleRight.pointerStyle
        case .bottomLeft: CaptureCropHandle.bottomLeft.pointerStyle
        case .bottomCenter: CaptureCropHandle.bottomCenter.pointerStyle
        case .bottomRight: CaptureCropHandle.bottomRight.pointerStyle
        case .arrowStart, .arrowEnd, .curveControl: dragging ? .grabActive : .grabIdle
        }
    }
}
