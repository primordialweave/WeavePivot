import AppKit
import SwiftUI
import WeaveDesignSystem
import WeaveMediaUI

struct AssetBundlePreviewEntry: Identifiable {
    let index: Int
    let url: URL
    let thumbnail: NSImage?

    var id: Int { index }
    var filename: String { url.lastPathComponent }
}

/// Shows the file-group slipcase or a single-file preview with navigation at its edges.
struct AssetBundlePreview<Detail: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.jadeForceOpaqueFallback) private var forceOpaqueFallback
    @State private var hoveredIndex: Int?

    let entries: [AssetBundlePreviewEntry]
    let selectedIndex: Int?
    let canMovePrevious: Bool
    let canMoveNext: Bool
    let localize: (String) -> String
    let onPreview: (Int) -> Void
    let onMovePrevious: () -> Void
    let onMoveNext: () -> Void
    let onShowOverview: () -> Void
    @ViewBuilder let detail: () -> Detail

    private var isDark: Bool { colorScheme == .dark }
    private var title: String? {
        (entries.first { $0.index == hoveredIndex } ?? entries.first)?.filename
    }

    var body: some View {
        Group {
            if selectedIndex != nil {
                detailWorkspace
            } else {
                GeometryReader { geometry in
                    artwork(
                        width: min(720, max(1, geometry.size.width - 36)),
                        height: min(440, max(1, geometry.size.height - 36))
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .onChange(of: selectedIndex) { hoveredIndex = nil }
    }

    private var detailWorkspace: some View {
        HStack(spacing: JadeSpacing.xs) {
            previousButton(size: 36)
                .accessibilityIdentifier("asset.bundle.detail.previous")
                .frame(width: 40)

            detail()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipShape(.rect(cornerRadius: 12))
                .jadeSurface(.inset, radius: 12)

            VStack(spacing: JadeSpacing.xs) {
                Spacer(minLength: 0)
                    .frame(height: 36)
                nextButton(size: 36)
                    .accessibilityIdentifier("asset.bundle.detail.next")
                JadeIconButton(icon: .grid, title: localize("asset.bundle.overview"), size: 36, action: onShowOverview)
                    .accessibilityIdentifier("asset.bundle.detail.overview")
            }
            .frame(width: 40)
        }
        .padding(JadeSpacing.sm)
    }

    private func artwork(width: CGFloat, height: CGFloat) -> some View {
        let edgeDepth: CGFloat = 22
        let availableWidth = max(1, width - edgeDepth)
        let cover = WeftSlipcaseCoverShape(cornerRadius: 18, rightCornerRadius: 9)
        let brocade: [Color] = isDark
            ? [Color(red: 0.098, green: 0.172, blue: 0.168), Color(red: 0.056, green: 0.112, blue: 0.114)]
            : [Color(red: 0.855, green: 0.916, blue: 0.900), Color(red: 0.765, green: 0.852, blue: 0.828)]
        let spine: [Color] = isDark
            ? [Color(red: 0.062, green: 0.120, blue: 0.118), Color(red: 0.095, green: 0.168, blue: 0.162)]
            : [Color(red: 0.21, green: 0.40, blue: 0.37), Color(red: 0.15, green: 0.32, blue: 0.30)]
        let warmGold = Color(red: 214.0 / 255.0, green: 174.0 / 255.0, blue: 102.0 / 255.0)

        return ZStack(alignment: .leading) {
            WeftSteppedFolioEdgesView(
                isDark: isDark, width: width, height: height, stepDepth: edgeDepth, leafCount: entries.count
            )

            cover.fill(LinearGradient(colors: brocade, startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay {
                    if !reduceTransparency && !forceOpaqueFallback {
                        Path { path in
                            for x in stride(from: CGFloat(22), to: availableWidth, by: 14) {
                                path.move(to: CGPoint(x: x, y: 0))
                                path.addLine(to: CGPoint(x: x, y: height))
                            }
                        }
                        .stroke(JadePalette.ink.opacity(0.06), lineWidth: 0.65)
                    }
                }
                .overlay(alignment: .leading) {
                    Rectangle()
                        .fill(LinearGradient(colors: spine, startPoint: .leading, endPoint: .trailing))
                        .frame(width: 17)
                        .overlay(alignment: .trailing) {
                            Rectangle().fill(warmGold.opacity(0.43)).frame(width: 1)
                        }
                }
                .clipShape(cover)
                .overlay {
                    cover.strokeBorder(warmGold.opacity(isDark ? 0.53 : 0.42), lineWidth: 1)
                }
                .overlay(alignment: .trailing) {
                    VStack(spacing: 112) {
                        WeftJadeClaspPinView(isDark: isDark, scale: 1.45)
                        WeftJadeClaspPinView(isDark: isDark, scale: 1.45)
                    }
                    .offset(x: 8)
                }
                .frame(width: availableWidth, height: height)
                .shadow(color: .black.opacity(isDark ? 0.40 : 0.15), radius: 9, y: 3)
                .allowsHitTesting(false)
                .accessibilityHidden(true)

            VStack(spacing: 10) {
                fan(width: availableWidth, height: height)

                if let title {
                    JadeAssetTitlePlaque(title: title, size: .standard, maxWidth: min(330, availableWidth * 0.62))
                }
            }
            .frame(width: availableWidth, height: height)
            .overlay {
                overviewNavigation
            }
        }
        .frame(width: width, height: height)
        .onChange(of: entries.map(\.id)) { hoveredIndex = nil }
    }

    private func fan(width: CGFloat, height: CGFloat) -> some View {
        let tileWidth = max(1, min(232, width * 0.30, (height - 38) * 1.3))
        let tileHeight = max(1, min(210, height * 0.59, tileWidth * 0.82))
        let lead = entries.first
        let ordered = entries.filter { $0.index != lead?.index } + (lead.map { [$0] } ?? [])

        return ZStack {
            ForEach(ordered) { entry in
                let position = fanPosition(for: entry, ordered: ordered, lead: lead?.index)
                let hovered = hoveredIndex == entry.index
                let shape = RoundedRectangle(cornerRadius: 10)
                Button {
                    onPreview(entry.index)
                } label: {
                    WeftSlipcasePreviewTileView(
                        path: entry.url.path,
                        thumbnail: entry.thumbnail,
                        size: CGSize(width: tileWidth, height: tileHeight),
                        isDark: isDark,
                        cornerRadius: 10,
                        playBadgeDiameter: 34
                    )
                    .overlay {
                        shape.strokeBorder(JadePalette.gemMid, lineWidth: hovered ? 2 : 0)
                    }
                    .contentShape(shape)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(entry.filename)
                .scaleEffect(reduceMotion ? 1 : (hovered ? 1.05 : (position == 0 ? 1 : 0.91)))
                .rotationEffect(.degrees(hovered && !reduceMotion ? 0 : Double(position) * 9))
                .offset(x: CGFloat(position) * tileWidth * 0.64,
                        y: hovered && !reduceMotion ? -5 : (position == 0 ? -3 : 4))
                .zIndex(hovered ? 2 : (position == 0 ? 1 : 0))
                .onHover { entered in
                    if entered {
                        hoveredIndex = entry.index
                    } else if hoveredIndex == entry.index {
                        hoveredIndex = nil
                    }
                }
                .animation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion), value: hovered)
            }
        }
        .frame(height: tileHeight + 40)
    }

    private func fanPosition(for entry: AssetBundlePreviewEntry, ordered: [AssetBundlePreviewEntry], lead: Int?) -> Int {
        if entry.index == lead { return ordered.count == 2 ? 1 : 0 }
        return entry.index == ordered.first?.index ? -1 : 1
    }

    private var overviewNavigation: some View {
        HStack {
            previousButton(size: 38)
            Spacer(minLength: 0)
            nextButton(size: 38)
        }
        .padding(.horizontal, 26)
    }

    private func previousButton(size: CGFloat) -> some View {
        JadeIconButton(icon: .arrowLeft, title: localize("asset.bundle.previous"), size: size, action: onMovePrevious)
            .disabled(!canMovePrevious)
    }

    private func nextButton(size: CGFloat) -> some View {
        JadeIconButton(icon: .arrowRight, title: localize("asset.bundle.next"), size: size, action: onMoveNext)
            .disabled(!canMoveNext)
    }
}
