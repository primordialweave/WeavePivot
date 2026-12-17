import AppKit
import ApplicationServices
import CoreGraphics
import Foundation
import Observation
import SwiftUI
import Vision
import WeaveKernelCore
import WeaveServices
import WeaveDesignSystem
import WeaveMediaUI

/// Scroll direction supported by the Scrolling Capture Engine (`CAP-P2-03`).
public enum CaptureScrollDirection: String, CaseIterable, Codable, Sendable, Equatable {
    case vertical
    case horizontal
}

/// Per-frame registration outcome emitted by `CaptureScrollStitcher` (`CAP-P2-03`).
public enum CaptureScrollStitchStatus: Equatable, Sendable {
    case seeded
    case stitched(deltaPixels: Int)
    case unchanged
    case scrollingTooFast
    case memoryCapReached
}

/// Pure deterministic vertical & horizontal scrolling long-screenshot stitcher (`CAP-P2-03`).
/// Uses Apple Vision hardware-accelerated `VNTranslationalImageRegistrationRequest` paired with
/// a deterministic strip-SAD verifier, sticky header/footer trimming, head/tail trim, and a soft memory ceiling.
public struct CaptureScrollStitcher: Sendable {
    public let direction: CaptureScrollDirection
    public let maxOutputDimension: Int
    public let maxOutputPixels: Int

    private var strips: [CGImage] = []
    private var totalPixelWidth: Int = 0
    private var totalPixelHeight: Int = 0
    public private(set) var lastFrame: CGImage?
    public private(set) var frameCount: Int = 0
    public private(set) var stickyHeaderPixels: Int = 0
    public var headTrimFraction: CGFloat = 0.0
    public var tailTrimFraction: CGFloat = 0.0

    public init(
        direction: CaptureScrollDirection = .vertical,
        maxOutputDimension: Int = 16_000,
        maxOutputPixels: Int = 28_000_000
    ) {
        self.direction = direction
        self.maxOutputDimension = max(512, maxOutputDimension)
        self.maxOutputPixels = max(1_000_000, maxOutputPixels)
    }

    /// Number of raw strip slices retained for single-pass final compositing (`P2-16`).
    public var stripCount: Int {
        strips.count
    }

    /// Lazily composes all retained strips in a single $O(N)$ pass instead of $O(N^2)$ per-frame redraws (`P2-16`).
    public var stitchedImage: CGImage? {
        composeAllStrips()
    }

    public var currentPixelSize: CGSize {
        guard totalPixelWidth > 0, totalPixelHeight > 0 else { return .zero }
        return CGSize(width: totalPixelWidth, height: totalPixelHeight)
    }

    /// Registers a newly captured frame and appends only the newly revealed content strip in $O(\text{strip})$ time (`P2-16`).
    @discardableResult
    public mutating func appendFrame(_ frame: CGImage) -> CaptureScrollStitchStatus {
        guard frame.width >= 16, frame.height >= 16 else { return .unchanged }
        guard let prev = lastFrame, !strips.isEmpty else {
            strips = [frame]
            totalPixelWidth = frame.width
            totalPixelHeight = frame.height
            lastFrame = frame
            frameCount = 1
            return .seeded
        }
        guard prev.width == frame.width && prev.height == frame.height else {
            return .unchanged
        }

        // 1. Detect sticky header/leading bar on first real movement so repeated navbars are excluded cleanly.
        let stickyLead = detectStickyLeadingMargin(previous: prev, next: frame)
        stickyHeaderPixels = max(stickyHeaderPixels, stickyLead)

        // 2. Estimate forward scroll shift along active axis (Vision FFT + deterministic strip verification).
        guard let shift = estimateForwardShift(previous: prev, next: frame, stickyLead: stickyLead) else {
            return .scrollingTooFast
        }
        if shift <= 2 {
            return .unchanged
        }

        let span = direction == .vertical ? frame.height : frame.width
        let maxSafeShift = Int(CGFloat(span - stickyLead) * 0.88)
        if shift > maxSafeShift {
            return .scrollingTooFast
        }

        // 3. Enforce memory protection ceiling.
        let nextW = direction == .horizontal ? totalPixelWidth + shift : totalPixelWidth
        let nextH = direction == .vertical ? totalPixelHeight + shift : totalPixelHeight
        if nextW > maxOutputDimension || nextH > maxOutputDimension || (nextW * nextH) > maxOutputPixels {
            return .memoryCapReached
        }

        guard let slice = cropNewStrip(from: frame, shift: shift) else {
            return .unchanged
        }
        strips.append(slice)
        totalPixelWidth = nextW
        totalPixelHeight = nextH
        lastFrame = frame
        frameCount += 1
        return .stitched(deltaPixels: shift)
    }

