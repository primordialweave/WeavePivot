import AppKit
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - Bespoke Song Celadon Plugin Control Center Micro-Instruments (`捕光镜` · `灵犀录` · `百宝箱`)

/// Bespoke Song Celadon horological micro-instrument kinds covering the remaining Capture, Clipboard,
/// and Toolbox Control Center controls (`HOROLOGY_INSTRUMENT_STANDARD`, `ADR-039`).
public enum JadePluginMicroInstrumentKind: Equatable, Sendable {
    /// `captureModule` (区域截图) — 6-blade optical camera shutter iris + crosshair reticle + brass shutter coin.
    case captureAperture
    /// `captureScroll` (滚动截图) — vertical diamond-knurled scroll drum + bidirectional guide chevrons inside 36-tick bezel.
    case captureScroll
    /// `captureRecord` (快速录屏) — CNC gold cinema lens bezel housing a luminous Cinnabar Gemstone REC jewel.
    case captureRecord
    /// `clipboardModule` (剪贴板记录) — celadon folio ledger plate with top brushed-gold clasp bar & emerald 6 o'clock bearing.
    case clipboardLedger
    /// `clipboardSkipNext` (跳过下一次复制) — half-shuttered bypass detent gate + amber armed jewel & `2×1` brass latch.
    case clipboardSkipNext
    /// `toolboxOpen` (百宝箱) — octagonal 8-faceted gold-inlaid celadon treasure casket crest with central keyhole seal.
    case toolboxCasket
    /// `toolboxOCR` (批量识字) — optical loupe reticle with 4 etched corner brackets & golden horizontal scan beam.
    case toolboxOCR
}

/// Unified Song Celadon horological Control Center tile for Capture, Clipboard, and Toolbox controls:
/// - **`.small1x1` (`64 × 64 pt`)**: Strictly pure `Circle()` Song Celadon orb with **ZERO text labels**
///   (`HOROLOGY_INSTRUMENT_STANDARD §2.1`).
/// - **`.pill2x1` (`158 × 64 pt`)**: Thick-rimmed Song Celadon capsule pairing the circular instrument dial on the left,
///   crisp title/subtitle in the center, and physical brass toggle latch / shutter coin / chevron on the right.
public struct JadePluginControlCenterInstrumentTile: View {
    public let kind: JadePluginMicroInstrumentKind
    public let title: String
    public let subtitle: String?
    public let size: ControlCenterTileSize
    public let isActive: Bool
    public let isEnabled: Bool
    public let isMistRedacted: Bool
    public let action: @MainActor () -> Void
    public let onDrillDown: (@MainActor () -> Void)?

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var isHovered = false
    @State private var isPressed = false

    public init(
        kind: JadePluginMicroInstrumentKind,
        title: String,
        subtitle: String? = nil,
        size: ControlCenterTileSize,
        isActive: Bool,
        isEnabled: Bool = true,
        isMistRedacted: Bool = false,
        action: @escaping @MainActor () -> Void,
        onDrillDown: (@MainActor () -> Void)? = nil
    ) {
        self.kind = kind
        self.title = title
        self.subtitle = subtitle
        self.size = size
        self.isActive = isActive
        self.isEnabled = isEnabled
        self.isMistRedacted = isMistRedacted
        self.action = action
        self.onDrillDown = onDrillDown
    }

    private var usesToggleLatch: Bool {
        kind == .clipboardSkipNext
    }

