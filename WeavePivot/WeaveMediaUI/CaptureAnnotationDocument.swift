import AppKit
import CoreGraphics
import CoreImage
import CoreText
import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers


/// Complete history snapshot capturing vector annotations, non-destructive composite images, transforms, and Song-Porcelain gallery frame.
struct CaptureDocumentSnapshot: Equatable, Sendable {
    let items: [CaptureAnnotationItem]
    let compositeImages: [CaptureCompositeImageLayer]
    let transform: CaptureCanvasTransform
    let galleryFrame: CaptureGalleryFrameConfig?
}

/// Pure non-destructive layer, multi-image composition, transform & gallery-frame document (`CAP-02`, `CAP-P0-03`, `CAP-P1-04..05`, `CAP-P2-01..02`, `CAP-P3-01`).
public struct CaptureAnnotationDocument: Codable, Sendable, Equatable {
    public static let currentSchemaVersion = 2

    public var schemaVersion: Int = CaptureAnnotationDocument.currentSchemaVersion
    public internal(set) var items: [CaptureAnnotationItem] = []
    public internal(set) var compositeImages: [CaptureCompositeImageLayer] = []
    public internal(set) var transform: CaptureCanvasTransform = CaptureCanvasTransform()
    public internal(set) var galleryFrame: CaptureGalleryFrameConfig? = nil

    var undoStack: [CaptureDocumentSnapshot] = []
    var redoStack: [CaptureDocumentSnapshot] = []

    enum CodingKeys: String, CodingKey {
        case schemaVersion, items, compositeImages, transform, galleryFrame
    }

    public init(
        items: [CaptureAnnotationItem] = [],
        compositeImages: [CaptureCompositeImageLayer] = [],
        transform: CaptureCanvasTransform = CaptureCanvasTransform(),
        galleryFrame: CaptureGalleryFrameConfig? = nil
    ) {
        self.items = items
        self.compositeImages = compositeImages
        self.transform = transform
        self.galleryFrame = galleryFrame
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        self.items = try c.decodeIfPresent([CaptureAnnotationItem].self, forKey: .items) ?? []
        self.compositeImages = try c.decodeIfPresent([CaptureCompositeImageLayer].self, forKey: .compositeImages) ?? []
        self.transform = try c.decodeIfPresent(CaptureCanvasTransform.self, forKey: .transform) ?? CaptureCanvasTransform()
        self.galleryFrame = try c.decodeIfPresent(CaptureGalleryFrameConfig.self, forKey: .galleryFrame)
        self.undoStack = []
        self.redoStack = []
    }

    public static func == (lhs: CaptureAnnotationDocument, rhs: CaptureAnnotationDocument) -> Bool {
        lhs.schemaVersion == rhs.schemaVersion
            && lhs.items == rhs.items
            && lhs.compositeImages == rhs.compositeImages
            && lhs.transform == rhs.transform
            && lhs.galleryFrame == rhs.galleryFrame
    }

