import AppKit
import SwiftUI
import WeavePluginKit
import WeaveKernelCore
import WeaveDesignSystem
import WeaveMediaUI


extension WeftArtifactBodyView {
    // MARK: 5. 如意玄金牌（链接 / 网页）

    func jadeLinkPlaqueCard(activeSpec: JadeMaterial.OpticalSpec) -> some View {
        let shape = WeftNotchedPlaqueShape()
        let plaqueColors: [Color] = [
            Color(red: 27.0 / 255.0, green: 24.0 / 255.0, blue: 31.0 / 255.0),
            Color(red: 14.0 / 255.0, green: 14.0 / 255.0, blue: 18.0 / 255.0)
        ]
        let rimColor = warmGold.opacity(0.58)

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
                        // Off-center jade-gold luster (`温润玄金光晕`)
                        if !reduceTransparency {
                            RadialGradient(
                                colors: [brightGold.opacity(0.16), .clear],
                                center: UnitPoint(x: 0.34, y: 0.18),
                                startRadius: 2,
                                endRadius: 72
                            )
                            .clipShape(shape)
                        }

                        // Double-incised gold relief border (`减地起阳双勾线`)
                        WeftNotchedPlaqueShape(insetAmount: 3.8)
                            .strokeBorder(rimColor.opacity(0.62), lineWidth: 0.75)
                        WeftNotchedPlaqueShape(insetAmount: 6.2)
                            .strokeBorder(rimColor.opacity(0.26), lineWidth: 0.45)

                        // Short antique-gold silk cord threading into the crown eyelet (`金丝穿孔`)
                        Capsule(style: .continuous)
                            .fill(LinearGradient(colors: [brightGold, warmGold], startPoint: .top, endPoint: .bottom))
                            .frame(width: 2.0, height: 15.0)
                            .padding(.top, 1.5)
                            .allowsHitTesting(false)

                        Circle()
                            .fill(ObsidianGoldPalette.shell)
                            .overlay(Circle().strokeBorder(brightGold.opacity(0.82), lineWidth: 0.9))
                            .frame(width: 5.5, height: 5.5)
                            .padding(.top, 14.5)

                        VStack(spacing: 4) {
                            Spacer(minLength: 24)
                            HStack(spacing: 4.5) {
                                JadeIcon(
                                    name: .link,
                                    size: 13.0,
                                    style: .engraved,
                                    monochromeColor: brightGold
                                )
                                JadeAssetTitlePlaque(title: domain, size: .compact)
                            }
                            if !path.isEmpty && path != "/" {
                                Text(path)
                                    .font(.system(size: 9.2, design: .monospaced))
                                    .foregroundStyle(ObsidianGoldPalette.secondaryText)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.center)
                            }
                            Spacer(minLength: 3)
                            // Delicate bottom Ruyi gold cloud flourish (`如意金云纹`)
                            HStack(spacing: 3) {
                                Circle().fill(warmGold.opacity(0.68)).frame(width: 2.5, height: 2.5)
                                Path { p in
                                    p.move(to: CGPoint(x: 0, y: 3))
                                    p.addQuadCurve(to: CGPoint(x: 8, y: 0.5), control: CGPoint(x: 4, y: 4.5))
                                    p.addQuadCurve(to: CGPoint(x: 16, y: 3), control: CGPoint(x: 12, y: 4.5))
                                }
                                .stroke(brightGold.opacity(0.88), style: StrokeStyle(lineWidth: 0.9, lineCap: .round))
                                .frame(width: 16, height: 4)
                                Circle().fill(warmGold.opacity(0.68)).frame(width: 2.5, height: 2.5)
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
                        ? LinearGradient(colors: [brightGold, warmGold], startPoint: .top, endPoint: .bottom)
                        : LinearGradient(
                            colors: [brightGold.opacity(0.55), rimColor],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                    lineWidth: isSelected ? 2.2 : 1.0
                )
            }
            .frame(width: frameSize.width, height: frameSize.height)
    }