    /// Returns the stitched image after applying optional non-destructive head & tail trimming (`CAP-P2-03`).
    public func finalTrimmedImage() -> CGImage? {
        guard let img = composeAllStrips() else { return nil }
        let lo = min(0.45, max(0.0, headTrimFraction))
        let hi = min(0.45, max(0.0, tailTrimFraction))
        guard lo + hi > 0.001, lo + hi < 0.92 else { return img }

        switch direction {
        case .vertical:
            let y = Int((lo * CGFloat(img.height)).rounded())
            let h = max(8, img.height - y - Int((hi * CGFloat(img.height)).rounded()))
            return img.cropping(to: CGRect(x: 0, y: y, width: img.width, height: h)) ?? img
        case .horizontal:
            let x = Int((lo * CGFloat(img.width)).rounded())
            let w = max(8, img.width - x - Int((hi * CGFloat(img.width)).rounded()))
            return img.cropping(to: CGRect(x: x, y: 0, width: w, height: img.height)) ?? img
        }
    }

    /// Renders a compact live HUD thumbnail directly from retained strips without allocating full-resolution intermediate canvases.
    public func makePreviewThumbnail(maxDimension: Int = 360) -> CGImage? {
        guard !strips.isEmpty, totalPixelWidth > 0, totalPixelHeight > 0 else { return nil }
        let maxSide = max(totalPixelWidth, totalPixelHeight)
        let scale = maxSide > maxDimension ? CGFloat(maxDimension) / CGFloat(maxSide) : 1.0
        let outW = max(1, Int((CGFloat(totalPixelWidth) * scale).rounded()))
        let outH = max(1, Int((CGFloat(totalPixelHeight) * scale).rounded()))
        return composeStrips(outputWidth: outW, outputHeight: outH)
    }

    private func cropNewStrip(from nextFrame: CGImage, shift: Int) -> CGImage? {
        switch direction {
        case .vertical:
            let sliceRect = CGRect(x: 0, y: nextFrame.height - shift, width: nextFrame.width, height: shift)
            return nextFrame.cropping(to: sliceRect)
        case .horizontal:
            let sliceRect = CGRect(x: nextFrame.width - shift, y: 0, width: shift, height: nextFrame.height)
            return nextFrame.cropping(to: sliceRect)
        }
    }

    private func composeAllStrips() -> CGImage? {
        guard !strips.isEmpty else { return nil }
        if strips.count == 1 { return strips[0] }
        return composeStrips(outputWidth: totalPixelWidth, outputHeight: totalPixelHeight)
    }

