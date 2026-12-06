import AppKit
import CoreGraphics
import CoreImage
import CoreText
import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers


extension CaptureAnnotationDocument {
    static func drawVectorItem(
        _ item: CaptureAnnotationItem,
        into ctx: CGContext,
        wF: CGFloat,
        hF: CGFloat,
        scale: CGFloat
    ) {
        ctx.saveGState()
        let strokeColor = cgColor(hex: item.strokeHex, alpha: item.opacity)
        let lineWidth = 3.0 * scale * item.lineWidthScale
        ctx.setStrokeColor(strokeColor)
        ctx.setFillColor(strokeColor)
        ctx.setLineWidth(lineWidth)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)

        let p1 = CGPoint(x: item.startNormalized.x * wF, y: (1.0 - item.startNormalized.y) * hF)
        let p2 = CGPoint(x: item.endNormalized.x * wF, y: (1.0 - item.endNormalized.y) * hF)

        if abs(item.rotationDegrees) > 0.1, item.tool == .rectangle || item.tool == .ellipse || item.tool == .text {
            let norm = item.normalizedBoundingRect
            let cx = norm.midX * wF
            let cy = (1.0 - norm.midY) * hF
            ctx.translateBy(x: cx, y: cy)
            ctx.rotate(by: -CGFloat(item.rotationDegrees) * .pi / 180.0)
            ctx.translateBy(x: -cx, y: -cy)
        }