    // MARK: 6. 玄锦鎏金 · 线装古籍函套（本地文件 / 文件夹）

    func threadBoundFolioCard(isDirectory: Bool, activeSpec: JadeMaterial.OpticalSpec, isTransportStream: Bool = false) -> some View {
        let shape = WeftTabbedFolioShape(hasIndexTab: isDirectory)
        let coverColors: [Color] = [
            Color(red: 24.0 / 255.0, green: 23.0 / 255.0, blue: 28.0 / 255.0),
            Color(red: 15.0 / 255.0, green: 15.0 / 255.0, blue: 19.0 / 255.0)
        ]
        let spineColors: [Color] = [
            Color(red: 36.0 / 255.0, green: 30.0 / 255.0, blue: 22.0 / 255.0),
            Color(red: 20.0 / 255.0, green: 18.0 / 255.0, blue: 16.0 / 255.0)
        ]
        let cornerCapColor = warmGold.opacity(0.24)
        let foreEdgeColors: [Color] = [
            Color(red: 56.0 / 255.0, green: 49.0 / 255.0, blue: 38.0 / 255.0),
            Color(red: 36.0 / 255.0, green: 32.0 / 255.0, blue: 26.0 / 255.0)
        ]
        let stitchColor = brightGold.opacity(0.88)
        let rimColor = warmGold.opacity(0.48)
        let spineWidth: CGFloat = 17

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
                        // Deep brocade four-eye thread-bound book spine (`深玄锦四眼线装书脊` — flush at x=0!)
                        ZStack(alignment: .trailing) {
                            LinearGradient(colors: spineColors, startPoint: .leading, endPoint: .trailing)

                            // Top & bottom brocade corner protectors (`上下锦包角`)
                            VStack {
                                Rectangle()
                                    .fill(cornerCapColor)
                                    .frame(height: 9)
                                    .overlay(alignment: .bottom) {
                                        Rectangle().fill(stitchColor.opacity(0.35)).frame(height: 0.5)
                                    }
                                Spacer(minLength: 0)
                                Rectangle()
                                    .fill(cornerCapColor)
                                    .frame(height: 9)
                                    .overlay(alignment: .top) {
                                        Rectangle().fill(stitchColor.opacity(0.35)).frame(height: 0.5)
                                    }
                            }
                            .padding(.top, isDirectory ? 7 : 0)

                            HStack(spacing: 0) {
                                Spacer(minLength: 0)
                                Rectangle().fill(Color.black.opacity(0.24)).frame(width: 1.0)
                                Rectangle()
                                    .fill(warmGold.opacity(0.30))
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

                        // Right cover + visual thumbnail preview and shared title plaque
                        if !isDirectory, let thumbnail {
                            let icon = JadeIconName.forAsset(asset)
                            let isVideo = isTransportStream || icon == .video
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

                                JadeAssetTitlePlaque(title: asset.preferredDisplayTitle, size: .compact)
                            }
                            .padding(.top, 14)
                            .padding(.bottom, 6)
                            .padding(.horizontal, 6.5)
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

                                JadeAssetTitlePlaque(title: asset.preferredDisplayTitle, size: .compact)
                                Spacer(minLength: 5)
                            }
                            .padding(.horizontal, 8)
                            .frame(maxWidth: .infinity)
                        }

                        // Right fore-edge page stack (`书口页纹`)
                        ZStack {
                            LinearGradient(colors: foreEdgeColors, startPoint: .leading, endPoint: .trailing)
                            VStack(spacing: 3.2) {
                                ForEach(0..<12, id: \.self) { _ in
                                    Rectangle()
                                        .fill(Color.black.opacity(0.32))
                                        .frame(height: 0.45)
                                }
                            }
                            .padding(.vertical, 7)
                        }
                        .frame(width: 3.0)
                        .overlay(alignment: .leading) {
                            Rectangle().fill(warmGold.opacity(0.32)).frame(width: 0.5)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .clipShape(shape)
                }
            }
            .overlay {
                shape.strokeBorder(
                    isSelected
                        ? LinearGradient(colors: [brightGold, warmGold], startPoint: .top, endPoint: .bottom)
                        : LinearGradient(
                            colors: [brightGold.opacity(0.36), rimColor],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                    lineWidth: isSelected ? 2.2 : 0.95
                )
            }
            .frame(width: frameSize.width, height: frameSize.height)
    }

