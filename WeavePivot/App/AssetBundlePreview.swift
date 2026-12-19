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
    @State private var detailEntered = false
    @State private var overviewEntered = true
    @State private var pageSlideOffset: CGFloat = 0
    @State private var pageSlideOpacity: Double = 1
    @State private var pageSlideAnimating = false
    @State private var pageSlideTask: Task<Void, Never>?

    let entries: [AssetBundlePreviewEntry]
    var totalCount: Int = 0
    var overviewOffset: Int = 0
    let selectedIndex: Int?
    let canMovePrevious: Bool
    let canMoveNext: Bool
    let localize: (String) -> String
    let onPreview: (Int) -> Void
    let onMovePrevious: () -> Void
    let onMoveNext: () -> Void
    var onJumpToOverviewOffset: ((Int) -> Void)? = nil
    let onShowOverview: () -> Void
    @ViewBuilder let detail: () -> Detail

    private var isDark: Bool { colorScheme == .dark }
    private var opaqueBackdrop: Bool { reduceTransparency || forceOpaqueFallback }
    private var effectiveTotalCount: Int { max(totalCount, entries.count) }
    private var activeEntry: AssetBundlePreviewEntry? {
        entries.first { $0.index == hoveredIndex } ?? entries.first
    }

    var body: some View {
        // Keep `detailWorkspace` / `QLPreviewView` un-wrapped by removal transitions so AppKit QuickLook
        // releases synchronously when switching to source views or returning to the slipcase overview;
        // apply pure-GPU arrival glides (`PAT-HERO`) directly on the active stage instead.
        ZStack {
            if selectedIndex != nil {
                detailWorkspace
            } else {
                GeometryReader { geometry in
                    artwork(
                        width: min(760, max(1, geometry.size.width - 44)),
                        height: min(468, max(1, geometry.size.height - 40))
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .animation(
                    overviewEntered
                        ? JadeMotion.resolve(JadeMotion.deckSwitch, reduceMotion: reduceMotion)
                        : nil
                ) { view in
                    view
                        .scaleEffect((overviewEntered || reduceMotion) ? 1.0 : 1.018, anchor: .center)
                        .opacity((overviewEntered || reduceMotion) ? 1.0 : 0.72)
                }
            }
        }
        .onChange(of: selectedIndex) { oldIndex, newIndex in
            hoveredIndex = nil
            if oldIndex == nil, newIndex != nil {
                triggerDetailEntrance()
            } else if oldIndex != nil, newIndex == nil {
                cancelPageSlide()
                triggerOverviewEntrance()
            } else if let oldIndex, let newIndex, oldIndex != newIndex {
                triggerDirectionalPageGlide(direction: newIndex > oldIndex ? 1 : -1)
            }
        }
        .onDisappear {
            cancelPageSlide()
        }
    }

    private func cancelPageSlide() {
        pageSlideTask?.cancel()
        pageSlideTask = nil
        pageSlideAnimating = false
        pageSlideOffset = 0
        pageSlideOpacity = 1
    }

    private func triggerDetailEntrance() {
        cancelPageSlide()
        guard !reduceMotion else {
            detailEntered = true
            return
        }
        detailEntered = false
        pageSlideTask = Task { @MainActor in
            await Task.yield()
            guard !Task.isCancelled else { return }
            detailEntered = true
        }
    }

    private func triggerOverviewEntrance() {
        guard !reduceMotion else {
            overviewEntered = true
            return
        }
        overviewEntered = false
        pageSlideTask = Task { @MainActor in
            await Task.yield()
            guard !Task.isCancelled else { return }
            overviewEntered = true
        }
    }

    private func triggerDirectionalPageGlide(direction: CGFloat) {
        cancelPageSlide()
        guard !reduceMotion else { return }
        pageSlideAnimating = false
        pageSlideOffset = direction * 18
        pageSlideOpacity = 0.72
        pageSlideTask = Task { @MainActor in
            await Task.yield()
            guard !Task.isCancelled else { return }
            pageSlideAnimating = true
            pageSlideOffset = 0
            pageSlideOpacity = 1.0
        }
    }

    private var detailWorkspace: some View {
        HStack(spacing: JadeSpacing.xs) {
            previousButton(size: 36)
                .accessibilityIdentifier("asset.bundle.detail.previous")
                .frame(width: 40)

            detail()
                .animation(
                    pageSlideAnimating
                        ? JadeMotion.resolve(JadeMotion.heroPage, reduceMotion: reduceMotion)
                        : nil
                ) { view in
                    view
                        .offset(x: reduceMotion ? 0 : pageSlideOffset)
                        .opacity(reduceMotion ? 1.0 : pageSlideOpacity)
                }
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
        .animation(
            detailEntered
                ? JadeMotion.resolve(JadeMotion.deckSwitch, reduceMotion: reduceMotion)
                : nil
        ) { view in
            view
                .offset(y: (detailEntered || reduceMotion) ? 0 : 6)
                .opacity((detailEntered || reduceMotion) ? 1.0 : 0.76)
        }
    }

    private func artwork(width: CGFloat, height: CGFloat) -> some View {
        let edgeDepth: CGFloat = 24
        let availableWidth = max(1, width - edgeDepth)
        let cover = WeftSlipcaseCoverShape(cornerRadius: 20, rightCornerRadius: 10)
        let brocade: [Color] = isDark
            ? [
                Color(red: 0.122, green: 0.210, blue: 0.198),
                Color(red: 0.084, green: 0.154, blue: 0.150),
                Color(red: 0.052, green: 0.104, blue: 0.106)
            ]
            : [
                Color(red: 0.908, green: 0.954, blue: 0.938),
                Color(red: 0.842, green: 0.908, blue: 0.888),
                Color(red: 0.752, green: 0.844, blue: 0.818)
            ]
        let spine: [Color] = isDark
            ? [Color(red: 0.054, green: 0.108, blue: 0.108), Color(red: 0.098, green: 0.174, blue: 0.168)]
            : [Color(red: 0.18, green: 0.37, blue: 0.34), Color(red: 0.13, green: 0.29, blue: 0.27)]
        let warmGold = Color(red: 214.0 / 255.0, green: 174.0 / 255.0, blue: 102.0 / 255.0)
        let rimAccent = isDark ? warmGold.opacity(0.55) : Color(red: 0.17, green: 0.38, blue: 0.34).opacity(0.36)

        return ZStack(alignment: .leading) {
            WeftSteppedFolioEdgesView(
                isDark: isDark,
                width: width,
                height: height,
                stepDepth: edgeDepth,
                leafCount: min(max(effectiveTotalCount, 2), 3)
            )

            // Song-brocade slipcase cover (`宋锦玉别函套`)
            cover
                .fill(LinearGradient(colors: brocade, startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay {
                    if !opaqueBackdrop {
                        // Whisper-subtle vertical brocade warp lines
                        Path { path in
                            for x in stride(from: CGFloat(28), to: availableWidth - 10, by: 20) {
                                path.move(to: CGPoint(x: x, y: 0))
                                path.addLine(to: CGPoint(x: x, y: height))
                            }
                        }
                        .stroke(
                            isDark ? Color.white.opacity(0.028) : Color(red: 0.14, green: 0.34, blue: 0.30).opacity(0.034),
                            lineWidth: 0.65
                        )

                        // Soft top luminous silk sheen
                        LinearGradient(
                            colors: [
                                Color.white.opacity(isDark ? 0.065 : 0.36),
                                .clear
                            ],
                            startPoint: .top,
                            endPoint: .center
                        )

                        // Subtle radial stage aura behind the fanned cards
                        RadialGradient(
                            colors: [
                                isDark ? warmGold.opacity(0.08) : Color.white.opacity(0.42),
                                .clear
                            ],
                            center: UnitPoint(x: 0.52, y: 0.44),
                            startRadius: 12,
                            endRadius: min(availableWidth, height) * 0.56
                        )

                        // Recessed double-hairline Song silk inner mat frame (`内框锦边`)
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(
                                isDark ? warmGold.opacity(0.20) : Color(red: 0.17, green: 0.38, blue: 0.34).opacity(0.15),
                                lineWidth: 0.75
                            )
                            .padding(.leading, 32)
                            .padding(.trailing, 18)
                            .padding(.vertical, 16)
                    }
                }
                .overlay(alignment: .leading) {
                    // Wrapped brocade spine + soft book-crease shadow (`包角书脊与折痕`)
                    Rectangle()
                        .fill(LinearGradient(colors: spine, startPoint: .leading, endPoint: .trailing))
                        .frame(width: 18)
                        .overlay(alignment: .trailing) {
                            Rectangle().fill(warmGold.opacity(isDark ? 0.50 : 0.44)).frame(width: 1)
                        }
                        .overlay(alignment: .trailing) {
                            LinearGradient(
                                colors: [Color.black.opacity(isDark ? 0.32 : 0.11), .clear],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                            .frame(width: 7)
                            .offset(x: 7)
                        }
                }
                .clipShape(cover)
                .overlay {
                    cover.strokeBorder(
                        LinearGradient(
                            colors: [
                                isDark ? Color.white.opacity(0.20) : Color.white.opacity(0.88),
                                rimAccent
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 1.0
                    )
                }
                .overlay(alignment: .trailing) {
                    VStack(spacing: max(84, height * 0.28)) {
                        WeftJadeClaspPinView(isDark: isDark, scale: 1.45)
                        WeftJadeClaspPinView(isDark: isDark, scale: 1.45)
                    }
                    .offset(x: 8)
                }
                .frame(width: availableWidth, height: height)
                .shadow(color: .black.opacity(isDark ? 0.44 : 0.14), radius: 12, y: 5)
                .allowsHitTesting(false)
                .accessibilityHidden(true)

            VStack(spacing: 12) {
                Spacer(minLength: 8)

                fan(width: availableWidth, height: height)

                VStack(spacing: 8) {
                    if let activeEntry {
                        HStack(spacing: 6) {
                            JadeGlyph(JadeIconName.forFileName(activeEntry.filename), size: 16)
                                .accessibilityHidden(true)
                            JadeAssetTitlePlaque(
                                title: activeEntry.filename,
                                size: .standard,
                                maxWidth: min(340, availableWidth * 0.58)
                            )
                        }
                        .id(activeEntry.index)
                        .transition(reduceMotion ? .identity : .opacity)
                        .animation(JadeMotion.resolve(.easeOut(duration: 0.18), reduceMotion: reduceMotion), value: activeEntry.index)
                    }

                    if effectiveTotalCount > 3 {
                        paginationBeadRail
                    }
                }
                .padding(.bottom, 12)
            }
            .padding(.leading, 14)
            .frame(width: availableWidth, height: height)
            .overlay {
                overviewNavigation
            }
        }
        .frame(width: width, height: height)
        .onChange(of: entries.map(\.id)) { hoveredIndex = nil }
    }

    private func fan(width: CGFloat, height: CGFloat) -> some View {
        let tileWidth = max(1, min(236, width * 0.30, (height - 54) * 1.28))
        let tileHeight = max(1, min(214, height * 0.56, tileWidth * 0.82))
        let stageWidth = max(1, width - 14)
        let stageHeight = tileHeight + 52
        let stageSize = CGSize(width: stageWidth, height: stageHeight)
        let tileSize = CGSize(width: tileWidth, height: tileHeight)
        let lead = entries.first
        let ordered = entries.filter { $0.index != lead?.index } + (lead.map { [$0] } ?? [])
        let slotEntries: [(entry: AssetBundlePreviewEntry, position: Int)] = ordered.map { entry in
            (entry, fanPosition(for: entry, ordered: ordered, lead: lead?.index))
        }
        let positions = slotEntries.map(\.position)
        let hoveredPosition: Int? = hoveredIndex.flatMap { target in
            slotEntries.first(where: { $0.entry.index == target })?.position
        }
        let fanSpring = JadeMotion.resolve(
            Animation.spring(duration: 0.34, bounce: 0.22),
            reduceMotion: reduceMotion
        )
        let spotlightStroke: Color = isDark
            ? Color(red: 238.0 / 255.0, green: 204.0 / 255.0, blue: 132.0 / 255.0)
            : JadePalette.gemMid

        return ZStack {
            ForEach(slotEntries, id: \.entry.id) { slot in
                let entry = slot.entry
                let position = slot.position
                let pose = WeftBundleFanMotion.cardPose(
                    position: position,
                    hoveredPosition: hoveredPosition,
                    cardCount: ordered.count,
                    tileWidth: tileWidth,
                    compact: false,
                    reduceMotion: reduceMotion
                )
                let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
                Button {
                    onPreview(entry.index)
                } label: {
                    WeftSlipcasePreviewTileView(
                        path: entry.url.path,
                        thumbnail: entry.thumbnail,
                        size: tileSize,
                        isDark: isDark,
                        cornerRadius: 11,
                        playBadgeDiameter: 36
                    )
                    .overlay {
                        if pose.isSpotlight {
                            shape.strokeBorder(spotlightStroke, lineWidth: 2.0)
                        }
                    }
                    .overlay {
                        if pose.isSpotlight && !opaqueBackdrop {
                            shape
                                .stroke(spotlightStroke.opacity(isDark ? 0.32 : 0.28), lineWidth: 5)
                                .blur(radius: 3)
                                .allowsHitTesting(false)
                        }
                    }
                    .contentShape(shape)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(entry.filename)
                .scaleEffect(pose.scale)
                .opacity(pose.opacity)
                .rotationEffect(.degrees(pose.angle))
                .offset(x: pose.offsetX, y: pose.offsetY)
                .shadow(
                    color: .black.opacity(pose.isSpotlight ? (isDark ? 0.54 : 0.22) : (isDark ? 0.36 : 0.14)),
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
                let hitPosition = WeftBundleFanMotion.hitTestPosition(
                    point: location,
                    stageSize: stageSize,
                    positions: positions,
                    currentHoveredPosition: hoveredPosition,
                    tileSize: tileSize,
                    compact: false,
                    reduceMotion: reduceMotion
                )
                let nextIndex = hitPosition.flatMap { pos in
                    slotEntries.first(where: { $0.position == pos })?.entry.index
                }
                if hoveredIndex != nextIndex {
                    hoveredIndex = nextIndex
                }
            case .ended:
                if hoveredIndex != nil {
                    hoveredIndex = nil
                }
            }
        }
        .animation(fanSpring, value: hoveredIndex)
        .animation(fanSpring, value: entries.map(\.id))
    }

    private func fanPosition(for entry: AssetBundlePreviewEntry, ordered: [AssetBundlePreviewEntry], lead: Int?) -> Int {
        if entry.index == lead { return ordered.count == 2 ? 1 : 0 }
        return entry.index == ordered.first?.index ? -1 : 1
    }

    @ViewBuilder
    private var paginationBeadRail: some View {
        let maxOffset = max(0, effectiveTotalCount - 3)
        let activeColor = isDark
            ? Color(red: 214.0 / 255.0, green: 174.0 / 255.0, blue: 102.0 / 255.0)
            : Color(red: 0.16, green: 0.44, blue: 0.38)
        let inactiveColor = isDark
            ? Color.white.opacity(0.22)
            : Color(red: 0.16, green: 0.38, blue: 0.34).opacity(0.24)
        let pillAnimation = JadeMotion.resolve(
            Animation.spring(duration: 0.30, bounce: 0.16),
            reduceMotion: reduceMotion
        )

        if effectiveTotalCount <= 12 {
            let visibleSet = Set(entries.map(\.index))
            HStack(spacing: 6) {
                ForEach(0..<effectiveTotalCount, id: \.self) { index in
                    let isVisible = visibleSet.contains(index)
                    let isHovered = hoveredIndex == index
                    Button {
                        let targetOffset = min(max(0, index - 1), maxOffset)
                        onJumpToOverviewOffset?(targetOffset)
                    } label: {
                        Capsule(style: .continuous)
                            .fill(isHovered ? JadePalette.gemMid : (isVisible ? activeColor : inactiveColor))
                            .frame(width: isHovered ? 16 : (isVisible ? 11 : 5.5), height: 5.5)
                            .padding(.vertical, 4)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(
                        String(format: localize("asset.bundle.pageItem"), index + 1, effectiveTotalCount)
                    )
                    .accessibilityAddTraits(isVisible ? .isSelected : [])
                    .accessibilityIdentifier("asset.bundle.page.\(index)")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 2)
            .background {
                Capsule(style: .continuous)
                    .fill(isDark ? Color.black.opacity(0.22) : Color.white.opacity(0.42))
                    .overlay {
                        Capsule(style: .continuous)
                            .strokeBorder(
                                isDark ? Color.white.opacity(0.10) : Color.white.opacity(0.70),
                                lineWidth: 0.6
                            )
                    }
            }
            .animation(pillAnimation, value: overviewOffset)
            .animation(pillAnimation, value: hoveredIndex)
        } else {
            let trackWidth: CGFloat = 112
            let thumbWidth = max(22, trackWidth * CGFloat(min(3, effectiveTotalCount)) / CGFloat(effectiveTotalCount))
            let progress = maxOffset > 0 ? CGFloat(overviewOffset) / CGFloat(maxOffset) : 0
            let firstVisible = min(overviewOffset + 1, effectiveTotalCount)
            let lastVisible = min(overviewOffset + 3, effectiveTotalCount)
            ZStack(alignment: .leading) {
                Capsule(style: .continuous)
                    .fill(inactiveColor)
                    .frame(width: trackWidth, height: 5)
                Capsule(style: .continuous)
                    .fill(activeColor)
                    .frame(width: thumbWidth, height: 5)
                    .offset(x: progress * (trackWidth - thumbWidth))
            }
            .animation(pillAnimation, value: overviewOffset)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(localize("asset.bundle.overview"))
            .accessibilityValue(
                String(format: localize("asset.bundle.pageRange"), firstVisible, lastVisible, effectiveTotalCount)
            )
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment:
                    if canMoveNext { onMoveNext() }
                case .decrement:
                    if canMovePrevious { onMovePrevious() }
                @unknown default:
                    break
                }
            }
        }
    }

    private var overviewNavigation: some View {
        HStack {
            previousButton(size: 38)
                .opacity(canMovePrevious ? 1.0 : 0.28)
            Spacer(minLength: 0)
            nextButton(size: 38)
                .opacity(canMoveNext ? 1.0 : 0.28)
        }
        .padding(.horizontal, 24)
        .padding(.leading, 12)
        .animation(JadeMotion.resolve(.easeOut(duration: 0.18), reduceMotion: reduceMotion), value: canMovePrevious)
        .animation(JadeMotion.resolve(.easeOut(duration: 0.18), reduceMotion: reduceMotion), value: canMoveNext)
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
