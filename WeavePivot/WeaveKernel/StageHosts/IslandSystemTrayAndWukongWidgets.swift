import AppKit
import SwiftUI
import WeaveDesignSystem
import WeaveKernelCore
import WeavePluginKit
import WeaveServices

// MARK: - 3. 暂存叠扇 (`builtin.system.trayMini`) — Full-Bleed Obsidian Gold Jade-Fan Vault

struct IslandSystemTrayMiniTile: View {
    @Environment(\.islandSurfaceStyle) private var islandSurfaceStyle
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Bindable var host: IslandStageHost
    let slotSize: IslandWidgetSize
    let isPreview: Bool

    @State private var isHeaderHovered = false
    @State private var hoveredItemID: String?
    @State private var copiedItemID: String?

    private var palette: JadeInstrumentPalette {
        .obsidianGold(islandSurfaceStyle: islandSurfaceStyle, reduceTransparency: reduceTransparency)
    }

    private var effectiveItems: [IslandShelfItem] {
        if !(isPreview && host.mistEnabled), !host.recentShelfItems.isEmpty {
            return host.recentShelfItems
        }
        guard isPreview else { return [] }
        return [
            IslandShelfItem(id: "preview.tray.1", kind: .image, title: "Hero-Mockup.png", subtitle: "PNG"),
            IslandShelfItem(id: "preview.tray.2", kind: .file, title: "Product-Brief.pdf", subtitle: "PDF"),
            IslandShelfItem(id: "preview.tray.3", kind: .text, title: "Release-Checklist", subtitle: "Text"),
            IslandShelfItem(id: "preview.tray.4", kind: .file, title: "WeaveDesign.fig", subtitle: "Figma")
        ]
    }

    private var effectiveCount: Int {
        if !(isPreview && host.mistEnabled), host.deskTotalCount > 0 {
            return host.deskTotalCount
        }
        return isPreview ? effectiveItems.count : 0
    }

    private var isRedacted: Bool {
        host.mistEnabled && !isPreview
    }

    private func thumbnail(for item: IslandShelfItem) -> NSImage? {
        guard !host.mistEnabled, !isRedacted else { return nil }
        return host.shelfThumbnails[item.id]
    }