    private func composeStrips(outputWidth outW: Int, outputHeight outH: Int) -> CGImage? {
        guard !strips.isEmpty, outW > 0, outH > 0, totalPixelWidth > 0, totalPixelHeight > 0 else { return nil }
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil, width: outW, height: outH, bitsPerComponent: 8, bytesPerRow: 0,
            space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }
        ctx.interpolationQuality = .medium
        let scaleX = CGFloat(outW) / CGFloat(totalPixelWidth)
        let scaleY = CGFloat(outH) / CGFloat(totalPixelHeight)
        switch direction {
        case .vertical:
            // CoreGraphics origin is bottom-left: first strip sits at the top (highest y).
            var topRemaining = totalPixelHeight
            for strip in strips {
                topRemaining -= strip.height
                let rect = CGRect(
                    x: 0,
                    y: CGFloat(topRemaining) * scaleY,
                    width: CGFloat(outW),
                    height: CGFloat(strip.height) * scaleY
                )
                ctx.draw(strip, in: rect)
            }
        case .horizontal:
            var xOffset = 0
            for strip in strips {
                let rect = CGRect(
                    x: CGFloat(xOffset) * scaleX,
                    y: 0,
                    width: CGFloat(strip.width) * scaleX,
                    height: CGFloat(outH)
                )
                ctx.draw(strip, in: rect)
                xOffset += strip.width
            }
        }
        return ctx.makeImage()
    }

    private func estimateForwardShift(previous: CGImage, next: CGImage, stickyLead: Int) -> Int? {
        // 1. Deterministic strip-SAD matcher (works identically for synthetic & real screenshots, sub-millisecond!)
        if let stripShift = estimateStripSADShift(previous: previous, next: next, stickyLead: stickyLead) {
            return stripShift
        }

        // 2. Hardware-accelerated Vision translational FFT fallback
        let interiorPrev: CGImage
        let interiorNext: CGImage
        if stickyLead > 0 {
            let cropRect: CGRect = direction == .vertical
                ? CGRect(x: 0, y: stickyLead, width: previous.width, height: max(16, previous.height - stickyLead))
                : CGRect(x: stickyLead, y: 0, width: max(16, previous.width - stickyLead), height: previous.height)
            interiorPrev = previous.cropping(to: cropRect) ?? previous
            interiorNext = next.cropping(to: cropRect) ?? next
        } else {
            interiorPrev = previous
            interiorNext = next
        }

        let request = VNTranslationalImageRegistrationRequest(targetedCGImage: interiorNext, options: [:])
        let handler = VNImageRequestHandler(cgImage: interiorPrev, options: [:])
        guard (try? handler.perform([request])) != nil,
              let obs = request.results?.first as? VNImageTranslationAlignmentObservation else {
            return nil
        }
        let tx = obs.alignmentTransform.tx
        let ty = obs.alignmentTransform.ty
        switch direction {
        case .vertical:
            // When scrolling down, content moves upward in image coordinates -> positive ty in Vision bottom-left coords.
            return Int(ty.rounded())
        case .horizontal:
            // When scrolling right, content moves leftward -> negative tx.
            return Int((-tx).rounded())
        }
    }

    /// Fast downsampled strip SAD matcher: searches where the interior strip of `next` matches inside `previous`.
    private func estimateStripSADShift(previous: CGImage, next: CGImage, stickyLead: Int) -> Int? {
        let w = previous.width
        let h = previous.height
        let sampleCols = min(64, max(16, w / 4))
        let sampleRows = min(64, max(16, h / 4))

        switch direction {
        case .vertical:
            guard let prevRowBuf = renderRowProjections(previous, sampleCols: sampleCols),
                  let nextRowBuf = renderRowProjections(next, sampleCols: sampleCols) else {
                return nil
            }
            let startRow = min(h - 16, stickyLead + 4)
            let templateH = min(40, max(12, (h - startRow) / 4))
            guard startRow + templateH < h else { return nil }

            let maxSearchShift = Int(CGFloat(h - startRow - templateH) * 0.92)
            guard maxSearchShift > 2 else { return nil }

            var bestShift = 0
            var bestError = Double.greatestFiniteMagnitude
            var zeroError = Double.greatestFiniteMagnitude

            for shift in 0...maxSearchShift {
                var err = 0
                for dy in 0..<templateH {
                    let prevRow = (startRow + shift + dy) * sampleCols
                    let nextRow = (startRow + dy) * sampleCols
                    for x in 0..<sampleCols {
                        err += abs(Int(prevRowBuf[prevRow + x]) - Int(nextRowBuf[nextRow + x]))
                    }
                }
                let avgErr = Double(err) / Double(templateH * sampleCols)
                if shift == 0 { zeroError = avgErr }
                if avgErr < bestError {
                    bestError = avgErr
                    bestShift = shift
                }
            }
            if zeroError < 1.5 { return 0 }
            // Require a confident visual lock (average gray delta < 14/255).
            return bestError < 14.0 ? bestShift : nil

        case .horizontal:
            guard let prevColBuf = renderColProjections(previous, sampleRows: sampleRows),
                  let nextColBuf = renderColProjections(next, sampleRows: sampleRows) else {
                return nil
            }
            let startCol = min(w - 16, stickyLead + 4)
            let templateW = min(40, max(12, (w - startCol) / 4))
            guard startCol + templateW < w else { return nil }

            let maxSearchShift = Int(CGFloat(w - startCol - templateW) * 0.92)
            guard maxSearchShift > 2 else { return nil }

            var bestShift = 0
            var bestError = Double.greatestFiniteMagnitude
            var zeroError = Double.greatestFiniteMagnitude

            for shift in 0...maxSearchShift {
                var err = 0
                for dx in 0..<templateW {
                    let prevCol = (startCol + shift + dx) * sampleRows
                    let nextCol = (startCol + dx) * sampleRows
                    for y in 0..<sampleRows {
                        err += abs(Int(prevColBuf[prevCol + y]) - Int(nextColBuf[nextCol + y]))
                    }
                }
                let avgErr = Double(err) / Double(templateW * sampleRows)
                if shift == 0 { zeroError = avgErr }
                if avgErr < bestError {
                    bestError = avgErr
                    bestShift = shift
                }
            }
            if zeroError < 1.5 { return 0 }
            return bestError < 14.0 ? bestShift : nil
        }
    }

    private func detectStickyLeadingMargin(previous: CGImage, next: CGImage) -> Int {
        switch direction {
        case .vertical:
            let limit = min(140, previous.height / 5)
            guard limit >= 8,
                  let p = renderRowProjections(previous, sampleCols: 32),
                  let n = renderRowProjections(next, sampleCols: 32) else { return 0 }
            var sameRows = 0
            for y in 0..<limit {
                var diff = 0
                let row = y * 32
                for x in 0..<32 { diff += abs(Int(p[row + x]) - Int(n[row + x])) }
                if Double(diff) / 32.0 < 2.0 { sameRows += 1 } else { break }
            }
            // Only count as sticky header if at least 12px matched identically at the top and content below actually changed.
            return (sameRows >= 12 && sameRows < limit) ? sameRows : 0

        case .horizontal:
            let limit = min(160, previous.width / 5)
            guard limit >= 8,
                  let p = renderColProjections(previous, sampleRows: 32),
                  let n = renderColProjections(next, sampleRows: 32) else { return 0 }
            var sameCols = 0
            for x in 0..<limit {
                var diff = 0
                let col = x * 32
                for y in 0..<32 { diff += abs(Int(p[col + y]) - Int(n[col + y])) }
                if Double(diff) / 32.0 < 2.0 { sameCols += 1 } else { break }
            }
            return (sameCols >= 12 && sameCols < limit) ? sameCols : 0
        }
    }

    /// Renders `image` at `(sampleCols × image.height)` grayscale so every image row is indexed at `y * sampleCols + x`.
    private func renderRowProjections(_ image: CGImage, sampleCols: Int) -> [UInt8]? {
        let h = image.height
        var buf = [UInt8](repeating: 0, count: sampleCols * h)
        let cs = CGColorSpaceCreateDeviceGray()
        let ok: Bool = buf.withUnsafeMutableBytes { ptr in
            guard let base = ptr.baseAddress,
                  let ctx = CGContext(
                      data: base, width: sampleCols, height: h, bitsPerComponent: 8, bytesPerRow: sampleCols,
                      space: cs, bitmapInfo: CGImageAlphaInfo.none.rawValue
                  ) else { return false }
            ctx.interpolationQuality = .low
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: sampleCols, height: h))
            return true
        }
        return ok ? buf : nil
    }

    /// Renders `image` at `(image.width × sampleRows)` grayscale transposed into column-major `x * sampleRows + y`.
    private func renderColProjections(_ image: CGImage, sampleRows: Int) -> [UInt8]? {
        let w = image.width
        var rowMajor = [UInt8](repeating: 0, count: w * sampleRows)
        let cs = CGColorSpaceCreateDeviceGray()
        let ok: Bool = rowMajor.withUnsafeMutableBytes { ptr in
            guard let base = ptr.baseAddress,
                  let ctx = CGContext(
                      data: base, width: w, height: sampleRows, bitsPerComponent: 8, bytesPerRow: w,
                      space: cs, bitmapInfo: CGImageAlphaInfo.none.rawValue
                  ) else { return false }
            ctx.interpolationQuality = .low
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: sampleRows))
            return true
        }
        guard ok else { return nil }
        var colMajor = [UInt8](repeating: 0, count: w * sampleRows)
        for y in 0..<sampleRows {
            let rowOff = y * w
            for x in 0..<w {
                colMajor[x * sampleRows + y] = rowMajor[rowOff + x]
            }
        }
        return colMajor
    }
}

