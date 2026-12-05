import AppKit
import SwiftUI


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
                bambooCodeSlipCard(languageTag: languageTag, activeSpec: activeSpec)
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
        .shadow(
            color: Color.black.opacity(isDark ? (isHovering ? 0.56 : 0.44) : (isHovering ? 0.22 : 0.14)),
            radius: isHovering ? 12 : 8.5,
            x: 0,
            y: isHovering ? 6 : 4
        )
    }

    // MARK: 1. 宋画立轴（图片 / 截图）

    func scrollPaintingCard(isScreenshot: Bool, activeSpec: JadeMaterial.OpticalSpec) -> some View {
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

    func scrollDowel(width: CGFloat) -> some View {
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

    func xuanPaperNoteCard(isRichText: Bool, activeSpec: JadeMaterial.OpticalSpec) -> some View {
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

    func bambooCodeSlipCard(languageTag: String, activeSpec: JadeMaterial.OpticalSpec) -> some View {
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

    func weibianCord(color: Color) -> some View {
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

    func pigmentColorDishCard(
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

}
