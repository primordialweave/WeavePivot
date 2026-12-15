import AppKit
import SwiftUI
import WeaveDesignSystem
import WeaveMediaUI

struct CaptureStudioHistoryControls: View {
    @Binding var document: CaptureAnnotationDocument
    @Binding var selectedItemID: UUID?
    let localize: (String) -> String
    var shortcutsEnabled: Bool = true

    var body: some View {
        JadeIconGroup {
            JadeIconButton(
                icon: .undo,
                title: localize("gallery.asset.annotation.undo"),
                size: 30,
                standAlone: false,
                shortcut: "⌘Z"
            ) {
                if forwardTextFieldHistoryIfEditing(redo: false) { return }
                _ = document.undo()
                clearMissingSelection()
            }
            .disabled(!document.canUndo)
            .keyboardShortcut(shortcutsEnabled ? KeyboardShortcut("z", modifiers: .command) : nil)

            JadeIconButton(
                icon: .redo,
                title: localize("gallery.asset.annotation.redo"),
                size: 30,
                standAlone: false,
                shortcut: "⇧⌘Z"
            ) {
                if forwardTextFieldHistoryIfEditing(redo: true) { return }
                _ = document.redo()
                clearMissingSelection()
            }
            .disabled(!document.canRedo)
            .keyboardShortcut(shortcutsEnabled ? KeyboardShortcut("z", modifiers: [.shift, .command]) : nil)
        }
    }

    private func forwardTextFieldHistoryIfEditing(redo: Bool) -> Bool {
        guard NSApp?.currentEvent?.type == .keyDown,
              let textView = NSApp?.keyWindow?.firstResponder as? NSTextView else {
            return false
        }
        if redo {
            textView.undoManager?.redo()
        } else {
            textView.undoManager?.undo()
        }
        return true
    }

    private func clearMissingSelection() {
        if let selectedItemID, document.item(for: selectedItemID) == nil {
            self.selectedItemID = nil
        }
    }
}

struct CaptureStudioTransformControls<PrecisionTools: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var document: CaptureAnnotationDocument
    @Binding var cropSession: CaptureCropSessionState
    @Binding var activeTool: CaptureAnnotationTool?
    @Binding var selectedItemID: UUID?
    @Binding var foldCutAxis: CaptureFoldAxis?
    let localize: (String) -> String
    var onBeginCropOrFold: () -> Void = {}
    @ViewBuilder var precisionTools: () -> PrecisionTools

    var body: some View {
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
                        onBeginCropOrFold()
                        foldCutAxis = nil
                        activeTool = nil
                        selectedItemID = nil
                        cropSession.begin()
                    }
                }
            }
            .jadeHoverTrigger()

            JadeIconButton(icon: .rotateClockwise, title: localize("capture.transform.rotate90"), size: 28, standAlone: false) {
                cropSession.cancel()
                document.rotateClockwise90()
            }
            JadeIconButton(icon: .flipHorizontal, title: localize("capture.transform.flipH"), selected: document.transform.flipHorizontal, size: 28, standAlone: false) {
                cropSession.cancel()
                document.toggleFlipHorizontal()
            }
            JadeIconButton(icon: .flipVertical, title: localize("capture.transform.flipV"), selected: document.transform.flipVertical, size: 28, standAlone: false) {
                cropSession.cancel()
                document.toggleFlipVertical()
            }
            JadeIconButton(icon: .foldCutHorizontal, title: localize("capture.transform.foldHorizontal"), selected: foldCutAxis == .horizontal, size: 28, standAlone: false) {
                toggleFoldCut(.horizontal)
            }
            JadeIconButton(icon: .foldCutVertical, title: localize("capture.transform.foldVertical"), selected: foldCutAxis == .vertical, size: 28, standAlone: false) {
                toggleFoldCut(.vertical)
            }

            precisionTools()

            if !document.transform.isIdentity {
                JadeIconButton(icon: .resetTransform, title: localize("capture.transform.reset"), size: 28, standAlone: false) {
                    cropSession.cancel()
                    document.resetTransforms()
                }
            }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 3)
        .jadeSurface(.inset, radius: 13)
    }

    private func toggleFoldCut(_ axis: CaptureFoldAxis) {
        cropSession.cancel()
        onBeginCropOrFold()
        foldCutAxis = foldCutAxis == axis ? nil : axis
        if foldCutAxis != nil { activeTool = nil }
    }
}
