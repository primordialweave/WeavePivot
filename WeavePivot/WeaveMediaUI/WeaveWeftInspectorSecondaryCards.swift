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


extension JadeInspectorArtifactPreviewCard {
    // MARK: 5. 温润云首青玉牌 / 玄金牌（链接 / 网页）

    func jadeLinkPlaqueInspector() -> some View {
        let currentTheme = theme
        let shape = WeftNotchedPlaqueShape()
        let plaqueColors: [Color] = currentTheme.isObsidianGold
            ? [Color(red: 0.115, green: 0.106, blue: 0.125), Color(red: 0.068, green: 0.065, blue: 0.082)]
            : (isDark
                ? [Color(red: 0.085, green: 0.215, blue: 0.265), Color(red: 0.048, green: 0.135, blue: 0.180)]
                : [Color(red: 0.918, green: 0.968, blue: 0.985), Color(red: 0.815, green: 0.918, blue: 0.955)])
        let rimColor = currentTheme.isObsidianGold
            ? warmGold.opacity(0.58)
            : (isDark
                ? Color(red: 0.48, green: 0.78, blue: 0.88).opacity(0.58)
                : Color(red: 0.22, green: 0.56, blue: 0.70).opacity(0.42))
        let cordColor = isDark ? brightGold.opacity(0.72) : Color(red: 0.74, green: 0.56, blue: 0.24).opacity(0.72)

        let raw = (asset.readableText ?? displayBody).trimmingCharacters(in: .whitespacesAndNewlines)
        let parsedURL = AssetContextDetector.allowedExternalWebURL(from: raw)
        let domain = parsedURL?.host ?? displayTitle

        return JadeArtifactDisplayStage {
            GeometryReader { geo in
                let plaqueWidth = min(max(168, geo.size.width - 14), 240)
                let plaqueHeight = max(86, geo.size.height - 4)

                ZStack(alignment: .top) {
                    // Delicate top silk cord threading into the crown eyelet (`玉牌丝绦`)
                    if !isMasked {
                        Capsule(style: .continuous)
                            .fill(cordColor)
                            .frame(width: 2.0, height: 10.0)
                            .offset(y: -1.5)
                            .allowsHitTesting(false)
                    }

                    shape
                        .fill(LinearGradient(colors: plaqueColors, startPoint: .top, endPoint: .bottom))
                        .overlay {
                            if isMasked {
                                cloudSilkMistInterior
                                    .clipShape(shape)
                            } else {
                                ZStack(alignment: .top) {
                                    // Off-center jade subsurface radiance (`温润玉光`)
                                    if !reduceTransparency {
                                        RadialGradient(
                                            colors: [
                                                currentTheme.isObsidianGold
                                                    ? brightGold.opacity(0.14)
                                                    : Color.white.opacity(isDark ? 0.14 : 0.72),
                                                .clear
                                            ],
                                            center: UnitPoint(x: 0.34, y: 0.20),
                                            startRadius: 3,
                                            endRadius: 96
                                        )
                                        .clipShape(shape)
                                    }

                                    // Double-incised jade relief border (`减地起阳双勾线`)
                                    WeftNotchedPlaqueShape(insetAmount: 3.6)
                                        .strokeBorder(rimColor.opacity(0.62), lineWidth: 0.85)
                                    WeftNotchedPlaqueShape(insetAmount: 6.2)
                                        .strokeBorder(rimColor.opacity(0.28), lineWidth: 0.5)

                                    // Native crown perforation eyelet (`玉穿孔`)
                                    Circle()
                                        .fill(isDark ? Color(red: 0.04, green: 0.09, blue: 0.12) : Color.white.opacity(0.96))
                                        .overlay(Circle().strokeBorder(cordColor, lineWidth: 0.95))
                                        .frame(width: 6.0, height: 6.0)
                                        .padding(.top, 7.5)

                                    VStack(spacing: 6) {
                                        Spacer(minLength: 16)
                                        if let parsedURL, AssetContextDetector.isAllowedExternalWebURL(parsedURL), let onOpenURL {
                                            Button {
                                                guard AssetContextDetector.isAllowedExternalWebURL(parsedURL) else { return }
                                                onOpenURL(parsedURL)
                                            } label: {
                                                HStack(spacing: 5) {
                                                    JadeAssetTitlePlaque(title: domain, size: .compact, maxWidth: plaqueWidth - 46)
                                                    JadeIcon(name: .openExternal, size: 13.5, style: .relief, material: .blueWater)
                                                        .accessibilityHidden(true)
                                                }
                                                .frame(minHeight: 26)
                                                .contentShape(Rectangle())
                                            }
                                            .buttonStyle(JadePressableStyle(scale: 0.97))
                                            .jadeCursor(.pointer)
                                        } else {
                                            JadeAssetTitlePlaque(title: domain, size: .compact, maxWidth: plaqueWidth - 28)
                                        }

                                        ScrollView {
                                            Text(raw)
                                                .font(JadeTypography.code)
                                                .foregroundStyle(
                                                    currentTheme.isObsidianGold
                                                        ? Color(red: 0.86, green: 0.82, blue: 0.72)
                                                        : (isDark
                                                            ? Color(red: 0.72, green: 0.88, blue: 0.93)
                                                            : Color(red: 0.18, green: 0.42, blue: 0.54))
                                                )
                                                .textSelection(.enabled)
                                                .multilineTextAlignment(.center)
                                                .frame(maxWidth: .infinity)
                                        }
                                        .scrollIndicators(.hidden)
                                        .frame(maxHeight: max(30, plaqueHeight - 78))

                                        // Delicate bottom Ruyi cloud flourish (`如意云纹`)
                                        HStack(spacing: 3.5) {
                                            Circle().fill(rimColor.opacity(0.65)).frame(width: 2.5, height: 2.5)
                                            Path { p in
                                                p.move(to: CGPoint(x: 0, y: 3.5))
                                                p.addQuadCurve(to: CGPoint(x: 9, y: 0.5), control: CGPoint(x: 4.5, y: 5.0))
                                                p.addQuadCurve(to: CGPoint(x: 18, y: 3.5), control: CGPoint(x: 13.5, y: 5.0))
                                            }
                                            .stroke(rimColor.opacity(0.88), style: StrokeStyle(lineWidth: 0.95, lineCap: .round))
                                            .frame(width: 18, height: 4.5)
                                            Circle().fill(rimColor.opacity(0.65)).frame(width: 2.5, height: 2.5)
                                        }
                                        .padding(.bottom, 7)
                                    }
                                    .padding(.horizontal, 12)
                                }
                            }
                        }
                        .overlay {
                            shape.strokeBorder(
                                LinearGradient(
                                    colors: [
                                        currentTheme.isObsidianGold
                                            ? brightGold.opacity(0.55)
                                            : (isDark ? Color(red: 0.65, green: 0.90, blue: 0.98).opacity(0.65) : Color.white.opacity(0.95)),
                                        rimColor
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: 1.0
                            )
                        }
                        .frame(width: plaqueWidth, height: plaqueHeight)
                        .shadow(color: .black.opacity(isDark ? 0.36 : 0.12), radius: 4, y: 2)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            }
        }
    }

    // MARK: 6. 流云弧耳 · 线装古籍函套（本地文件 / 文件夹）

    func threadBoundFolioInspector(isDirectory: Bool, isTransportStream: Bool = false) -> some View {
        let shape = WeftTabbedFolioShape(hasIndexTab: isDirectory)
        let coverColors: [Color] = isDark
            ? [Color(red: 0.105, green: 0.185, blue: 0.168), Color(red: 0.068, green: 0.125, blue: 0.115)]
            : [Color(red: 0.915, green: 0.958, blue: 0.938), Color(red: 0.845, green: 0.915, blue: 0.882)]
        let spineColors: [Color] = isDark
            ? [Color(red: 0.055, green: 0.115, blue: 0.105), Color(red: 0.088, green: 0.160, blue: 0.145)]
            : [Color(red: 0.22, green: 0.44, blue: 0.37), Color(red: 0.16, green: 0.36, blue: 0.30)]
        let cornerCapColor = isDark
            ? warmGold.opacity(0.24)
            : Color(red: 0.96, green: 0.93, blue: 0.84).opacity(0.32)
        let foreEdgeColors: [Color] = isDark
            ? [Color(red: 0.22, green: 0.27, blue: 0.24), Color(red: 0.14, green: 0.19, blue: 0.17)]
            : [Color(red: 0.985, green: 0.972, blue: 0.932), Color(red: 0.915, green: 0.892, blue: 0.835)]
        let stitchColor = isDark ? brightGold.opacity(0.85) : Color(red: 0.99, green: 0.97, blue: 0.92).opacity(0.92)
        let rimColor = isDark ? warmGold.opacity(0.48) : Color(red: 0.18, green: 0.42, blue: 0.35).opacity(0.36)
        let spineWidth: CGFloat = 20

        let path = WeftArtifactClassifier.resolvedFilePath(for: asset)
        let fileIcon = JadeFileIconCache.icon(forFilePath: path)

        return shape
            .fill(LinearGradient(colors: coverColors, startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay {
                if isMasked {
                    cloudSilkMistInterior
                        .clipShape(shape)
                } else {
                    HStack(spacing: 0) {
                        // Deep brocade four-eye thread-bound book spine (`深青绫四眼线装书脊` — flush at x=0!)
                        ZStack(alignment: .trailing) {
                            LinearGradient(colors: spineColors, startPoint: .leading, endPoint: .trailing)

                            // Top & bottom brocade corner protectors (`上下锦包角`)
                            VStack {
                                Rectangle()
                                    .fill(cornerCapColor)
                                    .frame(height: 11)
                                    .overlay(alignment: .bottom) {
                                        Rectangle().fill(stitchColor.opacity(0.35)).frame(height: 0.5)
                                    }
                                Spacer(minLength: 0)
                                Rectangle()
                                    .fill(cornerCapColor)
                                    .frame(height: 11)
                                    .overlay(alignment: .top) {
                                        Rectangle().fill(stitchColor.opacity(0.35)).frame(height: 0.5)
                                    }
                            }
                            .padding(.top, isDirectory ? 7 : 0)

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
                                            if isTransportStream || JadeIconName.forAsset(asset) == .video {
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

                                JadeAssetTitlePlaque(title: displayTitle, size: .compact, maxWidth: 250)
                            }
                            Spacer(minLength: 6)
                        }
                        .padding(.horizontal, 13)
                        .frame(maxWidth: .infinity)

                        // Right fore-edge page stack (`书口页纹`)
                        ZStack {
                            LinearGradient(colors: foreEdgeColors, startPoint: .leading, endPoint: .trailing)
                            VStack(spacing: 3.5) {
                                ForEach(0..<14, id: \.self) { _ in
                                    Rectangle()
                                        .fill(isDark ? Color.black.opacity(0.28) : Color(red: 0.56, green: 0.52, blue: 0.42).opacity(0.24))
                                        .frame(height: 0.45)
                                }
                            }
                            .padding(.vertical, 8)
                        }
                        .frame(width: 3.5)
                        .overlay(alignment: .leading) {
                            Rectangle().fill(rimColor.opacity(0.55)).frame(width: 0.5)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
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

    // MARK: 6B. 宋锦玉别书函 · 一函多册（多文件原子文件组）

    func folioSlipcaseInspector(fileCount: Int) -> some View {
        let stepDepth: CGFloat = 13
        let coverShape = WeftSlipcaseCoverShape(cornerRadius: 9.5, rightCornerRadius: 5.0)
        let brocadeColors: [Color] = isDark
            ? [
                Color(red: 0.118, green: 0.204, blue: 0.194),
                Color(red: 0.082, green: 0.152, blue: 0.148),
                Color(red: 0.052, green: 0.104, blue: 0.106)
            ]
            : [
                Color(red: 0.900, green: 0.948, blue: 0.932),
                Color(red: 0.838, green: 0.905, blue: 0.884),
                Color(red: 0.752, green: 0.844, blue: 0.818)
            ]
        let trimBandColors: [Color] = isDark
            ? [Color(red: 0.055, green: 0.108, blue: 0.108), Color(red: 0.098, green: 0.172, blue: 0.166)]
            : [Color(red: 0.18, green: 0.36, blue: 0.33), Color(red: 0.13, green: 0.29, blue: 0.27)]
        let rimColor = isDark ? warmGold.opacity(0.50) : Color(red: 0.17, green: 0.38, blue: 0.34).opacity(0.42)

        let paths = asset.allExternalFilePaths
        let previewPaths = Array(paths.prefix(3))
        let slotMapping: [(index: Int, position: Int)] = {
            switch previewPaths.count {
            case 3:
                return [(1, -1), (2, 1), (0, 0)]
            case 2:
                return [(1, -1), (0, 1)]
            default:
                return previewPaths.indices.map { ($0, 0) }
            }
        }()
        let activeFocusedPath: String? = {
            guard !isMasked, let focused = focusedBundlePath, paths.contains(focused) else { return nil }
            return focused
        }()
        let hoveredPath: String? = {
            guard !isMasked, activeFocusedPath == nil, let hoveredPos = hoveredSlipcaseSlotPosition,
                  let matched = slotMapping.first(where: { $0.position == hoveredPos }),
                  previewPaths.indices.contains(matched.index) else {
                return nil
            }
            return previewPaths[matched.index]
        }()
        let leadTitle: String = {
            if let activeFocusedPath {
                return URL(fileURLWithPath: activeFocusedPath).lastPathComponent
            }
            if let hoveredPath {
                return URL(fileURLWithPath: hoveredPath).lastPathComponent
            }
            if let first = paths.first {
                return URL(fileURLWithPath: first).lastPathComponent
            }
            return displayTitle
        }()
        let badgeCount = max(fileCount, paths.count)
        let fanAnimation = JadeMotion.resolve(
            Animation.spring(duration: 0.34, bounce: 0.20),
            reduceMotion: reduceMotion
        )

        return GeometryReader { geo in
            let fullWidth = max(80, geo.size.width)
            let fullHeight = max(60, geo.size.height)
            let caseWidth = max(60, fullWidth - stepDepth)

            ZStack(alignment: .leading) {
                WeftSteppedFolioEdgesView(
                    isDark: isDark,
                    width: fullWidth,
                    height: fullHeight,
                    stepDepth: stepDepth,
                    leafCount: isMasked ? 3 : min(max(badgeCount, 2), 3)
                )

                coverShape
                    .fill(LinearGradient(colors: brocadeColors, startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay {
                        if isMasked {
                            cloudSilkMistInterior
                                .clipShape(coverShape)
                        } else {
                            ZStack {
                                if !reduceTransparency {
                                    // Delicate Song-brocade vertical silk threads + top sheen
                                    Path { p in
                                        let step: CGFloat = 18
                                        var x: CGFloat = 20
                                        while x < caseWidth {
                                            p.move(to: CGPoint(x: x, y: 0))
                                            p.addLine(to: CGPoint(x: x, y: fullHeight))
                                            x += step
                                        }
                                    }
                                    .stroke(
                                        isDark ? Color.white.opacity(0.030) : Color(red: 0.14, green: 0.34, blue: 0.30).opacity(0.036),
                                        lineWidth: 0.6
                                    )
                                    .allowsHitTesting(false)

                                    LinearGradient(
                                        colors: [
                                            Color.white.opacity(isDark ? 0.06 : 0.32),
                                            .clear
                                        ],
                                        startPoint: .top,
                                        endPoint: .center
                                    )
                                    .allowsHitTesting(false)

                                    // Recessed Song-brocade inner mat border (`内框锦边`)
                                    RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                                        .strokeBorder(
                                            isDark ? warmGold.opacity(0.18) : Color(red: 0.17, green: 0.38, blue: 0.34).opacity(0.16),
                                            lineWidth: 0.65
                                        )
                                        .padding(.leading, 18)
                                        .padding(.trailing, 10)
                                        .padding(.vertical, 8)
                                        .allowsHitTesting(false)
                                }

                                HStack(spacing: 0) {
                                    Rectangle()
                                        .fill(LinearGradient(colors: trimBandColors, startPoint: .leading, endPoint: .trailing))
                                        .frame(width: 11)
                                        .overlay(alignment: .trailing) {
                                            Rectangle()
                                                .fill(warmGold.opacity(isDark ? 0.48 : 0.42))
                                                .frame(width: 0.85)
                                        }
                                        .overlay(alignment: .trailing) {
                                            LinearGradient(
                                                colors: [Color.black.opacity(isDark ? 0.28 : 0.10), .clear],
                                                startPoint: .leading,
                                                endPoint: .trailing
                                            )
                                            .frame(width: 5)
                                            .offset(x: 5)
                                        }

                                    VStack(spacing: 9) {
                                        Spacer(minLength: 6)

                                        if let focusedPath = activeFocusedPath {
                                            let focusedThumb = bundleThumbnails[focusedPath] ?? (focusedPath == paths.first ? thumbnail : nil)
                                            let stageHeight = max(54, fullHeight - 66)
                                            let isVideo = WeftSlipcasePreviewTileView.isVideoPath(focusedPath)
                                            Group {
                                                if let focusedThumb {
                                                    Image(nsImage: focusedThumb)
                                                        .resizable()
                                                        .interpolation(.high)
                                                        .scaledToFit()
                                                        .frame(maxHeight: stageHeight)
                                                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                                                        .overlay {
                                                            if isVideo {
                                                                JadeVideoPlayBadge(diameter: 28)
                                                            }
                                                        }
                                                        .overlay {
                                                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                                                .strokeBorder(
                                                                    isDark ? warmGold.opacity(0.62) : Color.white.opacity(0.95),
                                                                    lineWidth: 1.3
                                                                )
                                                        }
                                                        .overlay {
                                                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                                                .strokeBorder(
                                                                    isDark ? Color.black.opacity(0.42) : rimColor.opacity(0.32),
                                                                    lineWidth: 0.55
                                                                )
                                                        }
                                                        .shadow(color: .black.opacity(isDark ? 0.48 : 0.20), radius: 3, y: 1.5)
                                                } else {
                                                    let icon = JadeFileIconCache.shared.icon(forFilePath: focusedPath)
                                                    Image(nsImage: icon)
                                                        .resizable()
                                                        .scaledToFit()
                                                        .frame(width: 44, height: 44)
                                                        .shadow(color: .black.opacity(isDark ? 0.42 : 0.16), radius: 2.5, y: 1.2)
                                                }
                                            }
                                            .frame(maxWidth: .infinity, minHeight: 54, maxHeight: stageHeight)
                                            .contentShape(Rectangle())
                                            .onTapGesture {
                                                onQuickLookBundlePath?(focusedPath)
                                            }
                                        } else {
                                            let resolvedThumbs: [NSImage?] = previewPaths.map { path in
                                                bundleThumbnails[path] ?? (path == previewPaths.first ? thumbnail : nil)
                                            }
                                            let hasAnyRealPreview = resolvedThumbs.contains(where: { $0 != nil })
                                            let tileW: CGFloat = min(80, max(56, (caseWidth - 62) * 0.34))
                                            let tileH: CGFloat = min(62, max(44, fullHeight * 0.38))
                                            let stageWidth = max(1, caseWidth - 41)
                                            let stageHeight: CGFloat = hasAnyRealPreview ? tileH + 22 : 48
                                            let stageSize = CGSize(width: stageWidth, height: stageHeight)
                                            let hitTileSize = hasAnyRealPreview
                                                ? CGSize(width: tileW, height: tileH)
                                                : CGSize(width: 34, height: 34)
                                            let offsetXScale: CGFloat = hasAnyRealPreview ? 1.0 : 0.45
                                            let slotPositions = slotMapping.map(\.position)

                                            ZStack {
                                                ForEach(slotMapping, id: \.index) { slot in
                                                    let path = previewPaths[slot.index]
                                                    let pose = WeftBundleFanMotion.cardPose(
                                                        position: slot.position,
                                                        hoveredPosition: hoveredSlipcaseSlotPosition,
                                                        cardCount: previewPaths.count,
                                                        tileWidth: tileW,
                                                        compact: true,
                                                        reduceMotion: reduceMotion
                                                    )
                                                    let tileShape = RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                                                    Button {
                                                        onQuickLookBundlePath?(path)
                                                    } label: {
                                                        Group {
                                                            if hasAnyRealPreview {
                                                                WeftSlipcasePreviewTileView(
                                                                    path: path,
                                                                    thumbnail: resolvedThumbs[slot.index],
                                                                    size: CGSize(width: tileW, height: tileH),
                                                                    isDark: isDark,
                                                                    cornerRadius: 5.5,
                                                                    playBadgeDiameter: 18
                                                                )
                                                                .overlay {
                                                                    tileShape.strokeBorder(
                                                                        isDark ? brightGold.opacity(0.88) : JadePalette.gemMid,
                                                                        lineWidth: pose.isSpotlight ? 1.6 : 0
                                                                    )
                                                                }
                                                            } else {
                                                                let icon = JadeFileIconCache.shared.icon(forFilePath: path)
                                                                Image(nsImage: icon)
                                                                    .resizable()
                                                                    .scaledToFit()
                                                                    .frame(width: 34, height: 34)
                                                            }
                                                        }
                                                        .contentShape(tileShape)
                                                    }
                                                    .buttonStyle(.plain)
                                                    .accessibilityLabel(URL(fileURLWithPath: path).lastPathComponent)
                                                    .scaleEffect(pose.scale)
                                                    .opacity(pose.opacity)
                                                    .rotationEffect(.degrees(pose.angle))
                                                    .offset(
                                                        x: pose.offsetX * offsetXScale,
                                                        y: pose.offsetY
                                                    )
                                                    .shadow(
                                                        color: .black.opacity(pose.isSpotlight ? (isDark ? 0.56 : 0.24) : (isDark ? 0.36 : 0.14)),
                                                        radius: pose.shadowRadius,
                                                        y: pose.shadowY
                                                    )
                                                    .zIndex(pose.zIndex)
                                                }
                                            }
                                            .frame(width: stageWidth, height: stageHeight)
                                            .contentShape(Rectangle())
                                            .onContinuousHover(coordinateSpace: .local) { phase in
                                                switch phase {
                                                case .active(let location):
                                                    let nextPos = WeftBundleFanMotion.hitTestPosition(
                                                        point: location,
                                                        stageSize: stageSize,
                                                        positions: slotPositions,
                                                        currentHoveredPosition: hoveredSlipcaseSlotPosition,
                                                        tileSize: hitTileSize,
                                                        spreadWidth: tileW,
                                                        offsetXScale: offsetXScale,
                                                        compact: true,
                                                        reduceMotion: reduceMotion
                                                    )
                                                    if hoveredSlipcaseSlotPosition != nextPos {
                                                        hoveredSlipcaseSlotPosition = nextPos
                                                    }
                                                case .ended:
                                                    if hoveredSlipcaseSlotPosition != nil {
                                                        hoveredSlipcaseSlotPosition = nil
                                                    }
                                                }
                                            }
                                            .animation(fanAnimation, value: hoveredSlipcaseSlotPosition)
                                        }

                                        HStack(spacing: 6) {
                                            JadeAssetTitlePlaque(title: leadTitle, size: .compact, maxWidth: 250)
                                            let countBadge = Text("×\(badgeCount)")
                                                .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                                .foregroundStyle(
                                                    isDark
                                                        ? Color(red: 0.16, green: 0.10, blue: 0.03)
                                                        : Color(red: 0.12, green: 0.30, blue: 0.25)
                                                )
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background(
                                                    Capsule()
                                                        .fill(
                                                            isDark
                                                                ? LinearGradient(colors: [brightGold, warmGold], startPoint: .top, endPoint: .bottom)
                                                                : LinearGradient(
                                                                    colors: [Color(red: 0.84, green: 0.93, blue: 0.90), Color(red: 0.74, green: 0.87, blue: 0.83)],
                                                                    startPoint: .top,
                                                                    endPoint: .bottom
                                                                )
                                                        )
                                                )
                                                .overlay {
                                                    Capsule()
                                                        .strokeBorder(
                                                            isDark ? Color.white.opacity(0.28) : rimColor.opacity(0.45),
                                                            lineWidth: 0.55
                                                        )
                                                }
                                                .fixedSize(horizontal: true, vertical: false)
                                            if activeFocusedPath != nil, let onClearFocusedBundlePath {
                                                Button(action: onClearFocusedBundlePath) {
                                                    countBadge
                                                }
                                                .buttonStyle(JadePressableStyle(scale: 0.94))
                                                .jadeCursor(.pointer)
                                            } else {
                                                countBadge
                                            }
                                        }
                                        Spacer(minLength: 6)
                                    }
                                    .padding(.leading, 12)
                                    .padding(.trailing, 18)
                                }
                            }
                            .clipShape(coverShape)
                        }
                    }
                    .overlay {
                        coverShape.strokeBorder(
                            LinearGradient(
                                colors: [isDark ? Color.white.opacity(0.24) : Color.white.opacity(0.90), rimColor],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 0.95
                        )
                    }
                    .frame(width: caseWidth, height: fullHeight)
                    .shadow(color: .black.opacity(isDark ? 0.34 : 0.12), radius: 2.5, x: 1.5, y: 0)

                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    WeftJadeClaspPinView(isDark: isDark, scale: 1.05)
                    Spacer(minLength: 0)
                    WeftJadeClaspPinView(isDark: isDark, scale: 1.05)
                    Spacer(minLength: 0)
                }
                .frame(height: fullHeight)
                .offset(x: caseWidth - 11)
            }
            .onChange(of: asset.id) { hoveredSlipcaseSlotPosition = nil }
            .onChange(of: focusedBundlePath) { hoveredSlipcaseSlotPosition = nil }
        }
    }

    // MARK: 7. 八棱封缄宝匣（压缩归档包）

    func sealedArchiveCasketInspector(extensionLabel: String) -> some View {
        let currentTheme = theme
        let shape = WeftCasketBevelShape(chamfer: 9.5)
        let casketColors = currentTheme.casketLidColors
        let ribbonColors = currentTheme.casketRibbonColors
        let rimColor = currentTheme.warmGold.opacity(isDark ? 0.58 : 0.52)
        let sealSide: CGFloat = height > 200 ? 44 : 38

        return JadeArtifactDisplayStage {
            GeometryReader { geo in
                let boxWidth = min(max(176, geo.size.width - 10), 252)
                let boxHeight = max(86, geo.size.height - 4)

                shape
                    .fill(LinearGradient(colors: casketColors, startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay {
                        if isMasked {
                            cloudSilkMistInterior
                                .clipShape(shape)
                        } else {
                            ZStack {
                                // Whisper-subtle Song brocade diamond weave (`宋锦菱格暗纹`)
                                if !reduceTransparency {
                                    Path { p in
                                        let step: CGFloat = 15
                                        var x: CGFloat = -boxHeight
                                        while x < boxWidth + boxHeight {
                                            p.move(to: CGPoint(x: x, y: 0))
                                            p.addLine(to: CGPoint(x: x + boxHeight, y: boxHeight))
                                            p.move(to: CGPoint(x: x + boxHeight, y: 0))
                                            p.addLine(to: CGPoint(x: x, y: boxHeight))
                                            x += step
                                        }
                                    }
                                    .stroke(
                                        isDark ? warmGold.opacity(0.055) : Color(red: 0.56, green: 0.42, blue: 0.16).opacity(0.06),
                                        lineWidth: 0.6
                                    )
                                    .allowsHitTesting(false)
                                }

                                // Inner beveled gold inlay + 4 antique-gold corner brass brackets (`四隅鎏金包角`)
                                WeftCasketBevelShape(chamfer: 6.5, insetAmount: 5.5)
                                    .strokeBorder(rimColor.opacity(0.50), lineWidth: 0.75)

                                Path { p in
                                    let c: CGFloat = 9.5
                                    let arm: CGFloat = 14
                                    // Top-left
                                    p.move(to: CGPoint(x: 2, y: c + arm))
                                    p.addLine(to: CGPoint(x: 2, y: c))
                                    p.addLine(to: CGPoint(x: c, y: 2))
                                    p.addLine(to: CGPoint(x: c + arm, y: 2))
                                    // Top-right
                                    p.move(to: CGPoint(x: boxWidth - c - arm, y: 2))
                                    p.addLine(to: CGPoint(x: boxWidth - c, y: 2))
                                    p.addLine(to: CGPoint(x: boxWidth - 2, y: c))
                                    p.addLine(to: CGPoint(x: boxWidth - 2, y: c + arm))
                                    // Bottom-right
                                    p.move(to: CGPoint(x: boxWidth - 2, y: boxHeight - c - arm))
                                    p.addLine(to: CGPoint(x: boxWidth - 2, y: boxHeight - c))
                                    p.addLine(to: CGPoint(x: boxWidth - c, y: boxHeight - 2))
                                    p.addLine(to: CGPoint(x: boxWidth - c - arm, y: boxHeight - 2))
                                    // Bottom-left
                                    p.move(to: CGPoint(x: c + arm, y: boxHeight - 2))
                                    p.addLine(to: CGPoint(x: c, y: boxHeight - 2))
                                    p.addLine(to: CGPoint(x: 2, y: boxHeight - c))
                                    p.addLine(to: CGPoint(x: 2, y: boxHeight - c - arm))
                                }
                                .stroke(brightGold.opacity(isDark ? 0.62 : 0.72), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                                .allowsHitTesting(false)

                                // Crimson-lacquer silk cross-ribbon (`朱漆织金十字锦带`) with overlap cast shadow
                                Rectangle()
                                    .fill(LinearGradient(colors: ribbonColors, startPoint: .top, endPoint: .bottom))
                                    .frame(height: 10.0)
                                    .overlay {
                                        VStack {
                                            Rectangle().fill(warmGold.opacity(0.42)).frame(height: 0.6)
                                            Spacer()
                                            Rectangle().fill(warmGold.opacity(0.42)).frame(height: 0.6)
                                        }
                                    }
                                Rectangle()
                                    .fill(LinearGradient(colors: ribbonColors, startPoint: .leading, endPoint: .trailing))
                                    .frame(width: 10.0)
                                    .overlay {
                                        HStack {
                                            Rectangle().fill(warmGold.opacity(0.42)).frame(width: 0.6)
                                            Spacer()
                                            Rectangle().fill(warmGold.opacity(0.42)).frame(width: 0.6)
                                        }
                                    }
                                    .shadow(color: .black.opacity(0.30), radius: 2, x: 1, y: 0)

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
                                        // Sculpted octagonal wax/gold seal (`八棱鎏金朱泥封缄`)
                                        ZStack {
                                            WeftOctagonalSealShape()
                                                .fill(
                                                    LinearGradient(
                                                        colors: [brightGold, warmGold, deepGold],
                                                        startPoint: .topLeading,
                                                        endPoint: .bottomTrailing
                                                    )
                                                )
                                                .frame(width: sealSide, height: sealSide)
                                                .overlay {
                                                    WeftOctagonalSealShape(insetAmount: 2.8)
                                                        .strokeBorder(Color(red: 0.48, green: 0.16, blue: 0.10).opacity(0.68), lineWidth: 0.85)
                                                }
                                                .overlay {
                                                    WeftOctagonalSealShape()
                                                        .strokeBorder(Color.white.opacity(0.65), lineWidth: 0.8)
                                                }
                                                .shadow(color: .black.opacity(0.30), radius: 3.5, y: 2.0)

                                            Text(extensionLabel)
                                                .font(.system(size: height > 200 ? 10.2 : 9.2, weight: .heavy, design: .monospaced))
                                                .foregroundStyle(Color(red: 0.24, green: 0.11, blue: 0.04))
                                        }

                                        JadeAssetTitlePlaque(title: displayTitle, size: .compact, maxWidth: boxWidth - 26)
                                    }
                                    Spacer(minLength: 6)
                                }
                                .padding(.horizontal, 12)
                            }
                            .clipShape(shape)
                        }
                    }
                    .overlay {
                        shape.strokeBorder(
                            LinearGradient(
                                colors: [isDark ? brightGold.opacity(0.52) : Color.white.opacity(0.92), rimColor],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 1.0
                        )
                    }
                    .frame(width: boxWidth, height: boxHeight)
                    .shadow(color: .black.opacity(isDark ? 0.36 : 0.12), radius: 4, y: 2)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            }
        }
    }

    // MARK: 7B. 影戏胶片光匣（视频文件）

    func filmReelInspector(extensionLabel: String) -> some View {
        JadeArtifactDisplayStage {
            if isMasked {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.clear)
                    .overlay {
                        cloudSilkMistInterior
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(warmGold.opacity(isDark ? 0.42 : 0.30), lineWidth: 0.9)
                    }
            } else if isMissingExternalFile, let missingSourceBadgeText {
                VStack(spacing: 8) {
                    StatusBadge(kind: .missingSource, text: missingSourceBadgeText)
                    if let relocateActionTitle, let onRelocate {
                        JadePill(relocateActionTitle, icon: .locateFile, selected: true, height: 32) {
                            onRelocate()
                        }
                    }
                }
            } else {
                WeftFilmReelArtifactView(
                    thumbnail: thumbnail,
                    extensionLabel: extensionLabel,
                    title: displayTitle,
                    isCompact: false,
                    theme: theme,
                    reduceTransparency: reduceTransparency
                )
            }
        }
    }

    // MARK: 7C. 律吕黑胶玉盘（音频文件）

    func acousticJadeDiscInspector(extensionLabel: String) -> some View {
        JadeArtifactDisplayStage {
            if isMasked {
                Circle()
                    .fill(Color.clear)
                    .overlay {
                        cloudSilkMistInterior
                            .clipShape(Circle())
                    }
                    .overlay {
                        Circle()
                            .strokeBorder(warmGold.opacity(isDark ? 0.45 : 0.32), lineWidth: 0.9)
                    }
                    .frame(width: max(84, height - 28), height: max(84, height - 28))
            } else if isMissingExternalFile, let missingSourceBadgeText {
                VStack(spacing: 8) {
                    StatusBadge(kind: .missingSource, text: missingSourceBadgeText)
                    if let relocateActionTitle, let onRelocate {
                        JadePill(relocateActionTitle, icon: .locateFile, selected: true, height: 32) {
                            onRelocate()
                        }
                    }
                }
            } else {
                WeftAcousticJadeDiscView(
                    extensionLabel: extensionLabel,
                    title: displayTitle,
                    isCompact: false,
                    theme: theme,
                    reduceTransparency: reduceTransparency
                )
            }
        }
    }

    // MARK: 8. 云纱素屏（迷雾隐匿态）

    var cloudSilkMistInterior: some View {
        ZStack {
            LinearGradient(
                colors: theme.isObsidianGold
                    ? [Color(red: 0.095, green: 0.090, blue: 0.112), Color(red: 0.056, green: 0.054, blue: 0.070)]
                    : (isDark
                        ? [Color(red: 0.105, green: 0.185, blue: 0.168), Color(red: 0.068, green: 0.125, blue: 0.115)]
                        : [Color(red: 0.955, green: 0.985, blue: 0.975), Color(red: 0.880, green: 0.942, blue: 0.920)]),
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            if !reduceTransparency {
                RadialGradient(
                    colors: [
                        theme.isObsidianGold ? warmGold.opacity(0.09) : Color.white.opacity(isDark ? 0.07 : 0.65),
                        .clear
                    ],
                    center: .center,
                    startRadius: 6,
                    endRadius: height * 0.62
                )
                .allowsHitTesting(false)

                WeftCloudVeilArcShape()
                    .stroke(
                        theme.isObsidianGold
                            ? warmGold.opacity(0.18)
                            : (isDark ? Color.white.opacity(0.11) : Color(red: 0.24, green: 0.46, blue: 0.40).opacity(0.14)),
                        style: StrokeStyle(lineWidth: 0.85, lineCap: .round)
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

/// Interactive Inspector sub-file list for multi-file bundles (`玉别书函 · 分册目录`).
/// Displays real mini thumbnails (or macOS filetype icons), toggles focused single-file preview in the
/// slipcase stage on row click, and launches indexed macOS `QLPreviewPanel` via the trailing eye button.
public struct JadeBundleFileListView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.jadeAccentMaterial) private var accentMaterial

    public let paths: [String]
    public let thumbnails: [String: NSImage]
    public let focusedPath: String?
    public var maxVisibleCount: Int = 12
    public let moreOverflowText: (Int) -> String
    public let quickLookTitle: String
    public let onToggleFocus: (String) -> Void
    public let onQuickLookIndex: (Int) -> Void

    @State private var hoveredPath: String?

    public init(
        paths: [String],
        thumbnails: [String: NSImage],
        focusedPath: String?,
        maxVisibleCount: Int = 12,
        moreOverflowText: @escaping (Int) -> String,
        quickLookTitle: String,
        onToggleFocus: @escaping (String) -> Void,
        onQuickLookIndex: @escaping (Int) -> Void
    ) {
        self.paths = paths
        self.thumbnails = thumbnails
        self.focusedPath = focusedPath
        self.maxVisibleCount = maxVisibleCount
        self.moreOverflowText = moreOverflowText
        self.quickLookTitle = quickLookTitle
        self.onToggleFocus = onToggleFocus
        self.onQuickLookIndex = onQuickLookIndex
    }

    public var body: some View {
        let visiblePaths = Array(paths.prefix(maxVisibleCount))
        let overflowCount = max(0, paths.count - visiblePaths.count)
        let selectionSpec = accentMaterial.resolvedSoftSelectionSpec(for: colorScheme)
        let listContent = VStack(alignment: .leading, spacing: 3) {
            ForEach(Array(visiblePaths.enumerated()), id: \.offset) { idx, path in
                let isFocused = focusedPath == path
                let isHovered = hoveredPath == path
                let thumb = thumbnails[path]
                let isVideo = WeftSlipcasePreviewTileView.isVideoPath(path)
                let isImage = WeftSlipcasePreviewTileView.isImagePath(path)
                let name = URL(fileURLWithPath: path).lastPathComponent

                HStack(spacing: 7) {
                    Button {
                        onToggleFocus(path)
                    } label: {
                        HStack(spacing: 7) {
                            ZStack {
                                if let thumb {
                                    Color.clear
                                        .overlay(alignment: (!isVideo && !isImage) ? .top : .center) {
                                            Image(nsImage: thumb)
                                                .resizable()
                                                .interpolation(.high)
                                                .scaledToFill()
                                        }
                                        .clipped()
                                        .overlay {
                                            if isVideo {
                                                JadeVideoPlayBadge(diameter: 12)
                                            }
                                        }
                                } else {
                                    Image(nsImage: JadeFileIconCache.shared.icon(forFilePath: path))
                                        .resizable()
                                        .scaledToFit()
                                        .frame(width: 20, height: 20)
                                }
                            }
                            .frame(width: 28, height: 22)
                            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                            .overlay {
                                if thumb != nil {
                                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                                        .strokeBorder(
                                            colorScheme == .dark ? Color.white.opacity(0.22) : Color.black.opacity(0.10),
                                            lineWidth: 0.6
                                        )
                                }
                            }

                            Text(name)
                                .font(isFocused ? JadeTypography.caption.weight(.semibold) : JadeTypography.caption)
                                .foregroundStyle(isFocused ? JadePalette.ink : JadePalette.secondaryInk)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    JadeIconButton(
                        icon: .eye,
                        title: quickLookTitle,
                        size: 22,
                        standAlone: false
                    ) {
                        onQuickLookIndex(idx)
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .background {
                    if isFocused {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(selectionSpec.crown.opacity(colorScheme == .dark ? 0.85 : 0.72))
                            .overlay {
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .strokeBorder(selectionSpec.deepEdge.opacity(colorScheme == .dark ? 0.65 : 0.42), lineWidth: 0.75)
                            }
                    } else if isHovered {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(JadePalette.ink.opacity(colorScheme == .dark ? 0.06 : 0.04))
                    }
                }
                .onHover { hovering in
                    if hovering {
                        hoveredPath = path
                    } else if hoveredPath == path {
                        hoveredPath = nil
                    }
                }
            }

            if overflowCount > 0 {
                Text(moreOverflowText(overflowCount))
                    .font(JadeTypography.micro)
                    .foregroundStyle(JadePalette.muted)
                    .padding(.horizontal, 6)
                    .padding(.top, 2)
            }
        }

        Group {
            if visiblePaths.count > 4 {
                JadeScrollViewport {
                    listContent
                }
                .frame(maxHeight: 146)
            } else {
                listContent
            }
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .jadeSurface(.inset, radius: 10)
    }
}