/// Live observable state for the floating Scrolling Capture side HUD (`CAP-P2-03`).
@MainActor
@Observable
final class CaptureScrollingHUDState {
    var direction: CaptureScrollDirection = .vertical
    var previewImage: CGImage?
    var pixelWidth: Int = 0
    var pixelHeight: Int = 0
    var isScrollingTooFast: Bool = false
    var reachedMemoryCap: Bool = false
    var autoScrollEnabled: Bool = false
    var isAccessibilityAvailable: Bool = false
}

/// Floating Liquid Celadon side preview HUD for active scrolling long-screenshot sessions (`CAP-P2-03`).
final class CaptureScrollingHUDPanel: NSPanel {
    override var canBecomeKey: Bool { true }

    init(
        state: CaptureScrollingHUDState,
        anchorRegion: CaptureRegion,
        localize: @escaping (String) -> String,
        onToggleDirection: @escaping @MainActor (CaptureScrollDirection) -> Void,
        onToggleAutoScroll: @escaping @MainActor () -> Void,
        onFinish: @escaping @MainActor () -> Void,
        onCancel: @escaping @MainActor () -> Void
    ) {
        let size = CGSize(width: 220, height: 340)
        super.init(
            contentRect: CGRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false

        contentView = JadeFirstMouseHostingView(
            rootView: CaptureScrollingHUDView(
                state: state,
                localize: localize,
                onToggleDirection: onToggleDirection,
                onToggleAutoScroll: onToggleAutoScroll,
                onFinish: onFinish,
                onCancel: onCancel
            )
        )

        let screen = NSScreen.screens.first(where: { $0.frame.intersects(anchorRegion.globalPointsRect) }) ?? NSScreen.main
        let bounds = screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let rightX = anchorRegion.globalPointsRect.maxX + 14
        let leftX = anchorRegion.globalPointsRect.minX - size.width - 14
        let x: CGFloat
        if rightX + size.width <= bounds.maxX - 8 {
            x = rightX
        } else if leftX >= bounds.minX + 8 {
            x = leftX
        } else {
            x = bounds.maxX - size.width - 16
        }
        let y = min(max(bounds.minY + 16, anchorRegion.globalPointsRect.midY - size.height * 0.5), bounds.maxY - size.height - 16)
        setFrame(CGRect(x: x.rounded(), y: y.rounded(), width: size.width, height: size.height), display: true)
    }
}

private struct CaptureScrollingHUDView: View {
    @Bindable var state: CaptureScrollingHUDState
    let localize: (String) -> String
    let onToggleDirection: @MainActor (CaptureScrollDirection) -> Void
    let onToggleAutoScroll: @MainActor () -> Void
    let onFinish: @MainActor () -> Void
    let onCancel: @MainActor () -> Void

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 6) {
                JadeIcon(name: .scrollCapture, size: 16, style: .duoJade, useSemanticMaterial: true)
                Text(localize("capture.scroll.title"))
                    .font(JadeTypography.cardTitle)
                    .foregroundStyle(JadePalette.ink)
                Spacer(minLength: 0)
                Text("\(state.pixelWidth)×\(state.pixelHeight)")
                    .font(.system(size: 11, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(JadePalette.secondaryInk)
            }

            HStack(spacing: 6) {
                JadePill(localize("capture.scroll.vertical"), selected: state.direction == .vertical, height: 26, fullWidth: true) {
                    onToggleDirection(.vertical)
                }
                JadePill(localize("capture.scroll.horizontal"), selected: state.direction == .horizontal, height: 26, fullWidth: true) {
                    onToggleDirection(.horizontal)
                }
            }

            ZStack {
                if let img = state.previewImage {
                    Image(decorative: img, scale: 1.0)
                        .resizable()
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                } else {
                    Text(localize("capture.scroll.hint"))
                        .font(JadeTypography.caption)
                        .foregroundStyle(JadePalette.muted)
                        .multilineTextAlignment(.center)
                        .padding(12)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(6)
            .jadeSurface(.inset, radius: 12)

            if state.isScrollingTooFast {
                JadeTagPill(title: localize("capture.scroll.tooFast"), icon: .warning, material: .amberHoney, emphasis: .soft)
            } else if state.reachedMemoryCap {
                JadeTagPill(title: localize("capture.scroll.capReached"), icon: .info, material: .amberHoney, emphasis: .soft)
            }

            if state.isAccessibilityAvailable {
                JadePill(
                    localize(state.autoScrollEnabled ? "capture.scroll.autoStop" : "capture.scroll.autoStart"),
                    icon: state.autoScrollEnabled ? .pause : .play,
                    selected: state.autoScrollEnabled,
                    height: 28,
                    fullWidth: true,
                    action: onToggleAutoScroll
                )
            }

            HStack(spacing: 6) {
                JadePill(localize("component.action.cancel"), emphasis: .regular, height: 30, fullWidth: true, action: onCancel)
                    .keyboardShortcut(.cancelAction)
                JadePill(localize("capture.scroll.finish"), icon: .check, emphasis: .prominent, height: 30, fullWidth: true, action: onFinish)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(12)
        .frame(width: 212, height: 332)
        .nativeJadeGlass(
            in: RoundedRectangle(cornerRadius: 18, style: .continuous),
            tint: nil,
            interactive: true
        )
        .padding(4)
    }
}