    // MARK: 6B. 乌金玉别书函 · 一函多册（多文件原子文件组）

    func folioSlipcaseCard(fileCount: Int, activeSpec: JadeMaterial.OpticalSpec) -> some View {
        let stepDepth: CGFloat = 10.5
        let caseWidth = max(40, frameSize.width - stepDepth)
        let coverShape = WeftSlipcaseCoverShape(cornerRadius: 8.5, rightCornerRadius: 4.5)
        let brocadeColors: [Color] = [
            Color(red: 25.0 / 255.0, green: 23.0 / 255.0, blue: 28.0 / 255.0),
            Color(red: 15.0 / 255.0, green: 14.0 / 255.0, blue: 18.0 / 255.0)
        ]
        let trimBandColors: [Color] = [
            Color(red: 36.0 / 255.0, green: 30.0 / 255.0, blue: 22.0 / 255.0),
            Color(red: 22.0 / 255.0, green: 19.0 / 255.0, blue: 16.0 / 255.0)
        ]
        let rimColor = warmGold.opacity(0.50)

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
            // Right-peeking stepped multi-folio pages (`叠层宣纸书口`; obsidian-gold cream-gold via environment palette!)
            WeftSteppedFolioEdgesView(
                isDark: true,
                width: frameSize.width,
                height: frameSize.height,
                stepDepth: stepDepth,
                leafCount: isMasked ? 3 : min(max(badgeCount, 2), 3)
            )

            // Main obsidian-brocade slipcase cover (`乌金黛锦函套`)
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
                                .stroke(warmGold.opacity(0.045), lineWidth: 0.6)
                                .allowsHitTesting(false)
                            }

                            HStack(spacing: 0) {
                                // Left wrapped brocade edge trim (`包角锦边`)
                                Rectangle()
                                    .fill(LinearGradient(colors: trimBandColors, startPoint: .leading, endPoint: .trailing))
                                    .frame(width: 9)
                                    .overlay(alignment: .trailing) {
                                        Rectangle()
                                            .fill(warmGold.opacity(0.42))
                                            .frame(width: 0.75)
                                    }

                                VStack(spacing: 5) {
                                    Spacer(minLength: 14)

                                    // Fanned miniature real-file previews with depth attenuation
                                    let resolvedThumbs: [NSImage?] = previewPaths.map { path in
                                        bundleThumbnails[path] ?? (path == previewPaths.first ? thumbnail : nil)
                                    }
                                    let hasAnyRealPreview = resolvedThumbs.contains(where: { $0 != nil })
                                    let fanSlots: [(index: Int, x: CGFloat, y: CGFloat, angle: Double, scale: CGFloat, depthOpacity: Double)] = {
                                        switch previewPaths.count {
                                        case 3:
                                            return [
                                                (1, -18, 2.2, -9.5, 0.90, 0.84),
                                                (2, 18, 2.2, 9.5, 0.90, 0.84),
                                                (0, 0, -1.2, 0.0, 1.0, 1.0)
                                            ]
                                        case 2:
                                            return [
                                                (1, -12, 1.8, -7.5, 0.92, 0.86),
                                                (0, 9, -1.0, 4.0, 1.0, 1.0)
                                            ]
                                        default:
                                            return previewPaths.indices.map { ($0, 0, 0, 0, 1.0, 1.0) }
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
                                                    isDark: true,
                                                    cornerRadius: 4.0,
                                                    playBadgeDiameter: 14
                                                )
                                                .scaleEffect(slot.scale)
                                                .opacity(slot.depthOpacity)
                                                .offset(x: slot.x, y: slot.y)
                                                .rotationEffect(.degrees(slot.angle))
                                            } else {
                                                let icon = JadeFileIconCache.shared.icon(forFilePath: path)
                                                Image(nsImage: icon)
                                                    .resizable()
                                                    .scaledToFit()
                                                    .frame(width: 25, height: 25)
                                                    .scaleEffect(slot.scale)
                                                    .opacity(slot.depthOpacity)
                                                    .offset(x: slot.x * 0.62, y: slot.y)
                                                    .rotationEffect(.degrees(slot.angle * 0.8))
                                                    .shadow(color: .black.opacity(0.42), radius: 2, y: 1)
                                            }
                                        }
                                    }
                                    .frame(height: hasAnyRealPreview ? 36 : 29)