    public var isEmpty: Bool {
        items.isEmpty && compositeImages.isEmpty && transform.isIdentity && (galleryFrame?.isEnabled != true)
    }
    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }

    /// Next sequential step badge number (`1, 2, 3...`) for `.stepCounter` (`CAP-P1-04`).
    public var nextStepNumber: Int {
        (items.filter { $0.tool == .stepCounter }.map(\.stepNumber).max() ?? 0) + 1
    }

    /// Lightweight fingerprint of pixel-affecting layers (`mosaic`, `blur`, `spotlight`, `magnifier`) so interactive editors
    /// only re-rasterize the backdrop when pixel layers or canvas transforms change (`CAP-P0-03`, `CAP-P1-04`).
    public var mosaicSignature: [CaptureAnnotationItem] {
        items.filter { $0.tool.affectsBackdropPixels }
    }

    public mutating func append(_ item: CaptureAnnotationItem) {
        pushUndoSnapshot(currentSnapshot)
        items.append(item)
    }

    @discardableResult
    public mutating func updateItem(id: UUID, _ mutate: (inout CaptureAnnotationItem) -> Void) -> Bool {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return false }
        let before = currentSnapshot
        mutate(&items[idx])
        guard items != before.items else { return false }
        pushUndoSnapshot(before)
        return true
    }

    @discardableResult
    public mutating func setItemLive(_ updated: CaptureAnnotationItem) -> Bool {
        guard let idx = items.firstIndex(where: { $0.id == updated.id }) else { return false }
        items[idx] = updated
        return true
    }

    /// Inserts an item live during `⌥`-drag cloning or in-place text creation without pushing an extra undo checkpoint until commit.
    public mutating func insertItemLive(_ item: CaptureAnnotationItem) {
        items.append(item)
    }

    /// Replaces the live items array without pushing an undo checkpoint (used to discard cancelled in-place text drafts cleanly).
    public mutating func restoreItemsLive(_ nextItems: [CaptureAnnotationItem]) {
        items = nextItems
    }

    public mutating func commitUndoCheckpoint(from snapshotItems: [CaptureAnnotationItem]) {
        guard snapshotItems != items else { return }
        pushUndoSnapshot(
            CaptureDocumentSnapshot(
                items: snapshotItems,
                compositeImages: compositeImages,
                transform: transform,
                galleryFrame: galleryFrame
            )
        )
    }

    // MARK: - Non-Destructive Multi-Image Composition (`CAP-P3-01`)

    public mutating func appendCompositeImage(_ layer: CaptureCompositeImageLayer) {
        pushUndoSnapshot(currentSnapshot)
        compositeImages.append(layer)
    }

    @discardableResult
    public mutating func setCompositeImageLive(_ updated: CaptureCompositeImageLayer) -> Bool {
        guard let idx = compositeImages.firstIndex(where: { $0.id == updated.id }) else { return false }
        compositeImages[idx] = updated
        return true
    }

    public mutating func commitCompositeImageUndoCheckpoint(from snapshotLayers: [CaptureCompositeImageLayer]) {
        guard snapshotLayers != compositeImages else { return }
        pushUndoSnapshot(
            CaptureDocumentSnapshot(
                items: items,
                compositeImages: snapshotLayers,
                transform: transform,
                galleryFrame: galleryFrame
            )
        )
    }

    @discardableResult
    public mutating func removeCompositeImage(id: UUID) -> Bool {
        guard let idx = compositeImages.firstIndex(where: { $0.id == id }) else { return false }
        pushUndoSnapshot(currentSnapshot)
        compositeImages.remove(at: idx)
        return true
    }

    public func hitTestCompositeImage(at normalizedPoint: CGPoint, tolerance: CGFloat = 0.014) -> UUID? {
        for layer in compositeImages.reversed() {
            if layer.hitTest(normalizedPoint: normalizedPoint, tolerance: tolerance) {
                return layer.id
            }
        }
        return nil
    }

    public func compositeImage(for id: UUID) -> CaptureCompositeImageLayer? {
        compositeImages.first { $0.id == id }
    }

    @discardableResult
    public mutating func removeItem(id: UUID) -> Bool {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return false }
        pushUndoSnapshot(currentSnapshot)
        items.remove(at: idx)
        return true
    }

    // MARK: - Non-Destructive Canvas Transforms (`CAP-P1-05`)

    public mutating func setCropRect(_ rect: CGRect?) {
        let next = rect.map(CaptureCanvasTransform.sanitizedCropRect)
        guard transform.cropRectNormalized != next else { return }
        pushUndoSnapshot(currentSnapshot)
        transform.cropRectNormalized = next
    }

    /// Applies an interactive normalized crop (`rectInCurrentCanvas`, in `0...1` coordinates of the currently displayed canvas):
    /// - Composes non-destructively onto any existing crop, fold cuts, rotation, and flip transforms.
    /// - Synchronizes all existing vector annotations (`items`) and composite layers (`compositeImages`) into the new cropped `[0, 1]` space.
    /// - Pushes a single atomic undo snapshot so Undo/Redo restores both bitmap transform and annotation coordinates together (`CAP-P1-05`).
    @discardableResult
    public mutating func applyCrop(_ rectInCurrentCanvas: CGRect) -> Bool {
        let sanitized = CaptureCropGeometry.sanitized(rectInCurrentCanvas)
        guard !CaptureCropGeometry.isFullImage(sanitized) else { return false }

        pushUndoSnapshot(currentSnapshot)

        // 1. Map the crop rect from current oriented canvas space back to pre-orientation normalized space.
        var preOrientCrop = CaptureCropGeometry.inverseOrientRect(
            sanitized,
            quarterTurns: transform.quarterTurns,
            flipHorizontal: transform.flipHorizontal,
            flipVertical: transform.flipVertical
        )

        // 2. Map through any active fold cuts (updating/pruning fold cuts relative to the cropped bounds).
        if !transform.foldCuts.isEmpty {
            let xMapped = CaptureCropGeometry.mapIntervalThroughFoldCuts(
                minVal: preOrientCrop.minX,
                maxVal: preOrientCrop.maxX,
                cuts: transform.foldCuts,
                axis: .vertical
            )
            let yMapped = CaptureCropGeometry.mapIntervalThroughFoldCuts(
                minVal: preOrientCrop.minY,
                maxVal: preOrientCrop.maxY,
                cuts: xMapped.remainingCuts,
                axis: .horizontal
            )
            preOrientCrop = CaptureCropGeometry.sanitized(
                CGRect(
                    x: xMapped.minOrig,
                    y: yMapped.minOrig,
                    width: xMapped.maxOrig - xMapped.minOrig,
                    height: yMapped.maxOrig - yMapped.minOrig
                )
            )
            transform.foldCuts = yMapped.remainingCuts
        }

        // 3. Compose onto existing crop rect non-destructively (supports nested / sequential cropping).
        transform.cropRectNormalized = CaptureCropGeometry.composeCropRect(
            preOrientCrop,
            onto: transform.cropRectNormalized
        )

        // 4. Synchronize all existing annotations & composite image layers into the new cropped canvas space.
        items = items.compactMap { CaptureCropGeometry.remapItem($0, intoCrop: sanitized) }
        compositeImages = compositeImages.compactMap { CaptureCropGeometry.remapCompositeLayer($0, intoCrop: sanitized) }
        return true
    }

    public mutating func rotateClockwise90() {
        pushUndoSnapshot(currentSnapshot)
        transform.quarterTurns = (transform.quarterTurns + 1) % 4
    }

    public mutating func toggleFlipHorizontal() {
        pushUndoSnapshot(currentSnapshot)
        transform.flipHorizontal.toggle()
    }

    public mutating func toggleFlipVertical() {
        pushUndoSnapshot(currentSnapshot)
        transform.flipVertical.toggle()
    }

    public mutating func appendFoldCut(_ cut: CaptureFoldCut) {
        pushUndoSnapshot(currentSnapshot)
        transform.foldCuts.append(cut)
    }

    public mutating func resetTransforms() {
        guard !transform.isIdentity else { return }
        pushUndoSnapshot(currentSnapshot)
        transform = CaptureCanvasTransform()
    }

    /// Updates or disables the non-destructive Song-Porcelain Gallery Frame (`CAP-P2-02`).
    public mutating func setGalleryFrame(_ config: CaptureGalleryFrameConfig?) {
        let normalized: CaptureGalleryFrameConfig? = (config?.isEnabled == true) ? config : nil
        guard galleryFrame != normalized else { return }
        pushUndoSnapshot(currentSnapshot)
        galleryFrame = normalized
    }

    @discardableResult
    public mutating func undo() -> Bool {
        guard let previous = undoStack.popLast() else { return false }
        redoStack.append(currentSnapshot)
        items = previous.items
        compositeImages = previous.compositeImages
        transform = previous.transform
        galleryFrame = previous.galleryFrame
        return true
    }

    @discardableResult
    public mutating func redo() -> Bool {
        guard let next = redoStack.popLast() else { return false }
        undoStack.append(currentSnapshot)
        items = next.items
        compositeImages = next.compositeImages
        transform = next.transform
        galleryFrame = next.galleryFrame
        return true
    }

    public mutating func clearAll() {
        guard !isEmpty else { return }
        pushUndoSnapshot(currentSnapshot)
        items.removeAll()
        compositeImages.removeAll()
        transform = CaptureCanvasTransform()
        galleryFrame = nil
    }

    public func hitTest(at normalizedPoint: CGPoint, tolerance: CGFloat = 0.026) -> UUID? {
        for item in items.reversed() {
            if item.hitTest(normalizedPoint: normalizedPoint, tolerance: tolerance) {
                return item.id
            }
        }
        return nil
    }

    public func item(for id: UUID) -> CaptureAnnotationItem? {
        items.first { $0.id == id }
    }

    public func encodedJSON() -> String? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(self) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public static func decodeJSON(_ raw: String) -> CaptureAnnotationDocument? {
        guard let data = raw.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(CaptureAnnotationDocument.self, from: data)
    }

    var currentSnapshot: CaptureDocumentSnapshot {
        CaptureDocumentSnapshot(
            items: items,
            compositeImages: compositeImages,
            transform: transform,
            galleryFrame: galleryFrame
        )
    }

    private mutating func pushUndoSnapshot(_ snapshot: CaptureDocumentSnapshot) {
        undoStack.append(snapshot)
        if undoStack.count > 100 {
            undoStack.removeFirst(undoStack.count - 100)
        }
        redoStack.removeAll()
    }

    /// Downscales a `CGImage` proportionally if either edge exceeds `maxDimension`.
    public static func downscaleIfNeeded(_ image: CGImage, maxDimension: Int) -> CGImage {
        let maxEdge = max(image.width, image.height)
        guard maxDimension >= 32, maxEdge > maxDimension else { return image }
        let ratio = CGFloat(maxDimension) / CGFloat(maxEdge)
        let targetW = max(2, Int((CGFloat(image.width) * ratio).rounded()))
        let targetH = max(2, Int((CGFloat(image.height) * ratio).rounded()))
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: targetW,
            height: targetH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return image
        }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: targetW, height: targetH))
        return ctx.makeImage() ?? image
    }

}
