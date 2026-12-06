import AppKit
import CoreGraphics
import CoreImage
import CoreText
import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers


extension CaptureAnnotationDocument {
    /// Perimeter-sampled bilinear background infill erase lifting text/secrets cleanly into surrounding surface (`CAP-P2-01`).
    static func applySeamlessErase(
        rectNormalized: CGRect,
        buffer: UnsafeMutablePointer<UInt8>,
        width: Int,
        height: Int,
        bytesPerRow: Int
    ) {
        let minX = max(0, min(width - 1, Int((rectNormalized.minX * CGFloat(width)).rounded(.down))))
        let maxX = max(minX + 1, min(width, Int((rectNormalized.maxX * CGFloat(width)).rounded(.up))))
        let minY = max(0, min(height - 1, Int((rectNormalized.minY * CGFloat(height)).rounded(.down))))
        let maxY = max(minY + 1, min(height, Int((rectNormalized.maxY * CGFloat(height)).rounded(.up))))

        let topRow = max(0, minY - 2)
        let bottomRow = min(height - 1, maxY + 1)
        let leftCol = max(0, minX - 2)
        let rightCol = min(width - 1, maxX + 1)
        let spanX = max(1, maxX - minX)
        let spanY = max(1, maxY - minY)

        for py in minY..<maxY {
            let fy = Double(py - minY) / Double(spanY)
            let rowOff = py * bytesPerRow
            let leftIdx = py * bytesPerRow + leftCol * 4
            let rightIdx = py * bytesPerRow + rightCol * 4
            for px in minX..<maxX {
                let fx = Double(px - minX) / Double(spanX)
                let topIdx = topRow * bytesPerRow + px * 4
                let botIdx = bottomRow * bytesPerRow + px * 4
                let dst = rowOff + px * 4
                for c in 0..<3 {
                    let vInterp = Double(buffer[topIdx + c]) * (1.0 - fy) + Double(buffer[botIdx + c]) * fy
                    let hInterp = Double(buffer[leftIdx + c]) * (1.0 - fx) + Double(buffer[rightIdx + c]) * fx
                    // Weight vertical background sampling slightly higher (ideal for erasing horizontal text lines).
                    let val = vInterp * 0.65 + hInterp * 0.35
                    buffer[dst + c] = UInt8(max(0, min(255, Int(val.rounded()))))
                }
                buffer[dst + 3] = 255
            }
        }
    }

    @inline(__always)
    static func median3(_ a: Int, _ b: Int, _ c: Int) -> Double {
        if a <= b {
            if b <= c { return Double(b) }
            return Double(a <= c ? c : a)
        } else {
            if a <= c { return Double(a) }
            return Double(b <= c ? c : b)
        }
    }

