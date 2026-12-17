import AppKit
import SwiftUI
#if canImport(WeaveDesignSystem)
import WeaveDesignSystem
#endif

// MARK: - Traditional Song-Atelier Sculpted Vector Silhouettes (`宋器玉作 · 金纬八雅器物轮廓`)

/// Smooth S-curve Cloud-Crown Song Jade Waist Plaque (`云首弧肩青玉牌`) for Links & URLs.
/// Uses continuous tangent curves (`方中寓圆`) without harsh jagged polygonal kinks.
public struct WeftNotchedPlaqueShape: InsettableShape {
    public var insetAmount: CGFloat = 0

    public init(insetAmount: CGFloat = 0) {
        self.insetAmount = insetAmount
    }

    public func inset(by amount: CGFloat) -> WeftNotchedPlaqueShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    public func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: insetAmount, dy: insetAmount)
        guard r.width > 10, r.height > 10 else {
            return Path(roundedRect: r, cornerRadius: 4)
        }

        let crownW = min(r.width * 0.38, 56)
        let shoulderY = r.minY + min(9.5, r.height * 0.16)
        let cr = min(11.0, min(r.width, r.height) * 0.16)
        let cL = r.midX - crownW / 2
        let cR = r.midX + crownW / 2
        let blendW = min(14.0, r.width * 0.11)
        let crownDip = min(2.0, r.height * 0.08)
        let crownArch = min(1.8, r.height * 0.07)

        var p = Path()
        // Smooth Ruyi cloud crown sweeping organically into gentle curved shoulders
        p.move(to: CGPoint(x: cL, y: r.minY + crownDip))
        p.addQuadCurve(
            to: CGPoint(x: cR, y: r.minY + crownDip),
            control: CGPoint(x: r.midX, y: r.minY - crownArch)
        )
        // Right smooth S-curve shoulder descent
        p.addCurve(
            to: CGPoint(x: cR + blendW, y: shoulderY),
            control1: CGPoint(x: cR + blendW * 0.45, y: r.minY + crownDip),
            control2: CGPoint(x: cR + blendW * 0.55, y: shoulderY)
        )
        p.addLine(to: CGPoint(x: r.maxX - cr, y: shoulderY))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: shoulderY + cr), control: CGPoint(x: r.maxX, y: shoulderY))
        // Right edge & softly rounded bottom corners (`委角圆润`)
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - cr))
        p.addQuadCurve(to: CGPoint(x: r.maxX - cr, y: r.maxY), control: CGPoint(x: r.maxX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + cr, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.minX, y: r.maxY - cr), control: CGPoint(x: r.minX, y: r.maxY))
        // Left edge & left smooth S-curve shoulder ascent
        p.addLine(to: CGPoint(x: r.minX, y: shoulderY + cr))
        p.addQuadCurve(to: CGPoint(x: r.minX + cr, y: shoulderY), control: CGPoint(x: r.minX, y: shoulderY))
        p.addLine(to: CGPoint(x: cL - blendW, y: shoulderY))
        p.addCurve(
            to: CGPoint(x: cL, y: r.minY + crownDip),
            control1: CGPoint(x: cL - blendW * 0.55, y: shoulderY),
            control2: CGPoint(x: cL - blendW * 0.45, y: r.minY + crownDip)
        )
        p.closeSubpath()
        return p
    }
}

/// Xuan-paper letter slip (`宋版宣纸柔折花笺`) with a gracefully folded dog-ear corner at bottom-right.
public struct WeftFoldedXuanShape: InsettableShape {
    public var foldSize: CGFloat = 14
    public var cornerRadius: CGFloat = 8
    public var insetAmount: CGFloat = 0

    public init(foldSize: CGFloat = 14, cornerRadius: CGFloat = 8, insetAmount: CGFloat = 0) {
        self.foldSize = foldSize
        self.cornerRadius = cornerRadius
        self.insetAmount = insetAmount
    }

    public func inset(by amount: CGFloat) -> WeftFoldedXuanShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    public func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: insetAmount, dy: insetAmount)
        guard r.width > 10, r.height > 10 else {
            return Path(roundedRect: r, cornerRadius: cornerRadius)
        }
        let fold = min(foldSize, min(r.width, r.height) * 0.24)
        let cr = min(cornerRadius, min(r.width, r.height) * 0.20)

        var p = Path()
        p.move(to: CGPoint(x: r.minX + cr, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - cr, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY + cr), control: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - fold))
        p.addLine(to: CGPoint(x: r.maxX - fold, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + cr, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.minX, y: r.maxY - cr), control: CGPoint(x: r.minX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + cr))
        p.addQuadCurve(to: CGPoint(x: r.minX + cr, y: r.minY), control: CGPoint(x: r.minX, y: r.minY))
        p.closeSubpath()
        return p
    }
}

/// Graceful S-curve Song archival folder folio (`流云弧耳线装书匣`) for local files & folders.
public struct WeftTabbedFolioShape: InsettableShape {
    public var hasIndexTab: Bool
    public var insetAmount: CGFloat = 0

    public init(hasIndexTab: Bool, insetAmount: CGFloat = 0) {
        self.hasIndexTab = hasIndexTab
        self.insetAmount = insetAmount
    }

    public func inset(by amount: CGFloat) -> WeftTabbedFolioShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    public func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: insetAmount, dy: insetAmount)
        let cr: CGFloat = 9.5
        guard hasIndexTab, r.width > 34, r.height > 26 else {
            return Path(roundedRect: r, cornerRadius: cr)
        }
        let tabH: CGFloat = 7.5
        let tabFlatEnd = r.minX + min(r.width * 0.30, 44)
        let tabSlopeEnd = tabFlatEnd + 16
        let topCR: CGFloat = 7.5

        var p = Path()
        p.move(to: CGPoint(x: r.minX + topCR, y: r.minY))
        p.addLine(to: CGPoint(x: tabFlatEnd, y: r.minY))
        // Smooth flowing S-curve descent into main top edge (stopping cleanly left of center clasp)
        p.addCurve(
            to: CGPoint(x: tabSlopeEnd, y: r.minY + tabH),
            control1: CGPoint(x: tabFlatEnd + 7.5, y: r.minY),
            control2: CGPoint(x: tabSlopeEnd - 7.5, y: r.minY + tabH)
        )
        p.addLine(to: CGPoint(x: r.maxX - cr, y: r.minY + tabH))
        p.addQuadCurve(
            to: CGPoint(x: r.maxX, y: r.minY + tabH + cr),
            control: CGPoint(x: r.maxX, y: r.minY + tabH)
        )
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - cr))
        p.addQuadCurve(to: CGPoint(x: r.maxX - cr, y: r.maxY), control: CGPoint(x: r.maxX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + cr, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.minX, y: r.maxY - cr), control: CGPoint(x: r.minX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + topCR))
        p.addQuadCurve(to: CGPoint(x: r.minX + topCR, y: r.minY), control: CGPoint(x: r.minX, y: r.minY))
        p.closeSubpath()
        return p
    }
}

