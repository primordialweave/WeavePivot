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
    var warmGold: Color { Color(red: 214.0 / 255.0, green: 174.0 / 255.0, blue: 102.0 / 255.0) }
    var brightGold: Color { Color(red: 244.0 / 255.0, green: 218.0 / 255.0, blue: 158.0 / 255.0) }
    var deepGold: Color { Color(red: 138.0 / 255.0, green: 102.0 / 255.0, blue: 42.0 / 255.0) }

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
                        threadBoundFolioCard(isDirectory: false, activeSpec: activeSpec, isTransportStream: true)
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
        let silkColors: [Color] = [
            Color(red: 28.0 / 255.0, green: 25.0 / 255.0, blue: 22.0 / 255.0),
            Color(red: 17.0 / 255.0, green: 16.0 / 255.0, blue: 19.0 / 255.0)
        ]

        return ZStack {
            // Obsidian-gold silk mounting backing (`乌金绫裱`)
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(LinearGradient(colors: silkColors, startPoint: .top, endPoint: .bottom))
                .overlay {
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .strokeBorder(
                            isSelected
                                ? LinearGradient(colors: [brightGold, warmGold], startPoint: .top, endPoint: .bottom)
                                : LinearGradient(
                                    colors: [brightGold.opacity(0.42), warmGold.opacity(0.28)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                            lineWidth: isSelected ? 2.2 : 0.85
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
                                Color(red: 14.0 / 255.0, green: 14.0 / 255.0, blue: 18.0 / 255.0)
                                JadeIcon(name: .image, size: 28, style: .engraved, monochromeColor: brightGold)
                            }
                        }
                    }
                    .frame(width: max(20, mountW - 14), height: max(20, mountH - 20))
                    .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .strokeBorder(warmGold.opacity(0.62), lineWidth: 0.75)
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
                scrollDowel(width: mountW + dowelOverhang * 2)
                Spacer(minLength: 0)
                scrollDowel(width: mountW + dowelOverhang * 2)
            }
            .frame(width: mountW + dowelOverhang * 2, height: mountH + 1)
        }
        .frame(width: mountW, height: mountH)
    }

    func scrollDowel(width: CGFloat) -> some View {
        let rodColors: [Color] = [
            Color(red: 52.0 / 255.0, green: 44.0 / 255.0, blue: 34.0 / 255.0),
            Color(red: 26.0 / 255.0, green: 23.0 / 255.0, blue: 22.0 / 255.0),
            Color(red: 12.0 / 255.0, green: 11.0 / 255.0, blue: 14.0 / 255.0)
        ]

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
        .shadow(color: .black.opacity(0.38), radius: 1.5, y: 0.8)
        .allowsHitTesting(false)
    }

    // MARK: 2. 乌金泥金笺（文本 / 富文本）

    func xuanPaperNoteCard(isRichText: Bool, activeSpec: JadeMaterial.OpticalSpec) -> some View {
        let fold: CGFloat = 14
        let shape = WeftFoldedXuanShape(foldSize: fold, cornerRadius: 8)
        let paperColors: [Color] = [
            Color(red: 24.0 / 255.0, green: 22.0 / 255.0, blue: 27.0 / 255.0),
            Color(red: 15.0 / 255.0, green: 15.0 / 255.0, blue: 19.0 / 255.0)
        ]
        let frameCol = warmGold.opacity(0.46)
        let ruleCol = warmGold.opacity(0.16)
        let inkTitle = ObsidianGoldPalette.primaryText
        let inkBody = ObsidianGoldPalette.secondaryText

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
                        Color(red: 62.0 / 255.0, green: 52.0 / 255.0, blue: 36.0 / 255.0),
                        Color(red: 30.0 / 255.0, green: 26.0 / 255.0, blue: 22.0 / 255.0)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .frame(width: fold, height: fold)
            .shadow(color: .black.opacity(0.45), radius: 2.5, x: -1.2, y: -1.2)
            .allowsHitTesting(false)
        }
        .frame(width: frameSize.width, height: frameSize.height)
    }

    // MARK: 3. 玄木金简（代码 / JSON / 技术片段）

    func bambooCodeSlipCard(languageTag: String, activeSpec: JadeMaterial.OpticalSpec, excerpt: String?) -> some View {
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        let foreground = ObsidianGoldPalette.primaryText
        let well = RoundedRectangle(cornerRadius: 5.5, style: .continuous)

        return ZStack {
            // Vertical obsidian-ebony slats bound by dual gold cords (`玄木金编简牍`)
            HStack(spacing: 1.2) {
                ForEach(0..<5, id: \.self) { idx in
                    LinearGradient(
                        colors: idx.isMultiple(of: 2)
                            ? [Color(red: 28.0 / 255.0, green: 25.0 / 255.0, blue: 22.0 / 255.0), Color(red: 18.0 / 255.0, green: 17.0 / 255.0, blue: 21.0 / 255.0)]
                            : [Color(red: 24.0 / 255.0, green: 22.0 / 255.0, blue: 20.0 / 255.0), Color(red: 15.0 / 255.0, green: 15.0 / 255.0, blue: 18.0 / 255.0)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
            }
            .background(ObsidianGoldPalette.shell)
            .overlay {
                if !isMasked {
                    VStack {
                        Rectangle().fill(warmGold.opacity(0.45)).frame(height: 1.2).padding(.top, 11)
                        Spacer()
                        Rectangle().fill(warmGold.opacity(0.45)).frame(height: 1.2).padding(.bottom, 10)
                    }
                    .allowsHitTesting(false)
                }
            }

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
                            Text(excerpt)
                                .font(.system(size: 9.4, weight: .medium, design: .monospaced))
                                .lineLimit(4)
                        }
                    }
                    .foregroundStyle(foreground)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(well.fill(ObsidianGoldPalette.shell.opacity(reduceTransparency ? 1.0 : 0.88)))
                .overlay(well.strokeBorder(warmGold.opacity(0.22), lineWidth: 0.65))
                .clipShape(well)
                .padding(.horizontal, 9)
                .padding(.top, 18)
                .padding(.bottom, 17)
                .overlay(alignment: .bottomTrailing) {
                    Text(languageTag.uppercased())
                        .font(.system(size: 8.2, weight: .bold, design: .monospaced))
                        .foregroundStyle(ObsidianGoldPalette.shell)
                        .padding(.horizontal, 5.5)
                        .padding(.vertical, 1.5)
                        .background(
                            Capsule(style: .continuous)
                                .fill(LinearGradient(colors: [brightGold, warmGold], startPoint: .top, endPoint: .bottom))
                        )
                        .padding(.trailing, 10)
                        .padding(.bottom, 14)
                }
            }
        }
        .clipShape(shape)
        .overlay {
            shape.strokeBorder(
                isSelected
                    ? LinearGradient(colors: [brightGold, warmGold], startPoint: .top, endPoint: .bottom)
                    : LinearGradient(
                        colors: [brightGold.opacity(0.36), warmGold.opacity(0.45)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                lineWidth: isSelected ? 2.2 : 0.95
            )
        }
        .frame(width: frameSize.width, height: frameSize.height)
    }

    // MARK: 4. 玄金丹青颜料碟（色值 HEX / RGB / OKLCH）

    func pigmentColorDishCard(
        normalizedHex: String,
        rgba: WeaveRGBA,
        activeSpec: JadeMaterial.OpticalSpec
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)
        let plateColors: [Color] = [
            Color(red: 24.0 / 255.0, green: 23.0 / 255.0, blue: 29.0 / 255.0),
            Color(red: 14.0 / 255.0, green: 14.0 / 255.0, blue: 18.0 / 255.0)
        ]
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
                        // Delicate gold inlay frame
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(warmGold.opacity(0.22), lineWidth: 0.7)
                            .padding(5)

                        if !reduceTransparency {
                            RadialGradient(
                                colors: [pigmentColor.opacity(0.24), .clear],
                                center: UnitPoint(x: 0.5, y: 0.44),
                                startRadius: 6,
                                endRadius: 56
                            )
                            .clipShape(shape)
                        }

                        VStack(spacing: 6) {
                            Spacer(minLength: 14)
                            // Multi-ring sculpted Obsidian-Gold ceramic saucer (`乌金调色碟`)
                            ZStack {
                                Circle()
                                    .fill(
                                        LinearGradient(
                                            colors: [
                                                Color(red: 46.0 / 255.0, green: 40.0 / 255.0, blue: 32.0 / 255.0),
                                                Color(red: 20.0 / 255.0, green: 19.0 / 255.0, blue: 24.0 / 255.0)
                                            ],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                    )
                                    .frame(width: saucerOuter, height: saucerOuter)
                                    .overlay(Circle().strokeBorder(warmGold.opacity(0.50), lineWidth: 0.9))
                                    .shadow(color: .black.opacity(0.48), radius: 4, y: 2)

                                Circle()
                                    .fill(
                                        LinearGradient(
                                            colors: [
                                                Color(red: 12.0 / 255.0, green: 12.0 / 255.0, blue: 15.0 / 255.0),
                                                Color(red: 28.0 / 255.0, green: 26.0 / 255.0, blue: 32.0 / 255.0)
                                            ],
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
                                    .overlay(Circle().strokeBorder(Color.black.opacity(0.25), lineWidth: 0.7))
                                    .overlay(alignment: .topLeading) {
                                        Circle()
                                            .trim(from: 0.56, to: 0.76)
                                            .stroke(Color.white.opacity(0.62), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                                            .frame(width: pigmentPool * 0.72, height: pigmentPool * 0.72)
                                            .offset(x: pigmentPool * 0.14, y: pigmentPool * 0.14)
                                    }
                            }

                            JadeAssetTitlePlaque(title: normalizedHex, size: .compact)
                            Spacer(minLength: 4)
                        }
                        .padding(.horizontal, 8)
                    }
                }
            }
            .overlay {
                shape.strokeBorder(
                    isSelected
                        ? LinearGradient(colors: [brightGold, warmGold], startPoint: .top, endPoint: .bottom)
                        : LinearGradient(
                            colors: [brightGold.opacity(0.36), warmGold.opacity(0.20)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                    lineWidth: isSelected ? 2.2 : 1.0
                )
            }
            .frame(width: frameSize.width, height: frameSize.height)
    }

}