                                    HStack(spacing: 4) {
                                        JadeAssetTitlePlaque(title: leadTitle, size: .compact)
                                            .layoutPriority(1)
                                        Text("×\(badgeCount)")
                                            .font(.system(size: 9.2, weight: .bold, design: .monospaced))
                                            .foregroundStyle(Color(red: 0.16, green: 0.10, blue: 0.03))
                                            .padding(.horizontal, 4.5)
                                            .padding(.vertical, 1)
                                            .background(
                                                Capsule()
                                                    .fill(LinearGradient(colors: [brightGold, warmGold], startPoint: .top, endPoint: .bottom))
                                            )
                                            .overlay {
                                                Capsule()
                                                    .strokeBorder(Color.white.opacity(0.28), lineWidth: 0.55)
                                            }
                                            .fixedSize(horizontal: true, vertical: false)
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
                            ? LinearGradient(colors: [brightGold, warmGold], startPoint: .top, endPoint: .bottom)
                            : LinearGradient(
                                colors: [brightGold.opacity(0.36), rimColor],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                        lineWidth: isSelected ? 2.2 : 0.95
                    )
                }
                .frame(width: caseWidth, height: frameSize.height)
                .shadow(color: .black.opacity(0.38), radius: 2.2, x: 1.5, y: 0)