/// Softly-rounded Song beveled lacquer casket (`委角八棱玉匣`) with micro-rounded bevel vertices.
public struct WeftCasketBevelShape: InsettableShape {
    public var chamfer: CGFloat = 8.5
    public var insetAmount: CGFloat = 0

    public init(chamfer: CGFloat = 8.5, insetAmount: CGFloat = 0) {
        self.chamfer = chamfer
        self.insetAmount = insetAmount
    }

    public func inset(by amount: CGFloat) -> WeftCasketBevelShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    public func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: insetAmount, dy: insetAmount)
        let c = min(chamfer, min(r.width, r.height) * 0.18)
        let s = c * 0.32
        var p = Path()
        p.move(to: CGPoint(x: r.minX + c + s, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - c - s, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.maxX - c + s * 0.7, y: r.minY + s * 0.7), control: CGPoint(x: r.maxX - c, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - s * 0.7, y: r.minY + c - s * 0.7))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY + c + s), control: CGPoint(x: r.maxX, y: r.minY + c))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - c - s))
        p.addQuadCurve(to: CGPoint(x: r.maxX - s * 0.7, y: r.maxY - c + s * 0.7), control: CGPoint(x: r.maxX, y: r.maxY - c))
        p.addLine(to: CGPoint(x: r.maxX - c + s * 0.7, y: r.maxY - s * 0.7))
        p.addQuadCurve(to: CGPoint(x: r.maxX - c - s, y: r.maxY), control: CGPoint(x: r.maxX - c, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + c + s, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.minX + c - s * 0.7, y: r.maxY - s * 0.7), control: CGPoint(x: r.minX + c, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + s * 0.7, y: r.maxY - c + s * 0.7))
        p.addQuadCurve(to: CGPoint(x: r.minX, y: r.maxY - c - s), control: CGPoint(x: r.minX, y: r.maxY - c))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + c + s))
        p.addQuadCurve(to: CGPoint(x: r.minX + s * 0.7, y: r.minY + c - s * 0.7), control: CGPoint(x: r.minX, y: r.minY + c))
        p.addLine(to: CGPoint(x: r.minX + c - s * 0.7, y: r.minY + s * 0.7))
        p.addQuadCurve(to: CGPoint(x: r.minX + c + s, y: r.minY), control: CGPoint(x: r.minX + c, y: r.minY))
        p.closeSubpath()
        return p
    }
}

// MARK: - Optically-Aligned Ancient Han Miuzhuan `織` Cinnabar Seal (`汉印满白文 · 齐头齐脚`)

/// Dignified hand-carved square stone seal perimeter (`古印石章微残边`) without crooked distortions.
public struct WeftAncientSealBorderShape: Shape {
    public init() {}

    public func path(in rect: CGRect) -> Path {
        let sx = rect.width / 100.0
        let sy = rect.height / 100.0
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * sx, y: rect.minY + y * sy)
        }
        var p = Path()
        p.move(to: pt(7.5, 2.2))
        p.addLine(to: pt(28.0, 2.0))
        p.addLine(to: pt(29.4, 3.0))
        p.addLine(to: pt(31.2, 2.0))
        p.addLine(to: pt(72.0, 2.1))
        p.addLine(to: pt(73.2, 2.9))
        p.addLine(to: pt(74.8, 2.1))
        p.addLine(to: pt(92.5, 2.2))
        p.addQuadCurve(to: pt(97.8, 7.5), control: pt(97.8, 2.2))
        p.addLine(to: pt(97.9, 54.0))
        p.addLine(to: pt(96.9, 55.6))
        p.addLine(to: pt(97.9, 57.4))
        p.addLine(to: pt(97.8, 92.5))
        p.addQuadCurve(to: pt(92.5, 97.8), control: pt(97.8, 97.8))
        p.addLine(to: pt(64.0, 97.9))
        p.addLine(to: pt(62.4, 96.9))
        p.addLine(to: pt(60.6, 97.9))
        p.addLine(to: pt(7.5, 97.8))
        p.addQuadCurve(to: pt(2.2, 92.5), control: pt(2.2, 97.8))
        p.addLine(to: pt(2.1, 44.0))
        p.addLine(to: pt(3.1, 42.4))
        p.addLine(to: pt(2.1, 40.6))
        p.addLine(to: pt(2.2, 7.5))
        p.addQuadCurve(to: pt(7.5, 2.2), control: pt(2.2, 2.2))
        p.closeSubpath()
        return p
    }
}

/// Strictly optically grid-aligned Han Miuzhuan `織` (`糸` + `音` + `戈`):
/// - Visual top ink edge of all 3 columns locked to `y = 13.0` (`齐头`)
/// - Visual bottom ink edge of all 3 columns locked to `y = 87.0` (`齐脚`)
/// - Shared horizontal alignment tiers: `y = 33.0`, `y = 45.0`, `y = 56.5`, `y = 70.4`
/// - Symmetrical left/right margins (`14.0`) and identical column gutters (`5.5` & `5.5`).
public struct WeftMiuzhuanZhiGlyphShape: Shape {
    public init() {}

    public func path(in rect: CGRect) -> Path {
        let sx = rect.width / 100.0
        let sy = rect.height / 100.0
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * sx, y: rect.minY + y * sy)
        }
        func addSoftRect(_ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat, r: CGFloat = 2.4, to p: inout Path) {
            p.move(to: pt(x1 + r, y1))
            p.addLine(to: pt(x2 - r, y1))
            p.addQuadCurve(to: pt(x2, y1 + r), control: pt(x2, y1))
            p.addLine(to: pt(x2, y2 - r))
            p.addQuadCurve(to: pt(x2 - r, y2), control: pt(x2, y2))
            p.addLine(to: pt(x1 + r, y2))
            p.addQuadCurve(to: pt(x1, y2 - r), control: pt(x1, y2))
            p.addLine(to: pt(x1, y1 + r))
            p.addQuadCurve(to: pt(x1 + r, y1), control: pt(x1, y1))
            p.closeSubpath()
        }

        var p = Path()

        // Column 1: 糸 (`x = 14.3 ... 32.7`)
        // Upper silk coil: stroke center y = 15.75 (half-stroke 2.75 -> optical top = 13.0)
        addSoftRect(15.2, 15.75, 31.8, 33.0, r: 2.4, to: &p)
        p.move(to: pt(23.5, 33.0))
        p.addLine(to: pt(23.5, 39.5))
        // Lower silk coil: bottom center y = 56.5 (aligned with `日` top bar)
        addSoftRect(15.2, 39.5, 31.8, 56.5, r: 2.4, to: &p)
        // Lower three silk strands (`小`): all reaching optical bottom y = 87.0
        p.move(to: pt(23.5, 56.5))
        p.addLine(to: pt(23.5, 87.0))

        p.move(to: pt(15.8, 63.0))
        p.addLine(to: pt(15.8, 79.5))
        p.addQuadCurve(to: pt(14.3, 87.0), control: pt(15.7, 84.0))

        p.move(to: pt(31.2, 63.0))
        p.addLine(to: pt(31.2, 79.5))
        p.addQuadCurve(to: pt(32.7, 87.0), control: pt(31.3, 84.0))

        // Column 2: 音 (`x = 39.0 ... 61.0`)
        p.move(to: pt(50.0, 13.0))
        p.addLine(to: pt(50.0, 24.5))
        p.move(to: pt(39.8, 24.5))
        p.addLine(to: pt(60.2, 24.5))

        p.move(to: pt(44.2, 24.5))
        p.addLine(to: pt(44.2, 45.0))
        p.move(to: pt(55.8, 24.5))
        p.addLine(to: pt(55.8, 45.0))
        p.move(to: pt(39.0, 45.0))
        p.addLine(to: pt(61.0, 45.0))

        // Lower `日` enclosure: top center = 56.5, bottom center = 84.25 (optical bottom = 87.0)
        addSoftRect(41.2, 56.5, 58.8, 84.25, r: 2.4, to: &p)
        p.move(to: pt(41.2, 70.4))
        p.addLine(to: pt(58.8, 70.4))

        // Column 3: 戈 (`x = 67.2 ... 85.8`)
        // Horizontal halberd blade aligned with `糸` upper coil bottom (`y = 33.0`)
        p.move(to: pt(67.2, 33.0))
        p.addLine(to: pt(83.4, 33.0))
        p.addQuadCurve(to: pt(85.8, 35.6), control: pt(85.8, 33.0))
        // Upright halberd shaft: optical top = 13.0, bottom foot center = 84.25 (optical bottom = 87.0)
        p.move(to: pt(73.8, 13.0))
        p.addLine(to: pt(73.8, 73.5))
        p.addQuadCurve(to: pt(79.2, 84.25), control: pt(73.8, 84.25))
        p.addLine(to: pt(85.0, 84.25))
        p.addLine(to: pt(85.0, 74.0))
        // Crossing blade slash aligned with waist `y = 45.0` down to optical bottom `y = 87.0`
        p.move(to: pt(83.8, 45.0))
        p.addLine(to: pt(83.8, 54.0))
        p.addQuadCurve(to: pt(67.8, 87.0), control: pt(81.0, 72.0))
        // Top-right tassel mark aligned to optical top `y = 13.0`
        p.move(to: pt(81.0, 13.0))
        p.addLine(to: pt(84.8, 22.0))

        return p
    }
}

