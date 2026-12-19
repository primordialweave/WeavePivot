import SwiftUI

/// Ultra-restrained Song-dynasty corner filigree (`宋式底角暗纹`) for the expanded Weave Island shell.
/// Honors the global `showsFiligree` ("玉雕边框线") preference without wrapping the shell in a full double-frame:
/// renders only quiet single-layer bottom-left & bottom-right corner arcs + miniature diamond pins, leaving
/// the vertical walls clean and the bottom edge free for the signature fine-gold lip.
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
        let inset: CGFloat = 3.5
        let cornerGap: CGFloat = 2.0
        let w = width
        let h = height
        let topLimit = max(inset, collarTop + 6)
        let innerR = max(6, cornerRadius - inset)
        let cornerOffset = inset + cornerGap
        let cornerR = max(5, cornerRadius - cornerOffset)
        let scale = opacityScale

        let cornerSize = max(24, cornerOffset + cornerR + 4)
        let arcOpacity = min(0.32, 0.24 * scale)
        let beadOpacity = min(0.46, arcOpacity * 1.28)
        let isVisible = w >= 110 && h > topLimit + innerR + 14

        VStack(spacing: 0) {
            Spacer(minLength: 0)
            if isVisible {
                HStack(spacing: 0) {
                    IslandCornerFiligreeView(
                        isTrailing: false,
                        cornerOffset: cornerOffset,
                        cornerRadius: cornerR,
                        cornerGap: cornerGap,
                        arcColor: midColor.opacity(arcOpacity),
                        beadColor: crownColor.opacity(beadOpacity)
                    )
                    .frame(width: cornerSize, height: cornerSize)
                    Spacer(minLength: 0)
                    IslandCornerFiligreeView(
                        isTrailing: true,
                        cornerOffset: cornerOffset,
                        cornerRadius: cornerR,
                        cornerGap: cornerGap,
                        arcColor: midColor.opacity(arcOpacity),
                        beadColor: crownColor.opacity(beadOpacity)
                    )
                    .frame(width: cornerSize, height: cornerSize)
                }
            }
        }
        .frame(width: w, height: h)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct IslandCornerFiligreeView: View {
    let isTrailing: Bool
    let cornerOffset: CGFloat
    let cornerRadius: CGFloat
    let cornerGap: CGFloat
    let arcColor: Color
    let beadColor: Color

    var body: some View {
        ZStack {
            IslandCornerFiligreeArcShape(
                isTrailing: isTrailing,
                cornerOffset: cornerOffset,
                cornerRadius: cornerRadius
            )
            .stroke(arcColor, style: StrokeStyle(lineWidth: 0.78, lineCap: .round))

            IslandCornerFiligreeBeadShape(
                isTrailing: isTrailing,
                cornerOffset: cornerOffset,
                cornerRadius: cornerRadius,
                cornerGap: cornerGap
            )
            .fill(beadColor)
        }
    }
}

private struct IslandCornerFiligreeArcShape: Shape {
    let isTrailing: Bool
    let cornerOffset: CGFloat
    let cornerRadius: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let cx = isTrailing ? (rect.width - cornerOffset - cornerRadius) : (cornerOffset + cornerRadius)
        let cy = rect.height - cornerOffset - cornerRadius
        path.addArc(
            center: CGPoint(x: cx, y: cy),
            radius: cornerRadius,
            startAngle: .degrees(isTrailing ? 10 : 100),
            endAngle: .degrees(isTrailing ? 80 : 170),
            clockwise: false
        )
        return path
    }
}

private struct IslandCornerFiligreeBeadShape: Shape {
    let isTrailing: Bool
    let cornerOffset: CGFloat
    let cornerRadius: CGFloat
    let cornerGap: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let cx = isTrailing ? (rect.width - cornerOffset - cornerRadius) : (cornerOffset + cornerRadius)
        let cy = rect.height - cornerOffset - cornerRadius
        let diagX: CGFloat = isTrailing ? 1 : -1
        let midDist = cornerRadius + cornerGap * 0.5
        let beadRadius: CGFloat = 1.35
        let bx = cx + diagX * midDist * 0.7071
        let by = cy + midDist * 0.7071
        path.move(to: CGPoint(x: bx, y: by - beadRadius))
        path.addLine(to: CGPoint(x: bx + beadRadius, y: by))
        path.addLine(to: CGPoint(x: bx, y: by + beadRadius))
        path.addLine(to: CGPoint(x: bx - beadRadius, y: by))
        path.closeSubpath()
        return path
    }
}