        switch item.tool {
        case .rectangle:
            let rect = CGRect(x: min(p1.x, p2.x), y: min(p1.y, p2.y), width: abs(p2.x - p1.x), height: abs(p2.y - p1.y))
            let corner = min(rect.width, rect.height) * 0.25 * item.cornerRadiusScale
            if item.isHandDrawn {
                let path = handDrawnRectPath(rect, seed: item.id.hashValue, wobble: 1.8 * scale)
                if item.fillStyle == .filled {
                    ctx.setFillColor(cgColor(hex: item.strokeHex, alpha: item.opacity * 0.24))
                    ctx.addPath(path); ctx.fillPath()
                }
                ctx.addPath(path); ctx.strokePath()
            } else {
                let path = CGPath(roundedRect: rect, cornerWidth: corner, cornerHeight: corner, transform: nil)
                if item.fillStyle == .filled {
                    ctx.setFillColor(cgColor(hex: item.strokeHex, alpha: item.opacity * 0.24))
                    ctx.addPath(path); ctx.fillPath()
                }
                ctx.addPath(path); ctx.strokePath()
            }

        case .ellipse:
            let rect = CGRect(x: min(p1.x, p2.x), y: min(p1.y, p2.y), width: abs(p2.x - p1.x), height: abs(p2.y - p1.y))
            if item.fillStyle == .filled {
                ctx.setFillColor(cgColor(hex: item.strokeHex, alpha: item.opacity * 0.24))
                ctx.fillEllipse(in: rect)
            }
            ctx.strokeEllipse(in: rect)

        case .line:
            ctx.beginPath()
            ctx.move(to: p1)
            ctx.addLine(to: p2)
            ctx.strokePath()

        case .arrow:
            let headLength = 14.0 * scale * item.lineWidthScale
            let wingAngle: CGFloat = .pi / 6.5
            let ctrlCG: CGPoint? = item.arrowStyle == .curved
                ? CGPoint(x: item.resolvedCurveControlPoint.x * wF, y: (1.0 - item.resolvedCurveControlPoint.y) * hF)
                : nil

            let endTangentOrigin = ctrlCG ?? p1
            // Shorten shaft slightly inside filled triangle head so round cap never blunts the arrow tip.
            let shaftEnd: CGPoint = {
                guard item.arrowStyle == .filled else { return p2 }
                let dx = p2.x - endTangentOrigin.x
                let dy = p2.y - endTangentOrigin.y
                let dist = hypot(dx, dy)
                guard dist > headLength * 0.7 else { return p2 }
                let trim = headLength * 0.62
                return CGPoint(x: p2.x - (dx / dist) * trim, y: p2.y - (dy / dist) * trim)
            }()

            ctx.beginPath()
            ctx.move(to: p1)
            if let ctrlCG {
                ctx.addQuadCurve(to: shaftEnd, control: ctrlCG)
            } else {
                ctx.addLine(to: shaftEnd)
            }
            ctx.strokePath()

            drawArrowHead(
                at: p2,
                from: endTangentOrigin,
                length: headLength,
                wingAngle: wingAngle,
                filled: item.arrowStyle == .filled,
                in: ctx
            )
            if item.arrowStyle == .doubleHeaded {
                drawArrowHead(
                    at: p1,
                    from: p2,
                    length: headLength,
                    wingAngle: wingAngle,
                    filled: false,
                    in: ctx
                )
            }

        case .brush, .highlighter:
            let rawPts = item.points.isEmpty ? [item.startNormalized, item.endNormalized] : item.points
            let cgPts = rawPts.map { CGPoint(x: $0.x * wF, y: (1.0 - $0.y) * hF) }
            guard !cgPts.isEmpty else { break }
            let effectiveWidth = item.tool == .highlighter ? (16.0 * scale * item.lineWidthScale) : lineWidth
            if item.tool == .highlighter {
                // Translucent luminous ink remains vivid over both light papers AND dark-mode IDEs.
                ctx.setStrokeColor(cgColor(hex: item.strokeHex, alpha: min(0.42, item.opacity * 0.38)))
                ctx.setFillColor(cgColor(hex: item.strokeHex, alpha: min(0.42, item.opacity * 0.38)))
                ctx.setLineWidth(effectiveWidth)
                ctx.setLineCap(.round)
            }
            if cgPts.count == 1 {
                let r = effectiveWidth * 0.5
                ctx.fillEllipse(in: CGRect(x: cgPts[0].x - r, y: cgPts[0].y - r, width: effectiveWidth, height: effectiveWidth))
                break
            }
            ctx.beginPath()
            ctx.move(to: cgPts[0])
            if cgPts.count == 2 {
                ctx.addLine(to: cgPts[1])
            } else {
                for i in 1..<(cgPts.count - 1) {
                    let mid = CGPoint(x: (cgPts[i].x + cgPts[i + 1].x) * 0.5, y: (cgPts[i].y + cgPts[i + 1].y) * 0.5)
                    ctx.addQuadCurve(to: mid, control: cgPts[i])
                }
                ctx.addLine(to: cgPts[cgPts.count - 1])
            }
            ctx.strokePath()

        case .stepCounter:
            let radius = max(13.0, 15.0 * scale * item.lineWidthScale)
            let dist = hypot(p2.x - p1.x, p2.y - p1.y)
            if dist > radius * 1.15 {
                // Speech-bubble directional pointer tail from badge center to target p2
                let angle = atan2(p2.y - p1.y, p2.x - p1.x)
                let perp = angle + .pi * 0.5
                let baseSpread = radius * 0.52
                let b1 = CGPoint(x: p1.x + cos(perp) * baseSpread, y: p1.y + sin(perp) * baseSpread)
                let b2 = CGPoint(x: p1.x - cos(perp) * baseSpread, y: p1.y - sin(perp) * baseSpread)
                ctx.beginPath()
                ctx.move(to: b1)
                ctx.addLine(to: p2)
                ctx.addLine(to: b2)
                ctx.closePath()
                ctx.setFillColor(strokeColor)
                ctx.fillPath()
            }

            let circleRect = CGRect(x: p1.x - radius, y: p1.y - radius, width: radius * 2, height: radius * 2)
            ctx.setShadow(offset: CGSize(width: 0, height: -1.5 * scale), blur: 4 * scale, color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.28))
            ctx.setFillColor(strokeColor)
            ctx.fillEllipse(in: circleRect)
            ctx.setShadow(offset: .zero, blur: 0, color: nil)
            ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.92))
            ctx.setLineWidth(1.8 * scale)
            ctx.strokeEllipse(in: circleRect)

            let numStr = "\(item.stepNumber)"
            let fontSize = radius * (numStr.count >= 2 ? 0.92 : 1.12)
            let font = CTFontCreateWithName("SFProRounded-Bold" as CFString, fontSize, nil)
            let textColor: CGColor = item.strokeHex == 0xFFFFFF
                ? CGColor(srgbRed: 0.08, green: 0.16, blue: 0.14, alpha: 1.0)
                : CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1.0)
            let attr = NSAttributedString(
                string: numStr,
                attributes: [
                    NSAttributedString.Key(kCTFontAttributeName as String): font,
                    NSAttributedString.Key(kCTForegroundColorAttributeName as String): textColor
                ]
            )
            let line = CTLineCreateWithAttributedString(attr)
            let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
            ctx.textPosition = CGPoint(
                x: p1.x - bounds.width * 0.5 - bounds.origin.x,
                y: p1.y - bounds.height * 0.5 - bounds.origin.y
            )
            CTLineDraw(line, ctx)

        case .text:
            let label = item.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !label.isEmpty else { break }
            let fontSize = max(14.0, 18.0 * scale * item.lineWidthScale)
            let font = CTFontCreateWithName("PingFangSC-Semibold" as CFString, fontSize, nil)
            let ascent = CTFontGetAscent(font)
            let descent = CTFontGetDescent(font)
            let lineHeight = ascent + descent + 4.0 * scale
            let lines = label.components(separatedBy: .newlines)
            let attrs: [NSAttributedString.Key: Any] = [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): strokeColor
            ]
            let ctLines = lines.map { CTLineCreateWithAttributedString(NSAttributedString(string: $0.isEmpty ? " " : $0, attributes: attrs)) }
            let maxW = ctLines.map { CTLineGetBoundsWithOptions($0, .useOpticalBounds).width }.max() ?? 0
            let totalH = CGFloat(ctLines.count) * lineHeight

            let padX = item.fillStyle == .filled ? 8.0 * scale : 0.0
            let padY = item.fillStyle == .filled ? 4.0 * scale : 0.0
            if item.fillStyle == .filled {
                let bgRect = CGRect(
                    x: p1.x,
                    y: p1.y - totalH - padY * 2,
                    width: maxW + padX * 2,
                    height: totalH + padY * 2
                )
                let bgPath = CGPath(roundedRect: bgRect, cornerWidth: 6 * scale, cornerHeight: 6 * scale, transform: nil)
                ctx.setFillColor(CGColor(srgbRed: 0.05, green: 0.11, blue: 0.09, alpha: 0.80))
                ctx.addPath(bgPath)
                ctx.fillPath()
            } else {
                // Crisp subtle shadow ensures text legibility over both light & dark screenshots without a pill backdrop.
                ctx.setShadow(
                    offset: CGSize(width: 0, height: -1.0 * scale),
                    blur: 3.0 * scale,
                    color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.45)
                )
            }
            for (idx, ctLine) in ctLines.enumerated() {
                let baselineY = p1.y - padY - ascent - CGFloat(idx) * lineHeight
                ctx.textPosition = CGPoint(x: p1.x + padX, y: baselineY)
                CTLineDraw(ctLine, ctx)
            }

        case .mosaic, .blur, .solidRedact, .seamlessErase, .spotlight, .magnifier:
            break
        }
        ctx.restoreGState()
    }

    static func drawArrowHead(
        at tip: CGPoint,
        from origin: CGPoint,
        length: CGFloat,
        wingAngle: CGFloat,
        filled: Bool,
        in ctx: CGContext
    ) {
        let angle = atan2(tip.y - origin.y, tip.x - origin.x)
        let wing1 = CGPoint(x: tip.x - length * cos(angle - wingAngle), y: tip.y - length * sin(angle - wingAngle))
        let wing2 = CGPoint(x: tip.x - length * cos(angle + wingAngle), y: tip.y - length * sin(angle + wingAngle))
        if filled {
            ctx.beginPath()
            ctx.move(to: tip)
            ctx.addLine(to: wing1)
            ctx.addLine(to: wing2)
            ctx.closePath()
            ctx.fillPath()
        } else {
            ctx.beginPath()
            ctx.move(to: tip)
            ctx.addLine(to: wing1)
            ctx.move(to: tip)
            ctx.addLine(to: wing2)
            ctx.strokePath()
        }
    }

    static func handDrawnRectPath(_ rect: CGRect, seed: Int, wobble: CGFloat) -> CGPath {
        let path = CGMutablePath()
        let corners = [
            CGPoint(x: rect.minX, y: rect.minY),
            CGPoint(x: rect.maxX, y: rect.minY),
            CGPoint(x: rect.maxX, y: rect.maxY),
            CGPoint(x: rect.minX, y: rect.maxY)
        ]
        var state = UInt64(bitPattern: Int64(seed)) ^ 0x9E37_79B9_7F4A_7C15
        func jitter() -> CGFloat {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            let frac = CGFloat((state >> 33) & 0xFFFF) / 65535.0
            return (frac * 2.0 - 1.0) * wobble
        }
        path.move(to: CGPoint(x: corners[0].x + jitter(), y: corners[0].y + jitter()))
        for i in 0..<4 {
            let a = corners[i]
            let b = corners[(i + 1) % 4]
            let mid = CGPoint(x: (a.x + b.x) * 0.5 + jitter(), y: (a.y + b.y) * 0.5 + jitter())
            let end = CGPoint(x: b.x + jitter(), y: b.y + jitter())
            path.addQuadCurve(to: end, control: mid)
        }
        path.closeSubpath()
        return path
    }


    static func applyMosaic(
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
        let block = max(10, min(width, height) / 42)

        var y = minY
        while y < maxY {
            let blockEndY = min(maxY, y + block)
            var x = minX
            while x < maxX {
                let blockEndX = min(maxX, x + block)
                var sumR = 0, sumG = 0, sumB = 0, count = 0
                for py in y..<blockEndY {
                    let rowOffset = py * bytesPerRow
                    for px in x..<blockEndX {
                        let idx = rowOffset + px * 4
                        sumR += Int(buffer[idx])
                        sumG += Int(buffer[idx + 1])
                        sumB += Int(buffer[idx + 2])
                        count += 1
                    }
                }
                if count > 0 {
                    let hash = ((x &* 73856093) ^ (y &* 19349663)) & 7
                    let jitter = hash - 3
                    let avgR = UInt8(max(0, min(255, (sumR / count) + jitter)))
                    let avgG = UInt8(max(0, min(255, (sumG / count) + jitter)))
                    let avgB = UInt8(max(0, min(255, (sumB / count) + jitter)))
                    for py in y..<blockEndY {
                        let rowOffset = py * bytesPerRow
                        for px in x..<blockEndX {
                            let idx = rowOffset + px * 4
                            buffer[idx] = avgR
                            buffer[idx + 1] = avgG
                            buffer[idx + 2] = avgB
                            buffer[idx + 3] = 255
                        }
                    }
                }
                x = blockEndX
            }
            y = blockEndY
        }
    }

    static func cgColor(hex: UInt32, alpha: Double = 1.0) -> CGColor {
        let r = CGFloat((hex >> 16) & 0xFF) / 255.0
        let g = CGFloat((hex >> 8) & 0xFF) / 255.0
        let b = CGFloat(hex & 0xFF) / 255.0
        return CGColor(srgbRed: r, green: g, blue: b, alpha: alpha)
    }

    public static func swiftUIColor(hex: UInt32, alpha: Double = 1.0) -> Color {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        return Color(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }
}