/// Miniature authentic ancient Han-style white-character intaglio cinnabar seal (`汉印满白文 · 缪篆「織」字朱砂印章`).
public struct WeftAncientZhiSealView: View {
    public let size: CGFloat

    public init(size: CGFloat) {
        self.size = size
    }

    public var body: some View {
        let borderShape = WeftAncientSealBorderShape()
        let cinnabarLight = Color(red: 0.770, green: 0.168, blue: 0.125)
        let cinnabarMid   = Color(red: 0.682, green: 0.124, blue: 0.092)
        let cinnabarDeep  = Color(red: 0.585, green: 0.092, blue: 0.070)
        let paperIvory    = Color(red: 0.992, green: 0.964, blue: 0.916)

        ZStack {
            borderShape
                .fill(
                    LinearGradient(
                        colors: [cinnabarLight, cinnabarMid, cinnabarDeep],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            WeftMiuzhuanZhiGlyphShape()
                .stroke(
                    paperIvory.opacity(0.95),
                    style: StrokeStyle(
                        lineWidth: max(0.84, size * 0.055),
                        lineCap: .butt,
                        lineJoin: .miter,
                        miterLimit: 2.0
                    )
                )

            borderShape
                .stroke(cinnabarDeep.opacity(0.45), lineWidth: max(0.4, size * 0.018))
        }
        .frame(width: size, height: size)
        .rotationEffect(.degrees(-0.6))
        .shadow(color: cinnabarDeep.opacity(0.24), radius: 1.0, y: 0.5)
        .allowsHitTesting(false)
    }
}


/// Compact translucent play emblem overlaid on video poster thumbnails in Desk, Clipboard, and Inspector cards.
public struct JadeVideoPlayBadge: View {
    public var diameter: CGFloat = 24

    public init(diameter: CGFloat = 24) {
        self.diameter = diameter
    }

    public var body: some View {
        ZStack {
            Circle()
                .fill(Color.black.opacity(0.54))
            Circle()
                .strokeBorder(Color.white.opacity(0.72), lineWidth: 0.9)
            JadeIcon(name: .play, size: diameter * 0.56, style: .engraved)
                .foregroundStyle(.white)
                .offset(x: diameter * 0.04)
        }
        .frame(width: diameter, height: diameter)
        .shadow(color: .black.opacity(0.28), radius: 3, y: 1)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - Song Brocade Multi-Folio Slipcase Geometry (`玉别书函 · 一函多册`)

/// Sculpted Song/Ming brocade slipcase front flap (`四合函套前襟`) with rounded outer spine corners
/// and a gently recessed right wrap-over opening so multi-folio page edges peek cleanly on the right.
public struct WeftSlipcaseCoverShape: InsettableShape {
    public var cornerRadius: CGFloat = 8.5
    public var rightCornerRadius: CGFloat = 4.5
    public var insetAmount: CGFloat = 0

    public init(cornerRadius: CGFloat = 8.5, rightCornerRadius: CGFloat = 4.5, insetAmount: CGFloat = 0) {
        self.cornerRadius = cornerRadius
        self.rightCornerRadius = rightCornerRadius
        self.insetAmount = insetAmount
    }

    public func inset(by amount: CGFloat) -> WeftSlipcaseCoverShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    public func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: insetAmount, dy: insetAmount)
        guard r.width > 12, r.height > 12 else { return Path(r) }
        let lcr = min(cornerRadius, min(r.width, r.height) * 0.28)
        let rcr = min(rightCornerRadius, min(r.width, r.height) * 0.20)
        var p = Path()
        p.move(to: CGPoint(x: r.minX + lcr, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - rcr, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY + rcr), control: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - rcr))
        p.addQuadCurve(to: CGPoint(x: r.maxX - rcr, y: r.maxY), control: CGPoint(x: r.maxX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + lcr, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.minX, y: r.maxY - lcr), control: CGPoint(x: r.minX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + lcr))
        p.addQuadCurve(to: CGPoint(x: r.minX + lcr, y: r.minY), control: CGPoint(x: r.minX, y: r.minY))
        p.closeSubpath()
        return p
    }
}

/// Staggered Song-paper folio fore-edges (`叠层书口切面`) peeking from the right side of a slipcase,
/// giving unmistakable multi-file silhouette recognition even at compact Golden Weft dimensions.
public struct WeftSteppedFolioEdgesView: View {
    @Environment(\.jadeSurfacePalette) private var surfacePalette

    public let isDark: Bool
    public let width: CGFloat
    public let height: CGFloat
    public let stepDepth: CGFloat
    public var leafCount: Int = 3

    public init(isDark: Bool, width: CGFloat, height: CGFloat, stepDepth: CGFloat, leafCount: Int = 3) {
        self.isDark = isDark
        self.width = width
        self.height = height
        self.stepDepth = stepDepth
        self.leafCount = leafCount
    }

