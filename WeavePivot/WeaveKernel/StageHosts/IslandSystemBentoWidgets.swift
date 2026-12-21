import AppKit
import SwiftUI
import WeaveDesignSystem
import WeaveKernelCore
import WeavePluginKit
import WeaveServices

// MARK: - Shared Horological System Widget Optics & Reusable Primitives (`Horology/` SSOT)

enum SystemBentoOptics {
    static let celadonGlow = JadeObsidianPalette.emeraldGlow
    static let amberGlow = JadeObsidianPalette.amberGlow

    static func iconName(for kind: AssetKind) -> JadeIconName {
        switch kind {
        case .image: .image
        case .link: .link
        case .file: .document
        case .text: .text
        }
    }

    static func jewelTone(for kind: AssetKind) -> JadeInstrumentJewelTone {
        switch kind {
        case .link: .emerald
        case .image: .amber
        case .file, .text: .emerald
        }
    }

    static func kindAccentColor(for kind: AssetKind, palette: JadeInstrumentPalette) -> Color {
        switch kind {
        case .text: palette.goldLight
        case .link: palette.emeraldHighlight
        case .image: palette.amberHighlight
        case .file: palette.goldMid
        }
    }
}

/// Machined CNC brass-rimmed medallion hosting a kind glyph or image thumbnail inside a recessed collet.
struct SystemKindMedallion: View {
    let kind: AssetKind
    let thumbnail: NSImage?
    let isCopied: Bool
    let isHovered: Bool
    let boxSize: CGFloat
    let iconSize: CGFloat
    let cornerRadius: CGFloat
    let palette: JadeInstrumentPalette

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let accent = isCopied ? palette.emeraldHighlight : SystemBentoOptics.kindAccentColor(for: kind, palette: palette)

        if let thumbnail, !isCopied {
            Image(nsImage: thumbnail)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: boxSize, height: boxSize)
                .clipShape(shape)
                .overlay(
                    shape.strokeBorder(
                        isHovered ? palette.goldCream.opacity(0.85) : palette.goldMid.opacity(0.45),
                        lineWidth: 0.78
                    )
                )
        } else {
            ZStack {
                shape
                    .fill(
                        LinearGradient(
                            colors: isCopied
                                ? [palette.emeraldMid.opacity(0.28), palette.wellTop]
                                : [palette.raisedCardTop, palette.wellTop],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                JadeIcon(
                    name: isCopied ? .checkCircle : SystemBentoOptics.iconName(for: kind),
                    size: iconSize,
                    style: .engraved,
                    monochromeColor: isCopied ? palette.emeraldHighlight : (isHovered ? palette.goldCream : accent)
                )
            }
            .frame(width: boxSize, height: boxSize)
            .overlay(
                shape.strokeBorder(
                    isCopied
                        ? palette.emeraldMid.opacity(0.75)
                        : (isHovered ? palette.goldCream.opacity(0.72) : palette.goldMid.opacity(0.38)),
                    lineWidth: 0.72
                )
            )
        }
    }
}

/// Shared recessed obsidian horological channel for interactive list rows inside system widgets.
struct SystemInteractiveRowBackground: View {
    let isCopied: Bool
    let isHovered: Bool
    let radius: CGFloat
    let palette: JadeInstrumentPalette

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        ZStack {
            JadeInstrumentRecessedWell(shape: shape, palette: palette, overhangHeight: 3.0)
            if isCopied {
                shape.fill(palette.emeraldMid.opacity(0.16))
                shape.strokeBorder(palette.emeraldMid.opacity(0.72), lineWidth: 0.88)
            } else if isHovered {
                shape.fill(palette.goldMid.opacity(0.08))
                shape.strokeBorder(palette.goldLight.opacity(0.55), lineWidth: 0.78)
            }
        }
    }
}

/// Pure layout metrics for the 4 built-in system Bento widgets across every `IslandWidgetSize` footprint.
/// Keeps row budgets, column counts, and fan bounding boxes deterministic and unit-testable.
enum IslandSystemWidgetLayoutMetrics {
    static func clipboardItemLimit(for size: IslandWidgetSize) -> Int {
        switch size {
        case .small1x1: 1
        case .wide2x1: 2
        case .tall1x2: 5
        case .canvas2x2: 4
        }
    }

