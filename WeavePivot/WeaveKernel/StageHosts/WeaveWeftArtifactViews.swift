import AppKit
import SwiftUI

// MARK: - Traditional Song-Atelier Sculpted Vector Silhouettes (`宋器玉作 · 金纬八雅器物轮廓`)

/// Smooth S-curve Cloud-Crown Song Jade Waist Plaque (`云首弧肩青玉牌`) for Links & URLs.
/// Uses continuous tangent curves (`方中寓圆`) without harsh jagged polygonal kinks.
struct WeftNotchedPlaqueShape: InsettableShape {
    var insetAmount: CGFloat = 0

    func inset(by amount: CGFloat) -> WeftNotchedPlaqueShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    func path(in rect: CGRect) -> Path {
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
struct WeftFoldedXuanShape: InsettableShape {
    var foldSize: CGFloat = 14
    var cornerRadius: CGFloat = 8
    var insetAmount: CGFloat = 0

    func inset(by amount: CGFloat) -> WeftFoldedXuanShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    func path(in rect: CGRect) -> Path {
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
struct WeftTabbedFolioShape: InsettableShape {
    var hasIndexTab: Bool
    var insetAmount: CGFloat = 0

    func inset(by amount: CGFloat) -> WeftTabbedFolioShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    func path(in rect: CGRect) -> Path {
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
struct WeftCasketBevelShape: InsettableShape {
    var chamfer: CGFloat = 8.5
    var insetAmount: CGFloat = 0

    func inset(by amount: CGFloat) -> WeftCasketBevelShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    func path(in rect: CGRect) -> Path {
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
struct WeftAncientSealBorderShape: Shape {
    func path(in rect: CGRect) -> Path {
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
struct WeftMiuzhuanZhiGlyphShape: Shape {
    func path(in rect: CGRect) -> Path {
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
struct WeftAncientZhiSealView: View {
    let size: CGFloat

    var body: some View {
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

// MARK: - Unified Traditional Artifact Card Renderer (`宋器玉作 · 金纬八雅玉笺`)

/// Renders one hanging Golden Weft asset in its sculpted Song-atelier artifact form
/// across Celadon Light, Obsidian Dark, Mist Shield, and Reduce Transparency modes.
struct WeftArtifactBodyView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.jadeAccentMaterial) private var accentMaterial

    let asset: WeaveAsset
    let form: WeftArtifactForm
    let contentSize: CGSize
    let thumbnail: NSImage?
    let isMasked: Bool
    let isSelected: Bool
    let isHovering: Bool
    let reduceTransparency: Bool

    private var frameSize: CGSize {
        let inset = WeaveWeftLayout.cardFrameInset
        return CGSize(
            width: contentSize.width + inset * 2,
            height: contentSize.height + inset * 2
        )
    }

    private var isDark: Bool { colorScheme == .dark }
    private var warmGold: Color { Color(red: 214.0 / 255.0, green: 174.0 / 255.0, blue: 102.0 / 255.0) }
    private var brightGold: Color { Color(red: 244.0 / 255.0, green: 218.0 / 255.0, blue: 158.0 / 255.0) }
    private var deepGold: Color { Color(red: 138.0 / 255.0, green: 102.0 / 255.0, blue: 42.0 / 255.0) }

    var body: some View {
        let activeSpec = accentMaterial.resolvedSpec(for: colorScheme)
        Group {
            switch form {
            case let .scrollPainting(isScreenshot):
                scrollPaintingCard(isScreenshot: isScreenshot, activeSpec: activeSpec)
            case let .xuanPaperNote(isRichText):
                xuanPaperNoteCard(isRichText: isRichText, activeSpec: activeSpec)
            case let .bambooCodeSlip(languageTag):
                bambooCodeSlipCard(languageTag: languageTag, activeSpec: activeSpec)
            case let .pigmentColorDish(normalizedHex, rgba):
                pigmentColorDishCard(normalizedHex: normalizedHex, rgba: rgba, activeSpec: activeSpec)
            case .jadeLinkPlaque:
                jadeLinkPlaqueCard(activeSpec: activeSpec)
            case let .threadBoundFolio(isDirectory):
                threadBoundFolioCard(isDirectory: isDirectory, activeSpec: activeSpec)
            case let .sealedArchiveCasket(extensionLabel):
                sealedArchiveCasketCard(extensionLabel: extensionLabel, activeSpec: activeSpec)
            }
        }
        .shadow(
            color: Color.black.opacity(isDark ? (isHovering ? 0.56 : 0.44) : (isHovering ? 0.22 : 0.14)),
            radius: isHovering ? 12 : 8.5,
            x: 0,
            y: isHovering ? 6 : 4
        )
    }

    // MARK: 1. 宋画立轴（图片 / 截图）

    private func scrollPaintingCard(isScreenshot: Bool, activeSpec: JadeMaterial.OpticalSpec) -> some View {
        let mountW = frameSize.width
        let mountH = frameSize.height
        let dowelOverhang: CGFloat = 6.0
        let silkColors: [Color] = isDark
            ? [Color(red: 0.13, green: 0.21, blue: 0.18), Color(red: 0.085, green: 0.145, blue: 0.128)]
            : [Color(red: 0.975, green: 0.962, blue: 0.928), Color(red: 0.925, green: 0.908, blue: 0.865)]

        return ZStack {
            // Silk mounting backing (`宋画绫裱`)
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(LinearGradient(colors: silkColors, startPoint: .top, endPoint: .bottom))
                .overlay {
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .strokeBorder(
                            isSelected
                                ? LinearGradient(colors: [activeSpec.crown, activeSpec.body], startPoint: .top, endPoint: .bottom)
                                : LinearGradient(
                                    colors: [isDark ? brightGold.opacity(0.35) : Color.white.opacity(0.85), warmGold.opacity(0.32)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                            lineWidth: isSelected ? 2.2 : 0.8
                        )
                }
                .overlay {
                    // Inner painting canvas framed with delicate hairline gold (`金线包边`)
                    Group {
                        if isMasked {
                            cloudSilkMistInterior
                        } else if let thumbnail {
                            Image(nsImage: thumbnail)
                                .resizable()
                                .interpolation(.high)
                                .scaledToFill()
                        } else {
                            ZStack {
                                Color(red: isDark ? 0.09 : 0.90, green: isDark ? 0.15 : 0.95, blue: isDark ? 0.14 : 0.92)
                                JadeIcon(name: .image, size: 28, style: .relief)
                            }
                        }
                    }
                    .frame(width: max(20, mountW - 14), height: max(20, mountH - 20))
                    .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .strokeBorder(warmGold.opacity(isDark ? 0.62 : 0.52), lineWidth: 0.75)
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if isScreenshot && !isMasked {
                        let sealSize = min(21, max(16, (mountH - 20) * 0.20))
                        WeftAncientZhiSealView(size: sealSize)
                            .padding(.trailing, 10)
                            .padding(.bottom, 13)
                    }
                }
                .frame(width: mountW, height: mountH)

            // Sleek turned rosewood/ink-jade rollers (`细紫檀/墨玉轴杆 + 阶梯鎏金轴首`)
            VStack(spacing: 0) {
                scrollDowel(width: mountW + dowelOverhang * 2)
                Spacer(minLength: 0)
                scrollDowel(width: mountW + dowelOverhang * 2)
            }
            .frame(width: mountW + dowelOverhang * 2, height: mountH + 1)
        }
        .frame(width: mountW, height: mountH)
    }

    private func scrollDowel(width: CGFloat) -> some View {
        let rodColors: [Color] = isDark
            ? [Color(red: 0.28, green: 0.36, blue: 0.33), Color(red: 0.13, green: 0.20, blue: 0.18), Color(red: 0.06, green: 0.10, blue: 0.09)]
            : [Color(red: 0.42, green: 0.33, blue: 0.27), Color(red: 0.26, green: 0.19, blue: 0.15), Color(red: 0.14, green: 0.10, blue: 0.08)]

        return HStack(spacing: 0) {
            Capsule()
                .fill(LinearGradient(colors: [brightGold, warmGold, deepGold], startPoint: .top, endPoint: .bottom))
                .frame(width: 5.5, height: 5.8)
            Rectangle()
                .fill(LinearGradient(colors: [brightGold, deepGold], startPoint: .top, endPoint: .bottom))
                .frame(width: 1.5, height: 5.0)
            Rectangle()
                .fill(LinearGradient(colors: rodColors, startPoint: .top, endPoint: .bottom))
                .frame(height: 4.4)
            Rectangle()
                .fill(LinearGradient(colors: [brightGold, deepGold], startPoint: .top, endPoint: .bottom))
                .frame(width: 1.5, height: 5.0)
            Capsule()
                .fill(LinearGradient(colors: [brightGold, warmGold, deepGold], startPoint: .top, endPoint: .bottom))
                .frame(width: 5.5, height: 5.8)
        }
        .frame(width: width, height: 5.8)
        .shadow(color: .black.opacity(0.28), radius: 1.5, y: 0.8)
        .allowsHitTesting(false)
    }

    // MARK: 2. 宋版宣纸花笺 / 磁青笺（文本 / 富文本）

    private func xuanPaperNoteCard(isRichText: Bool, activeSpec: JadeMaterial.OpticalSpec) -> some View {
        let fold: CGFloat = 14
        let shape = WeftFoldedXuanShape(foldSize: fold, cornerRadius: 8)
        let paperColors: [Color] = isDark
            ? [Color(red: 0.088, green: 0.155, blue: 0.158), Color(red: 0.056, green: 0.105, blue: 0.112)]
            : [Color(red: 0.996, green: 0.986, blue: 0.958), Color(red: 0.962, green: 0.944, blue: 0.902)]
        let frameCol = isDark ? warmGold.opacity(0.45) : Color(red: 0.24, green: 0.44, blue: 0.38).opacity(0.32)
        let ruleCol = isDark ? warmGold.opacity(0.16) : Color(red: 0.24, green: 0.44, blue: 0.38).opacity(0.12)
        let inkTitle = isDark ? Color(red: 0.95, green: 0.96, blue: 0.92) : Color(red: 0.12, green: 0.22, blue: 0.19)
        let inkBody = isDark ? Color(red: 0.72, green: 0.82, blue: 0.78) : Color(red: 0.30, green: 0.42, blue: 0.38)

        let raw = asset.readableText ?? asset.defaultDisplayTitle
        let lines = raw.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: .newlines)
        let titleLine = asset.customAlias ?? lines.first ?? asset.defaultDisplayTitle
        let bodyText = asset.customAlias != nil ? raw : lines.dropFirst().joined(separator: "\n")

        return ZStack(alignment: .bottomTrailing) {
            shape
                .fill(LinearGradient(colors: paperColors, startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay {
                    if isMasked {
                        cloudSilkMistInterior
                            .clipShape(shape)
                    } else {
                        ZStack(alignment: .topLeading) {
                            // Refined single Song inner hairline frame
                            WeftFoldedXuanShape(foldSize: max(8, fold - 3), cornerRadius: 5)
                                .strokeBorder(frameCol, lineWidth: 0.75)
                                .padding(5)

                            // Whisper-soft horizontal rules (`乌丝栏 / 金丝栏`, never fighting text)
                            VStack(spacing: 0) {
                                ForEach(0..<3, id: \.self) { _ in
                                    Spacer(minLength: 0)
                                    Rectangle()
                                        .fill(ruleCol)
                                        .frame(height: 0.5)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 11)
                            .padding(.top, 20)
                            .padding(.bottom, 16)
                            .allowsHitTesting(false)

                            // Song woodblock lower fishtail (`宋版下黑鱼尾`) with flanking hairline ticks for Rich Text
                            if isRichText {
                                VStack {
                                    Spacer()
                                    HStack(spacing: 4) {
                                        Spacer()
                                        Rectangle().fill(frameCol.opacity(0.7)).frame(width: 12, height: 0.6)
                                        Path { p in
                                            p.move(to: CGPoint(x: 0, y: 4.5))
                                            p.addLine(to: CGPoint(x: 13, y: 4.5))
                                            p.addLine(to: CGPoint(x: 13, y: 0.5))
                                            p.addLine(to: CGPoint(x: 6.5, y: 2.8))
                                            p.addLine(to: CGPoint(x: 0, y: 0.5))
                                            p.closeSubpath()
                                        }
                                        .fill(isDark ? warmGold.opacity(0.72) : Color(red: 0.18, green: 0.44, blue: 0.36).opacity(0.70))
                                        .frame(width: 13, height: 4.5)
                                        Rectangle().fill(frameCol.opacity(0.7)).frame(width: 12, height: 0.6)
                                        Spacer()
                                    }
                                    .padding(.bottom, 8)
                                }
                                .allowsHitTesting(false)
                            }

                            // Crisp text content below top Jade Clasp
                            VStack(alignment: .leading, spacing: 3.5) {
                                Text(titleLine)
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(inkTitle)
                                    .lineLimit(bodyText.isEmpty ? 4 : 2)
                                if !bodyText.isEmpty {
                                    Text(bodyText)
                                        .font(.system(size: 9.8))
                                        .foregroundStyle(inkBody)
                                        .lineSpacing(1.6)
                                        .lineLimit(isRichText ? 3 : 4)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 12)
                            .padding(.top, 19)
                            .padding(.bottom, isRichText ? 15 : 10)
                        }
                    }
                }
                .overlay {
                    shape.strokeBorder(
                        isSelected
                            ? LinearGradient(colors: [activeSpec.crown, activeSpec.body], startPoint: .top, endPoint: .bottom)
                            : LinearGradient(
                                colors: [isDark ? brightGold.opacity(0.36) : Color.white.opacity(0.90), frameCol],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                        lineWidth: isSelected ? 2.2 : 0.9
                    )
                }

            // Softly curved Xuan paper dog-ear curl with realistic cast shadow
            Path { p in
                p.move(to: CGPoint(x: 0, y: fold))
                p.addQuadCurve(to: CGPoint(x: 2.5, y: 2.5), control: CGPoint(x: 1.2, y: fold * 0.42))
                p.addQuadCurve(to: CGPoint(x: fold, y: 0), control: CGPoint(x: fold * 0.42, y: 1.2))
                p.closeSubpath()
            }
            .fill(
                LinearGradient(
                    colors: isDark
                        ? [Color(red: 0.20, green: 0.30, blue: 0.28), Color(red: 0.10, green: 0.17, blue: 0.17)]
                        : [Color(red: 0.88, green: 0.85, blue: 0.77), Color(red: 0.98, green: 0.96, blue: 0.91)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .frame(width: fold, height: fold)
            .shadow(color: .black.opacity(isDark ? 0.42 : 0.16), radius: 2.5, x: -1.2, y: -1.2)
            .allowsHitTesting(false)
        }
        .frame(width: frameSize.width, height: frameSize.height)
    }

    // MARK: 3. 立体青竹简牍（代码 / JSON / 技术片段）

    private func bambooCodeSlipCard(languageTag: String, activeSpec: JadeMaterial.OpticalSpec) -> some View {
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        let slatHighlight = isDark ? Color(red: 0.125, green: 0.215, blue: 0.188) : Color(red: 0.945, green: 0.974, blue: 0.955)
        let slatShadow = isDark ? Color(red: 0.068, green: 0.132, blue: 0.116) : Color(red: 0.855, green: 0.918, blue: 0.884)
        let grooveColor = isDark ? Color.black.opacity(0.42) : Color(red: 0.15, green: 0.38, blue: 0.30).opacity(0.16)
        let cordGold = isDark ? warmGold.opacity(0.70) : Color(red: 0.62, green: 0.48, blue: 0.22).opacity(0.55)
        let raw = (asset.readableText ?? asset.defaultDisplayTitle).trimmingCharacters(in: .whitespacesAndNewlines)

        return ZStack {
            // 5 convexly shaded vertical bamboo slats (`五片立体青竹简`)
            HStack(spacing: 0) {
                ForEach(0..<5, id: \.self) { idx in
                    LinearGradient(
                        colors: [slatShadow, slatHighlight, slatHighlight, slatShadow],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    if idx < 4 {
                        Rectangle().fill(grooveColor).frame(width: 0.8)
                    }
                }
            }
            .clipShape(shape)

            if isMasked {
                cloudSilkMistInterior
                    .clipShape(shape)
            } else {
                ZStack(alignment: .topLeading) {
                    // Twin woven silk `韦编` cords with horizontal tie-knots over each slat seam
                    VStack(spacing: 0) {
                        weibianCord(color: cordGold)
                            .padding(.top, 10)
                        Spacer(minLength: 0)
                        weibianCord(color: cordGold)
                            .padding(.bottom, 10)
                    }
                    .allowsHitTesting(false)

                    // Subtle recessed ink-glass code well so monospace syntax stays razor-crisp
                    HStack(alignment: .top, spacing: 6) {
                        Capsule()
                            .fill(activeSpec.body.opacity(isDark ? 0.88 : 0.78))
                            .frame(width: 2.2)
                            .padding(.vertical, 2)

                        Text(raw)
                            .font(.system(size: 9.4, weight: .medium, design: .monospaced))
                            .foregroundStyle(isDark ? Color(red: 0.86, green: 0.96, blue: 0.92) : Color(red: 0.10, green: 0.24, blue: 0.20))
                            .lineLimit(4)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                            .fill(isDark ? Color.black.opacity(0.30) : Color.white.opacity(0.58))
                    )
                    .padding(.horizontal, 9)
                    .padding(.top, 18)
                    .padding(.bottom, 17)

                    // Engraved bamboo corner seal tag (`SWIFT` / `JSON` / `SQL` / `{}`)
                    VStack {
                        Spacer()
                        HStack {
                            Spacer()
                            Text(languageTag)
                                .font(.system(size: 8.0, weight: .bold, design: .monospaced))
                                .foregroundStyle(isDark ? brightGold : Color(red: 0.14, green: 0.36, blue: 0.28))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1.5)
                                .background(
                                    RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                                        .fill(isDark ? Color(red: 0.06, green: 0.12, blue: 0.11).opacity(0.92) : Color(red: 0.98, green: 0.99, blue: 0.98).opacity(0.94))
                                )
                                .overlay {
                                    RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                                        .strokeBorder(cordGold.opacity(0.75), lineWidth: 0.65)
                                }
                                .padding(.trailing, 10)
                                .padding(.bottom, 14)
                        }
                    }
                    .allowsHitTesting(false)
                }
                .clipShape(shape)
            }
        }
        .overlay {
            shape.strokeBorder(
                isSelected
                    ? LinearGradient(colors: [activeSpec.crown, activeSpec.body], startPoint: .top, endPoint: .bottom)
                    : LinearGradient(
                        colors: [isDark ? Color.white.opacity(0.22) : Color.white.opacity(0.92), cordGold.opacity(0.55)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                lineWidth: isSelected ? 2.2 : 0.95
            )
        }
        .frame(width: frameSize.width, height: frameSize.height)
    }

    private func weibianCord(color: Color) -> some View {
        ZStack {
            Rectangle().fill(color.opacity(0.65)).frame(height: 1.2)
            HStack(spacing: 0) {
                ForEach(0..<5, id: \.self) { idx in
                    Spacer(minLength: 0)
                    if idx < 4 {
                        RoundedRectangle(cornerRadius: 1, style: .continuous)
                            .fill(color)
                            .frame(width: 4.5, height: 2.6)
                    }
                }
            }
        }
    }

    // MARK: 4. 宋瓷丹青颜料碟（色值 HEX / RGB / OKLCH）

    private func pigmentColorDishCard(
        normalizedHex: String,
        rgba: WeaveRGBA,
        activeSpec: JadeMaterial.OpticalSpec
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)
        let plateColors: [Color] = isDark
            ? [Color(red: 0.115, green: 0.190, blue: 0.175), Color(red: 0.072, green: 0.128, blue: 0.118)]
            : [Color(red: 0.972, green: 0.992, blue: 0.984), Color(red: 0.895, green: 0.952, blue: 0.930)]
        let saucerOuter = min(frameSize.height * 0.50, frameSize.width * 0.42)
        let saucerBasin = saucerOuter * 0.845
        let pigmentPool = saucerOuter * 0.705
        let pigmentColor = rgba.swiftUIColor

        return shape
            .fill(LinearGradient(colors: plateColors, startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay {
                if isMasked {
                    cloudSilkMistInterior
                        .clipShape(shape)
                } else {
                    ZStack {
                        // Delicate porcelain inlay frame
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(
                                isDark ? Color.white.opacity(0.08) : Color(red: 0.18, green: 0.44, blue: 0.36).opacity(0.14),
                                lineWidth: 0.7
                            )
                            .padding(5)

                        if !reduceTransparency {
                            RadialGradient(
                                colors: [pigmentColor.opacity(isDark ? 0.22 : 0.14), .clear],
                                center: UnitPoint(x: 0.5, y: 0.44),
                                startRadius: 6,
                                endRadius: 56
                            )
                            .clipShape(shape)
                        }

                        VStack(spacing: 6) {
                            Spacer(minLength: 14)
                            // Multi-ring sculpted Song celadon ceramic saucer (`龙泉青瓷调色碟`)
                            ZStack {
                                Circle()
                                    .fill(
                                        LinearGradient(
                                            colors: isDark
                                                ? [Color(red: 0.26, green: 0.38, blue: 0.34), Color(red: 0.11, green: 0.19, blue: 0.17)]
                                                : [.white, Color(red: 0.84, green: 0.92, blue: 0.89)],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                    )
                                    .frame(width: saucerOuter, height: saucerOuter)
                                    .overlay(Circle().strokeBorder(isDark ? Color.white.opacity(0.18) : Color.white.opacity(0.95), lineWidth: 0.9))
                                    .shadow(color: .black.opacity(isDark ? 0.45 : 0.14), radius: 4, y: 2)

                                Circle()
                                    .fill(
                                        LinearGradient(
                                            colors: isDark
                                                ? [Color(red: 0.08, green: 0.14, blue: 0.13), Color(red: 0.16, green: 0.25, blue: 0.22)]
                                                : [Color(red: 0.82, green: 0.90, blue: 0.87), Color(red: 0.95, green: 0.98, blue: 0.97)],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                    )
                                    .frame(width: saucerBasin, height: saucerBasin)

                                Circle()
                                    .fill(
                                        RadialGradient(
                                            colors: [pigmentColor.opacity(0.92), pigmentColor, pigmentColor.opacity(0.88)],
                                            center: UnitPoint(x: 0.38, y: 0.34),
                                            startRadius: 2,
                                            endRadius: pigmentPool * 0.6
                                        )
                                    )
                                    .frame(width: pigmentPool, height: pigmentPool)
                                    .overlay(Circle().strokeBorder(Color.black.opacity(0.16), lineWidth: 0.7))
                                    .overlay(alignment: .topLeading) {
                                        Circle()
                                            .trim(from: 0.56, to: 0.76)
                                            .stroke(Color.white.opacity(0.62), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                                            .frame(width: pigmentPool * 0.72, height: pigmentPool * 0.72)
                                            .offset(x: pigmentPool * 0.14, y: pigmentPool * 0.14)
                                    }
                            }

                            // Silk pigment specimen label (`丹青色签`)
                            HStack(spacing: 5) {
                                Circle()
                                    .fill(pigmentColor)
                                    .frame(width: 6.5, height: 6.5)
                                    .overlay(Circle().strokeBorder(Color.black.opacity(0.18), lineWidth: 0.5))
                                Text(normalizedHex)
                                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(JadePalette.ink)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3)
                            .background(
                                Capsule()
                                    .fill(isDark ? Color.black.opacity(0.32) : Color.white.opacity(0.85))
                            )
                            .overlay {
                                Capsule()
                                    .strokeBorder(warmGold.opacity(isDark ? 0.35 : 0.32), lineWidth: 0.65)
                            }
                            Spacer(minLength: 4)
                        }
                        .padding(.horizontal, 8)
                    }
                }
            }
            .overlay {
                shape.strokeBorder(
                    isSelected
                        ? LinearGradient(colors: [activeSpec.crown, activeSpec.body], startPoint: .top, endPoint: .bottom)
                        : LinearGradient(
                            colors: [
                                isDark ? Color.white.opacity(0.22) : Color.white.opacity(0.95),
                                isDark ? Color.white.opacity(0.08) : Color(red: 0.18, green: 0.44, blue: 0.36).opacity(0.20)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                    lineWidth: isSelected ? 2.2 : 1.0
                )
            }
            .frame(width: frameSize.width, height: frameSize.height)
    }

    // MARK: 5. 温润云首青玉牌（链接 / 网页）

    private func jadeLinkPlaqueCard(activeSpec: JadeMaterial.OpticalSpec) -> some View {
        let shape = WeftNotchedPlaqueShape()
        // Restrained mineral blue-water celadon (`温润晴水蓝玉`) harmonizing with Song celadon palette
        let plaqueColors: [Color] = isDark
            ? [Color(red: 0.085, green: 0.215, blue: 0.265), Color(red: 0.048, green: 0.135, blue: 0.180)]
            : [Color(red: 0.918, green: 0.968, blue: 0.985), Color(red: 0.815, green: 0.918, blue: 0.955)]
        let rimColor = isDark
            ? Color(red: 0.48, green: 0.78, blue: 0.88).opacity(0.55)
            : Color(red: 0.22, green: 0.56, blue: 0.70).opacity(0.40)

        let raw = asset.readableText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? asset.defaultDisplayTitle
        let url = URL(string: raw)
        let domain = url?.host ?? raw
        let path = url?.path ?? ""

        return shape
            .fill(LinearGradient(colors: plaqueColors, startPoint: .top, endPoint: .bottom))
            .overlay {
                if isMasked {
                    cloudSilkMistInterior
                        .clipShape(shape)
                } else {
                    ZStack(alignment: .top) {
                        // Top luminous jade crown sheen (`玉石包浆高光`)
                        if !reduceTransparency {
                            RadialGradient(
                                colors: [Color.white.opacity(isDark ? 0.12 : 0.65), .clear],
                                center: UnitPoint(x: 0.5, y: 0.15),
                                startRadius: 2,
                                endRadius: 68
                            )
                            .clipShape(shape)
                        }

                        // Delicate incised inner contour following the smooth S-curve shoulders
                        WeftNotchedPlaqueShape(insetAmount: 4.5)
                            .strokeBorder(rimColor.opacity(0.55), lineWidth: 0.7)

                        // Sculpted circular silk-cord eyelet (`玉穿孔`) gleaming cleanly below clasp tip
                        Circle()
                            .fill(isDark ? Color(red: 0.04, green: 0.10, blue: 0.13) : Color.white.opacity(0.95))
                            .overlay(Circle().strokeBorder(rimColor, lineWidth: 0.85))
                            .frame(width: 5.5, height: 5.5)
                            .padding(.top, 15.0)

                        VStack(spacing: 4) {
                            Spacer(minLength: 24)
                            HStack(spacing: 4.5) {
                                JadeIcon(
                                    name: .link,
                                    size: 13.0,
                                    style: .relief,
                                    material: .blueWater
                                )
                                Text(domain)
                                    .font(.system(size: 11.2, weight: .semibold))
                                    .foregroundStyle(isDark ? Color(red: 0.88, green: 0.96, blue: 0.99) : Color(red: 0.08, green: 0.27, blue: 0.38))
                                    .lineLimit(1)
                            }
                            if !path.isEmpty && path != "/" {
                                Text(path)
                                    .font(.system(size: 9.2, design: .monospaced))
                                    .foregroundStyle(isDark ? Color(red: 0.64, green: 0.82, blue: 0.89) : Color(red: 0.24, green: 0.46, blue: 0.56))
                                    .lineLimit(2)
                                    .multilineTextAlignment(.center)
                            }
                            Spacer(minLength: 3)
                            // Delicate bottom Ruyi cloud flourish (`如意云纹`)
                            HStack(spacing: 3) {
                                Circle().fill(rimColor.opacity(0.6)).frame(width: 2.5, height: 2.5)
                                Path { p in
                                    p.move(to: CGPoint(x: 0, y: 3))
                                    p.addQuadCurve(to: CGPoint(x: 8, y: 0.5), control: CGPoint(x: 4, y: 4.5))
                                    p.addQuadCurve(to: CGPoint(x: 16, y: 3), control: CGPoint(x: 12, y: 4.5))
                                }
                                .stroke(rimColor.opacity(0.85), style: StrokeStyle(lineWidth: 0.9, lineCap: .round))
                                .frame(width: 16, height: 4)
                                Circle().fill(rimColor.opacity(0.6)).frame(width: 2.5, height: 2.5)
                            }
                            .padding(.bottom, 7)
                        }
                        .padding(.horizontal, 12)
                    }
                }
            }
            .overlay {
                shape.strokeBorder(
                    isSelected
                        ? LinearGradient(colors: [activeSpec.crown, activeSpec.body], startPoint: .top, endPoint: .bottom)
                        : LinearGradient(
                            colors: [
                                isDark ? Color(red: 0.65, green: 0.90, blue: 0.98).opacity(0.65) : Color.white.opacity(0.95),
                                rimColor
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                    lineWidth: isSelected ? 2.2 : 1.0
                )
            }
            .frame(width: frameSize.width, height: frameSize.height)
    }

    // MARK: 6. 流云弧耳 · 线装古籍函套（本地文件 / 文件夹）

    private func threadBoundFolioCard(isDirectory: Bool, activeSpec: JadeMaterial.OpticalSpec) -> some View {
        let shape = WeftTabbedFolioShape(hasIndexTab: isDirectory)
        let coverColors: [Color] = isDark
            ? [Color(red: 0.105, green: 0.185, blue: 0.168), Color(red: 0.068, green: 0.125, blue: 0.115)]
            : [Color(red: 0.915, green: 0.958, blue: 0.938), Color(red: 0.845, green: 0.915, blue: 0.882)]
        let spineColors: [Color] = isDark
            ? [Color(red: 0.055, green: 0.115, blue: 0.105), Color(red: 0.088, green: 0.160, blue: 0.145)]
            : [Color(red: 0.22, green: 0.44, blue: 0.37), Color(red: 0.16, green: 0.36, blue: 0.30)]
        let stitchColor = isDark ? brightGold.opacity(0.85) : Color(red: 0.99, green: 0.97, blue: 0.92).opacity(0.92)
        let rimColor = isDark ? warmGold.opacity(0.48) : Color(red: 0.18, green: 0.42, blue: 0.35).opacity(0.36)
        let spineWidth: CGFloat = 17

        let path = WeftArtifactClassifier.resolvedFilePath(for: asset)
        let fileIcon = NSWorkspace.shared.icon(forFile: path)

        return shape
            .fill(LinearGradient(colors: coverColors, startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay {
                if isMasked {
                    cloudSilkMistInterior
                        .clipShape(shape)
                } else {
                    HStack(spacing: 0) {
                        // Deep brocade four-eye thread-bound book spine (`深青绫四眼线装书脊`)
                        ZStack(alignment: .trailing) {
                            LinearGradient(colors: spineColors, startPoint: .leading, endPoint: .trailing)
                            HStack(spacing: 0) {
                                Spacer(minLength: 0)
                                Rectangle().fill(Color.black.opacity(0.24)).frame(width: 1.0)
                                Rectangle()
                                    .fill(isDark ? warmGold.opacity(0.28) : Color.white.opacity(0.42))
                                    .frame(width: 0.8)
                            }
                            VStack(spacing: 0) {
                                ForEach(0..<4, id: \.self) { _ in
                                    Spacer(minLength: 0)
                                    HStack(spacing: 0) {
                                        VStack(spacing: 1.4) {
                                            Rectangle().fill(stitchColor).frame(width: spineWidth - 4.5, height: 0.9)
                                            Rectangle().fill(stitchColor.opacity(0.7)).frame(width: spineWidth - 4.5, height: 0.6)
                                        }
                                        Circle()
                                            .fill(Color.black.opacity(0.45))
                                            .overlay(Circle().strokeBorder(stitchColor.opacity(0.85), lineWidth: 0.5))
                                            .frame(width: 2.8, height: 2.8)
                                    }
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.vertical, 11)
                            .padding(.top, isDirectory ? 7 : 0)
                        }
                        .frame(width: spineWidth)

                        // Right cover + visual thumbnail preview or Song double-framed ivory title slip (`宋版双框题签`)
                        if !isDirectory, let thumbnail {
                            let icon = JadeIconName.forAsset(asset)
                            let isVideo = icon == .video
                            let isDocumentCrop = !isVideo && icon != .image

                            VStack(spacing: 4) {
                                Color.clear
                                    .overlay(alignment: isDocumentCrop ? .top : .center) {
                                        Image(nsImage: thumbnail)
                                            .resizable()
                                            .interpolation(.high)
                                            .scaledToFill()
                                    }
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                                    .overlay {
                                        if isVideo {
                                            JadeVideoPlayBadge(diameter: 24)
                                        }
                                    }
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                                            .strokeBorder(rimColor.opacity(0.55), lineWidth: 0.7)
                                    }

                                Text(asset.preferredDisplayTitle)
                                    .font(.system(size: 9.8, weight: .semibold))
                                    .foregroundStyle(JadePalette.ink)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2.5)
                                    .frame(maxWidth: .infinity)
                                    .background(
                                        RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                                            .fill(isDark ? Color(red: 0.06, green: 0.12, blue: 0.11).opacity(0.86) : Color(red: 0.995, green: 0.986, blue: 0.960))
                                    )
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                                            .strokeBorder(rimColor.opacity(0.65), lineWidth: 0.65)
                                    }
                            }
                            .padding(.top, 14)
                            .padding(.bottom, 6)
                            .padding(.horizontal, 7)
                        } else {
                            VStack(spacing: 5.5) {
                                Spacer(minLength: isDirectory ? 16 : 14)
                                if isDirectory {
                                    JadeFolderGlyph(width: 34, height: 27)
                                } else {
                                    Image(nsImage: fileIcon)
                                        .resizable()
                                        .scaledToFit()
                                        .frame(width: 28, height: 28)
                                }

                                Text(asset.preferredDisplayTitle)
                                    .font(.system(size: 10.2, weight: .semibold))
                                    .foregroundStyle(JadePalette.ink)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.center)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3.8)
                                    .frame(maxWidth: .infinity)
                                    .background(
                                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                                            .fill(isDark ? Color(red: 0.06, green: 0.12, blue: 0.11).opacity(0.86) : Color(red: 0.995, green: 0.986, blue: 0.960))
                                    )
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                                            .strokeBorder(rimColor.opacity(0.65), lineWidth: 0.75)
                                    }
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                                            .strokeBorder(rimColor.opacity(0.28), lineWidth: 0.45)
                                            .padding(2)
                                    }
                                Spacer(minLength: 5)
                            }
                            .padding(.horizontal, 9)
                        }
                    }
                    .clipShape(shape)
                }
            }
            .overlay {
                shape.strokeBorder(
                    isSelected
                        ? LinearGradient(colors: [activeSpec.crown, activeSpec.body], startPoint: .top, endPoint: .bottom)
                        : LinearGradient(
                            colors: [isDark ? Color.white.opacity(0.22) : Color.white.opacity(0.90), rimColor],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                    lineWidth: isSelected ? 2.2 : 0.95
                )
            }
            .frame(width: frameSize.width, height: frameSize.height)
    }

    // MARK: 7. 宋锦鎏金封缄玉匣（压缩归档包）

    private func sealedArchiveCasketCard(extensionLabel: String, activeSpec: JadeMaterial.OpticalSpec) -> some View {
        let shape = WeftCasketBevelShape(chamfer: 8.5)
        let casketColors: [Color] = isDark
            ? [Color(red: 0.148, green: 0.145, blue: 0.105), Color(red: 0.088, green: 0.086, blue: 0.062)]
            : [Color(red: 0.976, green: 0.960, blue: 0.916), Color(red: 0.922, green: 0.892, blue: 0.822)]
        let ribbonColors: [Color] = isDark
            ? [warmGold.opacity(0.14), warmGold.opacity(0.32), warmGold.opacity(0.14)]
            : [warmGold.opacity(0.16), warmGold.opacity(0.34), warmGold.opacity(0.16)]
        let rimColor = isDark ? warmGold.opacity(0.58) : Color(red: 0.68, green: 0.52, blue: 0.22).opacity(0.48)

        return shape
            .fill(LinearGradient(colors: casketColors, startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay {
                if isMasked {
                    cloudSilkMistInterior
                        .clipShape(shape)
                } else {
                    ZStack {
                        // Whisper-subtle Song silk brocade diamond weave (`宋锦菱格暗纹`)
                        if !reduceTransparency {
                            Path { p in
                                let step: CGFloat = 14
                                let w = frameSize.width
                                let h = frameSize.height
                                var x: CGFloat = -h
                                while x < w + h {
                                    p.move(to: CGPoint(x: x, y: 0))
                                    p.addLine(to: CGPoint(x: x + h, y: h))
                                    p.move(to: CGPoint(x: x + h, y: 0))
                                    p.addLine(to: CGPoint(x: x, y: h))
                                    x += step
                                }
                            }
                            .stroke(
                                isDark ? warmGold.opacity(0.06) : Color(red: 0.56, green: 0.42, blue: 0.16).opacity(0.06),
                                lineWidth: 0.6
                            )
                            .allowsHitTesting(false)
                        }

                        // Inner beveled gold inlay contour
                        WeftCasketBevelShape(chamfer: 6.0, insetAmount: 5.0)
                            .strokeBorder(rimColor.opacity(0.50), lineWidth: 0.7)

                        // Sleek narrow silk cross-ribbon (`窄金丝十字锦带`)
                        Rectangle()
                            .fill(LinearGradient(colors: ribbonColors, startPoint: .leading, endPoint: .trailing))
                            .frame(width: 8.5)
                            .overlay {
                                HStack {
                                    Rectangle().fill(warmGold.opacity(0.35)).frame(width: 0.5)
                                    Spacer()
                                    Rectangle().fill(warmGold.opacity(0.35)).frame(width: 0.5)
                                }
                            }
                        Rectangle()
                            .fill(LinearGradient(colors: ribbonColors, startPoint: .top, endPoint: .bottom))
                            .frame(height: 8.5)
                            .overlay {
                                VStack {
                                    Rectangle().fill(warmGold.opacity(0.35)).frame(height: 0.5)
                                    Spacer()
                                    Rectangle().fill(warmGold.opacity(0.35)).frame(height: 0.5)
                                }
                            }

                        VStack(spacing: 5) {
                            Spacer(minLength: 16)
                            // Sculpted antique satin-gold diamond jade seal (`鎏金菱形玉封`)
                            ZStack {
                                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                                    .fill(
                                        LinearGradient(
                                            colors: [brightGold, warmGold, deepGold],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                    )
                                    .frame(width: 27, height: 27)
                                    .rotationEffect(.degrees(45))
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                                            .strokeBorder(Color.white.opacity(0.65), lineWidth: 0.75)
                                            .frame(width: 27, height: 27)
                                            .rotationEffect(.degrees(45))
                                    }
                                    .shadow(color: .black.opacity(0.24), radius: 3, y: 1.5)

                                Text(extensionLabel)
                                    .font(.system(size: 8.2, weight: .heavy, design: .monospaced))
                                    .foregroundStyle(Color(red: 0.22, green: 0.13, blue: 0.03))
                            }
                            .frame(height: 33)

                            Text(asset.preferredDisplayTitle)
                                .font(.system(size: 10.0, weight: .semibold))
                                .foregroundStyle(isDark ? Color(red: 0.96, green: 0.92, blue: 0.83) : Color(red: 0.26, green: 0.18, blue: 0.07))
                                .lineLimit(1)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 2.5)
                                .background(
                                    Capsule()
                                        .fill(isDark ? Color.black.opacity(0.45) : Color.white.opacity(0.85))
                                )
                                .overlay {
                                    Capsule()
                                        .strokeBorder(rimColor.opacity(0.45), lineWidth: 0.6)
                                }
                            Spacer(minLength: 5)
                        }
                        .padding(.horizontal, 10)
                    }
                    .clipShape(shape)
                }
            }
            .overlay {
                shape.strokeBorder(
                    isSelected
                        ? LinearGradient(colors: [activeSpec.crown, activeSpec.body], startPoint: .top, endPoint: .bottom)
                        : LinearGradient(
                            colors: [isDark ? brightGold.opacity(0.50) : Color.white.opacity(0.92), rimColor],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                    lineWidth: isSelected ? 2.2 : 1.0
                )
            }
            .frame(width: frameSize.width, height: frameSize.height)
    }

    // MARK: 8. 云纱素屏（迷雾隐匿态）

    private var cloudSilkMistInterior: some View {
        ZStack {
            LinearGradient(
                colors: isDark
                    ? [Color(red: 0.105, green: 0.185, blue: 0.168), Color(red: 0.068, green: 0.125, blue: 0.115)]
                    : [Color(red: 0.955, green: 0.985, blue: 0.975), Color(red: 0.880, green: 0.942, blue: 0.920)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            if !reduceTransparency {
                RadialGradient(
                    colors: [Color.white.opacity(isDark ? 0.07 : 0.65), .clear],
                    center: .center,
                    startRadius: 4,
                    endRadius: 58
                )
                .allowsHitTesting(false)
            }
            VStack(spacing: 4) {
                JadeIcon(name: .mistVeil, size: 22, style: .relief)
                Text(MistShieldMask.fixedPlaceholder)
                    .font(JadeTypography.micro)
                    .foregroundStyle(JadePalette.muted)
                    .lineLimit(1)
            }
            .padding(8)
        }
    }
}

// MARK: - Inspector & Sheet Full-Width Eight-Artifact Preview Card (`织台 / 剪贴板右侧八雅预览笺`)

/// Fluid full-width version of the eight Song-atelier traditional artifact forms tailored for
/// Weave Desk (`织台`) and Clipboard (`剪贴板`) right-hand inspector panels and expanded preview sheets.
/// Preserves full scrollable/selectable text, `.scaledToFit()` full-image visibility, missing-file
/// relocation, optional clickable URL launch, Mist Shield silhouette masking, and Reduce Transparency.
struct JadeInspectorArtifactPreviewCard: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var systemReduceTransparency
    @Environment(\.jadeForceOpaqueFallback) private var forceOpaqueFallback
    @Environment(\.jadeAccentMaterial) private var accentMaterial

    private static let imageFileExtensions: Set<String> = [
        "png", "jpg", "jpeg", "gif", "webp", "heic", "heif", "tiff", "tif", "bmp", "avif"
    ]

    let asset: WeaveAsset
    let height: CGFloat
    let thumbnail: NSImage?
    let isMasked: Bool
    let displayTitle: String
    let displayBody: String
    let fileFallbackIcon: JadeIconName?
    let missingSourceBadgeText: String?
    let relocateActionTitle: String?
    let onRelocate: (() -> Void)?
    let onOpenURL: ((URL) -> Void)?

    init(
        asset: WeaveAsset,
        height: CGFloat,
        thumbnail: NSImage?,
        isMasked: Bool,
        displayTitle: String? = nil,
        displayBody: String? = nil,
        fileFallbackIcon: JadeIconName? = nil,
        missingSourceBadgeText: String? = nil,
        relocateActionTitle: String? = nil,
        onRelocate: (() -> Void)? = nil,
        onOpenURL: ((URL) -> Void)? = nil
    ) {
        self.asset = asset
        self.height = height
        self.thumbnail = thumbnail
        self.isMasked = isMasked
        self.displayTitle = displayTitle ?? asset.preferredDisplayTitle
        self.displayBody = displayBody ?? (asset.defaultSearchableText.isEmpty ? asset.defaultDisplayTitle : asset.defaultSearchableText)
        self.fileFallbackIcon = fileFallbackIcon
        self.missingSourceBadgeText = missingSourceBadgeText
        self.relocateActionTitle = relocateActionTitle
        self.onRelocate = onRelocate
        self.onOpenURL = onOpenURL
    }

    private var isDark: Bool { colorScheme == .dark }
    private var reduceTransparency: Bool { systemReduceTransparency || forceOpaqueFallback }
    private var warmGold: Color { Color(red: 214.0 / 255.0, green: 174.0 / 255.0, blue: 102.0 / 255.0) }
    private var brightGold: Color { Color(red: 244.0 / 255.0, green: 218.0 / 255.0, blue: 158.0 / 255.0) }
    private var deepGold: Color { Color(red: 138.0 / 255.0, green: 102.0 / 255.0, blue: 42.0 / 255.0) }
    private var isMissingExternalFile: Bool { asset.sourceAvailability == .missingExternalFile }

    /// Resolves the canonical artifact form for the inspector card, promoting external image files
    /// that have a loaded thumbnail into Song Hanging Scrolls while keeping archives/docs intact.
    static func resolvedForm(
        for asset: WeaveAsset,
        hasThumbnail: Bool,
        isDirectoryOverride: Bool? = nil
    ) -> WeftArtifactForm {
        if asset.kind == .file,
           asset.sourceAvailability != .missingExternalFile,
           hasThumbnail {
            let ext = URL(fileURLWithPath: WeftArtifactClassifier.resolvedFilePath(for: asset)).pathExtension.lowercased()
            if imageFileExtensions.contains(ext) {
                return .scrollPainting(isScreenshot: WeftArtifactClassifier.isLikelyScreenshot(asset))
            }
        }
        return WeftArtifactClassifier.classify(asset, isDirectoryOverride: isDirectoryOverride)
    }

    var body: some View {
        let activeSpec = accentMaterial.resolvedSpec(for: colorScheme)
        let form = Self.resolvedForm(for: asset, hasThumbnail: thumbnail != nil)

        Group {
            switch form {
            case let .scrollPainting(isScreenshot):
                scrollPaintingInspector(isScreenshot: isScreenshot)
            case let .xuanPaperNote(isRichText):
                xuanPaperNoteInspector(isRichText: isRichText)
            case let .bambooCodeSlip(languageTag):
                bambooCodeSlipInspector(languageTag: languageTag, activeSpec: activeSpec)
            case let .pigmentColorDish(normalizedHex, rgba):
                pigmentColorDishInspector(normalizedHex: normalizedHex, rgba: rgba)
            case .jadeLinkPlaque:
                jadeLinkPlaqueInspector()
            case let .threadBoundFolio(isDirectory):
                threadBoundFolioInspector(isDirectory: isDirectory)
            case let .sealedArchiveCasket(extensionLabel):
                sealedArchiveCasketInspector(extensionLabel: extensionLabel)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .shadow(
            color: Color.black.opacity(isDark ? 0.36 : 0.10),
            radius: 6,
            x: 0,
            y: 3
        )
    }

    // MARK: 1. 宋画立轴（图片 / 截图）

    private func scrollPaintingInspector(isScreenshot: Bool) -> some View {
        let silkColors: [Color] = isDark
            ? [Color(red: 0.13, green: 0.21, blue: 0.18), Color(red: 0.085, green: 0.145, blue: 0.128)]
            : [Color(red: 0.975, green: 0.962, blue: 0.928), Color(red: 0.925, green: 0.908, blue: 0.865)]
        let mattingColor = isDark
            ? Color(red: 0.068, green: 0.118, blue: 0.108)
            : Color(red: 0.945, green: 0.935, blue: 0.905)
        let sealSize = min(24, max(18, (height - 24) * 0.165))

        return ZStack {
            // Silk mounting inset 6pt horizontally so protruding antique-gold finials never clip
            RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                .fill(LinearGradient(colors: silkColors, startPoint: .top, endPoint: .bottom))
                .overlay {
                    RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [isDark ? brightGold.opacity(0.35) : Color.white.opacity(0.85), warmGold.opacity(0.32)],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 0.8
                        )
                }
                .overlay {
                    ZStack {
                        mattingColor
                        if isMasked {
                            cloudSilkMistInterior
                        } else if let thumbnail {
                            Image(nsImage: thumbnail)
                                .resizable()
                                .interpolation(.high)
                                .scaledToFit()
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .accessibilityLabel(displayTitle)
                        } else {
                            JadeIcon(name: .image, size: 34, style: .relief)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 2.5, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                            .strokeBorder(warmGold.opacity(isDark ? 0.62 : 0.52), lineWidth: 0.75)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 11)
                }
                .overlay(alignment: .bottomTrailing) {
                    if isScreenshot && !isMasked {
                        WeftAncientZhiSealView(size: sealSize)
                            .padding(.trailing, 13)
                            .padding(.bottom, 15)
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 1)

            // Full-width sleek turned rosewood/ink-jade rollers + stepped antique-gold finials
            VStack(spacing: 0) {
                inspectorScrollDowel
                Spacer(minLength: 0)
                inspectorScrollDowel
            }
        }
    }

    private var inspectorScrollDowel: some View {
        let rodColors: [Color] = isDark
            ? [Color(red: 0.28, green: 0.36, blue: 0.33), Color(red: 0.13, green: 0.20, blue: 0.18), Color(red: 0.06, green: 0.10, blue: 0.09)]
            : [Color(red: 0.42, green: 0.33, blue: 0.27), Color(red: 0.26, green: 0.19, blue: 0.15), Color(red: 0.14, green: 0.10, blue: 0.08)]

        return HStack(spacing: 0) {
            Capsule()
                .fill(LinearGradient(colors: [brightGold, warmGold, deepGold], startPoint: .top, endPoint: .bottom))
                .frame(width: 6.0, height: 6.4)
            Rectangle()
                .fill(LinearGradient(colors: [brightGold, deepGold], startPoint: .top, endPoint: .bottom))
                .frame(width: 1.6, height: 5.4)
            Rectangle()
                .fill(LinearGradient(colors: rodColors, startPoint: .top, endPoint: .bottom))
                .frame(maxWidth: .infinity)
                .frame(height: 4.8)
            Rectangle()
                .fill(LinearGradient(colors: [brightGold, deepGold], startPoint: .top, endPoint: .bottom))
                .frame(width: 1.6, height: 5.4)
            Capsule()
                .fill(LinearGradient(colors: [brightGold, warmGold, deepGold], startPoint: .top, endPoint: .bottom))
                .frame(width: 6.0, height: 6.4)
        }
        .frame(height: 6.4)
        .shadow(color: .black.opacity(0.26), radius: 1.5, y: 0.8)
        .allowsHitTesting(false)
    }

    // MARK: 2. 宋版宣纸花笺 / 磁青笺（文本 / 富文本）

    private func xuanPaperNoteInspector(isRichText: Bool) -> some View {
        let fold: CGFloat = 16
        let shape = WeftFoldedXuanShape(foldSize: fold, cornerRadius: 9)
        let paperColors: [Color] = isDark
            ? [Color(red: 0.088, green: 0.155, blue: 0.158), Color(red: 0.056, green: 0.105, blue: 0.112)]
            : [Color(red: 0.996, green: 0.986, blue: 0.958), Color(red: 0.962, green: 0.944, blue: 0.902)]
        let frameCol = isDark ? warmGold.opacity(0.45) : Color(red: 0.24, green: 0.44, blue: 0.38).opacity(0.32)
        let ruleCol = isDark ? warmGold.opacity(0.14) : Color(red: 0.24, green: 0.44, blue: 0.38).opacity(0.11)
        let inkBody = isDark ? Color(red: 0.92, green: 0.95, blue: 0.91) : Color(red: 0.13, green: 0.23, blue: 0.20)
        let ruleCount = height > 200 ? 6 : 4

        return ZStack(alignment: .bottomTrailing) {
            shape
                .fill(LinearGradient(colors: paperColors, startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay {
                    if isMasked {
                        cloudSilkMistInterior
                            .clipShape(shape)
                    } else {
                        ZStack(alignment: .topLeading) {
                            WeftFoldedXuanShape(foldSize: max(9, fold - 3), cornerRadius: 6)
                                .strokeBorder(frameCol, lineWidth: 0.75)
                                .padding(5.5)

                            // Whisper-soft writing rules (`乌丝栏 / 金丝栏`)
                            VStack(spacing: 0) {
                                ForEach(0..<ruleCount, id: \.self) { _ in
                                    Spacer(minLength: 0)
                                    Rectangle().fill(ruleCol).frame(height: 0.5)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 14)
                            .allowsHitTesting(false)

                            if isRichText {
                                VStack {
                                    Spacer()
                                    HStack(spacing: 4) {
                                        Spacer()
                                        Rectangle().fill(frameCol.opacity(0.7)).frame(width: 14, height: 0.6)
                                        Path { p in
                                            p.move(to: CGPoint(x: 0, y: 4.5))
                                            p.addLine(to: CGPoint(x: 13, y: 4.5))
                                            p.addLine(to: CGPoint(x: 13, y: 0.5))
                                            p.addLine(to: CGPoint(x: 6.5, y: 2.8))
                                            p.addLine(to: CGPoint(x: 0, y: 0.5))
                                            p.closeSubpath()
                                        }
                                        .fill(isDark ? warmGold.opacity(0.72) : Color(red: 0.18, green: 0.44, blue: 0.36).opacity(0.70))
                                        .frame(width: 13, height: 4.5)
                                        Rectangle().fill(frameCol.opacity(0.7)).frame(width: 14, height: 0.6)
                                        Spacer()
                                    }
                                    .padding(.bottom, 8.5)
                                }
                                .allowsHitTesting(false)
                            }

                            ScrollView {
                                Text(displayBody)
                                    .font(JadeTypography.body)
                                    .foregroundStyle(inkBody)
                                    .textSelection(.enabled)
                                    .lineSpacing(4)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, 14)
                                    .padding(.top, 12)
                                    .padding(.bottom, isRichText ? 22 : 16)
                            }
                            .scrollIndicators(.hidden)
                            .clipShape(shape)
                        }
                    }
                }
                .overlay {
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [isDark ? brightGold.opacity(0.36) : Color.white.opacity(0.90), frameCol],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.9
                    )
                }

            // Softly curved Xuan paper dog-ear curl with realistic cast shadow
            Path { p in
                p.move(to: CGPoint(x: 0, y: fold))
                p.addQuadCurve(to: CGPoint(x: 2.8, y: 2.8), control: CGPoint(x: 1.3, y: fold * 0.42))
                p.addQuadCurve(to: CGPoint(x: fold, y: 0), control: CGPoint(x: fold * 0.42, y: 1.3))
                p.closeSubpath()
            }
            .fill(
                LinearGradient(
                    colors: isDark
                        ? [Color(red: 0.20, green: 0.30, blue: 0.28), Color(red: 0.10, green: 0.17, blue: 0.17)]
                        : [Color(red: 0.88, green: 0.85, blue: 0.77), Color(red: 0.98, green: 0.96, blue: 0.91)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .frame(width: fold, height: fold)
            .shadow(color: .black.opacity(isDark ? 0.42 : 0.16), radius: 2.5, x: -1.2, y: -1.2)
            .allowsHitTesting(false)
        }
    }

    // MARK: 3. 立体青竹简牍（代码 / JSON / 技术片段）

    private func bambooCodeSlipInspector(languageTag: String, activeSpec: JadeMaterial.OpticalSpec) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        let slatHighlight = isDark ? Color(red: 0.125, green: 0.215, blue: 0.188) : Color(red: 0.945, green: 0.974, blue: 0.955)
        let slatShadow = isDark ? Color(red: 0.068, green: 0.132, blue: 0.116) : Color(red: 0.855, green: 0.918, blue: 0.884)
        let grooveColor = isDark ? Color.black.opacity(0.42) : Color(red: 0.15, green: 0.38, blue: 0.30).opacity(0.16)
        let cordGold = isDark ? warmGold.opacity(0.70) : Color(red: 0.62, green: 0.48, blue: 0.22).opacity(0.55)
        let slatCount = height > 200 ? 9 : 7

        return ZStack {
            HStack(spacing: 0) {
                ForEach(0..<slatCount, id: \.self) { idx in
                    LinearGradient(
                        colors: [slatShadow, slatHighlight, slatHighlight, slatShadow],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    if idx < slatCount - 1 {
                        Rectangle().fill(grooveColor).frame(width: 0.8)
                    }
                }
            }
            .clipShape(shape)

            if isMasked {
                cloudSilkMistInterior
                    .clipShape(shape)
            } else {
                ZStack(alignment: .topLeading) {
                    VStack(spacing: 0) {
                        inspectorWeibianCord(color: cordGold, slatCount: slatCount)
                            .padding(.top, 9)
                        Spacer(minLength: 0)
                        inspectorWeibianCord(color: cordGold, slatCount: slatCount)
                            .padding(.bottom, 9)
                    }
                    .allowsHitTesting(false)

                    // Recessed scrollable & selectable monospace code well
                    HStack(alignment: .top, spacing: 7) {
                        Capsule()
                            .fill(activeSpec.body.opacity(isDark ? 0.88 : 0.78))
                            .frame(width: 2.4)
                            .padding(.vertical, 6)

                        ScrollView {
                            Text(displayBody)
                                .font(JadeTypography.code)
                                .foregroundStyle(isDark ? Color(red: 0.88, green: 0.96, blue: 0.92) : Color(red: 0.10, green: 0.24, blue: 0.20))
                                .textSelection(.enabled)
                                .lineSpacing(3.5)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.top, 6)
                                .padding(.bottom, 22)
                                .padding(.trailing, 4)
                        }
                        .scrollIndicators(.hidden)
                    }
                    .padding(.leading, 8)
                    .padding(.trailing, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                            .fill(isDark ? Color.black.opacity(0.32) : Color.white.opacity(0.64))
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 16)

                    // Engraved bamboo language seal tag (`SWIFT` / `JSON` / `SQL` / `{}`)
                    VStack {
                        Spacer()
                        HStack {
                            Spacer()
                            Text(languageTag)
                                .font(.system(size: 8.8, weight: .bold, design: .monospaced))
                                .foregroundStyle(isDark ? brightGold : Color(red: 0.14, green: 0.36, blue: 0.28))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(
                                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                                        .fill(isDark ? Color(red: 0.06, green: 0.12, blue: 0.11).opacity(0.94) : Color(red: 0.98, green: 0.99, blue: 0.98).opacity(0.95))
                                )
                                .overlay {
                                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                                        .strokeBorder(cordGold.opacity(0.75), lineWidth: 0.65)
                                }
                                .padding(.trailing, 13)
                                .padding(.bottom, 13)
                        }
                    }
                    .allowsHitTesting(false)
                }
                .clipShape(shape)
            }
        }
        .overlay {
            shape.strokeBorder(
                LinearGradient(
                    colors: [isDark ? Color.white.opacity(0.22) : Color.white.opacity(0.92), cordGold.opacity(0.55)],
                    startPoint: .top,
                    endPoint: .bottom
                ),
                lineWidth: 0.95
            )
        }
    }

    private func inspectorWeibianCord(color: Color, slatCount: Int) -> some View {
        ZStack {
            Rectangle().fill(color.opacity(0.65)).frame(height: 1.2)
            HStack(spacing: 0) {
                ForEach(0..<slatCount, id: \.self) { idx in
                    Spacer(minLength: 0)
                    if idx < slatCount - 1 {
                        RoundedRectangle(cornerRadius: 1, style: .continuous)
                            .fill(color)
                            .frame(width: 4.8, height: 2.8)
                    }
                }
            }
        }
    }

    // MARK: 4. 宋瓷丹青颜料碟（色值 HEX / RGB / OKLCH）

    private func pigmentColorDishInspector(normalizedHex: String, rgba: WeaveRGBA) -> some View {
        let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)
        let plateColors: [Color] = isDark
            ? [Color(red: 0.115, green: 0.190, blue: 0.175), Color(red: 0.072, green: 0.128, blue: 0.118)]
            : [Color(red: 0.972, green: 0.992, blue: 0.984), Color(red: 0.895, green: 0.952, blue: 0.930)]
        let saucerOuter = min(height * 0.52, 108)
        let saucerBasin = saucerOuter * 0.845
        let pigmentPool = saucerOuter * 0.705
        let pigmentColor = rgba.swiftUIColor
        let rawTrimmed = displayBody.trimmingCharacters(in: .whitespacesAndNewlines)
        let showsSecondaryRaw = !rawTrimmed.isEmpty && rawTrimmed.caseInsensitiveCompare(normalizedHex) != .orderedSame

        return shape
            .fill(LinearGradient(colors: plateColors, startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay {
                if isMasked {
                    cloudSilkMistInterior
                        .clipShape(shape)
                } else {
                    ZStack {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(
                                isDark ? Color.white.opacity(0.08) : Color(red: 0.18, green: 0.44, blue: 0.36).opacity(0.14),
                                lineWidth: 0.7
                            )
                            .padding(5.5)

                        if !reduceTransparency {
                            RadialGradient(
                                colors: [pigmentColor.opacity(isDark ? 0.22 : 0.15), .clear],
                                center: UnitPoint(x: 0.5, y: 0.42),
                                startRadius: 8,
                                endRadius: height * 0.56
                            )
                            .clipShape(shape)
                        }

                        VStack(spacing: 8) {
                            Spacer(minLength: 4)
                            ZStack {
                                Circle()
                                    .fill(
                                        LinearGradient(
                                            colors: isDark
                                                ? [Color(red: 0.26, green: 0.38, blue: 0.34), Color(red: 0.11, green: 0.19, blue: 0.17)]
                                                : [.white, Color(red: 0.84, green: 0.92, blue: 0.89)],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                    )
                                    .frame(width: saucerOuter, height: saucerOuter)
                                    .overlay(Circle().strokeBorder(isDark ? Color.white.opacity(0.18) : Color.white.opacity(0.95), lineWidth: 0.95))
                                    .shadow(color: .black.opacity(isDark ? 0.45 : 0.14), radius: 5, y: 2.5)

                                Circle()
                                    .fill(
                                        LinearGradient(
                                            colors: isDark
                                                ? [Color(red: 0.08, green: 0.14, blue: 0.13), Color(red: 0.16, green: 0.25, blue: 0.22)]
                                                : [Color(red: 0.82, green: 0.90, blue: 0.87), Color(red: 0.95, green: 0.98, blue: 0.97)],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                    )
                                    .frame(width: saucerBasin, height: saucerBasin)

                                Circle()
                                    .fill(
                                        RadialGradient(
                                            colors: [pigmentColor.opacity(0.92), pigmentColor, pigmentColor.opacity(0.88)],
                                            center: UnitPoint(x: 0.38, y: 0.34),
                                            startRadius: 2,
                                            endRadius: pigmentPool * 0.6
                                        )
                                    )
                                    .frame(width: pigmentPool, height: pigmentPool)
                                    .overlay(Circle().strokeBorder(Color.black.opacity(0.16), lineWidth: 0.75))
                                    .overlay(alignment: .topLeading) {
                                        Circle()
                                            .trim(from: 0.56, to: 0.76)
                                            .stroke(Color.white.opacity(0.62), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                                            .frame(width: pigmentPool * 0.72, height: pigmentPool * 0.72)
                                            .offset(x: pigmentPool * 0.14, y: pigmentPool * 0.14)
                                    }
                            }

                            VStack(spacing: 3) {
                                HStack(spacing: 6) {
                                    Circle()
                                        .fill(pigmentColor)
                                        .frame(width: 7.5, height: 7.5)
                                        .overlay(Circle().strokeBorder(Color.black.opacity(0.18), lineWidth: 0.5))
                                    Text(normalizedHex)
                                        .font(JadeTypography.code.weight(.semibold))
                                        .foregroundStyle(JadePalette.ink)
                                        .textSelection(.enabled)
                                        .lineLimit(1)
                                }
                                .padding(.horizontal, 11)
                                .padding(.vertical, 3.5)
                                .background(
                                    Capsule()
                                        .fill(isDark ? Color.black.opacity(0.32) : Color.white.opacity(0.86))
                                )
                                .overlay {
                                    Capsule()
                                        .strokeBorder(warmGold.opacity(isDark ? 0.35 : 0.32), lineWidth: 0.7)
                                }

                                if showsSecondaryRaw {
                                    Text(rawTrimmed)
                                        .font(JadeTypography.micro.monospaced())
                                        .foregroundStyle(JadePalette.muted)
                                        .textSelection(.enabled)
                                        .lineLimit(1)
                                }
                            }
                            Spacer(minLength: 4)
                        }
                        .padding(.horizontal, 12)
                    }
                }
            }
            .overlay {
                shape.strokeBorder(
                    LinearGradient(
                        colors: [
                            isDark ? Color.white.opacity(0.22) : Color.white.opacity(0.95),
                            isDark ? Color.white.opacity(0.08) : Color(red: 0.18, green: 0.44, blue: 0.36).opacity(0.20)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 1.0
                )
            }
    }

    // MARK: 5. 温润云首青玉牌（链接 / 网页）

    private func jadeLinkPlaqueInspector() -> some View {
        let shape = WeftNotchedPlaqueShape()
        let plaqueColors: [Color] = isDark
            ? [Color(red: 0.085, green: 0.215, blue: 0.265), Color(red: 0.048, green: 0.135, blue: 0.180)]
            : [Color(red: 0.918, green: 0.968, blue: 0.985), Color(red: 0.815, green: 0.918, blue: 0.955)]
        let rimColor = isDark
            ? Color(red: 0.48, green: 0.78, blue: 0.88).opacity(0.55)
            : Color(red: 0.22, green: 0.56, blue: 0.70).opacity(0.40)

        let raw = (asset.readableText ?? displayBody).trimmingCharacters(in: .whitespacesAndNewlines)
        let parsedURL = URL(string: raw)
        let domain = parsedURL?.host ?? displayTitle

        return shape
            .fill(LinearGradient(colors: plaqueColors, startPoint: .top, endPoint: .bottom))
            .overlay {
                if isMasked {
                    cloudSilkMistInterior
                        .clipShape(shape)
                } else {
                    ZStack(alignment: .top) {
                        if !reduceTransparency {
                            RadialGradient(
                                colors: [Color.white.opacity(isDark ? 0.12 : 0.65), .clear],
                                center: UnitPoint(x: 0.5, y: 0.16),
                                startRadius: 4,
                                endRadius: 96
                            )
                            .clipShape(shape)
                        }

                        WeftNotchedPlaqueShape(insetAmount: 4.0)
                            .strokeBorder(rimColor.opacity(0.55), lineWidth: 0.75)

                        // Native crown perforation eyelet (`玉穿孔` — centered cleanly inside the inner crown!)
                        Circle()
                            .fill(isDark ? Color(red: 0.04, green: 0.10, blue: 0.13) : Color.white.opacity(0.95))
                            .overlay(Circle().strokeBorder(rimColor, lineWidth: 0.9))
                            .frame(width: 6.0, height: 6.0)
                            .padding(.top, 8.0)

                        VStack(spacing: 7) {
                            Spacer(minLength: 17)
                            if let parsedURL, let onOpenURL {
                                JadePill(domain, icon: .openExternal, emphasis: .soft, material: .blueWater, height: 28, horizontalPadding: 10) {
                                    onOpenURL(parsedURL)
                                }
                            } else {
                                HStack(spacing: 5) {
                                    JadeIcon(name: .link, size: 14, style: .relief, material: .blueWater)
                                    Text(domain)
                                        .font(JadeTypography.cardTitle.weight(.semibold))
                                        .foregroundStyle(isDark ? Color(red: 0.88, green: 0.96, blue: 0.99) : Color(red: 0.08, green: 0.27, blue: 0.38))
                                        .lineLimit(1)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 3.5)
                                .background(
                                    Capsule()
                                        .fill(isDark ? Color.black.opacity(0.24) : Color.white.opacity(0.65))
                                )
                            }

                            ScrollView {
                                Text(raw)
                                    .font(JadeTypography.code)
                                    .foregroundStyle(isDark ? Color(red: 0.70, green: 0.86, blue: 0.92) : Color(red: 0.18, green: 0.42, blue: 0.54))
                                    .textSelection(.enabled)
                                    .multilineTextAlignment(.center)
                                    .frame(maxWidth: .infinity)
                            }
                            .scrollIndicators(.hidden)
                            .frame(maxHeight: max(36, height - 86))

                            // Delicate bottom Ruyi cloud flourish (`如意云纹`)
                            HStack(spacing: 3.5) {
                                Circle().fill(rimColor.opacity(0.6)).frame(width: 2.5, height: 2.5)
                                Path { p in
                                    p.move(to: CGPoint(x: 0, y: 3.5))
                                    p.addQuadCurve(to: CGPoint(x: 9, y: 0.5), control: CGPoint(x: 4.5, y: 5.0))
                                    p.addQuadCurve(to: CGPoint(x: 18, y: 3.5), control: CGPoint(x: 13.5, y: 5.0))
                                }
                                .stroke(rimColor.opacity(0.85), style: StrokeStyle(lineWidth: 0.95, lineCap: .round))
                                .frame(width: 18, height: 4.5)
                                Circle().fill(rimColor.opacity(0.6)).frame(width: 2.5, height: 2.5)
                            }
                            .padding(.bottom, 8)
                        }
                        .padding(.horizontal, 16)
                    }
                }
            }
            .overlay {
                shape.strokeBorder(
                    LinearGradient(
                        colors: [
                            isDark ? Color(red: 0.65, green: 0.90, blue: 0.98).opacity(0.65) : Color.white.opacity(0.95),
                            rimColor
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 1.0
                )
            }
    }

    // MARK: 6. 流云弧耳 · 线装古籍函套（本地文件 / 文件夹）

    private func threadBoundFolioInspector(isDirectory: Bool) -> some View {
        let shape = WeftTabbedFolioShape(hasIndexTab: isDirectory)
        let coverColors: [Color] = isDark
            ? [Color(red: 0.105, green: 0.185, blue: 0.168), Color(red: 0.068, green: 0.125, blue: 0.115)]
            : [Color(red: 0.915, green: 0.958, blue: 0.938), Color(red: 0.845, green: 0.915, blue: 0.882)]
        let spineColors: [Color] = isDark
            ? [Color(red: 0.055, green: 0.115, blue: 0.105), Color(red: 0.088, green: 0.160, blue: 0.145)]
            : [Color(red: 0.22, green: 0.44, blue: 0.37), Color(red: 0.16, green: 0.36, blue: 0.30)]
        let stitchColor = isDark ? brightGold.opacity(0.85) : Color(red: 0.99, green: 0.97, blue: 0.92).opacity(0.92)
        let rimColor = isDark ? warmGold.opacity(0.48) : Color(red: 0.18, green: 0.42, blue: 0.35).opacity(0.36)
        let spineWidth: CGFloat = 20

        let path = WeftArtifactClassifier.resolvedFilePath(for: asset)
        let fileIcon = NSWorkspace.shared.icon(forFile: path)

        return shape
            .fill(LinearGradient(colors: coverColors, startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay {
                if isMasked {
                    cloudSilkMistInterior
                        .clipShape(shape)
                } else {
                    HStack(spacing: 0) {
                        // Deep brocade four-eye thread-bound book spine (`深青绫四眼线装书脊`)
                        ZStack(alignment: .trailing) {
                            LinearGradient(colors: spineColors, startPoint: .leading, endPoint: .trailing)
                            HStack(spacing: 0) {
                                Spacer(minLength: 0)
                                Rectangle().fill(Color.black.opacity(0.24)).frame(width: 1.0)
                                Rectangle()
                                    .fill(isDark ? warmGold.opacity(0.28) : Color.white.opacity(0.42))
                                    .frame(width: 0.8)
                            }
                            VStack(spacing: 0) {
                                ForEach(0..<4, id: \.self) { _ in
                                    Spacer(minLength: 0)
                                    HStack(spacing: 0) {
                                        VStack(spacing: 1.6) {
                                            Rectangle().fill(stitchColor).frame(width: spineWidth - 5.0, height: 1.0)
                                            Rectangle().fill(stitchColor.opacity(0.7)).frame(width: spineWidth - 5.0, height: 0.65)
                                        }
                                        Circle()
                                            .fill(Color.black.opacity(0.45))
                                            .overlay(Circle().strokeBorder(stitchColor.opacity(0.85), lineWidth: 0.55))
                                            .frame(width: 3.2, height: 3.2)
                                    }
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.vertical, 13)
                            .padding(.top, isDirectory ? 7 : 0)
                        }
                        .frame(width: spineWidth)

                        // Right folio cover: missing-file recovery OR icon/thumbnail + Song title slip (`宋版双框题签`)
                        VStack(spacing: 8) {
                            Spacer(minLength: isDirectory ? 10 : 6)
                            if isMissingExternalFile, let missingSourceBadgeText {
                                StatusBadge(kind: .missingSource, text: missingSourceBadgeText)
                                if let relocateActionTitle, let onRelocate {
                                    JadePill(relocateActionTitle, icon: .locateFile, selected: true, height: 32) {
                                        onRelocate()
                                    }
                                }
                            } else {
                                if let thumbnail {
                                    Image(nsImage: thumbnail)
                                        .resizable()
                                        .interpolation(.high)
                                        .scaledToFit()
                                        .frame(maxHeight: max(48, height * 0.44))
                                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                                        .overlay {
                                            if JadeIconName.forAsset(asset) == .video {
                                                JadeVideoPlayBadge(diameter: 28)
                                            }
                                        }
                                        .overlay {
                                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                                .strokeBorder(rimColor.opacity(0.55), lineWidth: 0.7)
                                        }
                                } else if isDirectory {
                                    JadeFolderGlyph(width: 44, height: 35)
                                } else if let fileFallbackIcon, fileFallbackIcon != .document {
                                    JadeGlyph(fileFallbackIcon, size: 44)
                                } else {
                                    Image(nsImage: fileIcon)
                                        .resizable()
                                        .scaledToFit()
                                        .frame(width: 42, height: 42)
                                }

                                Text(displayTitle)
                                    .font(JadeTypography.control.weight(.semibold))
                                    .foregroundStyle(JadePalette.ink)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.center)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .frame(maxWidth: .infinity)
                                    .background(
                                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                                            .fill(isDark ? Color(red: 0.06, green: 0.12, blue: 0.11).opacity(0.86) : Color(red: 0.995, green: 0.986, blue: 0.960))
                                    )
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                                            .strokeBorder(rimColor.opacity(0.65), lineWidth: 0.75)
                                    }
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                                            .strokeBorder(rimColor.opacity(0.28), lineWidth: 0.45)
                                            .padding(2)
                                    }
                            }
                            Spacer(minLength: 6)
                        }
                        .padding(.horizontal, 14)
                    }
                    .clipShape(shape)
                }
            }
            .overlay {
                shape.strokeBorder(
                    LinearGradient(
                        colors: [isDark ? Color.white.opacity(0.22) : Color.white.opacity(0.90), rimColor],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.95
                )
            }
    }

    // MARK: 7. 宋锦鎏金封缄玉匣（压缩归档包）

    private func sealedArchiveCasketInspector(extensionLabel: String) -> some View {
        let shape = WeftCasketBevelShape(chamfer: 9.5)
        let casketColors: [Color] = isDark
            ? [Color(red: 0.148, green: 0.145, blue: 0.105), Color(red: 0.088, green: 0.086, blue: 0.062)]
            : [Color(red: 0.976, green: 0.960, blue: 0.916), Color(red: 0.922, green: 0.892, blue: 0.822)]
        let ribbonColors: [Color] = isDark
            ? [warmGold.opacity(0.14), warmGold.opacity(0.32), warmGold.opacity(0.14)]
            : [warmGold.opacity(0.16), warmGold.opacity(0.34), warmGold.opacity(0.16)]
        let rimColor = isDark ? warmGold.opacity(0.58) : Color(red: 0.68, green: 0.52, blue: 0.22).opacity(0.48)
        let sealSide: CGFloat = height > 200 ? 38 : 32

        return shape
            .fill(LinearGradient(colors: casketColors, startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay {
                if isMasked {
                    cloudSilkMistInterior
                        .clipShape(shape)
                } else {
                    ZStack {
                        if !reduceTransparency {
                            GeometryReader { geo in
                                Path { p in
                                    let step: CGFloat = 16
                                    let w = geo.size.width
                                    let h = geo.size.height
                                    var x: CGFloat = -h
                                    while x < w + h {
                                        p.move(to: CGPoint(x: x, y: 0))
                                        p.addLine(to: CGPoint(x: x + h, y: h))
                                        p.move(to: CGPoint(x: x + h, y: 0))
                                        p.addLine(to: CGPoint(x: x, y: h))
                                        x += step
                                    }
                                }
                                .stroke(
                                    isDark ? warmGold.opacity(0.06) : Color(red: 0.56, green: 0.42, blue: 0.16).opacity(0.06),
                                    lineWidth: 0.6
                                )
                            }
                            .allowsHitTesting(false)
                        }

                        WeftCasketBevelShape(chamfer: 6.5, insetAmount: 5.5)
                            .strokeBorder(rimColor.opacity(0.50), lineWidth: 0.75)

                        Rectangle()
                            .fill(LinearGradient(colors: ribbonColors, startPoint: .leading, endPoint: .trailing))
                            .frame(width: 9.5)
                            .overlay {
                                HStack {
                                    Rectangle().fill(warmGold.opacity(0.35)).frame(width: 0.5)
                                    Spacer()
                                    Rectangle().fill(warmGold.opacity(0.35)).frame(width: 0.5)
                                }
                            }
                        Rectangle()
                            .fill(LinearGradient(colors: ribbonColors, startPoint: .top, endPoint: .bottom))
                            .frame(height: 9.5)
                            .overlay {
                                VStack {
                                    Rectangle().fill(warmGold.opacity(0.35)).frame(height: 0.5)
                                    Spacer()
                                    Rectangle().fill(warmGold.opacity(0.35)).frame(height: 0.5)
                                }
                            }

                        VStack(spacing: 8) {
                            Spacer(minLength: 6)
                            if isMissingExternalFile, let missingSourceBadgeText {
                                StatusBadge(kind: .missingSource, text: missingSourceBadgeText)
                                if let relocateActionTitle, let onRelocate {
                                    JadePill(relocateActionTitle, icon: .locateFile, selected: true, height: 32) {
                                        onRelocate()
                                    }
                                }
                            } else {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .fill(
                                            LinearGradient(
                                                colors: [brightGold, warmGold, deepGold],
                                                startPoint: .topLeading,
                                                endPoint: .bottomTrailing
                                            )
                                        )
                                        .frame(width: sealSide, height: sealSide)
                                        .rotationEffect(.degrees(45))
                                        .overlay {
                                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                                .strokeBorder(Color.white.opacity(0.65), lineWidth: 0.8)
                                                .frame(width: sealSide, height: sealSide)
                                                .rotationEffect(.degrees(45))
                                        }
                                        .shadow(color: .black.opacity(0.24), radius: 3.5, y: 1.8)

                                    Text(extensionLabel)
                                        .font(.system(size: height > 200 ? 10.5 : 9.2, weight: .heavy, design: .monospaced))
                                        .foregroundStyle(Color(red: 0.22, green: 0.13, blue: 0.03))
                                }
                                .frame(height: sealSide * 1.25)

                                Text(displayTitle)
                                    .font(JadeTypography.control.weight(.semibold))
                                    .foregroundStyle(isDark ? Color(red: 0.96, green: 0.92, blue: 0.83) : Color(red: 0.26, green: 0.18, blue: 0.07))
                                    .lineLimit(1)
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 3.5)
                                    .background(
                                        Capsule()
                                            .fill(isDark ? Color.black.opacity(0.45) : Color.white.opacity(0.86))
                                    )
                                    .overlay {
                                        Capsule()
                                            .strokeBorder(rimColor.opacity(0.45), lineWidth: 0.65)
                                    }
                            }
                            Spacer(minLength: 6)
                        }
                        .padding(.horizontal, 14)
                    }
                    .clipShape(shape)
                }
            }
            .overlay {
                shape.strokeBorder(
                    LinearGradient(
                        colors: [isDark ? brightGold.opacity(0.50) : Color.white.opacity(0.92), rimColor],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 1.0
                )
            }
    }

    // MARK: 8. 云纱素屏（迷雾隐匿态）

    private var cloudSilkMistInterior: some View {
        ZStack {
            LinearGradient(
                colors: isDark
                    ? [Color(red: 0.105, green: 0.185, blue: 0.168), Color(red: 0.068, green: 0.125, blue: 0.115)]
                    : [Color(red: 0.955, green: 0.985, blue: 0.975), Color(red: 0.880, green: 0.942, blue: 0.920)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            if !reduceTransparency {
                RadialGradient(
                    colors: [Color.white.opacity(isDark ? 0.07 : 0.65), .clear],
                    center: .center,
                    startRadius: 6,
                    endRadius: height * 0.62
                )
                .allowsHitTesting(false)
            }
            VStack(spacing: 6) {
                JadeIcon(name: .mistVeil, size: height > 200 ? 34 : 28, style: .relief)
                Text(MistShieldMask.fixedPlaceholder)
                    .font(JadeTypography.caption)
                    .foregroundStyle(JadePalette.muted)
                    .lineLimit(1)
            }
            .padding(10)
        }
    }
}

/// Compact translucent play emblem overlaid on video poster thumbnails in Desk, Clipboard, and Inspector cards.
struct JadeVideoPlayBadge: View {
    var diameter: CGFloat = 24

    var body: some View {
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