    public var body: some View {
        let isObsidianGold = surfacePalette == .obsidianGold
        let warmGold = Color(red: 214.0 / 255.0, green: 174.0 / 255.0, blue: 102.0 / 255.0)
        let leafBorder = isObsidianGold
            ? warmGold.opacity(0.56)
            : (isDark ? warmGold.opacity(0.46) : Color(red: 0.44, green: 0.36, blue: 0.25).opacity(0.30))
        let leftInset: CGFloat = 12
        let baseWidth = max(20, width - leftInset)
        let clampedLeaves = min(max(leafCount, 2), 3)

        let backTop: Color = isObsidianGold
            ? Color(red: 0.275, green: 0.238, blue: 0.185)
            : (isDark ? Color(red: 0.145, green: 0.205, blue: 0.185) : Color(red: 0.905, green: 0.882, blue: 0.825))
        let backBottom: Color = isObsidianGold
            ? Color(red: 0.185, green: 0.158, blue: 0.122)
            : (isDark ? Color(red: 0.100, green: 0.148, blue: 0.135) : Color(red: 0.845, green: 0.818, blue: 0.755))

        let midTop: Color = isObsidianGold
            ? Color(red: 0.365, green: 0.318, blue: 0.245)
            : (isDark ? Color(red: 0.180, green: 0.245, blue: 0.222) : Color(red: 0.948, green: 0.928, blue: 0.878))
        let midBottom: Color = isObsidianGold
            ? Color(red: 0.245, green: 0.212, blue: 0.162)
            : (isDark ? Color(red: 0.125, green: 0.180, blue: 0.162) : Color(red: 0.892, green: 0.868, blue: 0.810))

        let frontTop: Color = isObsidianGold
            ? Color(red: 0.465, green: 0.405, blue: 0.312)
            : (isDark ? Color(red: 0.215, green: 0.285, blue: 0.258) : Color(red: 0.985, green: 0.972, blue: 0.935))
        let frontBottom: Color = isObsidianGold
            ? Color(red: 0.315, green: 0.272, blue: 0.208)
            : (isDark ? Color(red: 0.150, green: 0.210, blue: 0.190) : Color(red: 0.938, green: 0.916, blue: 0.862))

        ZStack(alignment: .leading) {
            if clampedLeaves >= 3 {
                // Back folio leaf (deepest, slightly shorter vertically for authentic stepped stack depth)
                leafLayer(
                    top: backTop,
                    bottom: backBottom,
                    border: leafBorder.opacity(0.75),
                    width: baseWidth,
                    height: max(20, height - 10)
                )
            }
            // Middle folio leaf (becomes back leaf when bundle has 2 files)
            leafLayer(
                top: midTop,
                bottom: midBottom,
                border: leafBorder.opacity(0.88),
                width: max(20, baseWidth - stepDepth * (clampedLeaves >= 3 ? 0.36 : 0.14)),
                height: max(20, height - 5.5)
            )
            // Frontmost folio leaf
            leafLayer(
                top: frontTop,
                bottom: frontBottom,
                border: leafBorder,
                width: max(20, baseWidth - stepDepth * (clampedLeaves >= 3 ? 0.72 : 0.56)),
                height: max(20, height - 1.5)
            )
        }
        .padding(.leading, leftInset)
        .frame(width: width, height: height, alignment: .leading)
        .allowsHitTesting(false)
    }

    private func leafLayer(
        top: Color,
        bottom: Color,
        border: Color,
        width: CGFloat,
        height: CGFloat
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: 5.5, style: .continuous)
        return shape
            .fill(LinearGradient(colors: [top, bottom], startPoint: .top, endPoint: .bottom))
            .overlay(alignment: .trailing) {
                // Fine paper-stack horizontal striations on the exposed fore-edge (`书口页纹`)
                VStack(spacing: 3.2) {
                    ForEach(0..<Int(max(4, min(14, height / 6.5))), id: \.self) { _ in
                        Rectangle()
                            .fill(border.opacity(0.28))
                            .frame(width: 5, height: 0.5)
                    }
                }
                .padding(.trailing, 1.5)
                .padding(.vertical, 5)
            }
            .overlay {
                shape.strokeBorder(border, lineWidth: 0.75)
            }
            .frame(width: width, height: height)
            .shadow(color: .black.opacity(isDark ? 0.34 : 0.10), radius: 1.4, x: 0.8, y: 0.4)
    }
}

/// Sculpted Song ivory / white-jade slipcase clasp pin (`白玉/象牙别子 + 细金丝搭襻`).
public struct WeftJadeClaspPinView: View {
    @Environment(\.jadeSurfacePalette) private var surfacePalette

    public let isDark: Bool
    public var scale: CGFloat = 1.0

    public init(isDark: Bool, scale: CGFloat = 1.0) {
        self.isDark = isDark
        self.scale = scale
    }

    public var body: some View {
        let isObsidianGold = surfacePalette == .obsidianGold
        let cordColor = isObsidianGold
            ? Color(red: 238.0 / 255.0, green: 202.0 / 255.0, blue: 128.0 / 255.0)
            : (isDark
                ? Color(red: 230.0 / 255.0, green: 194.0 / 255.0, blue: 120.0 / 255.0)
                : Color(red: 176.0 / 255.0, green: 138.0 / 255.0, blue: 68.0 / 255.0))
        let pinTop = isObsidianGold
            ? Color(red: 0.985, green: 0.945, blue: 0.835)
            : (isDark ? Color(red: 0.94, green: 0.95, blue: 0.90) : Color(red: 0.996, green: 0.992, blue: 0.972))
        let pinBottom = isObsidianGold
            ? Color(red: 0.82, green: 0.67, blue: 0.39)
            : (isDark ? Color(red: 0.64, green: 0.73, blue: 0.69) : Color(red: 0.84, green: 0.88, blue: 0.84))
        let pinRim = isObsidianGold
            ? Color(red: 0.48, green: 0.35, blue: 0.16)
            : (isDark ? Color(red: 0.30, green: 0.44, blue: 0.39) : Color(red: 0.56, green: 0.64, blue: 0.59))

        HStack(spacing: 0) {
            // Silk loop cord bridging the slipcase flap (`金丝搭襻`)
            Capsule()
                .fill(cordColor.opacity(0.90))
                .frame(width: 9.5 * scale, height: 1.7 * scale)
            // Carved tapered white-jade / ivory-gold toggle (`竖置白玉别子`)
            Capsule()
                .fill(LinearGradient(colors: [pinTop, pinBottom], startPoint: .leading, endPoint: .trailing))
                .overlay {
                    Capsule()
                        .strokeBorder(pinRim.opacity(0.68), lineWidth: 0.6)
                }
                .frame(width: 3.8 * scale, height: 11.8 * scale)
                .shadow(color: .black.opacity(isDark ? 0.50 : 0.22), radius: 1.4, x: 0.4, y: 0.7)
        }
        .allowsHitTesting(false)
    }
}

/// Framed miniature real-file preview card used inside `folioSlipcase` fanned stacks (Weft + Inspector).
/// Displays downsampled real content previews (photo, PDF page 1, video poster, QuickLook doc) when available,
/// and gracefully falls back to the real macOS filetype icon on a matching Xuan-paper/obsidian mat card.
public struct WeftSlipcasePreviewTileView: View {
    // The file group stores only thumbnail pixels and a path. TypeScript and MPEG
    // share .ts and .mts, so require an unambiguous extension for a play badge here.
    private static let videoExtensions: Set<String> = [
        "mp4", "mov", "m4v", "mkv", "avi", "webm", "m2ts", "flv", "wmv", "ogv", "3gp"
    ]
    private static let imageExtensions: Set<String> = [
        "png", "jpg", "jpeg", "gif", "webp", "heic", "heif", "tiff", "tif", "bmp", "avif", "svg"
    ]

