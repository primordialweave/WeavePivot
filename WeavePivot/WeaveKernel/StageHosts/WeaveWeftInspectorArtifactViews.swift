import AppKit
import SwiftUI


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

    static let imageFileExtensions: Set<String> = [
        "png", "jpg", "jpeg", "gif", "webp", "heic", "heif", "tiff", "tif", "bmp", "avif"
    ]

    let asset: WeaveAsset
    let height: CGFloat
    let thumbnail: NSImage?
    let bundleThumbnails: [String: NSImage]
    let focusedBundlePath: String?
    let isMasked: Bool
    let displayTitle: String
    let displayBody: String
    let fileFallbackIcon: JadeIconName?
    let missingSourceBadgeText: String?
    let relocateActionTitle: String?
    let onRelocate: (() -> Void)?
    let onOpenURL: ((URL) -> Void)?
    let onClearFocusedBundlePath: (() -> Void)?
    let onQuickLookBundlePath: ((String) -> Void)?

    init(
        asset: WeaveAsset,
        height: CGFloat,
        thumbnail: NSImage?,
        bundleThumbnails: [String: NSImage] = [:],
        focusedBundlePath: String? = nil,
        isMasked: Bool,
        displayTitle: String? = nil,
        displayBody: String? = nil,
        fileFallbackIcon: JadeIconName? = nil,
        missingSourceBadgeText: String? = nil,
        relocateActionTitle: String? = nil,
        onRelocate: (() -> Void)? = nil,
        onOpenURL: ((URL) -> Void)? = nil,
        onClearFocusedBundlePath: (() -> Void)? = nil,
        onQuickLookBundlePath: ((String) -> Void)? = nil
    ) {
        self.asset = asset
        self.height = height
        self.thumbnail = thumbnail
        self.bundleThumbnails = bundleThumbnails
        self.focusedBundlePath = focusedBundlePath
        self.isMasked = isMasked
        self.displayTitle = displayTitle ?? asset.preferredDisplayTitle
        self.displayBody = displayBody ?? (asset.defaultSearchableText.isEmpty ? asset.defaultDisplayTitle : asset.defaultSearchableText)
        self.fileFallbackIcon = fileFallbackIcon
        self.missingSourceBadgeText = missingSourceBadgeText
        self.relocateActionTitle = relocateActionTitle
        self.onRelocate = onRelocate
        self.onOpenURL = onOpenURL
        self.onClearFocusedBundlePath = onClearFocusedBundlePath
        self.onQuickLookBundlePath = onQuickLookBundlePath
    }

    var isDark: Bool { colorScheme == .dark }
    var reduceTransparency: Bool { systemReduceTransparency || forceOpaqueFallback }
    var warmGold: Color { Color(red: 214.0 / 255.0, green: 174.0 / 255.0, blue: 102.0 / 255.0) }
    var brightGold: Color { Color(red: 244.0 / 255.0, green: 218.0 / 255.0, blue: 158.0 / 255.0) }
    var deepGold: Color { Color(red: 138.0 / 255.0, green: 102.0 / 255.0, blue: 42.0 / 255.0) }
    var isMissingExternalFile: Bool { asset.sourceAvailability == .missingExternalFile }

    /// Resolves the canonical artifact form for the inspector card, promoting external image files
    /// that have a loaded thumbnail into Song Hanging Scrolls while keeping archives/docs intact.
    static func resolvedForm(
        for asset: WeaveAsset,
        hasThumbnail: Bool,
        isDirectoryOverride: Bool? = nil
    ) -> WeftArtifactForm {
        if asset.kind == .file,
           !asset.isMultiFileBundle,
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
            case let .folioSlipcase(fileCount):
                folioSlipcaseInspector(fileCount: fileCount)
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

    func scrollPaintingInspector(isScreenshot: Bool) -> some View {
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

    var inspectorScrollDowel: some View {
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

    func xuanPaperNoteInspector(isRichText: Bool) -> some View {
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

    func bambooCodeSlipInspector(languageTag: String, activeSpec: JadeMaterial.OpticalSpec) -> some View {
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

    func inspectorWeibianCord(color: Color, slatCount: Int) -> some View {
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

    func pigmentColorDishInspector(normalizedHex: String, rgba: WeaveRGBA) -> some View {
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

}