    static func trayItemLimit(for size: IslandWidgetSize) -> Int {
        switch size {
        case .small1x1: 1
        case .wide2x1: 2
        case .tall1x2: 4
        case .canvas2x2: 4
        }
    }

    static func capturePadColumns(for size: IslandWidgetSize) -> Int {
        switch size {
        case .tall1x2: 1
        case .small1x1, .wide2x1, .canvas2x2: 2
        }
    }

    /// Strict self-contained bounding box for a 3-card tray fan stack, guaranteeing rotated cards
    /// never spill beyond their container edges at rest or on hover.
    static func fanBoundingSize(cardWidth: CGFloat, cardHeight: CGFloat) -> CGSize {
        let horizontalSpread = max(8, (cardWidth * 0.28).rounded(.up))
        let verticalLift = max(4, (cardHeight * 0.24).rounded(.up))
        return CGSize(
            width: cardWidth + horizontalSpread + 4,
            height: cardHeight + verticalLift + 4
        )
    }
}

// MARK: - 1. 剪贴灵匣 (`builtin.system.clipboard`) — Full-Bleed Obsidian Gold Horological Vault

struct IslandSystemClipboardBentoTile: View {
    @Environment(\.islandSurfaceStyle) private var islandSurfaceStyle
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @Bindable var host: IslandStageHost
    let slotSize: IslandWidgetSize
    let isPreview: Bool

    @State private var copiedItemID: String?
    @State private var hoveredItemID: String?
    @State private var isHeaderHovered = false

    private var palette: JadeInstrumentPalette {
        .obsidianGold(islandSurfaceStyle: islandSurfaceStyle, reduceTransparency: reduceTransparency)
    }

    private var maxItems: Int {
        IslandSystemWidgetLayoutMetrics.clipboardItemLimit(for: slotSize)
    }

    private var effectiveCount: Int {
        if !(isPreview && host.mistEnabled), host.clipboardTotalCount > 0 {
            return host.clipboardTotalCount
        }
        return isPreview ? 5 : 0
    }