            // Twin sculpted ivory-gold toggle clasp pins with silk loops (`双玉金别子`)
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                WeftJadeClaspPinView(isDark: true, scale: 0.92)
                Spacer(minLength: 0)
                WeftJadeClaspPinView(isDark: true, scale: 0.92)
                Spacer(minLength: 0)
            }
            .frame(height: frameSize.height)
            .offset(x: caseWidth - 10)
        }
        .frame(width: frameSize.width, height: frameSize.height)
    }

    // MARK: 7. 八棱乌漆鎏金宝匣（压缩归档包）

    func sealedArchiveCasketCard(extensionLabel: String, activeSpec: JadeMaterial.OpticalSpec) -> some View {
        let currentTheme = theme
        let shape = WeftCasketBevelShape(chamfer: 8.5)
        let casketColors = currentTheme.casketLidColors
        let ribbonColors = currentTheme.casketRibbonColors
        let rimColor = warmGold.opacity(0.60)

        return shape
            .fill(LinearGradient(colors: casketColors, startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay {
                if isMasked {
                    cloudSilkMistInterior
                        .clipShape(shape)
                } else {
                    ZStack {
                        // Whisper-subtle obsidian silk brocade diamond weave (`暗锦菱格纹`)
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
                            .stroke(warmGold.opacity(0.055), lineWidth: 0.6)
                            .allowsHitTesting(false)
                        }

                        // Inner beveled gold inlay + 4 antique-gold corner brass brackets (`四隅鎏金包角`)
                        WeftCasketBevelShape(chamfer: 6.0, insetAmount: 5.0)
                            .strokeBorder(rimColor.opacity(0.50), lineWidth: 0.7)

                        Path { p in
                            let c: CGFloat = 8.5
                            let arm: CGFloat = 11
                            let w = frameSize.width
                            let h = frameSize.height
                            p.move(to: CGPoint(x: 2, y: c + arm))
                            p.addLine(to: CGPoint(x: 2, y: c))
                            p.addLine(to: CGPoint(x: c, y: 2))
                            p.addLine(to: CGPoint(x: c + arm, y: 2))

                            p.move(to: CGPoint(x: w - c - arm, y: 2))
                            p.addLine(to: CGPoint(x: w - c, y: 2))
                            p.addLine(to: CGPoint(x: w - 2, y: c))
                            p.addLine(to: CGPoint(x: w - 2, y: c + arm))

                            p.move(to: CGPoint(x: w - 2, y: h - c - arm))
                            p.addLine(to: CGPoint(x: w - 2, y: h - c))
                            p.addLine(to: CGPoint(x: w - c, y: h - 2))
                            p.addLine(to: CGPoint(x: w - c - arm, y: h - 2))

                            p.move(to: CGPoint(x: c + arm, y: h - 2))
                            p.addLine(to: CGPoint(x: c, y: h - 2))
                            p.addLine(to: CGPoint(x: 2, y: h - c))
                            p.addLine(to: CGPoint(x: 2, y: h - c - arm))
                        }
                        .stroke(brightGold.opacity(0.68), style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
                        .allowsHitTesting(false)

                        // Crimson-lacquer silk cross-ribbon (`朱漆织金十字锦带`) with crossing shadow
                        Rectangle()
                            .fill(LinearGradient(colors: ribbonColors, startPoint: .top, endPoint: .bottom))
                            .frame(height: 8.5)
                            .overlay {
                                VStack {
                                    Rectangle().fill(warmGold.opacity(0.42)).frame(height: 0.55)
                                    Spacer()
                                    Rectangle().fill(warmGold.opacity(0.42)).frame(height: 0.55)
                                }
                            }
                        Rectangle()
                            .fill(LinearGradient(colors: ribbonColors, startPoint: .leading, endPoint: .trailing))
                            .frame(width: 8.5)
                            .overlay {
                                HStack {
                                    Rectangle().fill(warmGold.opacity(0.42)).frame(width: 0.55)
                                    Spacer()
                                    Rectangle().fill(warmGold.opacity(0.42)).frame(width: 0.55)
                                }
                            }
                            .shadow(color: .black.opacity(0.32), radius: 1.8, x: 0.9, y: 0)

                        VStack(spacing: 5) {
                            Spacer(minLength: 16)
                            // Sculpted 8-sided octagonal wax/gold seal (`八棱鎏金封缄`)
                            ZStack {
                                WeftOctagonalSealShape()
                                    .fill(
                                        LinearGradient(
                                            colors: [brightGold, warmGold, deepGold],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                    )
                                    .frame(width: 31, height: 31)
                                    .overlay {
                                        WeftOctagonalSealShape(insetAmount: 2.4)
                                            .strokeBorder(Color(red: 0.48, green: 0.16, blue: 0.10).opacity(0.68), lineWidth: 0.75)
                                    }
                                    .overlay {
                                        WeftOctagonalSealShape()
                                            .strokeBorder(Color.white.opacity(0.65), lineWidth: 0.75)
                                    }
                                    .shadow(color: .black.opacity(0.30), radius: 3, y: 1.6)

                                Text(extensionLabel)
                                    .font(.system(size: 8.2, weight: .heavy, design: .monospaced))
                                    .foregroundStyle(Color(red: 0.24, green: 0.11, blue: 0.04))
                            }
                            .frame(height: 32)

                            JadeAssetTitlePlaque(title: asset.preferredDisplayTitle, size: .compact)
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
                        ? LinearGradient(colors: [brightGold, warmGold], startPoint: .top, endPoint: .bottom)
                        : LinearGradient(
                            colors: [brightGold.opacity(0.50), rimColor],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                    lineWidth: isSelected ? 2.2 : 1.0
                )
            }
            .frame(width: frameSize.width, height: frameSize.height)
    }

    // MARK: 7B. 影戏胶片光匣（视频文件）

    func filmReelCard(extensionLabel: String) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        return Group {
            if isMasked {
                shape
                    .fill(Color.clear)
                    .overlay {
                        cloudSilkMistInterior
                            .clipShape(shape)
                    }
                    .overlay {
                        shape.strokeBorder(
                            isSelected
                                ? LinearGradient(colors: [brightGold, warmGold], startPoint: .top, endPoint: .bottom)
                                : LinearGradient(colors: [brightGold.opacity(0.45), warmGold.opacity(0.30)], startPoint: .top, endPoint: .bottom),
                            lineWidth: isSelected ? 2.2 : 1.0
                        )
                    }
            } else {
                WeftFilmReelArtifactView(
                    thumbnail: thumbnail,
                    extensionLabel: extensionLabel,
                    title: asset.preferredDisplayTitle,
                    isCompact: true,
                    theme: theme,
                    reduceTransparency: reduceTransparency
                )
                .overlay {
                    if isSelected {
                        shape.strokeBorder(
                            LinearGradient(colors: [brightGold, warmGold], startPoint: .top, endPoint: .bottom),
                            lineWidth: 2.2
                        )
                    }
                }
            }
        }
        .frame(width: frameSize.width, height: frameSize.height)
    }

    // MARK: 7C. 律吕黑胶玉盘（音频文件）

    func acousticJadeDiscCard(extensionLabel: String) -> some View {
        let discDiameter = min(frameSize.width - 14, frameSize.height - 28)
        return VStack(spacing: 4) {
            Spacer(minLength: 10)
            if isMasked {
                Circle()
                    .fill(Color.clear)
                    .overlay {
                        cloudSilkMistInterior
                            .clipShape(Circle())
                    }
                    .overlay {
                        Circle()
                            .strokeBorder(
                                isSelected
                                    ? LinearGradient(colors: [brightGold, warmGold], startPoint: .top, endPoint: .bottom)
                                    : LinearGradient(colors: [brightGold.opacity(0.48), warmGold.opacity(0.30)], startPoint: .top, endPoint: .bottom),
                                lineWidth: isSelected ? 2.2 : 1.0
                            )
                    }
                    .frame(width: discDiameter, height: discDiameter)
            } else {
                WeftAcousticJadeDiscView(
                    extensionLabel: extensionLabel,
                    title: asset.preferredDisplayTitle,
                    isCompact: true,
                    theme: theme,
                    reduceTransparency: reduceTransparency
                )
                .frame(width: discDiameter, height: discDiameter)
                .overlay {
                    if isSelected {
                        Circle()
                            .strokeBorder(
                                LinearGradient(colors: [brightGold, warmGold], startPoint: .top, endPoint: .bottom),
                                lineWidth: 2.2
                            )
                    }
                }
                JadeAssetTitlePlaque(title: asset.preferredDisplayTitle, size: .compact, maxWidth: frameSize.width - 12)
            }
            Spacer(minLength: 2)
        }
        .frame(width: frameSize.width, height: frameSize.height)
    }

    // MARK: 8. 玄曜雾屏（迷雾隐匿态）

    var cloudSilkMistInterior: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 22.0 / 255.0, green: 21.0 / 255.0, blue: 26.0 / 255.0),
                    Color(red: 13.0 / 255.0, green: 13.0 / 255.0, blue: 17.0 / 255.0)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            if !reduceTransparency {
                RadialGradient(
                    colors: [warmGold.opacity(0.10), .clear],
                    center: .center,
                    startRadius: 4,
                    endRadius: 58
                )
                .allowsHitTesting(false)

                WeftCloudVeilArcShape()
                    .stroke(
                        warmGold.opacity(0.19),
                        style: StrokeStyle(lineWidth: 0.8, lineCap: .round)
                    )
                    .allowsHitTesting(false)
            }
            VStack(spacing: 4) {
                JadeIcon(name: .mistVeil, size: 22, style: .engraved, monochromeColor: brightGold)
                Text(MistShieldMask.fixedPlaceholder)
                    .font(JadeTypography.micro)
                    .foregroundStyle(ObsidianGoldPalette.secondaryText)
                    .lineLimit(1)
            }
            .padding(8)
        }
    }
}