    public let path: String
    public let thumbnail: NSImage?
    public let size: CGSize
    public let isDark: Bool
    public var cornerRadius: CGFloat = 4.5
    public var playBadgeDiameter: CGFloat = 15

    public init(
        path: String,
        thumbnail: NSImage?,
        size: CGSize,
        isDark: Bool,
        cornerRadius: CGFloat = 4.5,
        playBadgeDiameter: CGFloat = 15
    ) {
        self.path = path
        self.thumbnail = thumbnail
        self.size = size
        self.isDark = isDark
        self.cornerRadius = cornerRadius
        self.playBadgeDiameter = playBadgeDiameter
    }

    public static func isVideoPath(_ path: String) -> Bool {
        let ext = URL(fileURLWithPath: path).pathExtension.lowercased()
        return !ext.isEmpty && videoExtensions.contains(ext)
    }

    public static func isImagePath(_ path: String) -> Bool {
        let ext = URL(fileURLWithPath: path).pathExtension.lowercased()
        return !ext.isEmpty && imageExtensions.contains(ext)
    }

    public var body: some View {
        let isVideo = Self.isVideoPath(path)
        let isImage = Self.isImagePath(path)
        let isDocumentCrop = !isVideo && !isImage
        let matFill = isDark
            ? Color(red: 0.085, green: 0.145, blue: 0.138)
            : Color(red: 0.996, green: 0.990, blue: 0.972)
        let borderColor = isDark
            ? Color(red: 214.0 / 255.0, green: 174.0 / 255.0, blue: 102.0 / 255.0).opacity(0.62)
            : Color.white.opacity(0.95)
        let outerRim = isDark
            ? Color.black.opacity(0.42)
            : Color(red: 0.16, green: 0.36, blue: 0.32).opacity(0.28)

        ZStack {
            if let thumbnail {
                Color.clear
                    .overlay(alignment: isDocumentCrop ? .top : .center) {
                        Image(nsImage: thumbnail)
                            .resizable()
                            .interpolation(.high)
                            .scaledToFill()
                    }
                    .clipped()
                    .overlay {
                        if isVideo {
                            JadeVideoPlayBadge(diameter: playBadgeDiameter)
                        }
                    }
            } else {
                let icon = JadeFileIconCache.shared.icon(forFilePath: path)
                let iconSide = min(size.width, size.height) * 0.68
                matFill
                Image(nsImage: icon)
                    .resizable()
                    .scaledToFit()
                    .frame(width: iconSide, height: iconSide)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(borderColor, lineWidth: 1.35)
        }
        .overlay {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(outerRim, lineWidth: 0.55)
        }
        .shadow(color: .black.opacity(isDark ? 0.50 : 0.22), radius: 2.6, y: 1.4)
        .allowsHitTesting(false)
    }
}

// MARK: - Multi-File Bundle Folder + File Composite Thumbnail (`多文件青玉文件夹缩略图`)

/// Sculpted folder backplate silhouette with a smooth S-curve stepped top-left tab.
public struct WeftFolderTabBackShape: InsettableShape {
    public var insetAmount: CGFloat = 0

    public init(insetAmount: CGFloat = 0) {
        self.insetAmount = insetAmount
    }

    public func inset(by amount: CGFloat) -> WeftFolderTabBackShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    public func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: insetAmount, dy: insetAmount)
        guard r.width > 6, r.height > 6 else { return Path(r) }

        let corner = min(r.width, r.height) * 0.16
        let tabCorner = min(corner * 0.72, 5.5)
        let tabW = r.width * 0.42
        let tabH = max(5, r.height * 0.18)
        let shoulder = min(r.width * 0.10, tabH * 1.25)

        let minX = r.minX
        let maxX = r.maxX
        let minY = r.minY
        let maxY = r.maxY
        let bodyTop = minY + tabH

        var p = Path()
        // Start just below the top-left tab corner
        p.move(to: CGPoint(x: minX, y: minY + tabCorner))
        p.addQuadCurve(
            to: CGPoint(x: minX + tabCorner, y: minY),
            control: CGPoint(x: minX, y: minY)
        )
        p.addLine(to: CGPoint(x: minX + tabW - shoulder * 0.45, y: minY))
        // Smooth S-curve shoulder transitioning from tab to main body top edge
        p.addCurve(
            to: CGPoint(x: minX + tabW + shoulder, y: bodyTop),
            control1: CGPoint(x: minX + tabW + shoulder * 0.25, y: minY),
            control2: CGPoint(x: minX + tabW + shoulder * 0.22, y: bodyTop)
        )
        p.addLine(to: CGPoint(x: maxX - corner, y: bodyTop))
        p.addQuadCurve(
            to: CGPoint(x: maxX, y: bodyTop + corner),
            control: CGPoint(x: maxX, y: bodyTop)
        )
        p.addLine(to: CGPoint(x: maxX, y: maxY - corner))
        p.addQuadCurve(
            to: CGPoint(x: maxX - corner, y: maxY),
            control: CGPoint(x: maxX, y: maxY)
        )
        p.addLine(to: CGPoint(x: minX + corner, y: maxY))
        p.addQuadCurve(
            to: CGPoint(x: minX, y: maxY - corner),
            control: CGPoint(x: minX, y: maxY)
        )
        p.closeSubpath()
        return p
    }
}

// MARK: - Interactive Fanned Slipcase Deck Motion (`一函多册 · 展扇悬停动效`)

/// Pure deterministic rest / spotlight-hover / sympathetic sibling-parting pose math shared by
/// both the standalone multi-file preview window (`AssetBundlePreview`) and the right-hand
/// Desk/Clipboard `folioSlipcaseInspector` card.
public enum WeftBundleFanMotion {
    public struct CardPose: Equatable, Sendable {
        public let offsetX: CGFloat
        public let offsetY: CGFloat
        public let angle: Double
        public let scale: CGFloat
        public let opacity: Double
        public let zIndex: Double
        public let shadowRadius: CGFloat
        public let shadowY: CGFloat
        public let isSpotlight: Bool

        public init(
            offsetX: CGFloat,
            offsetY: CGFloat,
            angle: Double,
            scale: CGFloat,
            opacity: Double,
            zIndex: Double,
            shadowRadius: CGFloat,
            shadowY: CGFloat,
            isSpotlight: Bool
        ) {
            self.offsetX = offsetX
            self.offsetY = offsetY
            self.angle = angle
            self.scale = scale
            self.opacity = opacity
            self.zIndex = zIndex
            self.shadowRadius = shadowRadius
            self.shadowY = shadowY
            self.isSpotlight = isSpotlight
        }
    }

