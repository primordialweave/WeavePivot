import AppKit
import SwiftUI


extension WeftArtifactBodyView {
    // MARK: 5. 温润云首青玉牌（链接 / 网页）

    func jadeLinkPlaqueCard(activeSpec: JadeMaterial.OpticalSpec) -> some View {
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

    func threadBoundFolioCard(isDirectory: Bool, activeSpec: JadeMaterial.OpticalSpec) -> some View {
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

    // MARK: 6B. 宋锦玉别书函 · 一函多册（多文件原子文件组）

    func folioSlipcaseCard(fileCount: Int, activeSpec: JadeMaterial.OpticalSpec) -> some View {
        let stepDepth: CGFloat = 10.5
        let caseWidth = max(40, frameSize.width - stepDepth)
        let coverShape = WeftSlipcaseCoverShape(cornerRadius: 8.5, rightCornerRadius: 4.5)
        let brocadeColors: [Color] = isDark
            ? [Color(red: 0.098, green: 0.172, blue: 0.168), Color(red: 0.056, green: 0.112, blue: 0.114)]
            : [Color(red: 0.855, green: 0.916, blue: 0.900), Color(red: 0.765, green: 0.852, blue: 0.828)]
        let trimBandColors: [Color] = isDark
            ? [Color(red: 0.062, green: 0.120, blue: 0.118), Color(red: 0.095, green: 0.168, blue: 0.162)]
            : [Color(red: 0.21, green: 0.40, blue: 0.37), Color(red: 0.15, green: 0.32, blue: 0.30)]
        let rimColor = isDark ? warmGold.opacity(0.50) : Color(red: 0.17, green: 0.38, blue: 0.34).opacity(0.42)

        let paths = asset.allExternalFilePaths
        let previewPaths = Array(paths.prefix(3))
        let leadTitle: String = {
            if let first = paths.first {
                return URL(fileURLWithPath: first).lastPathComponent
            }
            return asset.preferredDisplayTitle
        }()
        let badgeCount = max(fileCount, paths.count)

        return ZStack(alignment: .leading) {
            // Right-peeking stepped multi-folio pages (`叠层宣纸书口`; fixed 3-leaf silhouette under Mist Shield)
            WeftSteppedFolioEdgesView(
                isDark: isDark,
                width: frameSize.width,
                height: frameSize.height,
                stepDepth: stepDepth,
                leafCount: isMasked ? 3 : min(max(badgeCount, 2), 3)
            )

            // Main Song brocade slipcase cover (`青玉黛锦函套`)
            coverShape
                .fill(LinearGradient(colors: brocadeColors, startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay {
                    if isMasked {
                        cloudSilkMistInterior
                            .clipShape(coverShape)
                    } else {
                        ZStack {
                            // Whisper-subtle vertical brocade silk weave (`暗锦经纬纹`)
                            if !reduceTransparency {
                                Path { p in
                                    let step: CGFloat = 12
                                    var x: CGFloat = 14
                                    while x < caseWidth {
                                        p.move(to: CGPoint(x: x, y: 0))
                                        p.addLine(to: CGPoint(x: x, y: frameSize.height))
                                        x += step
                                    }
                                }
                                .stroke(
                                    isDark ? Color.white.opacity(0.035) : Color(red: 0.14, green: 0.34, blue: 0.30).opacity(0.045),
                                    lineWidth: 0.6
                                )
                                .allowsHitTesting(false)
                            }

                            HStack(spacing: 0) {
                                // Left wrapped brocade edge trim (`包角锦边`)
                                Rectangle()
                                    .fill(LinearGradient(colors: trimBandColors, startPoint: .leading, endPoint: .trailing))
                                    .frame(width: 9)
                                    .overlay(alignment: .trailing) {
                                        Rectangle()
                                            .fill(warmGold.opacity(isDark ? 0.42 : 0.35))
                                            .frame(width: 0.75)
                                    }

                                VStack(spacing: 5) {
                                    Spacer(minLength: 14)

                                    // Fanned miniature real-file previews (or crisp filetype icon cluster before thumbnails load)
                                    let resolvedThumbs: [NSImage?] = previewPaths.map { path in
                                        bundleThumbnails[path] ?? (path == previewPaths.first ? thumbnail : nil)
                                    }
                                    let hasAnyRealPreview = resolvedThumbs.contains(where: { $0 != nil })
                                    // Draw lead file (`idx == 0`) front-and-center so hero thumbnail matches the title slip
                                    let fanSlots: [(index: Int, x: CGFloat, y: CGFloat, angle: Double, scale: CGFloat)] = {
                                        switch previewPaths.count {
                                        case 3:
                                            return [
                                                (1, -18, 2.2, -9.5, 0.90),
                                                (2, 18, 2.2, 9.5, 0.90),
                                                (0, 0, -1.2, 0.0, 1.0)
                                            ]
                                        case 2:
                                            return [
                                                (1, -12, 1.8, -7.5, 0.92),
                                                (0, 9, -1.0, 4.0, 1.0)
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
                                                    size: CGSize(width: 39, height: 31),
                                                    isDark: isDark,
                                                    cornerRadius: 4.0,
                                                    playBadgeDiameter: 14
                                                )
                                                .scaleEffect(slot.scale)
                                                .offset(x: slot.x, y: slot.y)
                                                .rotationEffect(.degrees(slot.angle))
                                            } else {
                                                let icon = JadeFileIconCache.shared.icon(forFilePath: path)
                                                Image(nsImage: icon)
                                                    .resizable()
                                                    .scaledToFit()
                                                    .frame(width: 25, height: 25)
                                                    .scaleEffect(slot.scale)
                                                    .offset(x: slot.x * 0.62, y: slot.y)
                                                    .rotationEffect(.degrees(slot.angle * 0.8))
                                                    .shadow(color: .black.opacity(isDark ? 0.42 : 0.16), radius: 2, y: 1)
                                            }
                                        }
                                    }
                                    .frame(height: hasAnyRealPreview ? 36 : 29)

                                    // Song double-framed ivory title slip + compact ×N jade count seal (`题签 + 玉数印`)
                                    HStack(spacing: 4) {
                                        Text(leadTitle)
                                            .font(.system(size: 9.8, weight: .semibold))
                                            .foregroundStyle(JadePalette.ink)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                        Spacer(minLength: 2)
                                        Text("×\(badgeCount)")
                                            .font(.system(size: 9.2, weight: .bold, design: .monospaced))
                                            .foregroundStyle(
                                                isDark
                                                    ? Color(red: 0.16, green: 0.10, blue: 0.03)
                                                    : Color(red: 0.12, green: 0.30, blue: 0.25)
                                            )
                                            .padding(.horizontal, 4.5)
                                            .padding(.vertical, 1)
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
                                    }
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 3)
                                    .background(
                                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                                            .fill(isDark ? Color(red: 0.055, green: 0.115, blue: 0.108).opacity(0.88) : Color(red: 0.996, green: 0.988, blue: 0.962))
                                    )
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                                            .strokeBorder(rimColor.opacity(0.65), lineWidth: 0.7)
                                    }

                                    Spacer(minLength: 5)
                                }
                                .padding(.leading, 7)
                                .padding(.trailing, 14)
                            }
                        }
                        .clipShape(coverShape)
                    }
                }
                .overlay {
                    coverShape.strokeBorder(
                        isSelected
                            ? LinearGradient(colors: [activeSpec.crown, activeSpec.body], startPoint: .top, endPoint: .bottom)
                            : LinearGradient(
                                colors: [isDark ? Color.white.opacity(0.24) : Color.white.opacity(0.90), rimColor],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                        lineWidth: isSelected ? 2.2 : 0.95
                    )
                }
                .frame(width: caseWidth, height: frameSize.height)
                .shadow(color: .black.opacity(isDark ? 0.34 : 0.12), radius: 2.2, x: 1.5, y: 0)

            // Twin sculpted white-jade clasps bridging the slipcase flap seam (`双白玉别子`)
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                WeftJadeClaspPinView(isDark: isDark, scale: 0.92)
                Spacer(minLength: 0)
                WeftJadeClaspPinView(isDark: isDark, scale: 0.92)
                Spacer(minLength: 0)
            }
            .frame(height: frameSize.height)
            .offset(x: caseWidth - 10)
        }
        .frame(width: frameSize.width, height: frameSize.height)
    }

    // MARK: 7. 宋锦鎏金封缄玉匣（压缩归档包）

    func sealedArchiveCasketCard(extensionLabel: String, activeSpec: JadeMaterial.OpticalSpec) -> some View {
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