    public var body: some View {
        let palette = JadeInstrumentPalette.celadon(colorScheme: colorScheme, reduceTransparency: reduceTransparency)
        let tooltipText = (subtitle?.isEmpty == false) ? "\(title) · \(subtitle!)" : title

        Button {
            guard isEnabled else { return }
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            if let onDrillDown {
                onDrillDown()
            } else {
                action()
            }
        } label: {
            Group {
                if size == .small1x1 {
                    compact1x1Orb(palette: palette)
                } else {
                    pill2x1Capsule(palette: palette)
                }
            }
            .scaleEffect(isPressed ? 0.96 : 1.0)
            .animation(JadeMotion.resolve(JadeMotion.interactive, reduceMotion: reduceMotion), value: isPressed)
            .animation(JadeMotion.resolve(JadeMotion.tactile, reduceMotion: reduceMotion), value: isActive)
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1.0 : 0.54)
        .jadeCursor(.pointer)
        .onHover { isHovered = $0 }
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in isPressed = true }
                .onEnded { _ in isPressed = false }
        )
        .jadeTooltip(tooltipText)
        .accessibilityLabel(title)
        .accessibilityValue(subtitle ?? "")
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }

    // MARK: - 1×1 Pure Circular Instrument Orb (ZERO Text)

    private func compact1x1Orb(palette: JadeInstrumentPalette) -> some View {
        let activeHighlight = isActive && !isMistRedacted
        return ZStack {
            JadeInstrumentCeladonShell(
                shape: Circle(),
                palette: palette,
                isHighlighted: isHovered || activeHighlight,
                brushedGoldOutline: activeHighlight || isHovered,
                rimThickness: 3.8
            )

            dialCore(palette: palette, diameter: 48)
        }
        .frame(width: 64, height: 64)
        .contentShape(Circle())
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - 2×1 Song Celadon Capsule Instrument

    private func pill2x1Capsule(palette: JadeInstrumentPalette) -> some View {
        let activeHighlight = isActive && !isMistRedacted
        let shape = Capsule(style: .continuous)
        return HStack(spacing: 6.5) {
            dialCore(palette: palette, diameter: 34)

            VStack(alignment: .leading, spacing: 1.5) {
                Text(title)
                    .font(.system(size: 11.2, weight: .semibold, design: .rounded))
                    .foregroundStyle(palette.primaryInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.76)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 9.4, weight: .medium, design: .rounded))
                        .foregroundStyle(
                            activeHighlight
                                ? (kind == .captureRecord ? palette.cinnabarMid : palette.warmGoldInk)
                                : palette.secondaryInk
                        )
                        .lineLimit(1)
                        .minimumScaleFactor(0.76)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            trailingHardware(palette: palette, activeHighlight: activeHighlight)
        }
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            JadeInstrumentCeladonShell(
                shape: shape,
                palette: palette,
                isHighlighted: isHovered || activeHighlight,
                brushedGoldOutline: activeHighlight || isHovered,
                rimThickness: 4.0
            )
        }
        .contentShape(shape)
    }

    @ViewBuilder
    private func trailingHardware(palette: JadeInstrumentPalette, activeHighlight: Bool) -> some View {
        if usesToggleLatch {
            JadeInstrumentBrassLatch(
                isOn: activeHighlight,
                palette: palette,
                width: 24,
                height: 13.5,
                reduceMotion: reduceMotion
            )
        } else if kind == .captureRecord {
            JadeInstrumentJewel(
                tone: .cinnabar,
                palette: palette,
                diameter: activeHighlight ? 10.5 : 8.5,
                lit: activeHighlight,
                colletRing: true
            )
            .padding(.trailing, 3)
        } else {
            HStack(spacing: 4) {
                ZStack {
                    Circle()
                        .fill(palette.brushedGoldVertical)
                        .frame(width: 17, height: 17)
                        .overlay(Circle().strokeBorder(palette.goldCream.opacity(0.84), lineWidth: 0.58))
                        .shadow(color: palette.dropShadow.opacity(0.42), radius: 1.4, y: 0.7)
                    JadeIcon(
                        name: trailingGlyph,
                        size: 8.8,
                        style: .engraved,
                        monochromeColor: palette.goldBronzeShadow
                    )
                }
                if onDrillDown != nil {
                    JadeIcon(
                        name: .chevronRight,
                        size: 8.5,
                        style: .engraved,
                        monochromeColor: palette.secondaryInk.opacity(0.85)
                    )
                }
            }
        }
    }

    private var trailingGlyph: JadeIconName {
        switch kind {
        case .captureAperture: .capture
        case .captureScroll: .scrollCapture
        case .captureRecord: .screenRecord
        case .clipboardLedger: .clipboard
        case .clipboardSkipNext: .mistVeil
        case .toolboxCasket: .toolbox
        case .toolboxOCR: .ocr
        }
    }

    // MARK: - Bespoke Horological Dials

    @ViewBuilder
    private func dialCore(palette: JadeInstrumentPalette, diameter: CGFloat) -> some View {
        if isMistRedacted {
            mistRedactedDial(palette: palette, diameter: diameter)
        } else {
            switch kind {
            case .captureAperture:
                captureApertureDial(palette: palette, diameter: diameter)
            case .captureScroll:
                captureScrollDrumDial(palette: palette, diameter: diameter)
            case .captureRecord:
                captureRecordShutterDial(palette: palette, diameter: diameter)
            case .clipboardLedger:
                clipboardLedgerDial(palette: palette, diameter: diameter)
            case .clipboardSkipNext:
                clipboardSkipGateDial(palette: palette, diameter: diameter)
            case .toolboxCasket:
                toolboxCasketDial(palette: palette, diameter: diameter)
            case .toolboxOCR:
                toolboxOCRLoupeDial(palette: palette, diameter: diameter)
            }
        }
    }

    private func mistRedactedDial(palette: JadeInstrumentPalette, diameter: CGFloat) -> some View {
        ZStack {
            JadeInstrumentBezelRing(palette: palette, diameter: diameter, tickCount: 36)
            JadeIcon(
                name: .mistVeil,
                size: max(12, diameter * 0.34),
                style: .engraved,
                monochromeColor: palette.isDark ? palette.goldCream : palette.warmGoldInk
            )
        }
        .frame(width: diameter, height: diameter)
    }

    /// 1. Capture Aperture Dial: 6-blade optical lens diaphragm with etched crosshair reticle & brushed-gold iris collar.
    private func captureApertureDial(palette: JadeInstrumentPalette, diameter: CGFloat) -> some View {
        ZStack {
            JadeInstrumentBezelRing(
                palette: palette,
                diameter: diameter,
                tickCount: 36,
                coronaTone: isActive ? .emerald : nil
            )

            Canvas { ctx, sz in
                let c = CGPoint(x: sz.width * 0.5, y: sz.height * 0.5)
                let r = min(sz.width, sz.height) * 0.35
                let apertureR = r * 0.44

                // 6 optical aperture shutter leaves around central lens opening
                for i in 0..<6 {
                    let a = (Double(i) / 6.0) * .pi * 2.0 - .pi / 6.0
                    let nextA = a + .pi / 3.0
                    let p0 = CGPoint(x: c.x + cos(a) * apertureR, y: c.y + sin(a) * apertureR)
                    let p1 = CGPoint(x: c.x + cos(nextA) * r * 0.95, y: c.y + sin(nextA) * r * 0.95)
                    var blade = Path()
                    blade.move(to: p0)
                    blade.addLine(to: p1)
                    ctx.stroke(blade, with: .color(palette.goldMid.opacity(0.72)), lineWidth: 0.85)
                }

                // Precision viewfinder corner reticle inside central lens
                let retR = apertureR * 0.86
                let brk = max(2.2, retR * 0.42)
                for (sx, sy): (CGFloat, CGFloat) in [(-1, -1), (1, -1), (-1, 1), (1, 1)] {
                    var corner = Path()
                    let x0 = c.x + sx * retR
                    let y0 = c.y + sy * retR
                    corner.move(to: CGPoint(x: x0 - sx * brk, y: y0))
                    corner.addLine(to: CGPoint(x: x0, y: y0))
                    corner.addLine(to: CGPoint(x: x0, y: y0 - sy * brk))
                    ctx.stroke(corner, with: .color(palette.isDark ? palette.goldCream : palette.warmGoldInk), lineWidth: 1.05)
                }
            }
        }
        .frame(width: diameter, height: diameter)
    }

    /// 2. Capture Scroll Drum Dial: vertical knurled brass scroll cylinder flanked by bidirectional guide chevrons.
    private func captureScrollDrumDial(palette: JadeInstrumentPalette, diameter: CGFloat) -> some View {
        ZStack {
            JadeInstrumentBezelRing(palette: palette, diameter: diameter, tickCount: 36)

            Canvas { ctx, sz in
                let c = CGPoint(x: sz.width * 0.5, y: sz.height * 0.5)
                let drumW = max(7.5, min(sz.width, sz.height) * 0.22)
                let drumH = max(14, min(sz.width, sz.height) * 0.44)
                let drumRect = CGRect(x: c.x - drumW * 0.5, y: c.y - drumH * 0.5, width: drumW, height: drumH)
                let drumPath = Path(roundedRect: drumRect, cornerRadius: drumW * 0.36)

                ctx.fill(
                    drumPath,
                    with: .linearGradient(
                        Gradient(colors: [palette.goldDeep, palette.goldCream, palette.goldLight, palette.goldMid, palette.goldDeep]),
                        startPoint: CGPoint(x: drumRect.minX, y: drumRect.midY),
                        endPoint: CGPoint(x: drumRect.maxX, y: drumRect.midY)
                    )
                )
                var ribs = Path()
                var y = drumRect.minY + 2.4
                while y < drumRect.maxY - 1.8 {
                    ribs.move(to: CGPoint(x: drumRect.minX + 1.0, y: y))
                    ribs.addLine(to: CGPoint(x: drumRect.maxX - 1.0, y: y))
                    y += 2.3
                }
                ctx.stroke(ribs, with: .color(palette.goldBronzeShadow.opacity(0.68)), lineWidth: 0.6)
                ctx.stroke(drumPath, with: .color(palette.goldBronzeShadow.opacity(0.82)), lineWidth: 0.72)

                // Up/Down scroll guide chevrons above and below the drum
                let chevW = drumW * 0.42
                for dir: CGFloat in [-1, 1] {
                    let tipY = c.y + dir * (drumH * 0.5 + 3.6)
                    var ch = Path()
                    ch.move(to: CGPoint(x: c.x - chevW, y: tipY - dir * 2.2))
                    ch.addLine(to: CGPoint(x: c.x, y: tipY))
                    ch.addLine(to: CGPoint(x: c.x + chevW, y: tipY - dir * 2.2))
                    ctx.stroke(
                        ch,
                        with: .color(palette.isDark ? palette.goldCream.opacity(0.88) : palette.warmGoldInk),
                        style: StrokeStyle(lineWidth: 1.0, lineCap: .round, lineJoin: .round)
                    )
                }
            }
        }
        .frame(width: diameter, height: diameter)
    }

    /// 3. Capture Record Shutter Dial: CNC gold cinema lens housing a luminous Cinnabar gemstone REC jewel in a brass collet.
    private func captureRecordShutterDial(palette: JadeInstrumentPalette, diameter: CGFloat) -> some View {
        ZStack {
            JadeInstrumentBezelRing(
                palette: palette,
                diameter: diameter,
                tickCount: 36,
                coronaTone: isActive ? .cinnabar : nil
            )

            // Recessed double brass cinema collet
            Circle()
                .strokeBorder(
                    isActive ? palette.cinnabarHighlight.opacity(0.88) : palette.goldMid.opacity(0.65),
                    lineWidth: 1.1
                )
                .frame(width: diameter * 0.48, height: diameter * 0.48)

            JadeInstrumentJewel(
                tone: .cinnabar,
                palette: palette,
                diameter: max(10, diameter * 0.31),
                lit: true,
                colletRing: true
            )
        }
        .frame(width: diameter, height: diameter)
    }

    /// 4. Clipboard Folio Ledger Dial: miniature celadon folio tablet + top brushed-gold clasp bar + 6 o'clock active emerald jewel.
    private func clipboardLedgerDial(palette: JadeInstrumentPalette, diameter: CGFloat) -> some View {
        ZStack {
            JadeInstrumentBezelRing(
                palette: palette,
                diameter: diameter,
                tickCount: 36,
                coronaTone: isActive ? .emerald : nil
            )

            Canvas { ctx, sz in
                let c = CGPoint(x: sz.width * 0.5, y: sz.height * 0.5)
                let padW = min(sz.width, sz.height) * 0.34
                let padH = padW * 1.18
                let padRect = CGRect(x: c.x - padW * 0.5, y: c.y - padH * 0.5 + 0.5, width: padW, height: padH)
                let padPath = Path(roundedRect: padRect, cornerRadius: max(2.2, padW * 0.16))

                ctx.fill(
                    padPath,
                    with: .linearGradient(
                        Gradient(colors: palette.isDark
                            ? [Color(red: 0.17, green: 0.28, blue: 0.25), Color(red: 0.08, green: 0.15, blue: 0.14)]
                            : [Color(red: 0.96, green: 0.99, blue: 0.98), Color(red: 0.78, green: 0.89, blue: 0.85)]),
                        startPoint: CGPoint(x: padRect.midX, y: padRect.minY),
                        endPoint: CGPoint(x: padRect.midX, y: padRect.maxY)
                    )
                )
                ctx.stroke(padPath, with: .color(palette.goldMid.opacity(0.85)), lineWidth: 0.85)

                // Top brushed-brass clipboard clasp bar
                let claspW = padW * 0.52
                let claspH = max(2.6, padH * 0.16)
                let claspRect = CGRect(x: c.x - claspW * 0.5, y: padRect.minY - claspH * 0.45, width: claspW, height: claspH)
                let claspPath = Path(roundedRect: claspRect, cornerRadius: claspH * 0.45)
                ctx.fill(claspPath, with: .color(palette.goldLight))
                ctx.stroke(claspPath, with: .color(palette.goldBronzeShadow.opacity(0.82)), lineWidth: 0.6)

                // Three horizontal silk-ruled ink entries
                for idx in 0..<3 {
                    let y = padRect.minY + padH * (0.34 + CGFloat(idx) * 0.21)
                    let lineW = padW * (idx == 2 ? 0.44 : 0.64)
                    var ln = Path()
                    ln.move(to: CGPoint(x: padRect.minX + padW * 0.18, y: y))
                    ln.addLine(to: CGPoint(x: padRect.minX + padW * 0.18 + lineW, y: y))
                    ctx.stroke(
                        ln,
                        with: .color(palette.isDark ? palette.goldCream.opacity(0.75) : palette.warmGoldInk.opacity(0.82)),
                        style: StrokeStyle(lineWidth: 0.9, lineCap: .round)
                    )
                }
            }

            if isActive {
                JadeInstrumentJewel(tone: .emerald, palette: palette, diameter: max(4.2, diameter * 0.12), lit: true, colletRing: true)
                    .offset(y: diameter * 0.28)
            }
        }
        .frame(width: diameter, height: diameter)
    }

    /// 5. Clipboard Skip-Next Detent Gate Dial: half-veiled bypass gate with amber armed detent jewel when armed.
    private func clipboardSkipGateDial(palette: JadeInstrumentPalette, diameter: CGFloat) -> some View {
        let lightMode = palette.isCeladon && !palette.isDark
        let armedStroke = lightMode ? palette.amberDeep : palette.amberHighlight
        return ZStack {
            JadeInstrumentBezelRing(
                palette: palette,
                diameter: diameter,
                tickCount: 36,
                coronaTone: isActive ? .amber : nil
            )

            Canvas { ctx, sz in
                let c = CGPoint(x: sz.width * 0.5, y: sz.height * 0.5)
                let r = min(sz.width, sz.height) * 0.30
                // Diagonal brushed-gold/amber bypass gate bar
                var slash = Path()
                slash.move(to: CGPoint(x: c.x - r * 0.68, y: c.y + r * 0.68))
                slash.addLine(to: CGPoint(x: c.x + r * 0.68, y: c.y - r * 0.68))
                ctx.stroke(
                    slash,
                    with: .color(isActive ? armedStroke : palette.goldMid.opacity(0.68)),
                    style: StrokeStyle(lineWidth: isActive ? 1.85 : 1.1, lineCap: .round)
                )
            }

            JadeIcon(
                name: .clipboard,
                size: max(10.5, diameter * 0.28),
                style: .engraved,
                monochromeColor: isActive ? armedStroke : (palette.isDark ? palette.goldCream.opacity(0.85) : palette.primaryInk.opacity(0.78))
            )

            if isActive {
                JadeInstrumentJewel(tone: .amber, palette: palette, diameter: max(4.6, diameter * 0.13), lit: true, colletRing: true)
                    .offset(y: diameter * 0.27)
            }
        }
        .frame(width: diameter, height: diameter)
    }

    /// 6. Toolbox Octagonal Casket Dial: 8-faceted brushed-gold inlaid celadon treasure lockbox + central keyhole medallion.
    private func toolboxCasketDial(palette: JadeInstrumentPalette, diameter: CGFloat) -> some View {
        ZStack {
            JadeInstrumentBezelRing(palette: palette, diameter: diameter, tickCount: 36)

            Canvas { ctx, sz in
                let c = CGPoint(x: sz.width * 0.5, y: sz.height * 0.5)
                let r = min(sz.width, sz.height) * 0.33
                var oct = Path()
                for i in 0..<8 {
                    let a = (Double(i) / 8.0) * .pi * 2.0 + .pi / 8.0
                    let pt = CGPoint(x: c.x + cos(a) * r, y: c.y + sin(a) * r)
                    if i == 0 { oct.move(to: pt) } else { oct.addLine(to: pt) }
                }
                oct.closeSubpath()
                ctx.fill(
                    oct,
                    with: .linearGradient(
                        Gradient(colors: palette.isDark
                            ? [Color(red: 0.19, green: 0.30, blue: 0.27), Color(red: 0.08, green: 0.15, blue: 0.14)]
                            : [Color(red: 0.95, green: 0.99, blue: 0.97), Color(red: 0.74, green: 0.87, blue: 0.83)]),
                        startPoint: CGPoint(x: c.x - r, y: c.y - r),
                        endPoint: CGPoint(x: c.x + r, y: c.y + r)
                    )
                )
                ctx.stroke(oct, with: .color(palette.goldMid.opacity(0.92)), lineWidth: 1.05)
            }

            JadeIcon(
                name: .toolbox,
                size: max(11.5, diameter * 0.30),
                style: .engraved,
                monochromeColor: palette.isDark ? palette.goldCream : palette.warmGoldInk
            )
        }
        .frame(width: diameter, height: diameter)
    }

    /// 7. Toolbox OCR Loupe Dial: optical scan reticle with 4 etched corner brackets & golden horizontal laser scanline.
    private func toolboxOCRLoupeDial(palette: JadeInstrumentPalette, diameter: CGFloat) -> some View {
        ZStack {
            JadeInstrumentBezelRing(palette: palette, diameter: diameter, tickCount: 36)

            Canvas { ctx, sz in
                let c = CGPoint(x: sz.width * 0.5, y: sz.height * 0.5)
                let r = min(sz.width, sz.height) * 0.24
                let brk = max(2.2, r * 0.42)
                for (sx, sy): (CGFloat, CGFloat) in [(-1, -1), (1, -1), (-1, 1), (1, 1)] {
                    var corner = Path()
                    let x0 = c.x + sx * r
                    let y0 = c.y + sy * r
                    corner.move(to: CGPoint(x: x0 - sx * brk, y: y0))
                    corner.addLine(to: CGPoint(x: x0, y: y0))
                    corner.addLine(to: CGPoint(x: x0, y: y0 - sy * brk))
                    ctx.stroke(
                        corner,
                        with: .color(palette.isDark ? palette.goldCream.opacity(0.88) : palette.warmGoldInk.opacity(0.90)),
                        style: StrokeStyle(lineWidth: 1.0, lineCap: .round, lineJoin: .round)
                    )
                }
                // Crisp horizontal emerald optical scan beam
                var scan = Path()
                scan.move(to: CGPoint(x: c.x - r * 0.88, y: c.y))
                scan.addLine(to: CGPoint(x: c.x + r * 0.88, y: c.y))
                ctx.stroke(
                    scan,
                    with: .linearGradient(
                        Gradient(colors: [palette.emeraldMid.opacity(0.18), palette.emeraldHighlight, palette.emeraldMid.opacity(0.18)]),
                        startPoint: CGPoint(x: c.x - r, y: c.y),
                        endPoint: CGPoint(x: c.x + r, y: c.y)
                    ),
                    lineWidth: 1.25
                )
            }

            JadeIcon(
                name: .ocr,
                size: max(10, diameter * 0.26),
                style: .engraved,
                monochromeColor: palette.isDark ? palette.goldCream : palette.primaryInk.opacity(0.85)
            )
        }
        .frame(width: diameter, height: diameter)
    }
}