    var body: some View {
        let p = palette
        GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height

            if isRedacted {
                JadeInstrumentMistShutter(
                    palette: p,
                    cornerRadius: 20,
                    caption: host.text("island.action.mist")
                )
                .frame(width: w, height: h)
            } else {
                let usesChamferCrown = (slotSize == .canvas2x2 || slotSize == .tall1x2)
                ZStack(alignment: .topTrailing) {
                    JadeInstrumentObsidianShell(
                        palette: p,
                        cornerRadius: 20,
                        chamferTopRight: usesChamferCrown ? 18 : 0,
                        showsCornerScrews: true,
                        grainSeed: 0x7472_6179_0303
                    )

                    if usesChamferCrown {
                        JadeInstrumentKnurledWheel(
                            width: 15,
                            height: 6.5,
                            pattern: .verticalRibs,
                            showsStemCollar: true,
                            palette: p,
                            tooltip: host.text("island.compartment.shelf")
                        ) {
                            host.selectCompartment(.shelf)
                        }
                        .rotationEffect(.degrees(45))
                        .offset(x: -2.0, y: 3.4)
                        .zIndex(3)
                    }

                    Group {
                        switch slotSize {
                        case .small1x1:
                            smallFanLayout(palette: p, size: proxy.size)
                        case .wide2x1:
                            wideSplitLayout(palette: p, height: h)
                        case .tall1x2:
                            tallStackLayout(palette: p)
                        case .canvas2x2:
                            canvasDeckLayout(palette: p)
                        }
                    }
                    .padding(.horizontal, w < 120 ? 9 : 11)
                    .padding(.vertical, h < 120 ? 8 : 10)
                    .frame(width: w, height: h, alignment: .topLeading)
                }
                .frame(width: w, height: h)
            }
        }
        .accessibilityLabel("\(host.text("island.compartment.shelf")), \(effectiveCount)")
    }

    // MARK: 1×1 Count Seal + Sculpted Gold-Edged Jade Fan

    private func smallFanLayout(palette p: JadeInstrumentPalette, size: CGSize) -> some View {
        let compact = min(size.width, size.height) < 120
        return Button {
            host.selectCompartment(.shelf)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .center, spacing: 4) {
                    Text("\(effectiveCount)")
                        .font(.system(size: compact ? 20 : 24, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(p.goldCream)
                        .contentTransition(.numericText())
                    Spacer(minLength: 4)
                    ZStack {
                        Circle()
                            .fill(p.brushedGoldVertical)
                            .frame(width: compact ? 20 : 22, height: compact ? 20 : 22)
                            .overlay(Circle().strokeBorder(p.goldCream.opacity(0.85), lineWidth: 0.6))
                            .shadow(color: p.dropShadow.opacity(0.55), radius: 1.8, y: 0.9)
                        JadeIcon(name: .desk, size: compact ? 10 : 11, style: .engraved, monochromeColor: p.goldBronzeShadow)
                    }
                }

                Spacer(minLength: 0)

                // Recessed obsidian trough cradling the 3-leaf fanned jade slips
                ZStack {
                    JadeInstrumentRecessedWell(
                        shape: RoundedRectangle(cornerRadius: 10, style: .continuous),
                        palette: p,
                        overhangHeight: 3.5
                    )
                    sculptedFanStack(
                        cardWidth: compact ? 42 : 52,
                        cardHeight: compact ? 20 : 26,
                        spreadHovered: isHeaderHovered,
                        palette: p
                    )
                }
                .frame(maxWidth: .infinity)
                .frame(height: compact ? 38 : 50)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .contentShape(Rectangle())
        }
        .buttonStyle(JadePressableStyle(scale: 0.96))
        .focusEffectDisabled()
        .onHover { hovering in
            withAnimation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion)) {
                isHeaderHovered = hovering
            }
        }
    }

    // MARK: 2×1 Split Fan Pillar + 2 Recessed Silk-Ruled Asset Slips

    private func wideSplitLayout(palette p: JadeInstrumentPalette, height: CGFloat) -> some View {
        let compact = height < 120
        return HStack(alignment: .center, spacing: 9) {
            Button {
                host.selectCompartment(.shelf)
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 5) {
                        Text("\(effectiveCount)")
                            .font(.system(size: compact ? 19 : 22, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(p.goldCream)
                            .contentTransition(.numericText())
                        Spacer(minLength: 0)
                        JadeInstrumentJewel(tone: .emerald, palette: p, diameter: 5.5, lit: effectiveCount > 0, colletRing: true)
                    }
                    Spacer(minLength: 0)
                    sculptedFanStack(cardWidth: 40, cardHeight: 20, spreadHovered: isHeaderHovered, palette: p)
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 5)
                .frame(width: 72, alignment: .leading)
                .frame(maxHeight: .infinity)
                .background {
                    JadeInstrumentRecessedWell(
                        shape: RoundedRectangle(cornerRadius: 10, style: .continuous),
                        palette: p,
                        overhangHeight: 3.5
                    )
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(JadePressableStyle(scale: 0.96))
            .focusEffectDisabled()
            .onHover { hovering in
                withAnimation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion)) {
                    isHeaderHovered = hovering
                }
            }

            // Vertical brushed-gold meridian bridge
            Rectangle()
                .fill(
                    LinearGradient(
                        colors: [p.goldDeep.opacity(0.32), p.goldLight.opacity(0.85), p.goldDeep.opacity(0.32)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: 1.2)
                .padding(.vertical, 3)

            if effectiveItems.isEmpty {
                trayOpenPromptButton(palette: p)
            } else {
                let rows = Array(effectiveItems.prefix(IslandSystemWidgetLayoutMetrics.trayItemLimit(for: .wide2x1)))
                VStack(alignment: .leading, spacing: 5.5) {
                    ForEach(rows) { item in
                        trayInteractiveRow(item, compact: compact, palette: p)
                    }
                    if rows.count < 2 {
                        Spacer(minLength: 0)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    // MARK: 1×2 Header + Mini-Fan + 4 Recessed Asset Rows

    private func tallStackLayout(palette p: JadeInstrumentPalette) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            trayHeaderButton(showTitle: false, cardWidth: 22, cardHeight: 13, palette: p)
            Rectangle().fill(p.silkRule).frame(height: 0.7)

            if effectiveItems.isEmpty {
                trayOpenPromptButton(palette: p)
            } else {
                let rows = Array(effectiveItems.prefix(IslandSystemWidgetLayoutMetrics.trayItemLimit(for: .tall1x2)))
                VStack(alignment: .leading, spacing: 4.5) {
                    ForEach(rows) { item in
                        trayInteractiveRow(item, compact: true, palette: p)
                    }
                    if rows.count < 4 {
                        Spacer(minLength: 0)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: 2×2 Master Jade-Fan Asset Deck

    private func canvasDeckLayout(palette p: JadeInstrumentPalette) -> some View {
        VStack(alignment: .leading, spacing: 5.5) {
            trayHeaderButton(showTitle: true, cardWidth: 26, cardHeight: 14, palette: p)
            Rectangle().fill(p.silkRule).frame(height: 0.7)

            if effectiveItems.isEmpty {
                trayOpenPromptButton(palette: p)
            } else {
                let gridItems = Array(effectiveItems.prefix(IslandSystemWidgetLayoutMetrics.trayItemLimit(for: .canvas2x2)))
                VStack(spacing: 6) {
                    HStack(spacing: 6) {
                        trayDeckSlot(gridItems.indices.contains(0) ? gridItems[0] : nil, palette: p)
                        trayDeckSlot(gridItems.indices.contains(1) ? gridItems[1] : nil, palette: p)
                    }
                    if gridItems.count > 2 {
                        HStack(spacing: 6) {
                            trayDeckSlot(gridItems.indices.contains(2) ? gridItems[2] : nil, palette: p)
                            trayDeckSlot(gridItems.indices.contains(3) ? gridItems[3] : nil, palette: p)
                        }
                    } else {
                        Spacer(minLength: 0)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    private func trayDeckSlot(_ item: IslandShelfItem?, palette p: JadeInstrumentPalette) -> some View {
        if let item {
            trayVisualCard(item, palette: p)
        } else {
            Color.clear
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func trayHeaderButton(showTitle: Bool, cardWidth: CGFloat, cardHeight: CGFloat, palette p: JadeInstrumentPalette) -> some View {
        Button {
            host.selectCompartment(.shelf)
        } label: {
            HStack(alignment: .center, spacing: 6) {
                ZStack {
                    Circle()
                        .fill(p.brushedGoldVertical)
                        .frame(width: 17, height: 17)
                        .overlay(Circle().strokeBorder(p.goldCream.opacity(0.82), lineWidth: 0.55))
                    JadeIcon(name: .desk, size: 9, style: .engraved, monochromeColor: p.goldBronzeShadow)
                }
                if showTitle {
                    Text(host.text("island.compartment.shelf"))
                        .font(.system(size: 10.6, weight: .bold, design: .rounded))
                        .foregroundStyle(isHeaderHovered ? p.goldCream : p.primaryInk)
                        .lineLimit(1)
                }
                Text("\(effectiveCount)")
                    .font(.system(size: showTitle ? 10.2 : 12.5, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(p.goldLight)
                    .contentTransition(.numericText())
                    .padding(.horizontal, 5.5)
                    .frame(height: 16)
                    .background {
                        JadeInstrumentRecessedWell(shape: Capsule(style: .continuous), palette: p, overhangHeight: 2.0)
                    }
                Spacer(minLength: 4)
                sculptedFanStack(cardWidth: cardWidth, cardHeight: cardHeight, spreadHovered: isHeaderHovered, palette: p)
            }
            .padding(.trailing, 18)
            .frame(height: 20)
            .contentShape(Rectangle())
        }
        .buttonStyle(JadePressableStyle(scale: 0.97))
        .focusEffectDisabled()
        .onHover { hovering in
            withAnimation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion)) {
                isHeaderHovered = hovering
            }
        }
    }

    private func trayOpenPromptButton(palette p: JadeInstrumentPalette) -> some View {
        Button {
            host.selectCompartment(.shelf)
        } label: {
            HStack(spacing: 6) {
                JadeIcon(name: .desk, size: 14, style: .engraved, monochromeColor: p.goldLight)
                Text(host.text("island.compartment.shelf"))
                    .font(.system(size: 10.8, weight: .semibold, design: .rounded))
                    .foregroundStyle(p.secondaryInk)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                JadeInstrumentRecessedWell(
                    shape: RoundedRectangle(cornerRadius: 10, style: .continuous),
                    palette: p,
                    overhangHeight: 3.0
                )
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(JadePressableStyle(scale: 0.97))
        .focusEffectDisabled()
    }

    private func trayInteractiveRow(_ item: IslandShelfItem, compact: Bool, palette p: JadeInstrumentPalette) -> some View {
        let isCopied = copiedItemID == item.id
        let isHovered = hoveredItemID == item.id
        let thumb = thumbnail(for: item)

        return Button {
            triggerCopy(item)
        } label: {
            HStack(spacing: compact ? 6 : 7.5) {
                SystemKindMedallion(
                    kind: item.kind,
                    thumbnail: thumb,
                    isCopied: isCopied,
                    isHovered: isHovered,
                    boxSize: compact ? 18 : 22,
                    iconSize: compact ? 10 : 12,
                    cornerRadius: compact ? 5 : 6,
                    palette: p
                )

                Text(isRedacted ? MistShieldMask.fixedPlaceholder : item.title)
                    .font(.system(size: compact ? 10.4 : 11.0, weight: isCopied ? .semibold : .medium))
                    .foregroundStyle(isCopied ? p.emeraldHighlight : (isHovered ? p.goldCream : p.primaryInk))
                    .lineLimit(1)

                Spacer(minLength: 2)

                if isCopied {
                    JadeInstrumentJewel(tone: .emerald, palette: p, diameter: 5.5, lit: true, colletRing: true)
                } else if isHovered {
                    JadeIcon(name: .copy, size: compact ? 9.5 : 10.5, style: .engraved, monochromeColor: p.goldLight)
                }
            }
            .padding(.horizontal, compact ? 6 : 7.5)
            .frame(minHeight: compact ? 22 : 28, maxHeight: .infinity)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                SystemInteractiveRowBackground(
                    isCopied: isCopied,
                    isHovered: isHovered,
                    radius: compact ? 8 : 9.5,
                    palette: p
                )
            }
            .contentShape(RoundedRectangle(cornerRadius: compact ? 8 : 9.5, style: .continuous))
        }
        .buttonStyle(JadePressableStyle(scale: 0.97))
        .focusEffectDisabled()
        .onHover { hovering in
            withAnimation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion)) {
                hoveredItemID = hovering ? item.id : (hoveredItemID == item.id ? nil : hoveredItemID)
            }
        }
    }

    private func trayVisualCard(_ item: IslandShelfItem, palette p: JadeInstrumentPalette) -> some View {
        let isCopied = copiedItemID == item.id
        let isHovered = hoveredItemID == item.id
        let thumb = thumbnail(for: item)

        return Button {
            triggerCopy(item)
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    SystemKindMedallion(
                        kind: item.kind,
                        thumbnail: thumb,
                        isCopied: isCopied,
                        isHovered: isHovered,
                        boxSize: 25,
                        iconSize: 13,
                        cornerRadius: 6.5,
                        palette: p
                    )

                    Spacer(minLength: 2)

                    if isCopied {
                        JadeInstrumentJewel(tone: .emerald, palette: p, diameter: 6, lit: true, colletRing: true)
                    } else if isHovered {
                        JadeIcon(name: .copy, size: 10.5, style: .engraved, monochromeColor: p.goldCream)
                    }
                }

                Spacer(minLength: 0)

                Text(isRedacted ? MistShieldMask.fixedPlaceholder : item.title)
                    .font(.system(size: 10.6, weight: isCopied ? .semibold : .medium))
                    .foregroundStyle(isCopied ? p.emeraldHighlight : (isHovered ? p.goldCream : p.primaryInk))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(7.5)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background {
                SystemInteractiveRowBackground(isCopied: isCopied, isHovered: isHovered, radius: 10, palette: p)
            }
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(JadePressableStyle(scale: 0.96))
        .focusEffectDisabled()
        .onHover { hovering in
            withAnimation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion)) {
                hoveredItemID = hovering ? item.id : (hoveredItemID == item.id ? nil : hoveredItemID)
            }
        }
    }

    /// Strictly self-contained 3-card gold-edged obsidian/jade fan stack whose rotated cards never escape `fanBoundingSize`.
    private func sculptedFanStack(
        cardWidth: CGFloat,
        cardHeight: CGFloat,
        spreadHovered: Bool,
        palette p: JadeInstrumentPalette
    ) -> some View {
        let count = min(3, max(1, effectiveItems.count))
        let frontItem = effectiveItems.first
        let frontThumb = frontItem.flatMap { thumbnail(for: $0) }
        let box = IslandSystemWidgetLayoutMetrics.fanBoundingSize(cardWidth: cardWidth, cardHeight: cardHeight)
        let maxStepX = max(2.5, (box.width - cardWidth - 4) / 2.0)
        let maxStepY = max(1.0, (box.height - cardHeight - 4) / 2.0)
        let spreadFactor: CGFloat = (spreadHovered && !reduceMotion) ? 1.0 : 0.78
        let cornerRadius = max(4.0, min(6.5, cardHeight * 0.28))

        return ZStack(alignment: .bottomLeading) {
            ForEach((0..<count).reversed(), id: \.self) { idx in
                let isFront = idx == 0
                let fanShape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                let offsetX = 2 + CGFloat(idx) * maxStepX * spreadFactor
                let offsetY = -2 - CGFloat(idx) * maxStepY * spreadFactor
                let angle = (Double(idx) * 3.8 - 2.0) * Double(spreadFactor)

                ZStack {
                    fanShape
                        .fill(
                            LinearGradient(
                                colors: isFront
                                    ? [p.raisedCardTop, p.shellBottom]
                                    : [p.shellTop.opacity(0.92), p.wellTop],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )

                    if isFront, let frontThumb {
                        Image(nsImage: frontThumb)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: cardWidth, height: cardHeight)
                            .clipShape(fanShape)
                            .opacity(0.90)
                    } else if isFront, let frontItem, cardHeight >= 14 {
                        JadeIcon(
                            name: SystemBentoOptics.iconName(for: frontItem.kind),
                            size: min(11, cardHeight * 0.50),
                            style: .engraved,
                            monochromeColor: p.goldCream
                        )
                    }
                }
                .overlay(
                    fanShape.strokeBorder(
                        isFront
                            ? (spreadHovered ? p.goldCream.opacity(0.88) : p.goldLight.opacity(0.68))
                            : p.goldMid.opacity(0.32),
                        lineWidth: isFront ? 0.85 : 0.6
                    )
                )
                .shadow(color: p.dropShadow.opacity(0.55), radius: 1.8, y: 1.0)
                .frame(width: cardWidth, height: cardHeight)
                .rotationEffect(.degrees(angle))
                .offset(x: offsetX, y: offsetY)
            }
        }
        .frame(width: box.width, height: box.height, alignment: .bottomLeading)
    }

    private func triggerCopy(_ item: IslandShelfItem) {
        copiedItemID = item.id
        host.copyBentoItemWithGoldBead(item)
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(850))
            if copiedItemID == item.id {
                copiedItemID = nil
            }
        }
    }
}

// MARK: - 4. 灵猴化身 (`builtin.system.wukongStage`) — Full-Bleed Obsidian Gold Gilded Brow Stage

struct IslandSystemWukongStageTile: View {
    @Environment(\.islandSurfaceStyle) private var islandSurfaceStyle
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @Bindable var host: IslandStageHost
    let slotSize: IslandWidgetSize
    let reduceMotionOverride: Bool

    @State private var isVisorHovered = false
    @State private var hoveredChip: String?

    private var palette: JadeInstrumentPalette {
        .obsidianGold(islandSurfaceStyle: islandSurfaceStyle, reduceTransparency: reduceTransparency)
    }

    private var effectiveReduceMotion: Bool {
        reduceMotion || reduceMotionOverride
    }

    private func jewelTone(for expression: WukongVisorExpression) -> JadeInstrumentJewelTone {
        switch expression {
        case .sentinel, .dizzy, .lowBattery, .acousticMuted:
            .cinnabar
        case .joy, .savor, .backflip, .charging, .downloadFlow:
            .emerald
        default:
            .amber
        }
    }

    var body: some View {
        let p = palette
        let expression = host.currentWukongVisorExpression
        let tone = jewelTone(for: expression)
        let moodTitle = host.text(expression.moodTitleKey)

        GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height
            let compact = h < 120

            ZStack {
                JadeInstrumentObsidianShell(
                    palette: p,
                    cornerRadius: 20,
                    showsCornerScrews: true,
                    grainSeed: 0x7775_6B6F_0404
                )

                Group {
                    if slotSize == .wide2x1 {
                        HStack(spacing: 10) {
                            visorPedestalButton(
                                expression: expression,
                                scale: compact ? 1.38 : 1.56,
                                palette: p,
                                width: compact ? 76 : 92,
                                height: compact ? 52 : 66
                            )

                            // Vertical brushed-gold meridian bridge
                            Rectangle()
                                .fill(
                                    LinearGradient(
                                        colors: [p.goldDeep.opacity(0.32), p.goldLight.opacity(0.85), p.goldDeep.opacity(0.32)],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                                .frame(width: 1.2)
                                .padding(.vertical, 4)

                            VStack(alignment: .leading, spacing: compact ? 6 : 8) {
                                HStack(spacing: 6) {
                                    JadeInstrumentJewel(tone: tone, palette: p, diameter: 6, lit: true, colletRing: true)
                                    Text(moodTitle)
                                        .font(.system(size: compact ? 11.4 : 12.2, weight: .bold, design: .rounded))
                                        .foregroundStyle(p.goldCream)
                                        .lineLimit(1)
                                    Spacer(minLength: 2)
                                    if host.mistEnabled {
                                        JadeIcon(
                                            name: .mistVeil,
                                            size: 11.5,
                                            style: .engraved,
                                            monochromeColor: p.amberHighlight
                                        )
                                    }
                                }

                                HStack(spacing: 6) {
                                    wukongStatChip(
                                        id: "desk",
                                        icon: .desk,
                                        value: "\(host.deskTotalCount)",
                                        accessibilityLabel: host.text("island.compartment.shelf"),
                                        palette: p
                                    ) {
                                        host.selectCompartment(.shelf)
                                    }
                                    wukongStatChip(
                                        id: "clipboard",
                                        icon: .clipboard,
                                        value: "\(host.clipboardTotalCount)",
                                        accessibilityLabel: host.text("island.action.clipboard"),
                                        palette: p
                                    ) {
                                        host.triggerShortcut(.showClipboard)
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    } else {
                        Button {
                            host.handleWukongPoke()
                        } label: {
                            VStack(spacing: compact ? 5 : 7) {
                                Spacer(minLength: 0)
                                visorChamber(
                                    expression: expression,
                                    scale: compact ? 1.30 : 1.48,
                                    palette: p,
                                    chamberW: compact ? 74 : 92,
                                    chamberH: compact ? 48 : 62
                                )
                                HStack(spacing: 5) {
                                    JadeInstrumentJewel(tone: tone, palette: p, diameter: 5, lit: true, colletRing: true)
                                    Text(moodTitle)
                                        .font(.system(size: 10.2, weight: .semibold, design: .rounded))
                                        .foregroundStyle(p.goldCream.opacity(0.92))
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 0)
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(JadePressableStyle(scale: 0.94))
                        .focusEffectDisabled()
                        .onHover { hovering in
                            withAnimation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: effectiveReduceMotion)) {
                                isVisorHovered = hovering
                            }
                            if hovering {
                                host.handleWukongHoverGreeting()
                            }
                        }
                    }
                }
                .padding(.horizontal, compact ? 9 : 12)
                .padding(.vertical, compact ? 8 : 10)
                .frame(width: w, height: h)
            }
            .frame(width: w, height: h)
        }
        .accessibilityLabel(moodTitle)
    }

    private func visorPedestalButton(
        expression: WukongVisorExpression,
        scale: CGFloat,
        palette p: JadeInstrumentPalette,
        width: CGFloat,
        height: CGFloat
    ) -> some View {
        Button {
            host.handleWukongPoke()
        } label: {
            visorChamber(expression: expression, scale: scale, palette: p, chamberW: width, chamberH: height)
                .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(JadePressableStyle(scale: 0.93))
        .focusEffectDisabled()
        .onHover { hovering in
            withAnimation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: effectiveReduceMotion)) {
                isVisorHovered = hovering
            }
            if hovering {
                host.handleWukongHoverGreeting()
            }
        }
    }

    private func visorChamber(
        expression: WukongVisorExpression,
        scale: CGFloat,
        palette p: JadeInstrumentPalette,
        chamberW: CGFloat,
        chamberH: CGFloat
    ) -> some View {
        let shape = Capsule(style: .continuous)
        return ZStack {
            JadeInstrumentRecessedWell(shape: shape, palette: p, overhangHeight: 4.0)
            shape.strokeBorder(
                isVisorHovered ? p.goldCream.opacity(0.88) : p.goldMid.opacity(0.55),
                lineWidth: 1.05
            )
            WukongGoldenVisorView(
                motion: host.motion,
                expression: expression,
                unitScale: scale,
                reduceMotion: effectiveReduceMotion
            )
            .scaleEffect(isVisorHovered && !effectiveReduceMotion ? 1.05 : 1.0)
        }
        .frame(width: chamberW, height: chamberH)
    }

    private func wukongStatChip(
        id: String,
        icon: JadeIconName,
        value: String,
        accessibilityLabel: String,
        palette p: JadeInstrumentPalette,
        action: @escaping @MainActor () -> Void
    ) -> some View {
        let isHovered = hoveredChip == id
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        return Button(action: action) {
            HStack(spacing: 5) {
                JadeIcon(
                    name: icon,
                    size: 11.5,
                    style: .engraved,
                    monochromeColor: isHovered ? p.goldCream : p.goldLight
                )
                Text(value)
                    .font(.system(size: 11.2, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(p.goldCream)
                    .contentTransition(.numericText())
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity)
            .frame(height: 28)
            .background {
                ZStack {
                    JadeInstrumentRecessedWell(shape: shape, palette: p, overhangHeight: 2.8)
                    if isHovered {
                        shape.strokeBorder(p.goldLight.opacity(0.65), lineWidth: 0.78)
                    }
                }
            }
            .contentShape(shape)
        }
        .buttonStyle(JadePressableStyle(scale: 0.95))
        .focusEffectDisabled()
        .onHover { hovering in
            withAnimation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: effectiveReduceMotion)) {
                hoveredChip = hovering ? id : (hoveredChip == id ? nil : hoveredChip)
            }
        }
        .accessibilityLabel("\(accessibilityLabel) \(value)")
    }
}