    /// Renders a tight ROI live preview patch for brushed Seamless Erase so dragging feels like a true WYSIWYG 120fps eraser
    /// without re-allocating the entire full-resolution canvas (`CAP-P2-01`).
    public static func renderLiveBrushedSeamlessErasePatch(
        from backdrop: CGImage,
        points: [CGPoint],
        lineWidthScale: CGFloat
    ) -> (image: CGImage, normalizedRect: CGRect)? {
        let width = backdrop.width
        let height = backdrop.height
        guard !points.isEmpty, width >= 2, height >= 2 else { return nil }
        let wF = CGFloat(width)
        let hF = CGFloat(height)
        let diameterPx = redactionBrushDiameter(lineWidthScale: lineWidthScale, canvasMinDimension: min(wF, hF))
        let radius = max(4.0, diameterPx * 0.5)
        let ringMargin = max(6, min(28, Int((radius * 0.45).rounded(.up))))
        let pad = Int(ceil(radius)) + ringMargin

        var minPxX = points[0].x * wF
        var maxPxX = minPxX
        var minPxY = points[0].y * hF
        var maxPxY = minPxY
        for p in points {
            let px = p.x * wF
            let py = p.y * hF
            minPxX = min(minPxX, px); maxPxX = max(maxPxX, px)
            minPxY = min(minPxY, py); maxPxY = max(maxPxY, py)
        }

        let roiMinX = max(0, Int(floor(minPxX)) - pad)
        let roiMaxX = min(width, Int(ceil(maxPxX)) + pad)
        let roiMinY = max(0, Int(floor(minPxY)) - pad)
        let roiMaxY = min(height, Int(ceil(maxPxY)) + pad)
        let roiW = roiMaxX - roiMinX
        let roiH = roiMaxY - roiMinY
        guard roiW >= 2, roiH >= 2 else { return nil }

        let cropRect = CGRect(x: roiMinX, y: roiMinY, width: roiW, height: roiH)
        guard let cropped = backdrop.cropping(to: cropRect) else { return nil }

        // Keep live drag latency sub-2ms even if the user scrubs over a giant area by bounding live patch pixel count.
        let maxLivePixels = 240_000.0
        let area = Double(roiW * roiH)
        let previewScale: CGFloat = area > maxLivePixels ? CGFloat(sqrt(maxLivePixels / area)) : 1.0
        let patchW = max(2, Int((CGFloat(roiW) * previewScale).rounded()))
        let patchH = max(2, Int((CGFloat(roiH) * previewScale).rounded()))
        let bytesPerRow = patchW * 4
        var buffer = [UInt8](repeating: 0, count: patchH * bytesPerRow)
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

        let localPoints = points.map { pt in
            CGPoint(
                x: min(1.0, max(0.0, (pt.x * wF - CGFloat(roiMinX)) / CGFloat(roiW))),
                y: min(1.0, max(0.0, (pt.y * hF - CGFloat(roiMinY)) / CGFloat(roiH)))
            )
        }
        let patchDiameter = max(4.0, diameterPx * (CGFloat(patchW) / CGFloat(roiW)))

        guard let renderedPatch = buffer.withUnsafeMutableBytes({ rawPtr -> CGImage? in
            guard let base = rawPtr.baseAddress,
                  let ctx = CGContext(
                      data: base,
                      width: patchW,
                      height: patchH,
                      bitsPerComponent: 8,
                      bytesPerRow: bytesPerRow,
                      space: colorSpace,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else { return nil }
            ctx.interpolationQuality = .medium
            ctx.draw(cropped, in: CGRect(x: 0, y: 0, width: patchW, height: patchH))
            applyBrushedSeamlessErase(
                points: localPoints,
                brushDiameter: patchDiameter,
                buffer: base.assumingMemoryBound(to: UInt8.self),
                width: patchW,
                height: patchH,
                bytesPerRow: bytesPerRow
            )
            return ctx.makeImage()
        }) else {
            return nil
        }

        let normRect = CGRect(
            x: CGFloat(roiMinX) / wF,
            y: CGFloat(roiMinY) / hF,
            width: CGFloat(roiW) / wF,
            height: CGFloat(roiH) / hF
        )
        return (renderedPatch, normRect)
    }

    /// Freehand circular rubber-eraser seamless infill: rasterizes the exact smooth stroke mask inside a tight ROI,
    /// performs 4-direction inverse-square-distance boundary-ring sampling with 3-px tangent median filtering to reject stray edge noise,
    /// smooths masked pixels via 3-pass neighborhood diffusion, and feathers anti-aliased edges cleanly (`CAP-P2-01`).
    static func applyBrushedSeamlessErase(
        points: [CGPoint],
        brushDiameter: CGFloat,
        buffer: UnsafeMutablePointer<UInt8>,
        width: Int,
        height: Int,
        bytesPerRow: Int
    ) {
        guard !points.isEmpty, width >= 2, height >= 2 else { return }
        let wF = CGFloat(width)
        let hF = CGFloat(height)
        let radius = max(4.0, brushDiameter * 0.5)
        let ringMargin = max(6, min(28, Int((radius * 0.45).rounded(.up))))
        let pad = Int(ceil(radius)) + ringMargin

        var minPxX = points[0].x * wF
        var maxPxX = minPxX
        var minPxY = points[0].y * hF
        var maxPxY = minPxY
        for p in points {
            let px = p.x * wF
            let py = p.y * hF
            minPxX = min(minPxX, px); maxPxX = max(maxPxX, px)
            minPxY = min(minPxY, py); maxPxY = max(maxPxY, py)
        }

        let roiMinX = max(0, Int(floor(minPxX)) - pad)
        let roiMaxX = min(width, Int(ceil(maxPxX)) + pad)
        let roiMinY = max(0, Int(floor(minPxY)) - pad)
        let roiMaxY = min(height, Int(ceil(maxPxY)) + pad)
        let roiW = roiMaxX - roiMinX
        let roiH = roiMaxY - roiMinY
        guard roiW >= 2, roiH >= 2 else { return }

        // 1. Rasterize anti-aliased circular brush stroke mask in ROI-local coordinates (row 0 = top of ROI).
        let pixelCount = roiW * roiH
        var mask = [UInt8](repeating: 0, count: pixelCount)
        let maskDrawn: Bool = mask.withUnsafeMutableBytes { ptr in
            guard let base = ptr.baseAddress,
                  let maskCtx = CGContext(
                      data: base,
                      width: roiW,
                      height: roiH,
                      bitsPerComponent: 8,
                      bytesPerRow: roiW,
                      space: CGColorSpaceCreateDeviceGray(),
                      bitmapInfo: CGImageAlphaInfo.none.rawValue
                  ) else { return false }
            maskCtx.setAllowsAntialiasing(true)
            maskCtx.setShouldAntialias(true)
            maskCtx.setFillColor(gray: 1.0, alpha: 1.0)
            maskCtx.setStrokeColor(gray: 1.0, alpha: 1.0)

            let cgPts = points.map { pt in
                CGPoint(
                    x: pt.x * wF - CGFloat(roiMinX),
                    y: CGFloat(roiH) - (pt.y * hF - CGFloat(roiMinY))
                )
            }
            if cgPts.count == 1 {
                let r = brushDiameter * 0.5
                maskCtx.fillEllipse(in: CGRect(x: cgPts[0].x - r, y: cgPts[0].y - r, width: brushDiameter, height: brushDiameter))
            } else {
                maskCtx.setLineWidth(brushDiameter)
                maskCtx.setLineCap(.round)
                maskCtx.setLineJoin(.round)
                maskCtx.beginPath()
                maskCtx.move(to: cgPts[0])
                if cgPts.count == 2 {
                    maskCtx.addLine(to: cgPts[1])
                } else {
                    for i in 1..<(cgPts.count - 1) {
                        let mid = CGPoint(x: (cgPts[i].x + cgPts[i + 1].x) * 0.5, y: (cgPts[i].y + cgPts[i + 1].y) * 0.5)
                        maskCtx.addQuadCurve(to: mid, control: cgPts[i])
                    }
                    maskCtx.addLine(to: cgPts[cgPts.count - 1])
                }
                maskCtx.strokePath()
            }
            return true
        }
        guard maskDrawn else { return }

        let maskThreshold: UInt8 = 24
        var sumR = [Double](repeating: 0, count: pixelCount)
        var sumG = [Double](repeating: 0, count: pixelCount)
        var sumB = [Double](repeating: 0, count: pixelCount)
        var sumW = [Double](repeating: 0, count: pixelCount)

        @inline(__always)
        func sampleRGBClean(lx: Int, ly: Int, tangentHorizontal: Bool) -> (Double, Double, Double) {
            let py = roiMinY + ly
            let px = roiMinX + lx
            let centerOff = py * bytesPerRow + px * 4
            let cr = Int(buffer[centerOff])
            let cg = Int(buffer[centerOff + 1])
            let cb = Int(buffer[centerOff + 2])

            let aX = tangentHorizontal ? max(0, lx - 1) : lx
            let aY = tangentHorizontal ? ly : max(0, ly - 1)
            let bX = tangentHorizontal ? min(roiW - 1, lx + 1) : lx
            let bY = tangentHorizontal ? ly : min(roiH - 1, ly + 1)

            let aClean = mask[aY * roiW + aX] < maskThreshold
            let bClean = mask[bY * roiW + bX] < maskThreshold
            let aOff = (roiMinY + aY) * bytesPerRow + (roiMinX + aX) * 4
            let bOff = (roiMinY + bY) * bytesPerRow + (roiMinX + bX) * 4

            let r1 = aClean ? Int(buffer[aOff]) : cr
            let g1 = aClean ? Int(buffer[aOff + 1]) : cg
            let b1 = aClean ? Int(buffer[aOff + 2]) : cb
            let r2 = bClean ? Int(buffer[bOff]) : cr
            let g2 = bClean ? Int(buffer[bOff + 1]) : cg
            let b2 = bClean ? Int(buffer[bOff + 2]) : cb
            return (median3(r1, cr, r2), median3(g1, cg, g2), median3(b1, cb, b2))
        }

        // 2. Four linear sweeps (L->R, R->L, T->B, B->T) accumulate nearest clean exterior boundary samples.
        for ly in 0..<roiH {
            let rowStart = ly * roiW
            var lastCleanX = -1
            for lx in 0..<roiW {
                let idx = rowStart + lx
                if mask[idx] < maskThreshold {
                    lastCleanX = lx
                } else if lastCleanX >= 0 {
                    let sx = (lastCleanX >= 2 && mask[rowStart + lastCleanX - 2] < maskThreshold)
                        ? (lastCleanX - 2)
                        : ((lastCleanX >= 1 && mask[rowStart + lastCleanX - 1] < maskThreshold) ? (lastCleanX - 1) : lastCleanX)
                    let dist = Double(lx - lastCleanX)
                    let w = 1.0 / (dist * dist + 1.0)
                    let (r, g, b) = sampleRGBClean(lx: sx, ly: ly, tangentHorizontal: false)
                    sumR[idx] += r * w
                    sumG[idx] += g * w
                    sumB[idx] += b * w
                    sumW[idx] += w
                }
            }

            var nextCleanX = -1
            for lx in stride(from: roiW - 1, through: 0, by: -1) {
                let idx = rowStart + lx
                if mask[idx] < maskThreshold {
                    nextCleanX = lx
                } else if nextCleanX >= 0 {
                    let sx = (nextCleanX + 2 < roiW && mask[rowStart + nextCleanX + 2] < maskThreshold)
                        ? (nextCleanX + 2)
                        : ((nextCleanX + 1 < roiW && mask[rowStart + nextCleanX + 1] < maskThreshold) ? (nextCleanX + 1) : nextCleanX)
                    let dist = Double(nextCleanX - lx)
                    let w = 1.0 / (dist * dist + 1.0)
                    let (r, g, b) = sampleRGBClean(lx: sx, ly: ly, tangentHorizontal: false)
                    sumR[idx] += r * w
                    sumG[idx] += g * w
                    sumB[idx] += b * w
                    sumW[idx] += w
                }
            }
        }

        for lx in 0..<roiW {
            var lastCleanY = -1
            for ly in 0..<roiH {
                let idx = ly * roiW + lx
                if mask[idx] < maskThreshold {
                    lastCleanY = ly
                } else if lastCleanY >= 0 {
                    let sy = (lastCleanY >= 2 && mask[(lastCleanY - 2) * roiW + lx] < maskThreshold)
                        ? (lastCleanY - 2)
                        : ((lastCleanY >= 1 && mask[(lastCleanY - 1) * roiW + lx] < maskThreshold) ? (lastCleanY - 1) : lastCleanY)
                    let dist = Double(ly - lastCleanY)
                    let w = 1.25 / (dist * dist + 1.0)
                    let (r, g, b) = sampleRGBClean(lx: lx, ly: sy, tangentHorizontal: true)
                    sumR[idx] += r * w
                    sumG[idx] += g * w
                    sumB[idx] += b * w
                    sumW[idx] += w
                }
            }

            var nextCleanY = -1
            for ly in stride(from: roiH - 1, through: 0, by: -1) {
                let idx = ly * roiW + lx
                if mask[idx] < maskThreshold {
                    nextCleanY = ly
                } else if nextCleanY >= 0 {
                    let sy = (nextCleanY + 2 < roiH && mask[(nextCleanY + 2) * roiW + lx] < maskThreshold)
                        ? (nextCleanY + 2)
                        : ((nextCleanY + 1 < roiH && mask[(nextCleanY + 1) * roiW + lx] < maskThreshold) ? (nextCleanY + 1) : nextCleanY)
                    let dist = Double(nextCleanY - ly)
                    let w = 1.25 / (dist * dist + 1.0)
                    let (r, g, b) = sampleRGBClean(lx: lx, ly: sy, tangentHorizontal: true)
                    sumR[idx] += r * w
                    sumG[idx] += g * w
                    sumB[idx] += b * w
                    sumW[idx] += w
                }
            }
        }

        // Fallback average color of clean exterior pixels inside ROI (handles edge-to-edge swipes).
        var cleanR = 0.0, cleanG = 0.0, cleanB = 0.0, cleanCount = 0.0
        var workR = [Double](repeating: 0, count: pixelCount)
        var workG = [Double](repeating: 0, count: pixelCount)
        var workB = [Double](repeating: 0, count: pixelCount)

        for ly in 0..<roiH {
            let rowOff = (roiMinY + ly) * bytesPerRow
            let mRow = ly * roiW
            for lx in 0..<roiW {
                let idx = mRow + lx
                let off = rowOff + (roiMinX + lx) * 4
                let r = Double(buffer[off])
                let g = Double(buffer[off + 1])
                let b = Double(buffer[off + 2])
                if mask[idx] < maskThreshold {
                    workR[idx] = r
                    workG[idx] = g
                    workB[idx] = b
                    cleanR += r
                    cleanG += g
                    cleanB += b
                    cleanCount += 1.0
                }
            }
        }

        let fbR = cleanCount > 0 ? cleanR / cleanCount : 240.0
        let fbG = cleanCount > 0 ? cleanG / cleanCount : 240.0
        let fbB = cleanCount > 0 ? cleanB / cleanCount : 240.0

        var maskedIndices: [Int] = []
        maskedIndices.reserveCapacity(pixelCount / 3)
        for idx in 0..<pixelCount where mask[idx] >= maskThreshold {
            maskedIndices.append(idx)
            let w = sumW[idx]
            if w > 0 {
                workR[idx] = sumR[idx] / w
                workG[idx] = sumG[idx] / w
                workB[idx] = sumB[idx] / w
            } else {
                workR[idx] = fbR
                workG[idx] = fbG
                workB[idx] = fbB
            }
        }
        guard !maskedIndices.isEmpty else { return }

        // 3. Three fast 3x3 harmonic diffusion passes strictly over masked pixels to erase directional cross seams.
        var nextR = workR
        var nextG = workG
        var nextB = workB
        for _ in 0..<3 {
            for idx in maskedIndices {
                let ly = idx / roiW
                let lx = idx - ly * roiW
                let yUp = max(0, ly - 1) * roiW
                let yMid = ly * roiW
                let yDn = min(roiH - 1, ly + 1) * roiW
                let xLt = max(0, lx - 1)
                let xRt = min(roiW - 1, lx + 1)

                let iTL = yUp + xLt, iTC = yUp + lx, iTR = yUp + xRt
                let iML = yMid + xLt, iMC = idx,      iMR = yMid + xRt
                let iBL = yDn + xLt, iBC = yDn + lx, iBR = yDn + xRt

                nextR[idx] = (workR[iMC] * 2.0 + (workR[iTC] + workR[iBC] + workR[iML] + workR[iMR]) * 1.5 + workR[iTL] + workR[iTR] + workR[iBL] + workR[iBR]) / 12.0
                nextG[idx] = (workG[iMC] * 2.0 + (workG[iTC] + workG[iBC] + workG[iML] + workG[iMR]) * 1.5 + workG[iTL] + workG[iTR] + workG[iBL] + workG[iBR]) / 12.0
                nextB[idx] = (workB[iMC] * 2.0 + (workB[iTC] + workB[iBC] + workB[iML] + workB[iMR]) * 1.5 + workB[iTL] + workB[iTR] + workB[iBL] + workB[iBR]) / 12.0
            }
            for idx in maskedIndices {
                workR[idx] = nextR[idx]
                workG[idx] = nextG[idx]
                workB[idx] = nextB[idx]
            }
        }

        // 4. Feather anti-aliased stroke edges cleanly back into RGBA pixel buffer.
        for ly in 0..<roiH {
            let rowOff = (roiMinY + ly) * bytesPerRow
            let mRow = ly * roiW
            for lx in 0..<roiW {
                let idx = mRow + lx
                let m = mask[idx]
                if m == 0 { continue }
                let dst = rowOff + (roiMinX + lx) * 4
                if m >= 250 {
                    buffer[dst] = UInt8(max(0, min(255, Int(workR[idx].rounded()))))
                    buffer[dst + 1] = UInt8(max(0, min(255, Int(workG[idx].rounded()))))
                    buffer[dst + 2] = UInt8(max(0, min(255, Int(workB[idx].rounded()))))
                    buffer[dst + 3] = 255
                } else {
                    let alpha = Double(m) / 255.0
                    let inv = 1.0 - alpha
                    let r = Double(buffer[dst]) * inv + workR[idx] * alpha
                    let g = Double(buffer[dst + 1]) * inv + workG[idx] * alpha
                    let b = Double(buffer[dst + 2]) * inv + workB[idx] * alpha
                    buffer[dst] = UInt8(max(0, min(255, Int(r.rounded()))))
                    buffer[dst + 1] = UInt8(max(0, min(255, Int(g.rounded()))))
                    buffer[dst + 2] = UInt8(max(0, min(255, Int(b.rounded()))))
                    buffer[dst + 3] = 255
                }
            }
        }
    }

    /// Deterministic cryptographically-jittered block pixelation (`CAP-P0-03`).
}
