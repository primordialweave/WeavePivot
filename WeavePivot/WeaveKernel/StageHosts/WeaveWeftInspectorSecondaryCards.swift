import AppKit
import SwiftUI


extension JadeInspectorArtifactPreviewCard {
    // MARK: 5. 温润云首青玉牌（链接 / 网页）

    func jadeLinkPlaqueInspector() -> some View {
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

    func threadBoundFolioInspector(isDirectory: Bool) -> some View {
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

    // MARK: 6B. 宋锦玉别书函 · 一函多册（多文件原子文件组）

    func folioSlipcaseInspector(fileCount: Int) -> some View {
        let stepDepth: CGFloat = 13
        let coverShape = WeftSlipcaseCoverShape(cornerRadius: 9.5, rightCornerRadius: 5.0)
        let brocadeColors: [Color] = isDark
            ? [Color(red: 0.098, green: 0.172, blue: 0.168), Color(red: 0.056, green: 0.112, blue: 0.114)]
            : [Color(red: 0.855, green: 0.916, blue: 0.900), Color(red: 0.765, green: 0.852, blue: 0.828)]
        let trimBandColors: [Color] = isDark
            ? [Color(red: 0.062, green: 0.120, blue: 0.118), Color(red: 0.095, green: 0.168, blue: 0.162)]
            : [Color(red: 0.21, green: 0.40, blue: 0.37), Color(red: 0.15, green: 0.32, blue: 0.30)]
        let rimColor = isDark ? warmGold.opacity(0.50) : Color(red: 0.17, green: 0.38, blue: 0.34).opacity(0.42)

        let paths = asset.allExternalFilePaths
        let previewPaths = Array(paths.prefix(3))
        let activeFocusedPath: String? = {
            guard !isMasked, let focused = focusedBundlePath, paths.contains(focused) else { return nil }
            return focused
        }()
        let leadTitle: String = {
            if let activeFocusedPath {
                return URL(fileURLWithPath: activeFocusedPath).lastPathComponent
            }
            if let first = paths.first {
                return URL(fileURLWithPath: first).lastPathComponent
            }
            return displayTitle
        }()
        let badgeCount = max(fileCount, paths.count)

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
                                    Path { p in
                                        let step: CGFloat = 14
                                        var x: CGFloat = 16
                                        while x < caseWidth {
                                            p.move(to: CGPoint(x: x, y: 0))
                                            p.addLine(to: CGPoint(x: x, y: fullHeight))
                                            x += step
                                        }
                                    }
                                    .stroke(
                                        isDark ? Color.white.opacity(0.035) : Color(red: 0.14, green: 0.34, blue: 0.30).opacity(0.045),
                                        lineWidth: 0.65
                                    )
                                    .allowsHitTesting(false)
                                }

                                HStack(spacing: 0) {
                                    Rectangle()
                                        .fill(LinearGradient(colors: trimBandColors, startPoint: .leading, endPoint: .trailing))
                                        .frame(width: 11)
                                        .overlay(alignment: .trailing) {
                                            Rectangle()
                                                .fill(warmGold.opacity(isDark ? 0.42 : 0.35))
                                                .frame(width: 0.8)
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
                                            let tileW: CGFloat = min(78, max(56, (caseWidth - 62) * 0.34))
                                            let tileH: CGFloat = min(60, max(44, fullHeight * 0.38))
                                            let spreadX: CGFloat = tileW * 0.62
                                            let fanSlots: [(index: Int, x: CGFloat, y: CGFloat, angle: Double, scale: CGFloat)] = {
                                                switch previewPaths.count {
                                                case 3:
                                                    return [
                                                        (1, -spreadX, 3.0, -9.5, 0.90),
                                                        (2, spreadX, 3.0, 9.5, 0.90),
                                                        (0, 0, -1.5, 0.0, 1.0)
                                                    ]
                                                case 2:
                                                    return [
                                                        (1, -spreadX * 0.60, 2.2, -7.5, 0.92),
                                                        (0, spreadX * 0.46, -1.2, 4.0, 1.0)
                                                    ]
                                                default:
                                                    return previewPaths.indices.map { ($0, 0, 0, 0, 1.0) }
                                                }
                                            }()

                                            ZStack {
                                                ForEach(fanSlots, id: \.index) { slot in
                                                    let path = previewPaths[slot.index]
                                                    if hasAnyRealPreview {
                                                        WeftSlipcasePreviewTileView(
                                                            path: path,
                                                            thumbnail: resolvedThumbs[slot.index],
                                                            size: CGSize(width: tileW, height: tileH),
                                                            isDark: isDark,
                                                            cornerRadius: 5.0,
                                                            playBadgeDiameter: 18
                                                        )
                                                        .scaleEffect(slot.scale)
                                                        .offset(x: slot.x, y: slot.y)
                                                        .rotationEffect(.degrees(slot.angle))
                                                    } else {
                                                        let icon = JadeFileIconCache.shared.icon(forFilePath: path)
                                                        Image(nsImage: icon)
                                                            .resizable()
                                                            .scaledToFit()
                                                            .frame(width: 34, height: 34)
                                                            .scaleEffect(slot.scale)
                                                            .offset(x: slot.x * 0.42, y: slot.y)
                                                            .rotationEffect(.degrees(slot.angle * 0.8))
                                                            .shadow(color: .black.opacity(isDark ? 0.42 : 0.16), radius: 2.5, y: 1.2)
                                                    }
                                                }
                                            }
                                            .frame(height: hasAnyRealPreview ? tileH + 10 : 40)
                                        }

                                        HStack(spacing: 6) {
                                            Text(leadTitle)
                                                .font(JadeTypography.control.weight(.semibold))
                                                .foregroundStyle(JadePalette.ink)
                                                .lineLimit(1)
                                                .truncationMode(.middle)
                                            Spacer(minLength: 4)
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
                                                .buttonStyle(.plain)
                                            } else {
                                                countBadge
                                            }
                                        }
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 5)
                                        .background(
                                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                                .fill(isDark ? Color(red: 0.055, green: 0.115, blue: 0.108).opacity(0.88) : Color(red: 0.996, green: 0.988, blue: 0.962))
                                        )
                                        .overlay {
                                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                                .strokeBorder(rimColor.opacity(0.65), lineWidth: 0.75)
                                        }
                                        .overlay {
                                            RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                                                .strokeBorder(rimColor.opacity(0.26), lineWidth: 0.45)
                                                .padding(2)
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
        }
    }

    // MARK: 7. 宋锦鎏金封缄玉匣（压缩归档包）

    func sealedArchiveCasketInspector(extensionLabel: String) -> some View {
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

    var cloudSilkMistInterior: some View {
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

/// Interactive Inspector sub-file list for multi-file bundles (`玉别书函 · 分册目录`).
/// Displays real mini thumbnails (or macOS filetype icons), toggles focused single-file preview in the
/// slipcase stage on row click, and launches indexed macOS `QLPreviewPanel` via the trailing eye button.
struct JadeBundleFileListView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.jadeAccentMaterial) private var accentMaterial

    let paths: [String]
    let thumbnails: [String: NSImage]
    let focusedPath: String?
    var maxVisibleCount: Int = 12
    let moreOverflowText: (Int) -> String
    let quickLookTitle: String
    let onToggleFocus: (String) -> Void
    let onQuickLookIndex: (Int) -> Void

    @State private var hoveredPath: String?

    var body: some View {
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
                ScrollView {
                    listContent
                }
                .frame(maxHeight: 146)
                .scrollIndicators(.automatic)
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
