import AppKit
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - Draggable Knurled Champagne-Gold Meridian Partition Bar (`可拖鎏金子午界尺`)

enum LianxingMeridianBarStyle: Equatable {
    case knurledBarrel
    case engravedPlaque(String)
}

/// Physical machined brushed-champagne-gold partition rail splitting `VISIBLE BAR` and `VEILED VAULT`.
/// Features lathe-turned brass flange end-collars flanking a cylindrical diamond-knurled central barrel
/// (or dense vertical milled knurling arms flanking the engraved `VISIBLE | VEILED` plaque in Compartment `State 02`).
struct LianxingMeridianPartitionBar: View {
    let style: LianxingInstrumentStyle
    let barStyle: LianxingMeridianBarStyle
    var caption: String? = nil
    var onVerticalDrag: ((CGFloat) -> Void)? = nil
    var onVerticalDragEnded: (() -> Void)? = nil

    @State private var isHovered = false

    var body: some View {
        VStack(spacing: 3.5) {
            GeometryReader { proxy in
                let w = max(60, proxy.size.width)
                let h = proxy.size.height

                ZStack {
                    if case .engravedPlaque = barStyle {
                        // Recessed obsidian milling channel cradling the knurled brass rack (`proto-comp State 02`)
                        Capsule(style: .continuous)
                            .fill(Color(red: 0.018, green: 0.020, blue: 0.026))
                            .frame(width: w + 4, height: barHeight + 4.4)
                            .overlay(
                                Capsule(style: .continuous)
                                    .strokeBorder(
                                        LinearGradient(
                                            colors: [Color.black.opacity(0.95), style.goldMid.opacity(0.24)],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        ),
                                        lineWidth: 0.75
                                    )
                            )
                    }

                    // Grounded cast drop shadow beneath the solid brass partition bar
                    Capsule(style: .continuous)
                        .fill(style.dropShadow.opacity(style.isCeladon ? 0.42 : 0.90))
                        .frame(width: w, height: barHeight)
                        .offset(y: 2.0)
                        .blur(radius: 1.5)

                    // Full-width machined brushed-champagne-gold ruler rail
                    RoundedRectangle(cornerRadius: barHeight * 0.36, style: .continuous)
                        .fill(
                            LinearGradient(
                                stops: [
                                    .init(color: style.goldCream, location: 0.00),
                                    .init(color: style.goldLight, location: 0.24),
                                    .init(color: style.goldMid, location: 0.64),
                                    .init(color: style.goldDeep, location: 0.90),
                                    .init(color: style.goldBronzeShadow, location: 1.00)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(width: w, height: barHeight)
                        .overlay {
                            Canvas { ctx, sz in
                                switch barStyle {
                                case .knurledBarrel:
                                    // Top chamfer specular glint line
                                    var sheen = Path()
                                    sheen.move(to: CGPoint(x: 3, y: 1.1))
                                    sheen.addLine(to: CGPoint(x: sz.width - 3, y: 1.1))
                                    ctx.stroke(sheen, with: .color(Color.white.opacity(0.55)), lineWidth: 0.65)

                                    // Micro-etched millimeter vernier graduations along the lower blade edge
                                    let inset: CGFloat = 14
                                    let span = max(8, sz.width - inset * 2)
                                    let ticks = max(20, Int(span / 3.8))
                                    for i in 0...ticks {
                                        let x = inset + (CGFloat(i) / CGFloat(ticks)) * span
                                        let isMaj = i % 5 == 0
                                        let len: CGFloat = isMaj ? sz.height * 0.56 : sz.height * 0.32
                                        var p = Path()
                                        p.move(to: CGPoint(x: x, y: sz.height - len - 0.8))
                                        p.addLine(to: CGPoint(x: x, y: sz.height - 0.8))
                                        ctx.stroke(p, with: .color(style.goldBronzeShadow.opacity(isMaj ? 0.72 : 0.42)), lineWidth: isMaj ? 0.68 : 0.44)
                                    }

                                case .engravedPlaque:
                                    // Dense precision vertical milled knurling teeth flanking `VISIBLE | VEILED`
                                    var x: CGFloat = 4.0
                                    while x < sz.width - 4.0 {
                                        var dark = Path()
                                        dark.move(to: CGPoint(x: x, y: 0.6))
                                        dark.addLine(to: CGPoint(x: x, y: sz.height - 0.6))
                                        ctx.stroke(dark, with: .color(style.goldBronzeShadow.opacity(0.82)), lineWidth: 0.72)
                                        var hi = Path()
                                        hi.move(to: CGPoint(x: x + 0.82, y: 0.6))
                                        hi.addLine(to: CGPoint(x: x + 0.82, y: sz.height - 0.6))
                                        ctx.stroke(hi, with: .color(style.goldCream.opacity(0.55)), lineWidth: 0.44)
                                        x += 2.25
                                    }
                                }
                            }
                        }
                        .overlay(
                            RoundedRectangle(cornerRadius: barHeight * 0.36, style: .continuous)
                                .strokeBorder(
                                    LinearGradient(
                                        colors: [style.goldCream.opacity(isHovered ? 0.98 : 0.82), style.goldBronzeShadow.opacity(0.88)],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    ),
                                    lineWidth: 0.78
                                )
                        )

                    // End-cap slotted retaining pins (obsidian/celadon `knurledBarrel` rails)
                    if case .knurledBarrel = barStyle {
                        HStack {
                            LianxingCornerScrew(style: style, diameter: 4.4, slotAngle: -20)
                                .padding(.leading, 4.5)
                            Spacer(minLength: 0)
                            LianxingCornerScrew(style: style, diameter: 4.4, slotAngle: 35)
                                .padding(.trailing, 4.5)
                        }
                    }

                    // Center interactive grip: flanged diamond-knurled cylinder OR engraved `VISIBLE | VEILED` plaque
                    switch barStyle {
                    case .knurledBarrel:
                        let gripW = min(74, max(40, w * 0.175))
                        let gripH = min(h, barHeight + 7.2)
                        flangedKnurledBarrelGrip(width: gripW, height: gripH)

                    case .engravedPlaque(let text):
                        HStack(spacing: 5) {
                            Circle()
                                .fill(style.goldBronzeShadow.opacity(0.82))
                                .frame(width: 2.6, height: 2.6)
                                .overlay(Circle().strokeBorder(style.goldCream.opacity(0.55), lineWidth: 0.4))
                            Text(text)
                                .font(.system(size: 7.4, weight: .semibold, design: .rounded))
                                .tracking(0.68)
                                .foregroundStyle(Color(red: 0.14, green: 0.10, blue: 0.04))
                            Circle()
                                .fill(style.goldBronzeShadow.opacity(0.82))
                                .frame(width: 2.6, height: 2.6)
                                .overlay(Circle().strokeBorder(style.goldCream.opacity(0.55), lineWidth: 0.4))
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 2.5)
                        .background(
                            Capsule(style: .continuous)
                                .fill(
                                    LinearGradient(
                                        stops: [
                                            .init(color: style.goldCream, location: 0.00),
                                            .init(color: style.goldLight, location: 0.34),
                                            .init(color: style.goldMid, location: 0.78),
                                            .init(color: style.goldDeep, location: 1.00)
                                        ],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                                .overlay(
                                    Capsule(style: .continuous)
                                        .strokeBorder(
                                            LinearGradient(
                                                colors: [Color.white.opacity(0.75), style.goldBronzeShadow.opacity(0.85)],
                                                startPoint: .top,
                                                endPoint: .bottom
                                            ),
                                            lineWidth: 0.75
                                        )
                                )
                                .shadow(color: Color.black.opacity(0.78), radius: 2.4, y: 1.2)
                        )
                    }
                }
                .frame(width: w, height: h)
                .contentShape(Rectangle().inset(by: -5))
                .jadeCursor(onVerticalDrag != nil ? .grab : .automatic)
                .gesture(
                    DragGesture(minimumDistance: 2)
                        .onChanged { value in
                            onVerticalDrag?(value.translation.height)
                        }
                        .onEnded { _ in
                            onVerticalDragEnded?()
                        }
                )
            }
            .frame(height: barStyle == .knurledBarrel ? 18.5 : 16)

            if let caption, !caption.isEmpty {
                Text(caption)
                    .font(.system(size: 8.2, weight: .semibold, design: .rounded))
                    .tracking(0.95)
                    .foregroundStyle(style.isCeladon ? style.secondaryInk : style.warmGoldInk.opacity(0.74))
                    .lineLimit(1)
            }
        }
        .onHover { hovering in
            JadeScrollActivity.shared.applyHover(hovering, to: &isHovered)
        }
    }

    private var barHeight: CGFloat {
        switch barStyle {
        case .knurledBarrel: style.isCeladon ? 10.2 : 8.4
        case .engravedPlaque: 6.6
        }
    }

    /// Lathe-turned 3-piece brass barrel: `[left flange collar | cylindrical diamond-knurled drum | right flange collar]`.
    private func flangedKnurledBarrelGrip(width: CGFloat, height: CGFloat) -> some View {
        let collarW: CGFloat = 3.8
        let drumW = max(24, width - collarW * 2)
        let drumShape = RoundedRectangle(cornerRadius: 2.2, style: .continuous)
        let collarShape = RoundedRectangle(cornerRadius: 2.0, style: .continuous)

        let cylinderGrad = LinearGradient(
            stops: [
                .init(color: style.goldDeep, location: 0.00),
                .init(color: style.goldLight, location: 0.14),
                .init(color: style.goldCream, location: 0.30),
                .init(color: style.goldLight, location: 0.52),
                .init(color: style.goldMid, location: 0.74),
                .init(color: style.goldDeep, location: 0.90),
                .init(color: style.goldBronzeShadow, location: 1.00)
            ],
            startPoint: .top,
            endPoint: .bottom
        )

        return HStack(spacing: -0.5) {
            // Left stepped brass retaining collar
            collarShape
                .fill(cylinderGrad)
                .frame(width: collarW, height: height - 1.2)
                .overlay(collarShape.strokeBorder(style.goldBronzeShadow.opacity(0.85), lineWidth: 0.55))

            // Central diamond-knurled solid brass drum with curved specular roll-off
            ZStack {
                drumShape
                    .fill(cylinderGrad)
                    .frame(width: drumW, height: height)
                    .overlay {
                        Canvas { ctx, sz in
                            var dark = Path()
                            var light = Path()
                            var x: CGFloat = -sz.height
                            while x < sz.width + sz.height {
                                dark.move(to: CGPoint(x: x, y: 0))
                                dark.addLine(to: CGPoint(x: x + sz.height, y: sz.height))
                                dark.move(to: CGPoint(x: x + sz.height, y: 0))
                                dark.addLine(to: CGPoint(x: x, y: sz.height))
                                light.move(to: CGPoint(x: x + 0.85, y: 0))
                                light.addLine(to: CGPoint(x: x + sz.height + 0.85, y: sz.height))
                                x += 2.25
                            }
                            ctx.stroke(dark, with: .color(style.goldBronzeShadow.opacity(0.76)), lineWidth: 0.66)
                            ctx.stroke(light, with: .color(style.goldCream.opacity(0.50)), lineWidth: 0.44)
                        }
                        .clipShape(drumShape)
                    }
                    // Cylindrical 3D sheen wrapping over the knurling texture
                    .overlay {
                        drumShape
                            .fill(
                                LinearGradient(
                                    stops: [
                                        .init(color: Color.black.opacity(0.24), location: 0.00),
                                        .init(color: Color.white.opacity(0.24), location: 0.28),
                                        .init(color: Color.white.opacity(0.00), location: 0.55),
                                        .init(color: Color.black.opacity(0.38), location: 1.00)
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                    }
                    .overlay(
                        drumShape
                            .strokeBorder(
                                LinearGradient(
                                    colors: [style.goldCream.opacity(0.95), style.goldBronzeShadow.opacity(0.88)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: 0.80
                            )
                    )
            }

            // Right stepped brass retaining collar
            collarShape
                .fill(cylinderGrad)
                .frame(width: collarW, height: height - 1.2)
                .overlay(collarShape.strokeBorder(style.goldBronzeShadow.opacity(0.85), lineWidth: 0.55))
        }
        .shadow(color: style.dropShadow.opacity(style.isCeladon ? 0.62 : 0.92), radius: 3.0, y: 2.0)
    }
}

// MARK: - 3-Stop Mechanical Vernier Filter Switch (`ALL · ACTIVE · VEILED` / `ALL · RUN · HIDDEN`)

struct LianxingVernierTriSwitch: View {
    let selected: JadeMenuBarDeckFilterMode
    let labels: (String, String, String)
    let style: LianxingInstrumentStyle
    var labelsAbove: Bool = false
    var compact: Bool = false
    var showsGraduationScale: Bool = false
    let reduceMotion: Bool
    let onSelect: (JadeMenuBarDeckFilterMode) -> Void

    private var selectedIndex: Int {
        switch selected {
        case .all: 0
        case .running: 1
        case .collected: 2
        }
    }

    var body: some View {
        VStack(spacing: compact ? 2.5 : 3.5) {
            if labelsAbove {
                labelsRow
            }

            GeometryReader { proxy in
                let w = max(56, proxy.size.width)
                let thumbW: CGFloat = style.isCeladon ? 26 : 11.5
                let thumbH: CGFloat = style.isCeladon ? 12.0 : 11.5
                let usable = max(1, w - thumbW - 4)
                let x = 2 + thumbW * 0.5 + usable * (CGFloat(selectedIndex) / 2.0)
                let slotH: CGFloat = style.isCeladon ? 7.8 : 6.2

                ZStack(alignment: .leading) {
                    // Recessed milled track slot with top overhang shadow + 3 engraved detent stops
                    Capsule(style: .continuous)
                        .fill(
                            LinearGradient(
                                stops: style.isCeladon
                                    ? [
                                        .init(color: style.wellTop, location: 0.00),
                                        .init(color: style.wellBottom, location: 0.62),
                                        .init(color: style.raisedCardTop.opacity(0.75), location: 1.00)
                                    ]
                                    : [
                                        .init(color: Color(red: 0.014, green: 0.016, blue: 0.022), location: 0.00),
                                        .init(color: Color(red: 0.044, green: 0.048, blue: 0.058), location: 0.70),
                                        .init(color: Color(red: 0.075, green: 0.080, blue: 0.092), location: 1.00)
                                    ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(width: w, height: slotH)
                        .overlay {
                            // 3 physical gold detent stops along the recessed track
                            HStack {
                                ForEach(0..<3, id: \.self) { idx in
                                    Circle()
                                        .fill(style.goldMid.opacity(idx == selectedIndex ? 0.85 : 0.38))
                                        .frame(width: 2.2, height: 2.2)
                                    if idx < 2 { Spacer(minLength: 0) }
                                }
                            }
                            .padding(.horizontal, thumbW * 0.5)
                        }
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(
                                    LinearGradient(
                                        colors: style.isCeladon
                                            ? [style.bezelInner, Color.white.opacity(style.isDark ? 0.18 : 0.92)]
                                            : [Color.black.opacity(0.92), style.goldMid.opacity(0.48)],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    ),
                                    lineWidth: 0.80
                                )
                        )

                    // Active brushed-gold rail left of thumb
                    Capsule(style: .continuous)
                        .fill(LinearGradient(colors: [style.goldCream, style.goldMid], startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(4, x), height: style.isCeladon ? 3.2 : 2.2)
                        .padding(.leading, 2)

                    // Tactile lathe-turned brushed-gold vernier sliding pill / stud
                    Group {
                        if style.isCeladon {
                            Capsule(style: .continuous)
                                .fill(
                                    LinearGradient(
                                        stops: [
                                            .init(color: style.goldCream, location: 0.00),
                                            .init(color: style.goldLight, location: 0.30),
                                            .init(color: style.goldMid, location: 0.72),
                                            .init(color: style.goldDeep, location: 1.00)
                                        ],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                                .frame(width: thumbW, height: thumbH)
                                .overlay {
                                    HStack(spacing: 2.0) {
                                        Rectangle()
                                            .fill(style.goldBronzeShadow.opacity(0.68))
                                            .frame(width: 1.0, height: thumbH * 0.54)
                                        Rectangle()
                                            .fill(style.goldCream.opacity(0.75))
                                            .frame(width: 0.8, height: thumbH * 0.54)
                                    }
                                }
                                .overlay(
                                    Capsule(style: .continuous)
                                        .strokeBorder(
                                            LinearGradient(
                                                colors: [Color.white.opacity(0.80), style.goldBronzeShadow.opacity(0.75)],
                                                startPoint: .top,
                                                endPoint: .bottom
                                            ),
                                            lineWidth: 0.72
                                        )
                                )
                                .shadow(color: style.dropShadow.opacity(0.58), radius: 2.2, y: 1.4)
                        } else {
                            ZStack {
                                Circle()
                                    .fill(
                                        RadialGradient(
                                            stops: [
                                                .init(color: Color.white.opacity(0.95), location: 0.00),
                                                .init(color: style.goldCream, location: 0.25),
                                                .init(color: style.goldLight, location: 0.54),
                                                .init(color: style.goldDeep, location: 0.92),
                                                .init(color: style.goldBronzeShadow, location: 1.00)
                                            ],
                                            center: UnitPoint(x: 0.30, y: 0.26),
                                            startRadius: 0.2,
                                            endRadius: thumbW * 0.66
                                        )
                                    )
                                    .frame(width: thumbW, height: thumbW)
                                Circle()
                                    .strokeBorder(style.goldBronzeShadow.opacity(0.45), lineWidth: 0.55)
                                    .frame(width: thumbW * 0.66, height: thumbW * 0.66)
                            }
                            .overlay(Circle().strokeBorder(style.goldCream.opacity(0.80), lineWidth: 0.62))
                            .shadow(color: Color.black.opacity(0.88), radius: 2.2, y: 1.4)
                        }
                    }
                    .position(x: x, y: proxy.size.height * 0.5)
                    .animation(JadeMotion.resolve(JadeMotion.tactile, reduceMotion: reduceMotion), value: selectedIndex)
                }
                .contentShape(Rectangle().inset(by: -5))
                .jadeCursor(.pointer)
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onEnded { gesture in
                            let ratio = min(1.0, max(0.0, gesture.location.x / max(1, w)))
                            let target: JadeMenuBarDeckFilterMode = ratio < 0.33 ? .all : (ratio < 0.67 ? .running : .collected)
                            if target != selected {
                                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                                onSelect(target)
                            }
                        }
                )
            }
            .frame(height: 13.5)

            if showsGraduationScale {
                Canvas { ctx, sz in
                    let count = 20
                    let span = max(10, sz.width - 8)
                    for i in 0...count {
                        let x = 4 + (CGFloat(i) / CGFloat(count)) * span
                        let isMaj = i % 5 == 0
                        let len: CGFloat = isMaj ? sz.height : sz.height * 0.52
                        var p = Path()
                        p.move(to: CGPoint(x: x, y: 0))
                        p.addLine(to: CGPoint(x: x, y: len))
                        ctx.stroke(
                            p,
                            with: .color(style.goldMid.opacity(isMaj ? 0.78 : 0.38)),
                            lineWidth: isMaj ? 0.70 : 0.44
                        )
                    }
                }
                .frame(height: 5.5)
                .allowsHitTesting(false)
            }

            if !labelsAbove {
                labelsRow
            }
        }
    }

    private var labelsRow: some View {
        HStack(spacing: 2) {
            stopButton(labels.0, mode: .all)
            Spacer(minLength: 0)
            stopButton(labels.1, mode: .running)
            Spacer(minLength: 0)
            stopButton(labels.2, mode: .collected)
        }
    }

    private func stopButton(_ text: String, mode: JadeMenuBarDeckFilterMode) -> some View {
        let isSelected = selected == mode
        return Button {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            onSelect(mode)
        } label: {
            Text(text)
                .font(.system(size: compact ? 6.6 : 7.6, weight: isSelected ? .bold : .medium, design: .rounded))
                .tracking(0.35)
                .foregroundStyle(
                    isSelected
                        ? (style.isCeladon ? style.primaryInk : style.goldCream)
                        : style.secondaryInk.opacity(0.82)
                )
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .buttonStyle(.plain)
        .jadeCursor(.pointer)
    }
}

// MARK: - Knurled Scan Crown / Vertical Thumbwheel with Stem Collar (`滚花校准表冠`)

enum LianxingKnurlPattern: Equatable {
    case verticalDiamond
    case verticalRibs
    case horizontalRibs
}

struct LianxingKnurledCrownWheel: View {
    let width: CGFloat
    let height: CGFloat
    let pattern: LianxingKnurlPattern
    var showsStemCollar: Bool = false
    let style: LianxingInstrumentStyle
    let tooltip: String
    let action: () -> Void

    @State private var isPressed = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: min(3.8, min(width, height) * 0.30), style: .continuous)
        let isVerticalCyl = pattern == .verticalDiamond || pattern == .horizontalRibs
        Button {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            action()
        } label: {
            Group {
                if showsStemCollar && pattern == .verticalRibs {
                    // Angled watchmaker crown: machined fluted barrel seated on a turned brass neck collar!
                    VStack(spacing: -0.6) {
                        flutedDrum(shape: shape, isVerticalCyl: false)
                        // Turned cylindrical brass crown neck / tube entering the 45° CNC chassis chamfer
                        Rectangle()
                            .fill(
                                LinearGradient(
                                    colors: [style.goldBronzeShadow, style.goldLight, style.goldMid, style.goldBronzeShadow],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: width * 0.54, height: 3.4)
                            .overlay(
                                Rectangle()
                                    .fill(Color.black.opacity(0.65))
                                    .frame(height: 0.9),
                                alignment: .top
                            )
                    }
                } else if showsStemCollar && pattern == .horizontalRibs {
                    // Side-mounted protruding scan thumbwheel anchored via a milled dark-brass flange seat
                    HStack(spacing: -0.6) {
                        Rectangle()
                            .fill(
                                LinearGradient(
                                    colors: [style.goldBronzeShadow, style.goldMid, style.goldDeep, style.goldBronzeShadow],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .frame(width: 3.2, height: height * 0.72)
                            .overlay(
                                Rectangle().fill(Color.black.opacity(0.75)).frame(width: 0.9),
                                alignment: .trailing
                            )
                        flutedDrum(shape: shape, isVerticalCyl: true)
                    }
                } else {
                    ZStack {
                        if pattern == .verticalDiamond {
                            // Recessed pocket housing vertical diamond-knurled golden scan roller (`proto-dropdown` top-right)
                            RoundedRectangle(cornerRadius: min(5.2, width * 0.36), style: .continuous)
                                .fill(
                                    LinearGradient(
                                        colors: style.isCeladon
                                            ? [style.wellTop, style.wellBottom]
                                            : [Color(red: 0.020, green: 0.022, blue: 0.030), Color(red: 0.045, green: 0.050, blue: 0.060)],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                .frame(width: width + 4.4, height: height + 4.4)
                                .overlay(
                                    RoundedRectangle(cornerRadius: min(5.2, width * 0.36), style: .continuous)
                                        .strokeBorder(
                                            LinearGradient(
                                                colors: style.isCeladon
                                                    ? [style.bezelInner, Color.white.opacity(style.isDark ? 0.18 : 0.90)]
                                                    : [Color.black.opacity(0.95), style.goldMid.opacity(0.28)],
                                                startPoint: .topLeading,
                                                endPoint: .bottomTrailing
                                            ),
                                            lineWidth: 0.85
                                        )
                                )
                        }
                        flutedDrum(shape: shape, isVerticalCyl: isVerticalCyl)
                    }
                }
            }
            .scaleEffect(isPressed ? 0.94 : 1.0)
            .contentShape(Rectangle().inset(by: -4))
        }
        .buttonStyle(.plain)
        .jadeCursor(.pointer)
        .jadeTooltip(tooltip)
        .accessibilityLabel(tooltip)
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in isPressed = true }
                .onEnded { _ in isPressed = false }
        )
    }

    private func flutedDrum(shape: RoundedRectangle, isVerticalCyl: Bool) -> some View {
        shape
            .fill(
                LinearGradient(
                    stops: [
                        .init(color: style.goldBronzeShadow, location: 0.00),
                        .init(color: style.goldLight, location: 0.18),
                        .init(color: style.goldCream, location: 0.34),
                        .init(color: style.goldLight, location: 0.56),
                        .init(color: style.goldMid, location: 0.78),
                        .init(color: style.goldBronzeShadow, location: 1.00)
                    ],
                    startPoint: isVerticalCyl ? .top : .leading,
                    endPoint: isVerticalCyl ? .bottom : .trailing
                )
            )
            .frame(width: width, height: height)
            .overlay {
                Canvas { ctx, sz in
                    switch pattern {
                    case .verticalDiamond:
                        var dark = Path()
                        var light = Path()
                        var y: CGFloat = -sz.width
                        while y < sz.height + sz.width {
                            dark.move(to: CGPoint(x: 0, y: y))
                            dark.addLine(to: CGPoint(x: sz.width, y: y + sz.width))
                            dark.move(to: CGPoint(x: sz.width, y: y))
                            dark.addLine(to: CGPoint(x: 0, y: y + sz.width))
                            light.move(to: CGPoint(x: 0, y: y + 0.9))
                            light.addLine(to: CGPoint(x: sz.width, y: y + sz.width + 0.9))
                            y += 2.5
                        }
                        ctx.stroke(dark, with: .color(style.goldBronzeShadow.opacity(0.74)), lineWidth: 0.66)
                        ctx.stroke(light, with: .color(style.goldCream.opacity(0.46)), lineWidth: 0.44)

                    case .verticalRibs:
                        var dark = Path()
                        var light = Path()
                        var x: CGFloat = 1.5
                        while x < sz.width - 1.2 {
                            dark.move(to: CGPoint(x: x, y: 0.4))
                            dark.addLine(to: CGPoint(x: x, y: sz.height - 0.4))
                            light.move(to: CGPoint(x: x + 0.82, y: 0.4))
                            light.addLine(to: CGPoint(x: x + 0.82, y: sz.height - 0.4))
                            x += 2.1
                        }
                        ctx.stroke(dark, with: .color(style.goldBronzeShadow.opacity(0.84)), lineWidth: 0.78)
                        ctx.stroke(light, with: .color(style.goldCream.opacity(0.58)), lineWidth: 0.48)

                    case .horizontalRibs:
                        var dark = Path()
                        var light = Path()
                        var y: CGFloat = 1.8
                        while y < sz.height - 1.4 {
                            dark.move(to: CGPoint(x: 0.5, y: y))
                            dark.addLine(to: CGPoint(x: sz.width - 0.5, y: y))
                            light.move(to: CGPoint(x: 0.5, y: y + 0.88))
                            light.addLine(to: CGPoint(x: sz.width - 0.5, y: y + 0.88))
                            y += 2.35
                        }
                        ctx.stroke(dark, with: .color(style.goldBronzeShadow.opacity(0.84)), lineWidth: 0.78)
                        ctx.stroke(light, with: .color(style.goldCream.opacity(0.56)), lineWidth: 0.48)
                    }
                }
                .clipShape(shape)
            }
            // Curved cylindrical specular wrap over the knurling grooves
            .overlay {
                shape
                    .fill(
                        LinearGradient(
                            stops: [
                                .init(color: Color.black.opacity(0.32), location: 0.00),
                                .init(color: Color.white.opacity(0.26), location: 0.28),
                                .init(color: Color.white.opacity(0.00), location: 0.56),
                                .init(color: Color.black.opacity(0.42), location: 1.00)
                            ],
                            startPoint: isVerticalCyl ? .top : .leading,
                            endPoint: isVerticalCyl ? .bottom : .trailing
                        )
                    )
            }
            .overlay(shape.strokeBorder(style.goldCream.opacity(0.68), lineWidth: 0.62))
            .shadow(color: style.dropShadow.opacity(0.80), radius: 2.4, y: 1.4)
    }
}

// MARK: - Sculpted Horizontal Brass Pull Latch (`Compartment State 01 ↔ State 02`)

struct LianxingBrassPullLatch: View {
    let isOpen: Bool
    let style: LianxingInstrumentStyle
    let width: CGFloat
    let height: CGFloat
    let tooltip: String
    let reduceMotion: Bool
    let action: () -> Void

    var body: some View {
        let knobD = height - 4.2
        Button {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            action()
        } label: {
            ZStack(alignment: isOpen ? .trailing : .leading) {
                // Milled brass-lined pill channel with top overhang cast shadow
                Capsule(style: .continuous)
                    .fill(
                        LinearGradient(
                            stops: [
                                .init(color: Color(red: 0.025, green: 0.022, blue: 0.016), location: 0.00),
                                .init(color: Color(red: 0.22, green: 0.17, blue: 0.09), location: 0.42),
                                .init(color: style.goldMid.opacity(0.72), location: 0.88),
                                .init(color: style.goldLight.opacity(0.62), location: 1.00)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: width, height: height)
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(
                                LinearGradient(
                                    colors: [Color.black.opacity(0.95), style.goldBronzeShadow, style.goldCream.opacity(0.80)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: 1.05
                            )
                    )

                // Lathe-turned domed solid champagne-gold slider button with concentric turning groove
                ZStack {
                    Circle()
                        .fill(
                            RadialGradient(
                                stops: [
                                    .init(color: Color.white.opacity(0.96), location: 0.00),
                                    .init(color: style.goldCream, location: 0.24),
                                    .init(color: style.goldLight, location: 0.54),
                                    .init(color: style.goldMid, location: 0.80),
                                    .init(color: style.goldDeep, location: 1.00)
                                ],
                                center: UnitPoint(x: 0.30, y: 0.26),
                                startRadius: 0.2,
                                endRadius: knobD * 0.66
                            )
                        )
                        .frame(width: knobD, height: knobD)
                    Circle()
                        .strokeBorder(
                            LinearGradient(
                                colors: [style.goldBronzeShadow.opacity(0.45), style.goldCream.opacity(0.60)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 0.6
                        )
                        .frame(width: knobD * 0.68, height: knobD * 0.68)
                }
                .overlay(Circle().strokeBorder(style.goldCream.opacity(0.82), lineWidth: 0.68))
                .shadow(color: Color.black.opacity(0.88), radius: 2.6, y: 1.4)
                .padding(.horizontal, 2.2)
            }
            .animation(JadeMotion.resolve(JadeMotion.tactile, reduceMotion: reduceMotion), value: isOpen)
            .contentShape(Capsule().inset(by: -4))
        }
        .buttonStyle(.plain)
        .jadeCursor(.pointer)
        .jadeTooltip(tooltip)
        .accessibilityLabel(tooltip)
    }
}

// MARK: - Cabochon Emerald Jewel Bearing (`1×1` Shoulder & Compartment Iris Collet — Delegated to `Horology/` SSOT)

struct LianxingEmeraldJewel: View {
    let lit: Bool
    let diameter: CGFloat
    let style: LianxingInstrumentStyle

    var body: some View {
        JadeInstrumentJewel(
            tone: .emerald,
            palette: style.palette,
            diameter: diameter,
            lit: lit,
            colletRing: true
        )
    }
}
