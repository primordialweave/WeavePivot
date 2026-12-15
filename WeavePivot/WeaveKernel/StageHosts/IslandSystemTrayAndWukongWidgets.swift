import AppKit
import SwiftUI
import WeaveDesignSystem
import WeaveKernelCore
import WeavePluginKit
import WeaveServices

// MARK: - 3. 暂存叠扇 (`builtin.system.trayMini`) — `1×1 / 2×1 / 1×2 / 2×2`

struct IslandSystemTrayMiniTile: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Bindable var host: IslandStageHost
    let slotSize: IslandWidgetSize
    let isPreview: Bool

    @State private var isHeaderHovered = false
    @State private var hoveredItemID: String?
    @State private var copiedItemID: String?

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
        Group {
            switch slotSize {
            case .small1x1:
                smallFanLayout
            case .wide2x1:
                wideSplitLayout
            case .tall1x2:
                tallStackLayout
            case .canvas2x2:
                canvasDeckLayout
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityLabel("\(host.text("island.compartment.shelf")), \(effectiveCount)")
    }

    // MARK: 1×1 Count + Sculpted Fan (`124 × 80`)

    private var smallFanLayout: some View {
        Button {
            host.selectCompartment(.shelf)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("\(effectiveCount)")
                        .font(.system(size: 24, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(ObsidianGoldPalette.champagne)
                        .contentTransition(.numericText())
                    Spacer(minLength: 4)
                    JadeIcon(
                        name: .desk,
                        size: 13.5,
                        style: .duoJade,
                        material: .obsidianGold,
                        active: isHeaderHovered
                    )
                }

                Spacer(minLength: 0)

                sculptedFanStack(cardWidth: 48, cardHeight: 24, spreadHovered: isHeaderHovered)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .contentShape(Rectangle())
        }
        .buttonStyle(JadePressableStyle(scale: 0.96))
        .jadeCursor(.pointer)
        .focusEffectDisabled()
        .onHover { hovering in
            withAnimation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion)) {
                isHeaderHovered = hovering
            }
        }
    }

    // MARK: 2×1 Split Fan + 2 Flexible Items (`282 × 80`)

    private var wideSplitLayout: some View {
        HStack(alignment: .center, spacing: 10) {
            Button {
                host.selectCompartment(.shelf)
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 4) {
                        Text("\(effectiveCount)")
                            .font(.system(size: 22, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(ObsidianGoldPalette.champagne)
                            .contentTransition(.numericText())
                        Spacer(minLength: 0)
                    }
                    Spacer(minLength: 0)
                    sculptedFanStack(cardWidth: 40, cardHeight: 20, spreadHovered: isHeaderHovered)
                }
                .frame(width: 70, alignment: .leading)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(JadePressableStyle(scale: 0.96))
            .jadeCursor(.pointer)
            .focusEffectDisabled()
            .onHover { hovering in
                withAnimation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion)) {
                    isHeaderHovered = hovering
                }
            }

            Rectangle()
                .fill(SystemBentoOptics.hairline)
                .frame(width: 0.75)
                .padding(.vertical, 4)

            if effectiveItems.isEmpty {
                trayOpenPromptButton
            } else {
                let rows = Array(effectiveItems.prefix(IslandSystemWidgetLayoutMetrics.trayItemLimit(for: .wide2x1)))
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(rows) { item in
                        trayInteractiveRow(item, compact: false)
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

    // MARK: 1×2 Header + Mini-Fan + 4 Flexible Items (`124 × 190`)

    private var tallStackLayout: some View {
        VStack(alignment: .leading, spacing: 4) {
            trayHeaderButton(showTitle: false, cardWidth: 22, cardHeight: 13)
            JadeDivider()

            if effectiveItems.isEmpty {
                trayOpenPromptButton
            } else {
                let rows = Array(effectiveItems.prefix(IslandSystemWidgetLayoutMetrics.trayItemLimit(for: .tall1x2)))
                VStack(alignment: .leading, spacing: 4.5) {
                    ForEach(rows) { item in
                        trayInteractiveRow(item, compact: true)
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

    // MARK: 2×2 Mini Shelf 2×2 Flexible Visual Deck (`282 × 190`)

    private var canvasDeckLayout: some View {
        VStack(alignment: .leading, spacing: 4) {
            trayHeaderButton(showTitle: true, cardWidth: 26, cardHeight: 14)
            JadeDivider()

            if effectiveItems.isEmpty {
                trayOpenPromptButton
            } else {
                let gridItems = Array(effectiveItems.prefix(IslandSystemWidgetLayoutMetrics.trayItemLimit(for: .canvas2x2)))
                VStack(spacing: 6) {
                    HStack(spacing: 6) {
                        trayDeckSlot(gridItems.indices.contains(0) ? gridItems[0] : nil)
                        trayDeckSlot(gridItems.indices.contains(1) ? gridItems[1] : nil)
                    }
                    if gridItems.count > 2 {
                        HStack(spacing: 6) {
                            trayDeckSlot(gridItems.indices.contains(2) ? gridItems[2] : nil)
                            trayDeckSlot(gridItems.indices.contains(3) ? gridItems[3] : nil)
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
    private func trayDeckSlot(_ item: IslandShelfItem?) -> some View {
        if let item {
            trayVisualCard(item)
        } else {
            Color.clear
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func trayHeaderButton(showTitle: Bool, cardWidth: CGFloat, cardHeight: CGFloat) -> some View {
        Button {
            host.selectCompartment(.shelf)
        } label: {
            HStack(alignment: .center, spacing: 6) {
                JadeIcon(
                    name: .desk,
                    size: 12.5,
                    style: .duoJade,
                    material: .obsidianGold,
                    active: isHeaderHovered
                )
                if showTitle {
                    Text(host.text("island.compartment.shelf"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(ObsidianGoldPalette.primaryText.opacity(isHeaderHovered ? 0.99 : 0.86))
                        .lineLimit(1)
                }
                Text("\(effectiveCount)")
                    .font(.system(size: showTitle ? 11 : 14, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(ObsidianGoldPalette.champagne)
                    .contentTransition(.numericText())
                Spacer(minLength: 4)
                sculptedFanStack(cardWidth: cardWidth, cardHeight: cardHeight, spreadHovered: isHeaderHovered)
            }
            .frame(height: 20)
            .contentShape(Rectangle())
        }
        .buttonStyle(JadePressableStyle(scale: 0.97))
        .jadeCursor(.pointer)
        .focusEffectDisabled()
        .onHover { hovering in
            withAnimation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion)) {
                isHeaderHovered = hovering
            }
        }
    }

    private var trayOpenPromptButton: some View {
        Button {
            host.selectCompartment(.shelf)
        } label: {
            HStack(spacing: 6) {
                JadeIcon(name: .desk, size: 15, style: .duoJade, material: .obsidianGold)
                Text(host.text("island.compartment.shelf"))
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(ObsidianGoldPalette.secondaryText)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(JadePressableStyle(scale: 0.97))
        .jadeCursor(.pointer)
        .focusEffectDisabled()
    }

    private func trayInteractiveRow(_ item: IslandShelfItem, compact: Bool) -> some View {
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
                    boxSize: compact ? 19 : 22,
                    iconSize: compact ? 11 : 12.5,
                    cornerRadius: compact ? 5 : 6
                )

                Text(isRedacted ? MistShieldMask.fixedPlaceholder : item.title)
                    .font(.system(size: compact ? 11 : 11.5, weight: isCopied ? .semibold : .medium))
                    .foregroundStyle(
                        isCopied
                            ? ObsidianGoldPalette.champagne
                            : ObsidianGoldPalette.primaryText.opacity(isHovered ? 0.99 : 0.91)
                    )
                    .lineLimit(1)

                Spacer(minLength: 2)

                if isCopied {
                    JadeIcon(
                        name: .checkCircle,
                        size: 11,
                        style: .duoJade,
                        material: .obsidianGold,
                        active: true
                    )
                }
            }
            .padding(.horizontal, compact ? 6.5 : 8)
            .frame(minHeight: compact ? 24 : 30, maxHeight: .infinity)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                SystemInteractiveRowBackground(
                    isCopied: isCopied,
                    isHovered: isHovered,
                    radius: compact ? 8.5 : 9.5
                )
            }
            .contentShape(RoundedRectangle(cornerRadius: compact ? 8.5 : 9.5, style: .continuous))
        }
        .buttonStyle(JadePressableStyle(scale: 0.97))
        .jadeCursor(.pointer)
        .focusEffectDisabled()
        .onHover { hovering in
            withAnimation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion)) {
                hoveredItemID = hovering ? item.id : (hoveredItemID == item.id ? nil : hoveredItemID)
            }
        }
    }

    private func trayVisualCard(_ item: IslandShelfItem) -> some View {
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
                        boxSize: 24,
                        iconSize: 13.5,
                        cornerRadius: 6.5
                    )

                    Spacer(minLength: 2)

                    if isCopied || isHovered {
                        JadeIcon(
                            name: isCopied ? .checkCircle : .copy,
                            size: 11.5,
                            style: .duoJade,
                            material: .obsidianGold,
                            active: true
                        )
                    }
                }

                Spacer(minLength: 0)

                Text(isRedacted ? MistShieldMask.fixedPlaceholder : item.title)
                    .font(.system(size: 11, weight: isCopied ? .semibold : .medium))
                    .foregroundStyle(
                        isCopied
                            ? ObsidianGoldPalette.champagne
                            : ObsidianGoldPalette.primaryText.opacity(isHovered ? 0.99 : 0.91)
                    )
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(7)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background {
                if isCopied {
                    JadeSelectionLozenge(radius: 10, material: .obsidianGold)
                }
            }
            .jadeSurface(
                .inset,
                radius: 10,
                selected: isCopied,
                hovered: isHovered
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(JadePressableStyle(scale: 0.96))
        .jadeCursor(.pointer)
        .focusEffectDisabled()
        .onHover { hovering in
            withAnimation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion)) {
                hoveredItemID = hovering ? item.id : (hoveredItemID == item.id ? nil : hoveredItemID)
            }
        }
    }

    /// Strictly self-contained 3-card fan stack whose rotated cards never escape `fanBoundingSize`.
    private func sculptedFanStack(cardWidth: CGFloat, cardHeight: CGFloat, spreadHovered: Bool) -> some View {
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
                                    ? [ObsidianGoldPalette.champagne.opacity(0.24), ObsidianGoldPalette.burnished.opacity(0.10)]
                                    : [Color.white.opacity(0.095), Color.white.opacity(0.032)],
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
                            .opacity(0.88)
                    } else if isFront, let frontItem, cardHeight >= 14 {
                        JadeIcon(
                            name: SystemBentoOptics.iconName(for: frontItem.kind),
                            size: min(11, cardHeight * 0.50),
                            style: .duoJade,
                            material: .obsidianGold,
                            active: spreadHovered
                        )
                    }
                }
                .overlay(
                    fanShape.strokeBorder(
                        isFront
                            ? ObsidianGoldPalette.champagne.opacity(spreadHovered ? 0.65 : 0.42)
                            : Color.white.opacity(0.14),
                        lineWidth: 0.7
                    )
                )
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

// MARK: - 4. 灵猴化身 (`builtin.system.wukongStage`) — `1×1 / 2×1`

struct IslandSystemWukongStageTile: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @Bindable var host: IslandStageHost
    let slotSize: IslandWidgetSize
    let reduceMotionOverride: Bool

    @State private var isVisorHovered = false
    @State private var hoveredChip: String?

    private var effectiveReduceMotion: Bool {
        reduceMotion || reduceMotionOverride
    }

    private func beaconColor(for expression: WukongVisorExpression) -> Color {
        switch expression {
        case .sentinel, .dizzy, .lowBattery, .acousticMuted:
            ObsidianGoldPalette.cinnabar
        case .joy, .savor, .backflip, .charging, .downloadFlow:
            SystemBentoOptics.celadonGlow
        default:
            ObsidianGoldPalette.champagne
        }
    }

    var body: some View {
        let expression = host.currentWukongVisorExpression
        let beacon = beaconColor(for: expression)
        let moodTitle = host.text(expression.moodTitleKey)

        Group {
            if slotSize == .wide2x1 {
                HStack(spacing: 11) {
                    visorPedestalButton(expression: expression, beacon: beacon, scale: 1.56)
                        .frame(width: 90)
                        .frame(maxHeight: .infinity)

                    Rectangle()
                        .fill(SystemBentoOptics.hairline)
                        .frame(width: 0.75)
                        .padding(.vertical, 6)

                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(beacon)
                                .frame(width: 6, height: 6)
                                .shadow(color: beacon.opacity(0.65), radius: 3)
                            Text(moodTitle)
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(ObsidianGoldPalette.primaryText)
                                .lineLimit(1)
                            Spacer(minLength: 2)
                            if host.mistEnabled {
                                JadeIcon(
                                    name: .mistVeil,
                                    size: 12,
                                    style: .duoJade,
                                    material: .obsidianGold,
                                    active: true
                                )
                            }
                        }

                        HStack(spacing: 6) {
                            wukongStatChip(
                                id: "desk",
                                icon: .desk,
                                value: "\(host.deskTotalCount)",
                                accessibilityLabel: host.text("island.compartment.shelf")
                            ) {
                                host.selectCompartment(.shelf)
                            }
                            wukongStatChip(
                                id: "clipboard",
                                icon: .clipboard,
                                value: "\(host.clipboardTotalCount)",
                                accessibilityLabel: host.text("island.action.clipboard")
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
                    VStack(spacing: 4) {
                        Spacer(minLength: 0)
                        visorHalo(expression: expression, beacon: beacon, scale: 1.46, haloWidth: 66, haloHeight: 44)
                        HStack(spacing: 4.5) {
                            Circle()
                                .fill(beacon)
                                .frame(width: 4.5, height: 4.5)
                                .shadow(color: beacon.opacity(0.60), radius: 2.5)
                            Text(moodTitle)
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(ObsidianGoldPalette.secondaryText)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(JadePressableStyle(scale: 0.94))
                .jadeCursor(.pointer)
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
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityLabel(moodTitle)
    }

    private func visorPedestalButton(
        expression: WukongVisorExpression,
        beacon: Color,
        scale: CGFloat
    ) -> some View {
        Button {
            host.handleWukongPoke()
        } label: {
            visorHalo(expression: expression, beacon: beacon, scale: scale, haloWidth: 74, haloHeight: 50)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(JadePressableStyle(scale: 0.93))
        .jadeCursor(.pointer)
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

    private func visorHalo(
        expression: WukongVisorExpression,
        beacon: Color,
        scale: CGFloat,
        haloWidth: CGFloat,
        haloHeight: CGFloat
    ) -> some View {
        ZStack {
            if !reduceTransparency {
                Ellipse()
                    .fill(
                        RadialGradient(
                            colors: [
                                beacon.opacity(isVisorHovered ? 0.25 : 0.14),
                                .clear
                            ],
                            center: .center,
                            startRadius: 4,
                            endRadius: haloWidth * 0.48
                        )
                    )
                    .frame(width: haloWidth, height: haloHeight)
            }
            if isVisorHovered {
                Ellipse()
                    .strokeBorder(beacon.opacity(0.24), lineWidth: 0.7)
                    .frame(width: haloWidth - 6, height: haloHeight - 4)
            }
            WukongGoldenVisorView(
                motion: host.motion,
                expression: expression,
                unitScale: scale,
                reduceMotion: effectiveReduceMotion
            )
            .scaleEffect(isVisorHovered && !effectiveReduceMotion ? 1.05 : 1.0)
        }
    }

    private func wukongStatChip(
        id: String,
        icon: JadeIconName,
        value: String,
        accessibilityLabel: String,
        action: @escaping @MainActor () -> Void
    ) -> some View {
        let isHovered = hoveredChip == id
        return Button(action: action) {
            HStack(spacing: 5) {
                JadeIcon(
                    name: icon,
                    size: 12.5,
                    style: .duoJade,
                    material: .obsidianGold,
                    active: isHovered
                )
                Text(value)
                    .font(.system(size: 11.5, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(ObsidianGoldPalette.champagne)
                    .contentTransition(.numericText())
            }
            .padding(.horizontal, 9)
            .frame(maxWidth: .infinity)
            .frame(height: 29)
            .jadeSurface(.inset, radius: 9, hovered: isHovered)
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(JadePressableStyle(scale: 0.95))
        .jadeCursor(.pointer)
        .focusEffectDisabled()
        .onHover { hovering in
            withAnimation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: effectiveReduceMotion)) {
                hoveredChip = hovering ? id : (hoveredChip == id ? nil : hoveredChip)
            }
        }
        .accessibilityLabel("\(accessibilityLabel) \(value)")
    }
}
