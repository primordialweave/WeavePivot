import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - Unified Liquid Celadon Jade Hairline Divider (P1)

/// Subtle celadon-tinted hairline separator replacing raw system grey `Divider()`.
/// Custom Song-dynasty celadon filigree divider (`宋式青玉纹样分割线`).
/// Echoes `JadeFiligreeBorder` with a tapered celadon-jade hairline and centered `盘长织结`
/// (horizontal) or `织纬菱节` (vertical) carved jade knot. Supports optional centered label
/// and a quiet `.hairline` variant for ultra-compact slots.
public struct JadeDivider: View {
    public enum Orientation: Sendable {
        case horizontal
        case vertical
    }

    public enum Style: Sendable {
        case filigree
        case hairline
    }

    public var orientation: Orientation = .horizontal
    public var style: Style = .filigree
    public var label: String? = nil
    public var opacity: Double = 0.26

    public init(
        orientation: Orientation = .horizontal,
        style: Style = .filigree,
        label: String? = nil,
        opacity: Double = 0.26
    ) {
        self.orientation = orientation
        self.style = style
        self.label = label
        self.opacity = opacity
    }

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.jadeSurfacePalette) private var surfacePalette
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.jadeForceOpaqueFallback) private var forceOpaqueFallback
    @Environment(\.jadeAppearance) private var appearance

    private var flat: Bool {
        forceOpaqueFallback || reduceTransparency || contrast == .increased
    }

    public var body: some View {
        let isObsidianGold = surfacePalette == .obsidianGold
        let isDark = isObsidianGold || colorScheme == .dark
        let spec = accentMaterial.resolvedSpec(for: isDark ? .dark : .light)
        let midJade = isObsidianGold ? JadeObsidianPalette.champagne : (isDark ? spec.crown : spec.body)
        let deepInk = isObsidianGold ? JadeObsidianPalette.burnishedGold : (isDark ? spec.caustic : spec.deepEdge)
        let crownJade = isObsidianGold ? JadeObsidianPalette.champagneBright : (isDark ? spec.rimLight : spec.crown)
        let lineOpacity = flat ? max(opacity, 0.34) : max(opacity, isDark ? 0.28 : 0.22)
        let effectiveStyle: Style = (style == .filigree && !appearance.showsFiligree) ? .hairline : style

        switch orientation {
        case .horizontal:
            if let label, !label.isEmpty {
                HStack(spacing: 8) {
                    horizontalLineSegment(leadingFade: true, midJade: midJade, deepInk: deepInk, lineOpacity: lineOpacity)
                    Text(label)
                        .font(JadeTypography.micro)
                        .foregroundStyle(JadePalette.muted(for: surfacePalette))
                        .lineLimit(1)
                        .fixedSize()
                    horizontalLineSegment(leadingFade: false, midJade: midJade, deepInk: deepInk, lineOpacity: lineOpacity)
                }
                .frame(height: 16)
                .accessibilityElement(children: .combine)
            } else if effectiveStyle == .hairline {
                Rectangle()
                    .fill(
                        LinearGradient(
                            colors: flat
                                ? [deepInk.opacity(lineOpacity), deepInk.opacity(lineOpacity)]
                                : [deepInk.opacity(0.03), midJade.opacity(lineOpacity), deepInk.opacity(0.03)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(height: 1)
                    .frame(maxWidth: .infinity)
                    .frame(height: style == .filigree ? 10 : 1)
                    .accessibilityHidden(true)
            } else {
                Canvas { ctx, size in
                    let w = size.width
                    let cy = size.height / 2
                    let mx = w / 2
                    guard w > 8 else { return }

                    let showKnot = w >= 64
                    let knotHalfW: CGFloat = 10.5
                    let knotHalfH: CGFloat = 3.0
                    let gap: CGFloat = showKnot ? (knotHalfW + 8.5) : 0

                    // Tapered left & right hairlines
                    let leftEnd = max(0, mx - gap)
                    if leftEnd > 1 {
                        var leftLine = Path()
                        leftLine.move(to: CGPoint(x: 0, y: cy))
                        leftLine.addLine(to: CGPoint(x: leftEnd, y: cy))
                        ctx.stroke(
                            leftLine,
                            with: .linearGradient(
                                Gradient(colors: flat
                                    ? [deepInk.opacity(lineOpacity), deepInk.opacity(lineOpacity)]
                                    : [deepInk.opacity(0.02), midJade.opacity(lineOpacity)]),
                                startPoint: CGPoint(x: 0, y: cy),
                                endPoint: CGPoint(x: leftEnd, y: cy)
                            ),
                            style: StrokeStyle(lineWidth: 0.9, lineCap: .round)
                        )
                    }

                    let rightStart = min(w, mx + gap)
                    if w - rightStart > 1 {
                        var rightLine = Path()
                        rightLine.move(to: CGPoint(x: rightStart, y: cy))
                        rightLine.addLine(to: CGPoint(x: w, y: cy))
                        ctx.stroke(
                            rightLine,
                            with: .linearGradient(
                                Gradient(colors: flat
                                    ? [deepInk.opacity(lineOpacity), deepInk.opacity(lineOpacity)]
                                    : [midJade.opacity(lineOpacity), deepInk.opacity(0.02)]),
                                startPoint: CGPoint(x: rightStart, y: cy),
                                endPoint: CGPoint(x: w, y: cy)
                            ),
                            style: StrokeStyle(lineWidth: 0.9, lineCap: .round)
                        )
                    }

                    guard showKnot else { return }

                    // Center endless-weave lozenge (`盘长织结印`)
                    let knotStroke = flat ? deepInk.opacity(0.56) : midJade.opacity(min(0.58, lineOpacity * 1.95))
                    var outer = Path()
                    outer.move(to: CGPoint(x: mx - knotHalfW, y: cy))
                    outer.addLine(to: CGPoint(x: mx, y: cy - knotHalfH))
                    outer.addLine(to: CGPoint(x: mx + knotHalfW, y: cy))
                    outer.addLine(to: CGPoint(x: mx, y: cy + knotHalfH))
                    outer.closeSubpath()
                    if !flat {
                        ctx.fill(outer, with: .color(isDark ? .black.opacity(0.35) : .white.opacity(0.65)))
                    }
                    ctx.stroke(outer, with: .color(knotStroke), style: StrokeStyle(lineWidth: 0.9, lineJoin: .round))

                    var core = Path()
                    core.move(to: CGPoint(x: mx - 3.0, y: cy))
                    core.addLine(to: CGPoint(x: mx, y: cy - 1.45))
                    core.addLine(to: CGPoint(x: mx + 3.0, y: cy))
                    core.addLine(to: CGPoint(x: mx, y: cy + 1.45))
                    core.closeSubpath()
                    ctx.fill(core, with: .color(knotStroke))

                    // Flanking micro beads & crown highlight accent wings
                    for dir in [-1.0, 1.0] {
                        let bx = mx + CGFloat(dir) * (knotHalfW + 4.8)
                        ctx.fill(
                            Path(ellipseIn: CGRect(x: bx - 1.2, y: cy - 1.2, width: 2.4, height: 2.4)),
                            with: .color(knotStroke.opacity(0.84))
                        )
                        if !flat, w >= 120 {
                            var wing = Path()
                            wing.move(to: CGPoint(x: mx + CGFloat(dir) * (knotHalfW + 9.5), y: cy))
                            wing.addLine(to: CGPoint(x: mx + CGFloat(dir) * (knotHalfW + 21.0), y: cy))
                            ctx.stroke(wing, with: .color(crownJade.opacity(0.42)), style: StrokeStyle(lineWidth: 0.95, lineCap: .round))
                        }
                    }
                }
                .frame(height: 10)
                .frame(maxWidth: .infinity)
                .accessibilityHidden(true)
            }

        case .vertical:
            if style == .hairline {
                Rectangle()
                    .fill(
                        LinearGradient(
                            colors: flat
                                ? [deepInk.opacity(lineOpacity), deepInk.opacity(lineOpacity)]
                                : [deepInk.opacity(0.03), midJade.opacity(lineOpacity), deepInk.opacity(0.03)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: 1)
                    .accessibilityHidden(true)
            } else {
                Canvas { ctx, size in
                    let cx = size.width / 2
                    let h = size.height
                    let my = h / 2
                    guard h > 8 else { return }

                    let showNode = h >= 26
                    let nodeHalfH: CGFloat = min(7.5, h * 0.22)
                    let nodeHalfW: CGFloat = 2.4
                    let gap: CGFloat = showNode ? (nodeHalfH + 5.0) : 0

                    let topEnd = max(0, my - gap)
                    if topEnd > 1 {
                        var topLine = Path()
                        topLine.move(to: CGPoint(x: cx, y: 0))
                        topLine.addLine(to: CGPoint(x: cx, y: topEnd))
                        ctx.stroke(
                            topLine,
                            with: .linearGradient(
                                Gradient(colors: flat
                                    ? [deepInk.opacity(lineOpacity), deepInk.opacity(lineOpacity)]
                                    : [deepInk.opacity(0.02), midJade.opacity(lineOpacity)]),
                                startPoint: CGPoint(x: cx, y: 0),
                                endPoint: CGPoint(x: cx, y: topEnd)
                            ),
                            style: StrokeStyle(lineWidth: 0.9, lineCap: .round)
                        )
                    }

                    let bottomStart = min(h, my + gap)
                    if h - bottomStart > 1 {
                        var bottomLine = Path()
                        bottomLine.move(to: CGPoint(x: cx, y: bottomStart))
                        bottomLine.addLine(to: CGPoint(x: cx, y: h))
                        ctx.stroke(
                            bottomLine,
                            with: .linearGradient(
                                Gradient(colors: flat
                                    ? [deepInk.opacity(lineOpacity), deepInk.opacity(lineOpacity)]
                                    : [midJade.opacity(lineOpacity), deepInk.opacity(0.02)]),
                                startPoint: CGPoint(x: cx, y: bottomStart),
                                endPoint: CGPoint(x: cx, y: h)
                            ),
                            style: StrokeStyle(lineWidth: 0.9, lineCap: .round)
                        )
                    }

                    guard showNode else { return }

                    let nodeStroke = flat ? deepInk.opacity(0.54) : midJade.opacity(min(0.55, lineOpacity * 1.9))
                    var diamond = Path()
                    diamond.move(to: CGPoint(x: cx, y: my - nodeHalfH))
                    diamond.addLine(to: CGPoint(x: cx + nodeHalfW, y: my))
                    diamond.addLine(to: CGPoint(x: cx, y: my + nodeHalfH))
                    diamond.addLine(to: CGPoint(x: cx - nodeHalfW, y: my))
                    diamond.closeSubpath()
                    if !flat {
                        ctx.fill(diamond, with: .color(.white.opacity(0.62)))
                    }
                    ctx.stroke(diamond, with: .color(nodeStroke), style: StrokeStyle(lineWidth: 0.85, lineJoin: .round))

                    ctx.fill(
                        Path(ellipseIn: CGRect(x: cx - 1.1, y: my - 1.1, width: 2.2, height: 2.2)),
                        with: .color(nodeStroke)
                    )

                    if h >= 44 {
                        for dir in [-1.0, 1.0] {
                            let by = my + CGFloat(dir) * (nodeHalfH + 3.6)
                            ctx.fill(
                                Path(ellipseIn: CGRect(x: cx - 1.0, y: by - 1.0, width: 2.0, height: 2.0)),
                                with: .color(nodeStroke.opacity(0.80))
                            )
                        }
                    }
                }
                .frame(width: 9)
                .accessibilityHidden(true)
            }
        }
    }

    private func horizontalLineSegment(
        leadingFade: Bool,
        midJade: Color,
        deepInk: Color,
        lineOpacity: Double
    ) -> some View {
        HStack(spacing: 4) {
            if !leadingFade {
                Circle()
                    .fill(midJade.opacity(flat ? 0.55 : 0.42))
                    .frame(width: 3, height: 3)
            }
            Rectangle()
                .fill(
                    LinearGradient(
                        colors: flat
                            ? [deepInk.opacity(lineOpacity), deepInk.opacity(lineOpacity)]
                            : (leadingFade
                                ? [deepInk.opacity(0.02), midJade.opacity(lineOpacity)]
                                : [midJade.opacity(lineOpacity), deepInk.opacity(0.02)]),
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .frame(height: 0.9)
            if leadingFade {
                Circle()
                    .fill(midJade.opacity(flat ? 0.55 : 0.42))
                    .frame(width: 3, height: 3)
            }
        }
        .accessibilityHidden(true)
    }
}
