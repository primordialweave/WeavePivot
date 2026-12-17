import AppKit
import SwiftUI
import WeavePluginKit
import WeaveKernelCore
import WeaveDesignSystem
import WeaveMediaUI


// MARK: - Unified Traditional Artifact Card Renderer (`宋器玉作 · 金纬八雅玉笺`)

/// Renders one hanging Golden Weft asset in its sculpted Song-atelier artifact form
/// across Celadon Light, Obsidian Dark, Mist Shield, and Reduce Transparency modes.
struct WeftArtifactBodyView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.jadeSurfacePalette) private var surfacePalette
    @Environment(\.jadeAccentMaterial) private var accentMaterial

    let asset: WeaveAsset
    let form: WeftArtifactForm
    let contentSize: CGSize
    let thumbnail: NSImage?
    var bundleThumbnails: [String: NSImage] = [:]
    let isMasked: Bool
    let isSelected: Bool
    let isHovering: Bool
    let reduceTransparency: Bool

    var frameSize: CGSize {
        let inset = WeaveWeftLayout.cardFrameInset
        return CGSize(
            width: contentSize.width + inset * 2,
            height: contentSize.height + inset * 2
        )
    }

    var isDark: Bool { colorScheme == .dark }
    var theme: WeftArtifactSurfaceTheme {
        // Golden Weft always hangs on the obsidian-gold stage.
        .obsidianGold
    }
    var warmGold: Color { theme.warmGold }
    var brightGold: Color { theme.brightGold }
    var deepGold: Color { theme.deepGold }

    var body: some View {
        let activeSpec = accentMaterial.resolvedSpec(for: colorScheme)
        Group {
            switch form {
            case let .scrollPainting(isScreenshot):
                scrollPaintingCard(isScreenshot: isScreenshot, activeSpec: activeSpec)
            case let .xuanPaperNote(isRichText):
                xuanPaperNoteCard(isRichText: isRichText, activeSpec: activeSpec)
            case let .bambooCodeSlip(languageTag):
                WeftSourceExcerptView(asset: asset, limit: 4_096, isMasked: isMasked) { preview in
                    switch preview {
                    case .media:
                        filmReelCard(extensionLabel: "TS")
                    case .source(let excerpt):
                        bambooCodeSlipCard(languageTag: languageTag, activeSpec: activeSpec, excerpt: excerpt)
                    }
                }
            case let .pigmentColorDish(normalizedHex, rgba):
                pigmentColorDishCard(normalizedHex: normalizedHex, rgba: rgba, activeSpec: activeSpec)
            case .jadeLinkPlaque:
                jadeLinkPlaqueCard(activeSpec: activeSpec)
            case let .threadBoundFolio(isDirectory):
                threadBoundFolioCard(isDirectory: isDirectory, activeSpec: activeSpec)
            case let .folioSlipcase(fileCount):
                folioSlipcaseCard(fileCount: fileCount, activeSpec: activeSpec)
            case let .sealedArchiveCasket(extensionLabel):
                sealedArchiveCasketCard(extensionLabel: extensionLabel, activeSpec: activeSpec)
            case let .filmReelFrame(extensionLabel):
                filmReelCard(extensionLabel: extensionLabel)
            case let .acousticJadeDisc(extensionLabel):
                acousticJadeDiscCard(extensionLabel: extensionLabel)
            }
        }
        // Single static shadow (constant radius & offset) so 120Hz hover and scrolling never
        // re-rasterize dynamic blur radii or allocate duplicate offscreen shadow layers across cards.
        .shadow(
            color: Color.black.opacity(isDark ? 0.48 : 0.16),
            radius: 9.5,
            x: 0,
            y: 4.5
        )
    }

    // MARK: 1. 宋画立轴（图片 / 截图）

    func scrollPaintingCard(isScreenshot: Bool, activeSpec: JadeMaterial.OpticalSpec) -> some View {
        let mountW = frameSize.width
        let mountH = frameSize.height
        let dowelOverhang: CGFloat = 6.0
        let currentTheme = theme

        return ZStack {
            // Obsidian-gold silk mounting backing (`乌金绫裱`)
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(LinearGradient(colors: currentTheme.scrollSilkColors, startPoint: .top, endPoint: .bottom))
                .overlay(alignment: .top) {
                    if !isMasked {
                        WeftJingyanBandsOverlay(theme: currentTheme, length: 11, width: 2.6)
                            .padding(.top, 5)
                    }
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .strokeBorder(
                            isSelected
                                ? LinearGradient(colors: [brightGold, warmGold], startPoint: .top, endPoint: .bottom)
                                : LinearGradient(
                                    colors: [brightGold.opacity(0.44), warmGold.opacity(0.28)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                            lineWidth: isSelected ? 2.2 : 0.85
                        )
                }
                .overlay {
                    // Inner painting canvas framed with delicate double gold hairline (`双金线包边`)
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
                                Color(red: 14.0 / 255.0, green: 14.0 / 255.0, blue: 18.0 / 255.0)
                                JadeIcon(name: .image, size: 28, style: .engraved, monochromeColor: brightGold)
                            }
                        }
                    }
                    .frame(width: max(20, mountW - 14), height: max(20, mountH - 20))
                    .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
                    .overlay {
                        ZStack {
                            RoundedRectangle(cornerRadius: 2, style: .continuous)
                                .strokeBorder(warmGold.opacity(0.66), lineWidth: 0.75)
                            RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                                .strokeBorder(warmGold.opacity(0.28), lineWidth: 0.45)
                                .padding(1.8)
                        }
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

            // Sleek turned ebony-obsidian rollers (`乌木玄金轴杆 + 阶梯鎏金轴首`)
            VStack(spacing: 0) {
                WeftSongScrollDowel(isDark: true, scale: 0.92)
                Spacer(minLength: 0)
                WeftSongScrollDowel(isDark: true, scale: 0.92)
            }
            .frame(width: mountW + dowelOverhang * 2, height: mountH + 1)
        }
        .frame(width: mountW, height: mountH)
    }

    // MARK: 2. 乌金泥金笺（文本 / 富文本）

    func xuanPaperNoteCard(isRichText: Bool, activeSpec: JadeMaterial.OpticalSpec) -> some View {
        let fold: CGFloat = 14
        let shape = WeftFoldedXuanShape(foldSize: fold, cornerRadius: 8)
        let paperColors: [Color] = [
            Color(red: 25.0 / 255.0, green: 23.0 / 255.0, blue: 27.0 / 255.0),
            Color(red: 15.0 / 255.0, green: 15.0 / 255.0, blue: 19.0 / 255.0)
        ]
        let frameCol = warmGold.opacity(0.46)
        let ruleCol = warmGold.opacity(0.15)
        let screenLineCol = warmGold.opacity(0.05)
        let inkTitle = ObsidianGoldPalette.primaryText
        let inkBody = ObsidianGoldPalette.secondaryText

        let raw = asset.readableText ?? asset.defaultDisplayTitle
        let lines = raw.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: .newlines)
        let titleLine = asset.customAlias ?? lines.first ?? asset.defaultDisplayTitle
        let bodyText = asset.customAlias != nil ? raw : lines.dropFirst().joined(separator: "\n")

        return ZStack(alignment: .bottomTrailing) {
            // Subtle stacked second Xuan sheet peeking 2pt below (`叠页泥金边`)
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color(red: 36.0 / 255.0, green: 31.0 / 255.0, blue: 24.0 / 255.0))
                .overlay {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(warmGold.opacity(0.28), lineWidth: 0.6)
                }
                .padding(.top, 2.5)
                .padding(.leading, 2.5)
                .allowsHitTesting(false)

            shape
                .fill(LinearGradient(colors: paperColors, startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay {
                    if isMasked {
                        cloudSilkMistInterior
                            .clipShape(shape)
                    } else {
                        ZStack(alignment: .topLeading) {
                            // Vertical bamboo-screen paper texture (`宣纸帘纹`)
                            if !reduceTransparency {
                                Path { p in
                                    let step: CGFloat = 16
                                    var x: CGFloat = 14
                                    while x < frameSize.width - 10 {
                                        p.move(to: CGPoint(x: x, y: 6))
                                        p.addLine(to: CGPoint(x: x, y: frameSize.height - 6))
                                        x += step
                                    }
                                }
                                .stroke(screenLineCol, lineWidth: 0.5)
                                .allowsHitTesting(false)

                                // Static antique gold-leaf flecks (`泥金洒金点`)
                                let flecks: [(CGFloat, CGFloat, CGFloat)] = [
                                    (0.14, 0.20, 2.0), (0.82, 0.16, 1.8), (0.68, 0.30, 2.3),
                                    (0.22, 0.72, 1.7), (0.86, 0.58, 2.0), (0.48, 0.84, 1.6)
                                ]
                                ForEach(0..<flecks.count, id: \.self) { idx in
                                    let fleck = flecks[idx]
                                    RoundedRectangle(cornerRadius: 0.5)
                                        .fill(brightGold.opacity(idx.isMultiple(of: 2) ? 0.28 : 0.18))
                                        .frame(width: fleck.2, height: fleck.2 * 0.75)
                                        .rotationEffect(.degrees(Double(idx * 31)))
                                        .position(x: frameSize.width * fleck.0, y: frameSize.height * fleck.1)
                                }
                            }

                            // Refined Song inner hairline frame (+ double border for Rich Text)
                            WeftFoldedXuanShape(foldSize: max(8, fold - 3), cornerRadius: 5)
                                .strokeBorder(frameCol, lineWidth: 0.75)
                                .padding(5)
                            if isRichText {
                                WeftFoldedXuanShape(foldSize: max(6, fold - 5), cornerRadius: 4)
                                    .strokeBorder(frameCol.opacity(0.45), lineWidth: 0.45)
                                    .padding(7.4)
                            }

                            // Whisper-soft horizontal rules (`金丝栏`, never fighting text)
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
                                        .fill(warmGold.opacity(0.75))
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
                            ? LinearGradient(colors: [brightGold, warmGold], startPoint: .top, endPoint: .bottom)
                            : LinearGradient(
                                colors: [brightGold.opacity(0.38), frameCol],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                        lineWidth: isSelected ? 2.2 : 0.9
                    )
                }
                .padding(.trailing, 2)
                .padding(.bottom, 2)

            // Softly curved obsidian-gold paper dog-ear curl with realistic cast shadow
            Path { p in
                p.move(to: CGPoint(x: 0, y: fold))
                p.addQuadCurve(to: CGPoint(x: 2.5, y: 2.5), control: CGPoint(x: 1.2, y: fold * 0.42))
                p.addQuadCurve(to: CGPoint(x: fold, y: 0), control: CGPoint(x: fold * 0.42, y: 1.2))
                p.closeSubpath()
            }
            .fill(
                LinearGradient(
                    colors: [
                        Color(red: 66.0 / 255.0, green: 55.0 / 255.0, blue: 38.0 / 255.0),
                        Color(red: 30.0 / 255.0, green: 26.0 / 255.0, blue: 22.0 / 255.0)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .frame(width: fold, height: fold)
            .padding(.trailing, 2)
            .padding(.bottom, 2)
            .shadow(color: .black.opacity(0.45), radius: 2.5, x: -1.2, y: -1.2)
            .allowsHitTesting(false)
        }
        .frame(width: frameSize.width, height: frameSize.height)
    }

    // MARK: 3. 玄木金简（代码 / JSON / 技术片段）

    func bambooCodeSlipCard(languageTag: String, activeSpec: JadeMaterial.OpticalSpec, excerpt: String?) -> some View {
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        let well = RoundedRectangle(cornerRadius: 5.5, style: .continuous)
        let currentTheme = theme

        return ZStack {
            WeftBambooBacking(
                reduceTransparency: reduceTransparency,
                slatCount: 5,
                showsCords: !isMasked,
                showsArchedTips: true
            )
            .environment(\.jadeSurfacePalette, .obsidianGold)

            if isMasked {
                cloudSilkMistInterior
            } else {
                HStack(alignment: .top, spacing: 6) {
                    Capsule()
                        .fill(warmGold.opacity(0.88))
                        .frame(width: 2.2)
                        .padding(.vertical, 2)

                    VStack(alignment: .leading, spacing: 3) {
                        if asset.kind == .file {
                            Text(asset.preferredDisplayTitle)
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(brightGold)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        if let excerpt, !excerpt.isEmpty {
                            Text(
                                WeftCodeSyntaxHighlighter.highlight(
                                    excerpt,
                                    languageTag: languageTag,
                                    theme: currentTheme,
                                    maxLines: 5,
                                    maxCharacters: 320
                                )
                            )
                            .font(.system(size: 9.2, weight: .medium, design: .monospaced))
                            .lineLimit(4)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5.5)
                .background(
                    well.fill(
                        WeftBambooBacking.wellColor(
                            isDark: true,
                            opaque: reduceTransparency,
                            isObsidianGold: true
                        )
                    )
                )
                .overlay(well.strokeBorder(warmGold.opacity(0.24), lineWidth: 0.65))
                .clipShape(well)
                .padding(.horizontal, 9)
                .padding(.top, 17)
                .padding(.bottom, 16)
                .overlay(alignment: .bottomTrailing) {
                    WeftBambooLanguageSeal(tag: languageTag.uppercased(), fontSize: 7.8)
                        .environment(\.jadeSurfacePalette, .obsidianGold)
                        .padding(.trailing, 10)
                        .padding(.bottom, 12)
                }
            }
        }
        .clipShape(shape)
        .overlay {
            shape.strokeBorder(
                isSelected
                    ? LinearGradient(colors: [brightGold, warmGold], startPoint: .top, endPoint: .bottom)
                    : LinearGradient(
                        colors: [brightGold.opacity(0.38), warmGold.opacity(0.46)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                lineWidth: isSelected ? 2.2 : 0.95
            )
        }
        .frame(width: frameSize.width, height: frameSize.height)
    }

    // MARK: 4. 葵口玄瓷丹青碟（色值 HEX / RGB / OKLCH）

    func pigmentColorDishCard(
        normalizedHex: String,
        rgba: WeaveRGBA,
        activeSpec: JadeMaterial.OpticalSpec
    ) -> some View {
        let currentTheme = theme
        let lotusShape = WeftLotusSaucerShape(petalCount: 8, petalDepth: 0.068)
        let saucerOuter = max(62, min(frameSize.height - 28, frameSize.width * 0.64))
        let saucerBasin = saucerOuter * 0.78
        let pigmentPool = saucerOuter * 0.64
        let pigmentColor = rgba.swiftUIColor
        let luminance = (0.2126 * Double(rgba.red) + 0.7152 * Double(rgba.green) + 0.0722 * Double(rgba.blue)) / 255.0
        let specularColor = luminance > 0.78 ? Color.black.opacity(0.18) : Color.white.opacity(0.68)
        let poolRimColor = luminance > 0.80 ? Color.black.opacity(0.24) : Color.black.opacity(0.22)

        return ZStack {
            if isMasked {
                lotusShape
                    .fill(LinearGradient(colors: currentTheme.porcelainGlazeColors, startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay {
                        cloudSilkMistInterior.clipShape(lotusShape)
                    }
                    .overlay {
                        lotusShape.strokeBorder(
                            isSelected ? brightGold : currentTheme.porcelainRimColor,
                            lineWidth: isSelected ? 2.2 : 1.0
                        )
                    }
                    .frame(width: saucerOuter + 12, height: saucerOuter + 12)
            } else {
                VStack(spacing: 5) {
                    Spacer(minLength: 10)
                    // Direct 8-petal Song mallow porcelain dish silhouette (`八瓣葵口玄瓷碟`, no outer brick box!)
                    ZStack {
                        lotusShape
                            .fill(
                                LinearGradient(
                                    colors: currentTheme.porcelainGlazeColors,
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .overlay {
                                WeftPorcelainCrackleOverlay(theme: currentTheme)
                                    .clipShape(lotusShape)
                            }
                            .overlay {
                                lotusShape.strokeBorder(
                                    isSelected
                                        ? LinearGradient(colors: [brightGold, warmGold], startPoint: .top, endPoint: .bottom)
                                        : LinearGradient(
                                            colors: [brightGold.opacity(0.68), warmGold.opacity(0.32)],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        ),
                                    lineWidth: isSelected ? 2.2 : 1.0
                                )
                            }
                            .frame(width: saucerOuter, height: saucerOuter)

                        Circle()
                            .fill(
                                LinearGradient(
                                    colors: [
                                        Color(red: 0.052, green: 0.056, blue: 0.052),
                                        Color(red: 0.145, green: 0.160, blue: 0.150)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .frame(width: saucerBasin, height: saucerBasin)

                        Circle()
                            .fill(
                                RadialGradient(
                                    colors: [pigmentColor.opacity(0.95), pigmentColor, pigmentColor.opacity(0.86)],
                                    center: UnitPoint(x: 0.36, y: 0.32),
                                    startRadius: 2,
                                    endRadius: pigmentPool * 0.62
                                )
                            )
                            .frame(width: pigmentPool, height: pigmentPool)
                            .overlay(Circle().strokeBorder(poolRimColor, lineWidth: 0.75))
                            .overlay(alignment: .topLeading) {
                                Circle()
                                    .trim(from: 0.56, to: 0.76)
                                    .stroke(specularColor, style: StrokeStyle(lineWidth: 2.0, lineCap: .round))
                                    .frame(width: pigmentPool * 0.72, height: pigmentPool * 0.72)
                                    .offset(x: pigmentPool * 0.14, y: pigmentPool * 0.14)
                            }
                    }

                    JadeAssetTitlePlaque(title: normalizedHex, size: .compact)
                    Spacer(minLength: 2)
                }
            }
        }
        .frame(width: frameSize.width, height: frameSize.height)
    }

}
