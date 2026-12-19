import AppKit
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif
#if canImport(WeaveKernelCore)
import WeaveKernelCore
#endif
#if canImport(WeaveDesignSystem)
import WeaveDesignSystem
#endif


// MARK: - Inspector & Sheet Full-Width Eight-Artifact Preview Card (`织台 / 剪贴板右侧八雅预览笺`)

/// Fluid full-width version of the eight Song-atelier traditional artifact forms tailored for
/// Weave Desk (`织台`) and Clipboard (`剪贴板`) right-hand inspector panels and expanded preview sheets.
/// Preserves full scrollable/selectable text, `.scaledToFit()` full-image visibility, missing-file
/// relocation, optional clickable URL launch, Mist Shield silhouette masking, and Reduce Transparency.
public struct JadeInspectorArtifactPreviewCard: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.jadeSurfacePalette) private var surfacePalette
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var systemReduceTransparency
    @Environment(\.jadeForceOpaqueFallback) private var forceOpaqueFallback
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @State var hoveredSlipcaseSlotPosition: Int?

    public static let imageFileExtensions: Set<String> = [
        "png", "jpg", "jpeg", "gif", "webp", "heic", "heif", "tiff", "tif", "bmp", "avif"
    ]

    public let asset: WeaveAsset
    public let height: CGFloat
    public let thumbnail: NSImage?
    public let bundleThumbnails: [String: NSImage]
    public let focusedBundlePath: String?
    public let isMasked: Bool
    public let displayTitle: String
    public let displayBody: String
    public let fileFallbackIcon: JadeIconName?
    public let missingSourceBadgeText: String?
    public let relocateActionTitle: String?
    public let onRelocate: (() -> Void)?
    public let onOpenURL: ((URL) -> Void)?
    public let onClearFocusedBundlePath: (() -> Void)?
    public let onQuickLookBundlePath: ((String) -> Void)?

    public init(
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
        self.displayBody = displayBody ?? (asset.previewBodyText.isEmpty ? asset.defaultDisplayTitle : asset.previewBodyText)
        self.fileFallbackIcon = fileFallbackIcon
        self.missingSourceBadgeText = missingSourceBadgeText
        self.relocateActionTitle = relocateActionTitle
        self.onRelocate = onRelocate
        self.onOpenURL = onOpenURL
        self.onClearFocusedBundlePath = onClearFocusedBundlePath
        self.onQuickLookBundlePath = onQuickLookBundlePath
    }

    var isDark: Bool { colorScheme == .dark }
    var theme: WeftArtifactSurfaceTheme {
        WeftArtifactSurfaceTheme(colorScheme: colorScheme, surfacePalette: surfacePalette)
    }
    var reduceTransparency: Bool { systemReduceTransparency || forceOpaqueFallback }
    var warmGold: Color { theme.warmGold }
    var brightGold: Color { theme.brightGold }
    var deepGold: Color { theme.deepGold }
    var isMissingExternalFile: Bool { asset.sourceAvailability == .missingExternalFile }
    var hasPreviewMetadata: Bool {
        JadeAssetPreviewMetadataHeader.hasVisibleMetadata(alias: asset.customAlias, tags: asset.tags)
    }

    /// Resolves the canonical artifact form for the inspector card, promoting external image files
    /// that have a loaded thumbnail into Song Hanging Scrolls while keeping archives/docs intact.
    public static func resolvedForm(
        for asset: WeaveAsset,
        hasThumbnail: Bool,
        isDirectoryOverride: Bool? = nil
    ) -> WeftArtifactForm {
        if asset.kind == .file,
           !asset.isMultiFileBundle,
           asset.sourceAvailability != .missingExternalFile,
           hasThumbnail {
            let ext = WeftArtifactClassifier.resolvedFileExtension(for: asset)
            if imageFileExtensions.contains(ext) {
                return .scrollPainting(isScreenshot: WeftArtifactClassifier.isLikelyScreenshot(asset))
            }
        }
        return WeftArtifactClassifier.classify(asset, isDirectoryOverride: isDirectoryOverride)
    }

    public var body: some View {
        let activeSpec = accentMaterial.resolvedSpec(for: colorScheme)
        let form = Self.resolvedForm(for: asset, hasThumbnail: thumbnail != nil)

        Group {
            switch form {
            case let .scrollPainting(isScreenshot):
                scrollPaintingInspector(isScreenshot: isScreenshot)
            case let .xuanPaperNote(isRichText):
                xuanPaperNoteInspector(isRichText: isRichText)
            case let .bambooCodeSlip(languageTag):
                WeftSourceExcerptView(asset: asset, limit: 16_384, isMasked: isMasked) { preview in
                    switch preview {
                    case .media:
                        filmReelInspector(extensionLabel: "TS")
                    case .source(let excerpt):
                        bambooCodeSlipInspector(languageTag: languageTag, activeSpec: activeSpec, excerpt: excerpt)
                    }
                }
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
            case let .filmReelFrame(extensionLabel):
                filmReelInspector(extensionLabel: extensionLabel)
            case let .acousticJadeDisc(extensionLabel):
                acousticJadeDiscInspector(extensionLabel: extensionLabel)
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

    // MARK: 1. 宋画立轴 / 手卷（图片 / 截图）

    func scrollPaintingInspector(isScreenshot: Bool) -> some View {
        let currentTheme = theme
        let silkColors = currentTheme.scrollSilkColors
        let mattingColor = currentTheme.isObsidianGold
            ? Color(red: 0.058, green: 0.056, blue: 0.052)
            : (isDark ? Color(red: 0.068, green: 0.118, blue: 0.108) : Color(red: 0.945, green: 0.935, blue: 0.905))
        let sealSize = min(22, max(16, (height - 34) * 0.165))
        let isHandscroll: Bool = {
            guard !isMasked, let thumbnail, thumbnail.size.height > 1 else { return false }
            return (thumbnail.size.width / thumbnail.size.height) > 1.48
        }()

        return JadeArtifactDisplayStage(
            cornerRadius: 12,
            contentPadding: EdgeInsets(top: 10, leading: 10, bottom: 10, trailing: 10)
        ) {
            if isHandscroll {
                // Wide landscape Song handscroll (`宋画手卷`) with left/right vertical carved dowels
                ZStack {
                    RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                        .fill(LinearGradient(colors: silkColors, startPoint: .leading, endPoint: .trailing))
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
                                if let thumbnail {
                                    Image(nsImage: thumbnail)
                                        .resizable()
                                        .interpolation(.high)
                                        .scaledToFit()
                                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                                        .accessibilityLabel(displayTitle)
                                }
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 2.0, style: .continuous))
                            .overlay {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 2.0, style: .continuous)
                                        .strokeBorder(warmGold.opacity(isDark ? 0.65 : 0.56), lineWidth: 0.75)
                                    RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                                        .strokeBorder(warmGold.opacity(isDark ? 0.28 : 0.24), lineWidth: 0.45)
                                        .padding(2.0)
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                        }
                        .overlay(alignment: .bottomTrailing) {
                            if isScreenshot {
                                WeftAncientZhiSealView(size: sealSize)
                                    .padding(.trailing, 17)
                                    .padding(.bottom, 12)
                            }
                        }
                        .padding(.horizontal, 3)
                        .padding(.vertical, 4)

                    HStack(spacing: 0) {
                        WeftSongHandscrollDowel(theme: currentTheme, scale: 0.96)
                        Spacer(minLength: 0)
                        WeftSongHandscrollDowel(theme: currentTheme, scale: 0.96)
                    }
                }
                .shadow(color: .black.opacity(isDark ? 0.40 : 0.14), radius: 5, y: 2.5)
            } else {
                // Classic vertical Song hanging scroll (`宋画立轴`) with twin Jingyan ribbons (`惊燕带`)
                ZStack {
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
                        .overlay(alignment: .top) {
                            if !isMasked {
                                WeftJingyanBandsOverlay(theme: currentTheme, length: 12, width: 3.0)
                                    .padding(.top, 5)
                            }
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
                                    JadeIcon(name: .image, size: 32, style: .relief)
                                }
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 2.2, style: .continuous))
                            .overlay {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 2.2, style: .continuous)
                                        .strokeBorder(warmGold.opacity(isDark ? 0.64 : 0.54), lineWidth: 0.75)
                                    RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                                        .strokeBorder(warmGold.opacity(isDark ? 0.28 : 0.24), lineWidth: 0.45)
                                        .padding(2.0)
                                }
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 12)
                        }
                        .overlay(alignment: .bottomTrailing) {
                            if isScreenshot && !isMasked {
                                WeftAncientZhiSealView(size: sealSize)
                                    .padding(.trailing, 14)
                                    .padding(.bottom, 16)
                            }
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)

                    VStack(spacing: 0) {
                        WeftSongScrollDowel(isDark: isDark, scale: 0.96)
                        Spacer(minLength: 0)
                        WeftSongScrollDowel(isDark: isDark, scale: 0.96)
                    }
                }
                .shadow(color: .black.opacity(isDark ? 0.40 : 0.14), radius: 5, y: 2.5)
            }
        }
    }

    // MARK: 2. 宋版宣纸花笺 / 磁青泥金笺（文本 / 富文本）

    func xuanPaperNoteInspector(isRichText: Bool) -> some View {
        let currentTheme = theme
        let fold: CGFloat = 16
        let shape = WeftFoldedXuanShape(foldSize: fold, cornerRadius: 9)
        let paperColors: [Color] = currentTheme.isObsidianGold
            ? [Color(red: 0.115, green: 0.106, blue: 0.098), Color(red: 0.072, green: 0.068, blue: 0.065)]
            : (isDark
                ? [Color(red: 0.088, green: 0.155, blue: 0.158), Color(red: 0.056, green: 0.105, blue: 0.112)]
                : [Color(red: 0.996, green: 0.986, blue: 0.958), Color(red: 0.962, green: 0.944, blue: 0.902)])
        let underSheetColor: Color = currentTheme.isObsidianGold
            ? Color(red: 0.16, green: 0.145, blue: 0.115)
            : (isDark ? Color(red: 0.045, green: 0.085, blue: 0.090) : Color(red: 0.905, green: 0.885, blue: 0.835))
        let frameCol = isDark ? warmGold.opacity(0.45) : Color(red: 0.24, green: 0.44, blue: 0.38).opacity(0.32)
        let ruleCol = isDark ? warmGold.opacity(0.14) : Color(red: 0.24, green: 0.44, blue: 0.38).opacity(0.11)
        let screenLineCol = isDark ? warmGold.opacity(0.045) : Color(red: 0.32, green: 0.44, blue: 0.38).opacity(0.05)
        let inkBody = currentTheme.isObsidianGold
            ? Color(red: 0.94, green: 0.90, blue: 0.82)
            : (isDark ? Color(red: 0.92, green: 0.95, blue: 0.91) : Color(red: 0.13, green: 0.23, blue: 0.20))
        let ruleCount = height > 200 ? 6 : 4

        return ZStack(alignment: .bottomTrailing) {
            // Subtle stacked second Xuan sheet peeking 2pt below (`叠页宣纸边`)
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(underSheetColor)
                .overlay {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(frameCol.opacity(0.45), lineWidth: 0.65)
                }
                .padding(.top, 3)
                .padding(.leading, 3)
                .allowsHitTesting(false)

            shape
                .fill(LinearGradient(colors: paperColors, startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay {
                    if isMasked {
                        cloudSilkMistInterior
                            .clipShape(shape)
                    } else {
                        ZStack(alignment: .topLeading) {
                            // Vertical bamboo-screen Xuan paper laid lines (`宣纸帘纹`)
                            if !reduceTransparency {
                                GeometryReader { geo in
                                    Path { p in
                                        let step: CGFloat = 18
                                        var x: CGFloat = 16
                                        while x < geo.size.width - 10 {
                                            p.move(to: CGPoint(x: x, y: 6))
                                            p.addLine(to: CGPoint(x: x, y: geo.size.height - 6))
                                            x += step
                                        }
                                    }
                                    .stroke(screenLineCol, lineWidth: 0.5)
                                }
                                .allowsHitTesting(false)
                            }

                            // Static antique gold-leaf flecks on dark Xuan (`磁青泥金洒金`)
                            if isDark && !reduceTransparency {
                                GeometryReader { geo in
                                    let flecks: [(CGFloat, CGFloat, CGFloat)] = [
                                        (0.14, 0.18, 2.2), (0.82, 0.15, 1.8), (0.66, 0.28, 2.6),
                                        (0.24, 0.68, 1.9), (0.86, 0.56, 2.2), (0.48, 0.82, 1.6),
                                        (0.74, 0.78, 2.0)
                                    ]
                                    ForEach(0..<flecks.count, id: \.self) { idx in
                                        let fleck = flecks[idx]
                                        RoundedRectangle(cornerRadius: 0.6)
                                            .fill(brightGold.opacity(idx.isMultiple(of: 2) ? 0.24 : 0.16))
                                            .frame(width: fleck.2, height: fleck.2 * 0.75)
                                            .rotationEffect(.degrees(Double(idx * 29)))
                                            .position(x: geo.size.width * fleck.0, y: geo.size.height * fleck.1)
                                    }
                                }
                                .allowsHitTesting(false)
                            }

                            WeftFoldedXuanShape(foldSize: max(9, fold - 3), cornerRadius: 6)
                                .strokeBorder(frameCol, lineWidth: 0.75)
                                .padding(5.5)

                            if isRichText {
                                // Song woodblock double border (`宋版四周双边`)
                                WeftFoldedXuanShape(foldSize: max(7, fold - 5), cornerRadius: 4.5)
                                    .strokeBorder(frameCol.opacity(0.45), lineWidth: 0.5)
                                    .padding(8.2)
                            }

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
                                VStack(alignment: .leading, spacing: 8) {
                                    if !isMasked && hasPreviewMetadata {
                                        JadeAssetPreviewMetadataHeader(
                                            alias: asset.customAlias,
                                            tags: asset.tags,
                                            compact: false,
                                            showsDivider: true
                                        )
                                    }
                                    Text(displayBody)
                                        .font(JadeTypography.body)
                                        .foregroundStyle(inkBody)
                                        .textSelection(.enabled)
                                        .lineSpacing(4)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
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
                .padding(.trailing, 2)
                .padding(.bottom, 2)

            // Softly curved Xuan paper dog-ear curl with realistic cast shadow
            Path { p in
                p.move(to: CGPoint(x: 0, y: fold))
                p.addQuadCurve(to: CGPoint(x: 2.8, y: 2.8), control: CGPoint(x: 1.3, y: fold * 0.42))
                p.addQuadCurve(to: CGPoint(x: fold, y: 0), control: CGPoint(x: fold * 0.42, y: 1.3))
                p.closeSubpath()
            }
            .fill(
                LinearGradient(
                    colors: currentTheme.isObsidianGold
                        ? [Color(red: 0.25, green: 0.21, blue: 0.15), Color(red: 0.12, green: 0.105, blue: 0.088)]
                        : (isDark
                            ? [Color(red: 0.20, green: 0.30, blue: 0.28), Color(red: 0.10, green: 0.17, blue: 0.17)]
                            : [Color(red: 0.88, green: 0.85, blue: 0.77), Color(red: 0.98, green: 0.96, blue: 0.91)]),
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .frame(width: fold, height: fold)
            .padding(.trailing, 2)
            .padding(.bottom, 2)
            .shadow(color: .black.opacity(isDark ? 0.42 : 0.16), radius: 2.5, x: -1.2, y: -1.2)
            .allowsHitTesting(false)
        }
    }

    // MARK: 3. 立体青竹简牍（代码 / JSON / 技术片段）

    func bambooCodeSlipInspector(languageTag: String, activeSpec: JadeMaterial.OpticalSpec, excerpt: String?) -> some View {
        let currentTheme = theme
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        let well = RoundedRectangle(cornerRadius: 6.5, style: .continuous)
        let cordGold = WeftBambooBacking.cordColor(isDark: isDark, isObsidianGold: currentTheme.isObsidianGold)
        let codeSource = asset.kind == .file ? (excerpt ?? "") : displayBody

        return ZStack {
            WeftBambooBacking(
                reduceTransparency: reduceTransparency,
                slatCount: height > 200 ? 9 : 7,
                showsCords: !isMasked,
                showsArchedTips: true
            )

            if isMasked {
                cloudSilkMistInterior
            } else if isMissingExternalFile, let missingSourceBadgeText {
                VStack(spacing: 8) {
                    StatusBadge(kind: .missingSource, text: missingSourceBadgeText)
                    if let relocateActionTitle, let onRelocate {
                        JadePill(relocateActionTitle, icon: .locateFile, emphasis: .prominent, height: 32, action: onRelocate)
                    }
                }
            } else {
                HStack(alignment: .top, spacing: 7) {
                    Capsule()
                        .fill(
                            currentTheme.isObsidianGold
                                ? warmGold.opacity(0.88)
                                : activeSpec.body.opacity(isDark ? 0.88 : 0.78)
                        )
                        .frame(width: 2.4)
                        .padding(.vertical, 6)

                    ScrollView {
                        VStack(alignment: .leading, spacing: 6) {
                            if !isMasked && hasPreviewMetadata {
                                JadeAssetPreviewMetadataHeader(
                                    alias: asset.customAlias,
                                    tags: asset.tags,
                                    compact: true,
                                    showsDivider: true
                                )
                            }
                            if asset.kind == .file && JadeAssetPreviewMetadataHeader.trimmedAlias(asset.customAlias) == nil {
                                Text(displayTitle)
                                    .font(JadeTypography.caption)
                                    .fontWeight(.semibold)
                                    .foregroundStyle(currentTheme.isObsidianGold ? brightGold : JadePalette.ink)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            if !codeSource.isEmpty {
                                Text(
                                    WeftCodeSyntaxHighlighter.highlight(
                                        codeSource,
                                        languageTag: languageTag,
                                        theme: currentTheme,
                                        maxLines: height > 200 ? 22 : 12,
                                        maxCharacters: 1_800
                                    )
                                )
                                .font(JadeTypography.code)
                                .textSelection(.enabled)
                                .lineSpacing(3.5)
                            }
                        }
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
                    well.fill(
                        WeftBambooBacking.wellColor(
                            isDark: isDark,
                            opaque: reduceTransparency,
                            isObsidianGold: currentTheme.isObsidianGold
                        )
                    )
                )
                .overlay {
                    well.strokeBorder(cordGold.opacity(isDark ? 0.24 : 0.28), lineWidth: 0.65)
                }
                .clipShape(well)
                .padding(.horizontal, 10)
                .padding(.vertical, 17)
                .overlay(alignment: .bottomTrailing) {
                    WeftBambooLanguageSeal(tag: languageTag.uppercased(), fontSize: 8.6)
                        .padding(.trailing, 13)
                        .padding(.bottom, 13)
                }
            }
        }
        .clipShape(shape)
        .overlay {
            shape.strokeBorder(
                LinearGradient(
                    colors: [
                        currentTheme.isObsidianGold ? brightGold.opacity(0.36) : (isDark ? Color.white.opacity(0.22) : Color.white.opacity(0.92)),
                        cordGold.opacity(0.55)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                ),
                lineWidth: 0.95
            )
        }
    }

    // MARK: 4. 葵口宋瓷丹青碟（色值 HEX / RGB / OKLCH）

    func pigmentColorDishInspector(normalizedHex: String, rgba: WeaveRGBA) -> some View {
        let currentTheme = theme
        let lotusShape = WeftLotusSaucerShape(petalCount: 8, petalDepth: 0.068)
        let saucerOuter = min(height * 0.60, 118)
        let saucerBasin = saucerOuter * 0.78
        let pigmentPool = saucerOuter * 0.64
        let pigmentColor = rgba.swiftUIColor
        let luminance = (0.2126 * Double(rgba.red) + 0.7152 * Double(rgba.green) + 0.0722 * Double(rgba.blue)) / 255.0
        let specularColor = luminance > 0.78 ? Color.black.opacity(0.18) : Color.white.opacity(0.68)
        let poolRimColor = luminance > 0.80 ? Color.black.opacity(0.24) : Color.black.opacity(0.16)
        let rawTrimmed = displayBody.trimmingCharacters(in: .whitespacesAndNewlines)
        let showsSecondaryRaw = !rawTrimmed.isEmpty && rawTrimmed.caseInsensitiveCompare(normalizedHex) != .orderedSame

        return JadeArtifactDisplayStage(
            cornerRadius: 12,
            contentPadding: EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12)
        ) {
            if isMasked {
                lotusShape
                    .fill(LinearGradient(colors: currentTheme.porcelainGlazeColors, startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay {
                        cloudSilkMistInterior.clipShape(lotusShape)
                    }
                    .overlay {
                        lotusShape.strokeBorder(currentTheme.porcelainRimColor, lineWidth: 1.0)
                    }
                    .frame(width: saucerOuter * 1.08, height: saucerOuter * 1.08)
                    .shadow(color: .black.opacity(isDark ? 0.44 : 0.16), radius: 6, y: 3)
            } else {
                ZStack {
                    if !reduceTransparency {
                        RadialGradient(
                            colors: [pigmentColor.opacity(isDark ? 0.24 : 0.16), .clear],
                            center: UnitPoint(x: 0.5, y: 0.40),
                            startRadius: 6,
                            endRadius: height * 0.54
                        )
                        .allowsHitTesting(false)
                    }

                    VStack(spacing: 7) {
                        Spacer(minLength: 2)
                        ZStack {
                            // Outer 8-petal Song mallow celadon porcelain dish (`八瓣葵口宋瓷碟`)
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
                                    lotusShape.strokeBorder(currentTheme.porcelainRimColor, lineWidth: 1.0)
                                }
                                .frame(width: saucerOuter, height: saucerOuter)
                                .shadow(color: .black.opacity(isDark ? 0.48 : 0.18), radius: 6.5, y: 3.0)

                            // Recessed inner glazed basin (`瓷碟凹池`)
                            Circle()
                                .fill(
                                    LinearGradient(
                                        colors: currentTheme.isObsidianGold
                                            ? [Color(red: 0.055, green: 0.060, blue: 0.056), Color(red: 0.15, green: 0.165, blue: 0.155)]
                                            : (isDark
                                                ? [Color(red: 0.068, green: 0.125, blue: 0.115), Color(red: 0.16, green: 0.255, blue: 0.228)]
                                                : [Color(red: 0.78, green: 0.87, blue: 0.835), Color(red: 0.96, green: 0.985, blue: 0.975)]),
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                .frame(width: saucerBasin, height: saucerBasin)

                            // Liquid mineral pigment pool (`丹青颜料液面`)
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
                                        .stroke(specularColor, style: StrokeStyle(lineWidth: 2.3, lineCap: .round))
                                        .frame(width: pigmentPool * 0.72, height: pigmentPool * 0.72)
                                        .offset(x: pigmentPool * 0.14, y: pigmentPool * 0.14)
                                }
                        }

                        VStack(spacing: 2.5) {
                            JadeAssetTitlePlaque(title: normalizedHex, size: .compact, maxWidth: 220)
                                .textSelection(.enabled)

                            if showsSecondaryRaw {
                                Text(rawTrimmed)
                                    .font(JadeTypography.micro.monospaced())
                                    .foregroundStyle(JadePalette.muted)
                                    .textSelection(.enabled)
                                    .lineLimit(1)
                            }
                        }
                        Spacer(minLength: 2)
                    }
                }
            }
        }
    }

}


public enum WeftSongScrollPalette {
    public static let warmGold = Color(red: 214.0 / 255.0, green: 174.0 / 255.0, blue: 102.0 / 255.0)
    public static let brightGold = Color(red: 244.0 / 255.0, green: 218.0 / 255.0, blue: 158.0 / 255.0)
    public static let deepGold = Color(red: 138.0 / 255.0, green: 102.0 / 255.0, blue: 42.0 / 255.0)

    public static func silk(isDark: Bool) -> [Color] {
        isDark
            ? [Color(red: 0.13, green: 0.21, blue: 0.18), Color(red: 0.085, green: 0.145, blue: 0.128)]
            : [Color(red: 0.975, green: 0.962, blue: 0.928), Color(red: 0.925, green: 0.908, blue: 0.865)]
    }
}

public struct WeftSongScrollDowel: View {
    @Environment(\.jadeSurfacePalette) private var surfacePalette

    public let isDark: Bool
    public var scale: CGFloat = 1

    public init(isDark: Bool, scale: CGFloat = 1) {
        self.isDark = isDark
        self.scale = scale
    }

    public var body: some View {
        let isObsidianGold = surfacePalette == .obsidianGold
        let rodColors: [Color] = isObsidianGold
            ? [Color(red: 0.24, green: 0.21, blue: 0.17), Color(red: 0.12, green: 0.105, blue: 0.088), Color(red: 0.055, green: 0.048, blue: 0.040)]
            : (isDark
                ? [Color(red: 0.28, green: 0.36, blue: 0.33), Color(red: 0.13, green: 0.20, blue: 0.18), Color(red: 0.06, green: 0.10, blue: 0.09)]
                : [Color(red: 0.42, green: 0.33, blue: 0.27), Color(red: 0.26, green: 0.19, blue: 0.15), Color(red: 0.14, green: 0.10, blue: 0.08)])

        HStack(spacing: 0) {
            finial
            collar
            Rectangle()
                .fill(LinearGradient(colors: rodColors, startPoint: .top, endPoint: .bottom))
                .frame(maxWidth: .infinity)
                .frame(height: 4.8 * scale)
            collar
            finial
        }
        .frame(height: 6.4 * scale)
        .shadow(color: .black.opacity(0.26), radius: 1.5 * scale, y: 0.8 * scale)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var finial: some View {
        Capsule()
            .fill(LinearGradient(
                colors: [WeftSongScrollPalette.brightGold, WeftSongScrollPalette.warmGold, WeftSongScrollPalette.deepGold],
                startPoint: .top,
                endPoint: .bottom
            ))
            .frame(width: 6 * scale, height: 6.4 * scale)
    }

    private var collar: some View {
        Rectangle()
            .fill(LinearGradient(
                colors: [WeftSongScrollPalette.brightGold, WeftSongScrollPalette.deepGold],
                startPoint: .top,
                endPoint: .bottom
            ))
            .frame(width: 1.6 * scale, height: 5.4 * scale)
    }
}