    /// Computes a card's visual pose inside a 1-, 2-, or 3-card fanned slipcase deck.
    /// - Parameters:
    ///   - position: Slot position (`-1` left, `0` center, `+1` right).
    ///   - hoveredPosition: Currently hovered slot position, or `nil` at rest.
    ///   - cardCount: Number of visible cards (`1...3`).
    ///   - tileWidth: Card width used to scale horizontal fan spread proportionally.
    ///   - compact: `true` for the compact inspector card; `false` for the standalone preview window.
    ///   - reduceMotion: When `true`, suppresses translation/rotation/scale motion while keeping clear focus highlight.
    public static func cardPose(
        position: Int,
        hoveredPosition: Int?,
        cardCount: Int,
        tileWidth: CGFloat,
        compact: Bool,
        reduceMotion: Bool
    ) -> CardPose {
        let clampedCount = max(1, min(3, cardCount))
        let isLead: Bool = {
            if clampedCount == 2 { return position >= 0 }
            return position == 0
        }()

        // Base rest geometry tailored for 1-, 2-, or 3-card compositions.
        let restX: CGFloat
        let restY: CGFloat
        let restAngle: Double
        let restScale: CGFloat
        let restOpacity: Double
        let restZ: Double = isLead ? 2 : 1

        switch clampedCount {
        case 1:
            restX = 0
            restY = 0
            restAngle = 0
            restScale = 1.0
            restOpacity = 1.0
        case 2:
            if position < 0 {
                restX = -tileWidth * (compact ? 0.36 : 0.44)
                restY = compact ? 3.0 : 6.0
                restAngle = -7.5
                restScale = 0.92
                restOpacity = 0.90
            } else {
                restX = tileWidth * (compact ? 0.30 : 0.36)
                restY = compact ? -1.5 : -3.0
                restAngle = 3.5
                restScale = 1.0
                restOpacity = 1.0
            }
        default:
            if position == 0 {
                restX = 0
                restY = compact ? -2.0 : -4.0
                restAngle = 0
                restScale = 1.0
                restOpacity = 1.0
            } else {
                let sign = CGFloat(position < 0 ? -1 : 1)
                restX = sign * tileWidth * (compact ? 0.60 : 0.62)
                restY = compact ? 4.0 : 8.0
                restAngle = Double(sign) * 8.5
                restScale = 0.90
                restOpacity = 0.90
            }
        }

        let baseShadowRadius: CGFloat = isLead ? (compact ? 4.5 : 8.0) : (compact ? 2.5 : 4.5)
        let baseShadowY: CGFloat = isLead ? (compact ? 2.4 : 4.0) : (compact ? 1.2 : 2.2)

        guard let hoveredPosition else {
            return CardPose(
                offsetX: restX,
                offsetY: restY,
                angle: restAngle,
                scale: restScale,
                opacity: restOpacity,
                zIndex: restZ,
                shadowRadius: baseShadowRadius,
                shadowY: baseShadowY,
                isSpotlight: false
            )
        }

        let isHovered = (position == hoveredPosition)
        if reduceMotion {
            return CardPose(
                offsetX: restX,
                offsetY: restY,
                angle: restAngle,
                scale: restScale,
                opacity: isHovered ? 1.0 : 0.84,
                zIndex: isHovered ? 5 : restZ,
                shadowRadius: isHovered ? (compact ? 6.5 : 11.0) : baseShadowRadius,
                shadowY: isHovered ? (compact ? 3.2 : 5.5) : baseShadowY,
                isSpotlight: isHovered
            )
        }

        if isHovered {
            let liftY: CGFloat = compact ? -9.0 : -16.0
            let peekX: CGFloat = restX * (position == 0 ? 1.0 : 1.06)
            // Straighten gently toward upright while keeping a whisper of organic hand-held tilt.
            let gentleAngle: Double = Double(position) * 1.6
            return CardPose(
                offsetX: peekX,
                offsetY: liftY,
                angle: gentleAngle,
                scale: compact ? 1.08 : 1.07,
                opacity: 1.0,
                zIndex: 5,
                shadowRadius: compact ? 9.0 : 16.0,
                shadowY: compact ? 5.0 : 10.0,
                isSpotlight: true
            )
        }

        // Sympathetic parting: non-hovered siblings glide gently away and soften in contrast.
        let awaySign: CGFloat = position < hoveredPosition ? -1 : 1
        let partDistance: CGFloat = compact ? 7.5 : 13.0
        let extraSpread: CGFloat = (abs(position - hoveredPosition) == 2) ? (compact ? 1.2 : 1.25) : 1.0
        let partedX = restX + awaySign * partDistance * extraSpread
        let partedY = restY + (compact ? 2.0 : 3.5)
        let partedAngle = restAngle + Double(awaySign) * (compact ? 2.0 : 2.6)
        return CardPose(
            offsetX: partedX,
            offsetY: partedY,
            angle: partedAngle,
            scale: restScale * 0.96,
            opacity: 0.80,
            zIndex: restZ,
            shadowRadius: max(2.0, baseShadowRadius * 0.75),
            shadowY: max(1.0, baseShadowY * 0.8),
            isSpotlight: false
        )
    }

    /// Resolves which card slot (if any) is under `point` in the fan stage's local coordinate space.
    /// Evaluates every card's exact inverse transform (`offset` -> `rotationEffect` -> `scaleEffect`)
    /// and selects the highest-`zIndex` hit so overlapping animated cards hand off focus cleanly
    /// without SwiftUI per-card `.onHover` / `zIndex` tracking traps.
    public static func hitTestPosition(
        point: CGPoint,
        stageSize: CGSize,
        positions: [Int],
        currentHoveredPosition: Int?,
        tileSize: CGSize,
        spreadWidth: CGFloat? = nil,
        offsetXScale: CGFloat = 1.0,
        compact: Bool,
        reduceMotion: Bool
    ) -> Int? {
        guard !positions.isEmpty, tileSize.width > 0, tileSize.height > 0 else { return nil }
        let centerX = stageSize.width * 0.5
        let centerY = stageSize.height * 0.5
        let halfW = tileSize.width * 0.5
        let halfH = tileSize.height * 0.5
        let effectiveSpreadWidth = spreadWidth ?? tileSize.width
        let cardCount = positions.count

        var bestPosition: Int?
        var bestZIndex: Double = -.infinity

        for position in positions {
            let pose = cardPose(
                position: position,
                hoveredPosition: currentHoveredPosition,
                cardCount: cardCount,
                tileWidth: effectiveSpreadWidth,
                compact: compact,
                reduceMotion: reduceMotion
            )
            let dx = point.x - (centerX + pose.offsetX * offsetXScale)
            let dy = point.y - (centerY + pose.offsetY)
            let rad = -pose.angle * .pi / 180.0
            let cosA = cos(rad)
            let sinA = sin(rad)
            let unrotatedX = dx * cosA - dy * sinA
            let unrotatedY = dx * sinA + dy * cosA
            let scale = max(0.01, pose.scale)
            let localX = unrotatedX / scale
            let localY = unrotatedY / scale

            guard abs(localX) <= halfW && abs(localY) <= halfH else { continue }
            if pose.zIndex > bestZIndex || (pose.zIndex == bestZIndex && abs(position) < abs(bestPosition ?? Int.max)) {
                bestZIndex = pose.zIndex
                bestPosition = position
            }
        }

        return bestPosition
    }
}

