import SwiftUI

/// Song-dynasty etched filigree overlay (`宋式鎏金嵌丝边饰`) for the expanded Weave Island shell.
/// Shares exact corner double-arc, diamond-pin, and side `织纬菱节` proportions with `JadeFiligreeCanvas`
/// while fading cleanly before the `#000000` notch collar and keeping the bottom-center clear for the Ruyi staff.
struct IslandShellFiligreeOverlay: View {
    let width: CGFloat
    let height: CGFloat
    let cornerRadius: CGFloat
    let collarTop: CGFloat
    let deepColor: Color
    let midColor: Color
    let crownColor: Color
    let opacityScale: Double

    var body: some View {
        let inset: CGFloat = 4.5
        let cornerGap: CGFloat = 3.5
        let w = width
        let h = height
        let topLimit = max(inset, collarTop + 6)
        let innerR = max(6, cornerRadius - inset)
        let cornerOffset = inset + cornerGap
        let cornerR = max(5, cornerRadius - cornerOffset)
        let scale = opacityScale

        Canvas { ctx, size in
            guard size.width >= 110, size.height > topLimit + innerR + 14 else { return }
            let cw = size.width
            let ch = size.height

            // 1. Etched U-shaped inner filigree perimeter (fades gently toward the notch collar).
            var uPath = Path()
            uPath.move(to: CGPoint(x: inset, y: topLimit))
            uPath.addLine(to: CGPoint(x: inset, y: ch - inset - innerR))
            uPath.addArc(
                center: CGPoint(x: inset + innerR, y: ch - inset - innerR),
                radius: innerR,
                startAngle: .degrees(180),
                endAngle: .degrees(90),
                clockwise: true
            )
            uPath.addLine(to: CGPoint(x: cw - inset - innerR, y: ch - inset))
            uPath.addArc(
                center: CGPoint(x: cw - inset - innerR, y: ch - inset - innerR),
                radius: innerR,
                startAngle: .degrees(90),
                endAngle: .degrees(0),
                clockwise: true
            )
            uPath.addLine(to: CGPoint(x: cw - inset, y: topLimit))

            ctx.stroke(
                uPath,
                with: .linearGradient(
                    Gradient(stops: [
                        .init(color: deepColor.opacity(0.0), location: 0.0),
                        .init(color: deepColor.opacity(0.11 * scale), location: 0.28),
                        .init(color: midColor.opacity(0.24 * scale), location: 0.80),
                        .init(color: midColor.opacity(0.32 * scale), location: 1.0)
                    ]),
                    startPoint: CGPoint(x: cw * 0.5, y: topLimit),
                    endPoint: CGPoint(x: cw * 0.5, y: ch - inset)
                ),
                style: StrokeStyle(lineWidth: 0.75, lineCap: .round)
            )

            // 2. Bottom-left & bottom-right Song-dynasty corner double-arc + inset jade diamond pin.
            let arcOpacity = min(0.46, 0.34 * scale)
            let beadRadius: CGFloat = 1.45
            let midDist = cornerR + cornerGap * 0.5
            var arcsPath = Path()
            var beadsPath = Path()

            func addBottomCorner(cx: CGFloat, cy: CGFloat, startDeg: Double, endDeg: Double, diagX: CGFloat) {
                arcsPath.addArc(
                    center: CGPoint(x: cx, y: cy),
                    radius: cornerR,
                    startAngle: .degrees(startDeg),
                    endAngle: .degrees(endDeg),
                    clockwise: false
                )
                let bx = cx + diagX * midDist * 0.7071
                let by = cy + midDist * 0.7071
                beadsPath.move(to: CGPoint(x: bx, y: by - beadRadius))
                beadsPath.addLine(to: CGPoint(x: bx + beadRadius, y: by))
                beadsPath.addLine(to: CGPoint(x: bx, y: by + beadRadius))
                beadsPath.addLine(to: CGPoint(x: bx - beadRadius, y: by))
                beadsPath.closeSubpath()
            }

            addBottomCorner(cx: cw - cornerOffset - cornerR, cy: ch - cornerOffset - cornerR, startDeg: 6, endDeg: 84, diagX: 1)
            addBottomCorner(cx: cornerOffset + cornerR, cy: ch - cornerOffset - cornerR, startDeg: 96, endDeg: 174, diagX: -1)

            ctx.stroke(arcsPath, with: .color(midColor.opacity(arcOpacity)), style: StrokeStyle(lineWidth: 0.82, lineCap: .round))
            ctx.fill(beadsPath, with: .color(crownColor.opacity(min(0.68, arcOpacity * 1.24))))

            // 3. Left & right mid-edge vertical warp-weft nodes (`左右织纬菱节`) on tall expanded islands.
            let belowCollarHeight = ch - topLimit
            if belowCollarHeight >= 150 {
                let nodeOpacity = min(0.44, 0.34 * scale)
                let my = topLimit + belowCollarHeight * 0.5
                func drawVerticalNode(x: CGFloat) {
                    var diamond = Path()
                    diamond.move(to: CGPoint(x: x, y: my - 7.8))
                    diamond.addLine(to: CGPoint(x: x + 2.3, y: my))
                    diamond.addLine(to: CGPoint(x: x, y: my + 7.8))
                    diamond.addLine(to: CGPoint(x: x - 2.3, y: my))
                    diamond.closeSubpath()
                    ctx.fill(diamond, with: .color(JadeObsidianPalette.wellBottom.opacity(0.88)))
                    ctx.stroke(diamond, with: .color(midColor.opacity(nodeOpacity)), style: StrokeStyle(lineWidth: 0.82, lineJoin: .round))
                    ctx.fill(
                        Path(ellipseIn: CGRect(x: x - 1.05, y: my - 1.05, width: 2.1, height: 2.1)),
                        with: .color(crownColor.opacity(min(0.82, nodeOpacity * 1.18)))
                    )
                    for dir in [-1.0, 1.0] {
                        let by = my + CGFloat(dir) * 12.4
                        ctx.fill(
                            Path(ellipseIn: CGRect(x: x - 1.0, y: by - 1.0, width: 2.0, height: 2.0)),
                            with: .color(midColor.opacity(nodeOpacity * 0.80))
                        )
                    }
                }
                drawVerticalNode(x: inset)
                drawVerticalNode(x: cw - inset)
            }
        }
        .frame(width: w, height: h)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