    private var displayItems: [IslandShelfItem] {
        if !(isPreview && host.mistEnabled) {
            let source = host.recentClipboardItems.isEmpty ? host.recentShelfItems : host.recentClipboardItems
            if !source.isEmpty {
                return Array(source.prefix(maxItems))
            }
        }
        guard isPreview else { return [] }
        let samples: [IslandShelfItem] = [
            IslandShelfItem(
                id: "preview.clip.1",
                kind: .text,
                title: "WeavePivot v1.2 Release Notes",
                subtitle: "Text",
                previewText: "Obsidian Gold × Liquid Celadon Glass"
            ),
            IslandShelfItem(id: "preview.clip.2", kind: .link, title: "https://primordialweave.dev/sdk", subtitle: "URL"),
            IslandShelfItem(id: "preview.clip.3", kind: .image, title: "celadon-glass-token.png", subtitle: "PNG"),
            IslandShelfItem(id: "preview.clip.4", kind: .file, title: "contributions.json", subtitle: "JSON"),
            IslandShelfItem(id: "preview.clip.5", kind: .text, title: "swift test --filter Island", subtitle: "Text")
        ]
        return Array(samples.prefix(maxItems))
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
                let usesChamferCrown = (slotSize == .canvas2x2 || slotSize == .tall1x2) && !displayItems.isEmpty
                ZStack(alignment: .topTrailing) {
                    JadeInstrumentObsidianShell(
                        palette: p,
                        cornerRadius: 20,
                        chamferTopRight: usesChamferCrown ? 18 : 0,
                        showsCornerScrews: true,
                        grainSeed: 0x636C_6970_0101
                    )

                    if usesChamferCrown {
                        JadeInstrumentKnurledWheel(
                            width: 15,
                            height: 6.5,
                            pattern: .verticalRibs,
                            showsStemCollar: true,
                            palette: p,
                            tooltip: host.text("island.action.clipboard")
                        ) {
                            host.triggerShortcut(.showClipboard)
                        }
                        .rotationEffect(.degrees(45))
                        .offset(x: -2.0, y: 3.4)
                        .zIndex(3)
                    }

                    Group {
                        if displayItems.isEmpty {
                            emptyVaultChamber(palette: p, compact: h < 120)
                        } else {
                            switch slotSize {
                            case .small1x1:
                                if let first = displayItems.first {
                                    smallFocusLayout(for: first, palette: p, height: h)
                                }
                            case .wide2x1:
                                wideDialAndDualSlipsLayout(palette: p, height: h)
                            case .tall1x2:
                                tallHistoryLayout(palette: p)
                            case .canvas2x2:
                                canvasSpotlightLayout(palette: p, compactH: h < 220)
                            }
                        }
                    }
                    .padding(.horizontal, w < 120 ? 8 : 11)
                    .padding(.vertical, h < 120 ? 8 : 10)
                    .frame(width: w, height: h, alignment: .topLeading)
                }
                .frame(width: w, height: h)
            }
        }
        .accessibilityLabel(host.text("island.v4.widget.clipboard"))
    }

    // MARK: Empty Chamber

    private func emptyVaultChamber(palette p: JadeInstrumentPalette, compact: Bool) -> some View {
        Button {
            host.triggerShortcut(.showClipboard)
        } label: {
            VStack(spacing: 6) {
                Spacer(minLength: 0)
                ZStack {
                    JadeInstrumentBezelRing(
                        palette: p,
                        diameter: compact ? 42 : 50,
                        tickCount: 36
                    )
                    JadeIcon(
                        name: .clipboard,
                        size: compact ? 15 : 18,
                        style: .engraved,
                        monochromeColor: p.goldLight
                    )
                }
                Text(host.text("island.action.clipboard"))
                    .font(.system(size: 10.2, weight: .semibold, design: .rounded))
                    .foregroundStyle(p.secondaryInk)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(JadePressableStyle(scale: 0.96))
        .focusEffectDisabled()
    }

    // MARK: 1×1 Pocket Clipboard Seal

    private func smallFocusLayout(for item: IslandShelfItem, palette p: JadeInstrumentPalette, height: CGFloat) -> some View {
        let isCopied = copiedItemID == item.id
        let isHovered = hoveredItemID == item.id
        let thumb = thumbnail(for: item)
        let slipShape = RoundedRectangle(cornerRadius: 10, style: .continuous)

        return Button {
            triggerCopy(item)
        } label: {
            VStack(alignment: .leading, spacing: height < 120 ? 4 : 6) {
                HStack(spacing: 5) {
                    SystemKindMedallion(
                        kind: item.kind,
                        thumbnail: nil,
                        isCopied: isCopied,
                        isHovered: isHovered,
                        boxSize: 21,
                        iconSize: 11,
                        cornerRadius: 6,
                        palette: p
                    )

                    if item.isPinned && !isCopied {
                        JadeInstrumentJewel(tone: .amber, palette: p, diameter: 5.5, lit: true, colletRing: true)
                    } else if isCopied {
                        JadeInstrumentJewel(tone: .emerald, palette: p, diameter: 5.5, lit: true, colletRing: true)
                    }

                    Spacer(minLength: 2)

                    if effectiveCount > 0 {
                        Text("\(effectiveCount)")
                            .font(.system(size: 10.5, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(p.goldCream)
                            .contentTransition(.numericText())
                            .padding(.horizontal, 6)
                            .frame(height: 17)
                            .background {
                                JadeInstrumentRecessedWell(shape: Capsule(style: .continuous), palette: p, overhangHeight: 2.2)
                            }
                            .overlay(Capsule(style: .continuous).strokeBorder(p.goldMid.opacity(0.45), lineWidth: 0.6))
                    }
                }

                // Recessed latest-clip obsidian slip
                HStack(alignment: .center, spacing: 6) {
                    if let thumb {
                        SystemKindMedallion(
                            kind: item.kind,
                            thumbnail: thumb,
                            isCopied: isCopied,
                            isHovered: isHovered,
                            boxSize: 28,
                            iconSize: 13,
                            cornerRadius: 6,
                            palette: p
                        )
                    }

                    Text(displayTitle(for: item))
                        .font(.system(size: height < 120 ? 10.2 : 11.0, weight: isCopied ? .semibold : .medium))
                        .foregroundStyle(isCopied ? p.emeraldHighlight : p.goldCream.opacity(isHovered ? 1.0 : 0.92))
                        .lineLimit(height < 120 ? 2 : 3)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background {
                    SystemInteractiveRowBackground(isCopied: isCopied, isHovered: isHovered, radius: 10, palette: p)
                }
                .contentShape(slipShape)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .buttonStyle(JadePressableStyle(scale: 0.96))
        .focusEffectDisabled()
        .onHover { hovering in
            withAnimation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion)) {
                hoveredItemID = hovering ? item.id : (hoveredItemID == item.id ? nil : hoveredItemID)
            }
        }
    }

    // MARK: 2×1 Escapement Count Dial + Dual Silk-Ruled Slips

    private func wideDialAndDualSlipsLayout(palette p: JadeInstrumentPalette, height: CGFloat) -> some View {
        let dialD = max(44, min(64, height - 28))
        return HStack(spacing: 9) {
            // Left CNC 48-tick Clipboard Count Dial (tap opens Weft/Clipboard)
            Button {
                host.triggerShortcut(.showClipboard)
            } label: {
                ZStack {
                    JadeInstrumentBezelRing(
                        palette: p,
                        diameter: dialD,
                        tickCount: 48,
                        coronaTone: copiedItemID != nil ? .emerald : nil,
                        showOuterCoronaSpace: copiedItemID != nil
                    )
                    VStack(spacing: 1) {
                        JadeIcon(
                            name: .clipboard,
                            size: max(9, dialD * 0.19),
                            style: .engraved,
                            monochromeColor: p.goldLight
                        )
                        Text("\(effectiveCount)")
                            .font(.system(size: max(11, dialD * 0.25), weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(p.goldCream)
                            .contentTransition(.numericText())
                    }
                }
                .frame(width: dialD, height: dialD)
            }
            .buttonStyle(JadePressableStyle(scale: 0.95))
            .focusEffectDisabled()
            .jadeTooltip(host.text("island.action.clipboard"))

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

            // Right: Dual recessed obsidian slips
            VStack(spacing: 5.5) {
                ForEach(displayItems) { item in
                    clipboardRow(
                        item,
                        palette: p,
                        compact: height < 120,
                        showThumbnail: true,
                        maxRowHeight: .infinity
                    )
                }
                if displayItems.count < 2 {
                    Spacer(minLength: 0)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    // MARK: 1×2 Vertical History Rack

    private func tallHistoryLayout(palette p: JadeInstrumentPalette) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            clipboardHeaderButton(palette: p, reserveCrownSpace: true)
            Rectangle().fill(p.silkRule).frame(height: 0.7)
            VStack(spacing: 4) {
                ForEach(displayItems) { item in
                    clipboardRow(item, palette: p, compact: true, showThumbnail: false, maxRowHeight: .infinity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: 2×2 Master Clipboard Vault Console

    private func canvasSpotlightLayout(palette p: JadeInstrumentPalette, compactH: Bool) -> some View {
        VStack(alignment: .leading, spacing: compactH ? 4.5 : 6) {
            clipboardHeaderButton(palette: p, reserveCrownSpace: true)

            if let lead = displayItems.first {
                spotlightHeroCard(for: lead, palette: p, compactH: compactH)
            }

            if displayItems.count > 1 {
                Rectangle().fill(p.silkRule).frame(height: 0.7)

                VStack(spacing: 4.5) {
                    ForEach(Array(displayItems.dropFirst().prefix(3))) { item in
                        clipboardRow(
                            item,
                            palette: p,
                            compact: true,
                            showThumbnail: false,
                            maxRowHeight: compactH ? 28 : 34
                        )
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func clipboardHeaderButton(palette p: JadeInstrumentPalette, reserveCrownSpace: Bool) -> some View {
        Button {
            host.triggerShortcut(.showClipboard)
        } label: {
            HStack(spacing: 6) {
                ZStack {
                    Circle()
                        .fill(p.brushedGoldVertical)
                        .frame(width: 17, height: 17)
                        .overlay(Circle().strokeBorder(p.goldCream.opacity(0.82), lineWidth: 0.55))
                    JadeIcon(name: .clipboard, size: 9, style: .engraved, monochromeColor: p.goldBronzeShadow)
                }
                Text(host.text("island.v4.widget.clipboard"))
                    .font(.system(size: 10.6, weight: .bold, design: .rounded))
                    .foregroundStyle(isHeaderHovered ? p.goldCream : p.primaryInk)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if effectiveCount > 0 {
                    Text("\(effectiveCount)")
                        .font(.system(size: 10.2, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(p.goldLight)
                        .contentTransition(.numericText())
                        .padding(.horizontal, 6)
                        .frame(height: 16)
                        .background {
                            JadeInstrumentRecessedWell(shape: Capsule(style: .continuous), palette: p, overhangHeight: 2.0)
                        }
                }
            }
            .padding(.trailing, reserveCrownSpace ? 18 : 0)
            .frame(height: 19)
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

    private func spotlightHeroCard(for item: IslandShelfItem, palette p: JadeInstrumentPalette, compactH: Bool) -> some View {
        let isCopied = copiedItemID == item.id
        let isHovered = hoveredItemID == item.id
        let thumb = thumbnail(for: item)
        let excerpt: String? = {
            guard !isRedacted,
                  let preview = item.previewText?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !preview.isEmpty,
                  preview != item.title else { return nil }
            return preview
        }()

        return Button {
            triggerCopy(item)
        } label: {
            HStack(spacing: 9) {
                SystemKindMedallion(
                    kind: item.kind,
                    thumbnail: thumb,
                    isCopied: isCopied,
                    isHovered: isHovered,
                    boxSize: thumb != nil ? 34 : 30,
                    iconSize: 14,
                    cornerRadius: 7.5,
                    palette: p
                )

                VStack(alignment: .leading, spacing: 2) {
                    Text(displayTitle(for: item))
                        .font(.system(size: 11.4, weight: .semibold))
                        .foregroundStyle(isCopied ? p.emeraldHighlight : p.goldCream)
                        .lineLimit(excerpt == nil ? 2 : 1)

                    if let excerpt {
                        Text(excerpt)
                            .font(.system(size: 9.6, weight: .regular))
                            .foregroundStyle(p.secondaryInk)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if isCopied {
                    JadeInstrumentJewel(tone: .emerald, palette: p, diameter: 6.5, lit: true, colletRing: true)
                } else if isHovered {
                    JadeIcon(name: .copy, size: 11.5, style: .engraved, monochromeColor: p.goldCream)
                }
            }
            .padding(.horizontal, 9)
            .frame(height: compactH ? 42 : 50)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                SystemInteractiveRowBackground(isCopied: isCopied, isHovered: isHovered, radius: 10.5, palette: p)
            }
            .contentShape(RoundedRectangle(cornerRadius: 10.5, style: .continuous))
        }
        .buttonStyle(JadePressableStyle(scale: 0.97))
        .focusEffectDisabled()
        .onHover { hovering in
            withAnimation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion)) {
                hoveredItemID = hovering ? item.id : (hoveredItemID == item.id ? nil : hoveredItemID)
            }
        }
    }

    private func clipboardRow(
        _ item: IslandShelfItem,
        palette p: JadeInstrumentPalette,
        compact: Bool,
        showThumbnail: Bool,
        maxRowHeight: CGFloat
    ) -> some View {
        let isCopied = copiedItemID == item.id
        let isHovered = hoveredItemID == item.id
        let thumb = showThumbnail ? thumbnail(for: item) : nil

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

                Text(displayTitle(for: item))
                    .font(.system(size: compact ? 10.4 : 11.0, weight: isCopied ? .semibold : .medium))
                    .foregroundStyle(isCopied ? p.emeraldHighlight : (isHovered ? p.goldCream : p.primaryInk))
                    .lineLimit(1)

                Spacer(minLength: 4)

                if isCopied {
                    JadeInstrumentJewel(tone: .emerald, palette: p, diameter: 5.5, lit: true, colletRing: true)
                } else if isHovered {
                    JadeIcon(name: .copy, size: compact ? 9.5 : 10.5, style: .engraved, monochromeColor: p.goldLight)
                }
            }
            .padding(.horizontal, compact ? 6 : 7.5)
            .frame(minHeight: compact ? 22 : 28, maxHeight: maxRowHeight)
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

    private func displayTitle(for item: IslandShelfItem) -> String {
        isRedacted ? MistShieldMask.fixedPlaceholder : item.title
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

// MARK: - 2. 捕光瞬截 (`builtin.system.captureCluster`) — Full-Bleed Obsidian Gold Quad-Shutter Instrument

struct IslandSystemCaptureClusterTile: View {
    @Environment(\.islandSurfaceStyle) private var islandSurfaceStyle
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @Bindable var host: IslandStageHost
    let slotSize: IslandWidgetSize

    private var palette: JadeInstrumentPalette {
        .obsidianGold(islandSurfaceStyle: islandSurfaceStyle, reduceTransparency: reduceTransparency)
    }

    private struct CapturePadItem: Identifiable {
        let id: String
        let icon: JadeIconName
        let title: String
        let shortcutHint: String?
        let activeJewelTone: JadeInstrumentJewelTone?
        let action: @MainActor () -> Void
    }

    private func padItems() -> [CapturePadItem] {
        [
            CapturePadItem(
                id: "capture.region",
                icon: .capture,
                title: host.text("island.action.capture"),
                shortcutHint: host.shortcutHint(for: .captureRegion),
                activeJewelTone: nil
            ) {
                host.executeQuickAction(.captureRegion)
            },
            CapturePadItem(
                id: "capture.scroll",
                icon: .scrollCapture,
                title: host.text("capture.scroll.short"),
                shortcutHint: host.shortcutHint(for: .captureScrolling),
                activeJewelTone: nil
            ) {
                host.executeQuickAction(.captureScroll)
            },
            CapturePadItem(
                id: "capture.record",
                icon: .screenRecord,
                title: host.text("capture.record.startShort"),
                shortcutHint: host.shortcutHint(for: .captureQuickRecord),
                activeJewelTone: host.isScreenRecordingActive ? .cinnabar : nil
            ) {
                host.executeQuickAction(.captureQuickRecord)
            },
            CapturePadItem(
                id: "capture.mist",
                icon: .mistVeil,
                title: host.text("island.action.mist"),
                shortcutHint: host.shortcutHint(for: .toggleMist),
                activeJewelTone: host.mistEnabled ? .emerald : nil
            ) {
                host.executeQuickAction(.toggleMist)
            }
        ]
    }

    var body: some View {
        let p = palette
        let items = padItems()

        GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height
            let insetPad: CGFloat = min(w, h) < 120 ? 8 : 11

            ZStack {
                JadeInstrumentObsidianShell(
                    palette: p,
                    cornerRadius: 20,
                    showsCornerScrews: true,
                    grainSeed: 0x6361_7074_0202
                )

                Group {
                    switch slotSize {
                    case .small1x1:
                        twoByTwoMatrix(items: items, style: .iconOnly, spacing: 6, palette: p)
                    case .wide2x1:
                        twoByTwoMatrix(items: items, style: .wideCompact, spacing: 6, palette: p)
                    case .tall1x2:
                        VStack(spacing: 6) {
                            ForEach(items) { item in
                                CaptureHorologyPadButton(item: item, style: .tallStrip, palette: p)
                            }
                        }
                    case .canvas2x2:
                        twoByTwoMatrix(items: items, style: .heroDeck, spacing: 7.5, palette: p)
                    }
                }
                .padding(insetPad)
                .frame(width: w, height: h)
            }
            .frame(width: w, height: h)
        }
        .accessibilityLabel(host.text("island.v4.widget.captureCluster"))
    }

    private func twoByTwoMatrix(
        items: [CapturePadItem],
        style: CapturePadStyle,
        spacing: CGFloat,
        palette: JadeInstrumentPalette
    ) -> some View {
        VStack(spacing: spacing) {
            HStack(spacing: spacing) {
                CaptureHorologyPadButton(item: items[0], style: style, palette: palette)
                CaptureHorologyPadButton(item: items[1], style: style, palette: palette)
            }
            HStack(spacing: spacing) {
                CaptureHorologyPadButton(item: items[2], style: style, palette: palette)
                CaptureHorologyPadButton(item: items[3], style: style, palette: palette)
            }
        }
    }

    private enum CapturePadStyle {
        case iconOnly
        case wideCompact
        case tallStrip
        case heroDeck
    }

    private struct CaptureHorologyPadButton: View {
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        let item: CapturePadItem
        let style: CapturePadStyle
        let palette: JadeInstrumentPalette

        @State private var isHovered = false

        var body: some View {
            let activeTone = item.activeJewelTone
            let isActive = activeTone != nil
            let padRadius: CGFloat = style == .heroDeck ? 12 : 9.5
            let padShape = RoundedRectangle(cornerRadius: padRadius, style: .continuous)
            let activeColors = activeTone.map { palette.jewelColors(for: $0) }

            Button {
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                item.action()
            } label: {
                Group {
                    switch style {
                    case .iconOnly:
                        ZStack(alignment: .topTrailing) {
                            ZStack {
                                Circle()
                                    .fill(
                                        RadialGradient(
                                            colors: isActive
                                                ? [(activeColors?.mid ?? palette.goldMid).opacity(0.28), palette.wellTop]
                                                : [palette.raisedCardTop, palette.wellTop],
                                            center: UnitPoint(x: 0.35, y: 0.30),
                                            startRadius: 1,
                                            endRadius: 18
                                        )
                                    )
                                    .frame(width: 30, height: 30)
                                    .overlay(
                                        Circle().strokeBorder(
                                            isActive
                                                ? (activeColors?.highlight ?? palette.goldCream).opacity(0.85)
                                                : (isHovered ? palette.goldCream.opacity(0.85) : palette.goldMid.opacity(0.48)),
                                            lineWidth: 0.85
                                        )
                                    )

                                JadeIcon(
                                    name: item.icon,
                                    size: 14.5,
                                    style: .engraved,
                                    monochromeColor: isActive
                                        ? (activeColors?.highlight ?? palette.goldCream)
                                        : (isHovered ? palette.goldCream : palette.goldLight)
                                )
                                .scaleEffect(isHovered && !reduceMotion ? 1.07 : 1.0)
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)

                            if let tone = activeTone {
                                JadeInstrumentJewel(tone: tone, palette: palette, diameter: 5.2, lit: true, colletRing: true)
                                    .padding(5)
                            }
                        }

                    case .wideCompact, .tallStrip:
                        HStack(spacing: style == .tallStrip ? 8 : 6.5) {
                            ZStack {
                                Circle()
                                    .fill(palette.raisedCardTop)
                                    .frame(width: style == .tallStrip ? 24 : 22, height: style == .tallStrip ? 24 : 22)
                                    .overlay(
                                        Circle().strokeBorder(
                                            isActive
                                                ? (activeColors?.highlight ?? palette.goldCream).opacity(0.82)
                                                : palette.goldMid.opacity(0.48),
                                            lineWidth: 0.78
                                        )
                                    )
                                JadeIcon(
                                    name: item.icon,
                                    size: style == .tallStrip ? 12 : 11,
                                    style: .engraved,
                                    monochromeColor: isActive
                                        ? (activeColors?.highlight ?? palette.goldCream)
                                        : (isHovered ? palette.goldCream : palette.goldLight)
                                )
                            }

                            Text(item.title)
                                .font(.system(size: 10.6, weight: .semibold, design: .rounded))
                                .foregroundStyle(
                                    isActive
                                        ? (activeColors?.highlight ?? palette.goldCream)
                                        : (isHovered ? palette.goldCream : pInk)
                                )
                                .lineLimit(1)

                            Spacer(minLength: 2)

                            if let tone = activeTone {
                                JadeInstrumentJewel(tone: tone, palette: palette, diameter: 5.6, lit: true, colletRing: true)
                            }
                        }
                        .padding(.horizontal, style == .tallStrip ? 8 : 7)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                    case .heroDeck:
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(alignment: .top) {
                                ZStack {
                                    Circle()
                                        .fill(
                                            RadialGradient(
                                                colors: isActive
                                                    ? [(activeColors?.mid ?? palette.goldMid).opacity(0.28), palette.wellTop]
                                                    : [palette.raisedCardTop, palette.wellTop],
                                                center: UnitPoint(x: 0.35, y: 0.30),
                                                startRadius: 1,
                                                endRadius: 20
                                            )
                                        )
                                        .frame(width: 34, height: 34)
                                        .overlay(
                                            Circle().strokeBorder(
                                                isActive
                                                    ? (activeColors?.highlight ?? palette.goldCream).opacity(0.88)
                                                    : (isHovered ? palette.goldCream.opacity(0.85) : palette.goldMid.opacity(0.55)),
                                                lineWidth: 0.9
                                            )
                                        )

                                    JadeIcon(
                                        name: item.icon,
                                        size: 16,
                                        style: .engraved,
                                        monochromeColor: isActive
                                            ? (activeColors?.highlight ?? palette.goldCream)
                                            : (isHovered ? palette.goldCream : palette.goldLight)
                                    )
                                    .scaleEffect(isHovered && !reduceMotion ? 1.07 : 1.0)
                                }

                                Spacer(minLength: 4)

                                if let tone = activeTone {
                                    JadeInstrumentJewel(tone: tone, palette: palette, diameter: 6.5, lit: true, colletRing: true)
                                        .padding(.top, 4)
                                } else if let hint = item.shortcutHint, !hint.isEmpty {
                                    Text(hint)
                                        .font(.system(size: 8.6, weight: .semibold, design: .rounded).monospacedDigit())
                                        .foregroundStyle(palette.warmGoldInk)
                                        .lineLimit(1)
                                        .fixedSize()
                                        .padding(.horizontal, 5.5)
                                        .frame(height: 16)
                                        .background(palette.wellTop, in: Capsule(style: .continuous))
                                        .overlay(
                                            Capsule(style: .continuous)
                                                .strokeBorder(palette.goldMid.opacity(0.42), lineWidth: 0.55)
                                        )
                                }
                            }

                            Spacer(minLength: 2)

                            Text(item.title)
                                .font(.system(size: 11.4, weight: .semibold, design: .rounded))
                                .foregroundStyle(
                                    isActive
                                        ? (activeColors?.highlight ?? palette.goldCream)
                                        : (isHovered ? palette.goldCream : pInk)
                                )
                                .lineLimit(1)
                        }
                        .padding(9)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    }
                }
                .background {
                    ZStack {
                        JadeInstrumentRecessedWell(shape: padShape, palette: palette, overhangHeight: 3.5)
                        if let activeColors {
                            padShape.fill(activeColors.mid.opacity(0.14))
                            padShape.strokeBorder(activeColors.mid.opacity(0.75), lineWidth: 0.95)
                        } else if isHovered {
                            padShape.fill(palette.goldMid.opacity(0.08))
                            padShape.strokeBorder(palette.goldLight.opacity(0.62), lineWidth: 0.82)
                        }
                    }
                }
                .contentShape(padShape)
            }
            .buttonStyle(JadePressableStyle(scale: 0.94))
            .focusEffectDisabled()
            .onHover { hovering in
                withAnimation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion)) {
                    isHovered = hovering
                }
            }
            .jadeTooltip(item.title, icon: item.icon)
            .accessibilityLabel(item.title)
        }

        private var pInk: Color {
            palette.primaryInk.opacity(0.92)
        }
    }
}