/// Deterministic rest / hover / Reduce-Motion pose math for `WeftMultiFileFolderThumbnail`.
public enum WeftMultiFileFolderMotion {
    public struct SlotPose: Equatable, Sendable {
        public let x: CGFloat
        public let y: CGFloat
        public let angle: Double
        public let scale: CGFloat

        public init(x: CGFloat, y: CGFloat, angle: Double, scale: CGFloat) {
            self.x = x
            self.y = y
            self.angle = angle
            self.scale = scale
        }
    }

    public struct FlapPose: Equatable, Sendable {
        public let offsetY: CGFloat
        public let scaleX: CGFloat
        public let scaleY: CGFloat

        public init(offsetY: CGFloat, scaleX: CGFloat, scaleY: CGFloat) {
            self.offsetY = offsetY
            self.scaleX = scaleX
            self.scaleY = scaleY
        }
    }

    public static func flapPose(isList: Bool, isHovered: Bool, reduceMotion: Bool) -> FlapPose {
        guard isHovered && !reduceMotion else {
            return FlapPose(offsetY: 0, scaleX: 1.0, scaleY: 1.0)
        }
        if isList {
            return FlapPose(offsetY: 1.1, scaleX: 1.02, scaleY: 0.93)
        }
        return FlapPose(offsetY: 2.0, scaleX: 1.025, scaleY: 0.92)
    }

    /// Returns back-to-front poses for up to 2 visible cards (List) or 3 visible cards (Grid).
    /// The last pose in the array is always the frontmost primary file card.
    public static func fileSlotPoses(
        count: Int,
        isList: Bool,
        isHovered: Bool,
        reduceMotion: Bool
    ) -> [SlotPose] {
        let clamped = max(1, min(count, isList ? 2 : 3))
        let animatedHover = isHovered && !reduceMotion

        if isList {
            if clamped == 1 {
                return [
                    animatedHover
                        ? SlotPose(x: 0, y: -7.0, angle: 0.0, scale: 1.06)
                        : SlotPose(x: 0, y: -2.0, angle: -2.0, scale: 1.0)
                ]
            }
            if animatedHover {
                return [
                    SlotPose(x: -10.5, y: -6.5, angle: -12.5, scale: 0.95),
                    SlotPose(x: 8.5, y: -8.5, angle: 7.5, scale: 1.06)
                ]
            }
            return [
                SlotPose(x: -6.5, y: -1.5, angle: -6.5, scale: 0.91),
                SlotPose(x: 5.5, y: -3.0, angle: 4.0, scale: 1.0)
            ]
        }

        switch clamped {
        case 1:
            return [
                animatedHover
                    ? SlotPose(x: 0, y: -24.0, angle: 0.0, scale: 1.07)
                    : SlotPose(x: 0, y: -13.0, angle: -2.0, scale: 1.0)
            ]
        case 2:
            if animatedHover {
                return [
                    SlotPose(x: -22.0, y: -20.0, angle: -13.0, scale: 0.97),
                    SlotPose(x: 17.0, y: -25.0, angle: 9.0, scale: 1.06)
                ]
            }
            return [
                SlotPose(x: -13.0, y: -11.0, angle: -6.5, scale: 0.93),
                SlotPose(x: 10.5, y: -14.0, angle: 4.5, scale: 1.0)
            ]
        default:
            if animatedHover {
                return [
                    SlotPose(x: -31.0, y: -19.5, angle: -15.5, scale: 0.95),
                    SlotPose(x: 31.0, y: -19.5, angle: 15.5, scale: 0.95),
                    SlotPose(x: 0.0, y: -26.5, angle: 0.0, scale: 1.07)
                ]
            }
            return [
                SlotPose(x: -20.0, y: -9.5, angle: -8.5, scale: 0.89),
                SlotPose(x: 20.0, y: -9.5, angle: 8.5, scale: 0.89),
                SlotPose(x: 0.0, y: -14.0, angle: 0.0, scale: 1.0)
            ]
        }
    }
}

/// Composite Folder + File(s) thumbnail for multi-file bundles in Desk & Clipboard List/Grid cards.
/// Displays a sculpted celadon folder holding real file preview cards that smoothly lift and fan out
/// on card hover (`@Environment(\.jadeIconHovered)`), while respecting Mist Shield & Reduce Motion.
public struct WeftMultiFileFolderThumbnail: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.jadeIconHovered) private var isHovered
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public let filePaths: [String]
    public let bundleThumbnails: [String: NSImage]
    public let fallbackThumbnail: NSImage?
    public let isMasked: Bool
    public let isList: Bool
    public let cornerRadius: CGFloat

    public init(
        filePaths: [String],
        bundleThumbnails: [String: NSImage],
        fallbackThumbnail: NSImage? = nil,
        isMasked: Bool,
        isList: Bool,
        cornerRadius: CGFloat
    ) {
        self.filePaths = filePaths
        self.bundleThumbnails = bundleThumbnails
        self.fallbackThumbnail = fallbackThumbnail
        self.isMasked = isMasked
        self.isList = isList
        self.cornerRadius = cornerRadius
    }

    private var isDark: Bool { colorScheme == .dark }

    public var body: some View {
        if isMasked {
            ZStack {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(JadePalette.recessedWell)
                JadeIcon(name: .mistVeil, size: isList ? 24 : 32, style: .relief)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            .clipShape(.rect(cornerRadius: cornerRadius))
            .accessibilityHidden(true)
        } else {
            let maxVisible = isList ? 2 : 3
            let visiblePaths = Array(filePaths.prefix(maxVisible))
            let displayCount = max(1, visiblePaths.count)
            let poses = WeftMultiFileFolderMotion.fileSlotPoses(
                count: displayCount,
                isList: isList,
                isHovered: isHovered,
                reduceMotion: reduceMotion
            )
            let flapPose = WeftMultiFileFolderMotion.flapPose(
                isList: isList,
                isHovered: isHovered,
                reduceMotion: reduceMotion
            )
            // Order indices back-to-front so `visiblePaths[0]` is always the lead front card.
            let backToFrontIndices: [Int] = {
                switch visiblePaths.count {
                case 3: [1, 2, 0]
                case 2: [1, 0]
                case 1: [0]
                default: []
                }
            }()

            let folderW: CGFloat = isList ? 56 : 104
            let folderH: CGFloat = isList ? 38 : 64
            let pocketH: CGFloat = folderH * 0.62
            let pocketRadius: CGFloat = isList ? 7.5 : 11.5
            let tileSize = isList ? CGSize(width: 30, height: 24) : CGSize(width: 54, height: 42)
            let hoverAnimation = JadeMotion.resolve(
                isHovered
                    ? Animation.spring(duration: 0.32, bounce: 0.22)
                    : Animation.spring(duration: 0.20, bounce: 0.0),
                reduceMotion: reduceMotion
            )

            let accentSpec = accentMaterial.resolvedSpec(for: colorScheme)
            let backTop = isDark
                ? Color(red: 0.145, green: 0.285, blue: 0.255)
                : Color(red: 0.56, green: 0.78, blue: 0.71)
            let backBottom = isDark
                ? Color(red: 0.088, green: 0.185, blue: 0.172)
                : Color(red: 0.34, green: 0.60, blue: 0.53)
            let frontTop = isDark
                ? Color(red: 0.22, green: 0.42, blue: 0.37)
                : Color(red: 0.74, green: 0.90, blue: 0.84)
            let frontBottom = isDark
                ? Color(red: 0.115, green: 0.255, blue: 0.232)
                : Color(red: 0.44, green: 0.71, blue: 0.63)

            ZStack {
                if !isList {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(JadePalette.recessedWell)
                }

                ZStack(alignment: .bottom) {
                    // Layer 1: Sculpted jade folder backplate with top-left tab
                    WeftFolderTabBackShape()
                        .fill(
                            LinearGradient(
                                colors: [backTop, backBottom],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .overlay {
                            WeftFolderTabBackShape()
                                .strokeBorder(
                                    isDark ? Color.white.opacity(0.20) : Color.white.opacity(0.70),
                                    lineWidth: 0.75
                                )
                        }
                        .frame(width: folderW, height: folderH)
                        .shadow(
                            color: Color.black.opacity(isDark ? 0.36 : 0.12),
                            radius: isList ? 2.5 : 4.5,
                            y: isList ? 1.2 : 2.2
                        )

                    // Layer 2: Real file preview card(s) nestled inside and fanning out on hover
                    ZStack {
                        if backToFrontIndices.isEmpty {
                            syntheticFileSheet(size: tileSize)
                                .scaleEffect(poses[0].scale)
                                .rotationEffect(.degrees(poses[0].angle))
                                .offset(x: poses[0].x, y: poses[0].y)
                        } else {
                            ForEach(Array(backToFrontIndices.enumerated()), id: \.offset) { orderIdx, pathIdx in
                                let path = visiblePaths[pathIdx]
                                let pose = poses[min(orderIdx, poses.count - 1)]
                                let isLeadCard = (orderIdx == backToFrontIndices.count - 1)
                                let resolvedThumb = bundleThumbnails[path] ?? (pathIdx == 0 ? fallbackThumbnail : nil)
                                let staggerDelay: Double = (isHovered && !reduceMotion)
                                    ? Double(backToFrontIndices.count - 1 - orderIdx) * 0.026
                                    : 0
                                let cardAnimation = JadeMotion.resolve(
                                    (isHovered
                                        ? Animation.spring(duration: 0.34, bounce: 0.24)
                                        : Animation.spring(duration: 0.22, bounce: 0.04))
                                        .delay(staggerDelay),
                                    reduceMotion: reduceMotion
                                )
                                WeftSlipcasePreviewTileView(
                                    path: path,
                                    thumbnail: resolvedThumb,
                                    size: tileSize,
                                    isDark: isDark,
                                    cornerRadius: isList ? 4.5 : 6.0,
                                    playBadgeDiameter: isList ? 12 : 16
                                )
                                .overlay {
                                    if isLeadCard && isHovered {
                                        RoundedRectangle(cornerRadius: isList ? 4.5 : 6.0, style: .continuous)
                                            .strokeBorder(
                                                isDark ? accentSpec.rimLight.opacity(0.65) : Color.white.opacity(0.85),
                                                lineWidth: 1.0
                                            )
                                    }
                                }
                                .opacity(isLeadCard ? 1.0 : (isHovered ? 0.98 : 0.86))
                                .scaleEffect(pose.scale)
                                .rotationEffect(.degrees(pose.angle))
                                .offset(x: pose.x, y: pose.y)
                                .animation(cardAnimation, value: isHovered)
                            }
                        }
                    }
                    .frame(width: folderW, height: folderH)

                    // Layer 3: Front celadon folder pocket flap + embossed file count pill
                    RoundedRectangle(cornerRadius: pocketRadius, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [frontTop, frontBottom],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: pocketRadius, style: .continuous)
                                .fill(
                                    LinearGradient(
                                        colors: [
                                            Color.white.opacity(isHovered ? (isDark ? 0.28 : 0.52) : (isDark ? 0.14 : 0.30)),
                                            Color.clear
                                        ],
                                        startPoint: .top,
                                        endPoint: .center
                                    )
                                )
                        }
                        .overlay {
                            RoundedRectangle(cornerRadius: pocketRadius, style: .continuous)
                                .strokeBorder(
                                    LinearGradient(
                                        colors: [
                                            Color.white.opacity(isHovered ? 0.90 : (isDark ? 0.32 : 0.72)),
                                            accentSpec.rimLight.opacity(isHovered ? 0.52 : (isDark ? 0.28 : 0.36))
                                        ],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    ),
                                    lineWidth: isList ? 0.85 : 1.05
                                )
                        }
                        .overlay(alignment: .bottomTrailing) {
                            if filePaths.count > 1 {
                                Text("×\(filePaths.count)")
                                    .font(.system(size: isList ? 8.5 : 10.5, weight: .bold, design: .monospaced))
                                    .foregroundStyle(isDark ? Color.white.opacity(0.92) : Color(red: 0.08, green: 0.24, blue: 0.20))
                                    .padding(.horizontal, isList ? 4.0 : 5.5)
                                    .padding(.vertical, isList ? 1.0 : 1.8)
                                    .background(
                                        Capsule().fill(
                                            isDark ? Color.black.opacity(0.32) : Color.white.opacity(0.68)
                                        )
                                    )
                                    .padding(.trailing, isList ? 4.5 : 7)
                                    .padding(.bottom, isList ? 3.5 : 6)
                            }
                        }
                        .frame(width: folderW, height: pocketH)
                        .scaleEffect(x: flapPose.scaleX, y: flapPose.scaleY, anchor: .bottom)
                        .rotation3DEffect(
                            .degrees(isHovered && !reduceMotion ? (isList ? 8 : 11) : 0),
                            axis: (x: 1, y: 0, z: 0),
                            anchor: .bottom,
                            perspective: 0.45
                        )
                        .offset(y: flapPose.offsetY)
                        .shadow(
                            color: Color.black.opacity(isHovered ? (isDark ? 0.42 : 0.18) : (isDark ? 0.28 : 0.10)),
                            radius: isHovered ? 4.5 : 2,
                            y: isHovered ? -1.8 : -0.8
                        )
                        .animation(hoverAnimation, value: isHovered)
                }
                .offset(y: isList ? 4.5 : 11)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            .clipShape(.rect(cornerRadius: cornerRadius))
            .accessibilityHidden(true)
        }
    }

    private func syntheticFileSheet(size: CGSize) -> some View {
        let fill = isDark
            ? Color(red: 0.12, green: 0.19, blue: 0.18)
            : Color(red: 0.996, green: 0.990, blue: 0.972)
        return RoundedRectangle(cornerRadius: isList ? 4.5 : 6.0, style: .continuous)
            .fill(fill)
            .overlay {
                RoundedRectangle(cornerRadius: isList ? 4.5 : 6.0, style: .continuous)
                    .strokeBorder(Color.white.opacity(isDark ? 0.30 : 0.92), lineWidth: 1.0)
            }
            .frame(width: size.width, height: size.height)
    }
}
