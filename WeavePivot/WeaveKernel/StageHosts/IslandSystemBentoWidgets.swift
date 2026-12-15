import AppKit
import SwiftUI
import WeaveDesignSystem
import WeaveKernelCore
import WeavePluginKit
import WeaveServices

// MARK: - Shared Obsidian-Gold System Widget Micro-Tokens & Reusable Primitives

enum SystemBentoOptics {
    static let celadonGlow = Color(red: 0.388, green: 0.761, blue: 0.659)
    static let amberGlow = Color(red: 0.929, green: 0.725, blue: 0.369)
    static let hairline = ObsidianGoldPalette.champagne.opacity(0.14)
    static let subtleRowFill = Color.white.opacity(0.032)
    static let subtleRowStroke = ObsidianGoldPalette.champagne.opacity(0.08)
    static let hoverRowStroke = ObsidianGoldPalette.champagne.opacity(0.24)

    static func accentColor(for kind: AssetKind) -> Color {
        switch kind {
        case .text: ObsidianGoldPalette.champagne
        case .link: celadonGlow
        case .image: amberGlow
        case .file: ObsidianGoldPalette.burnished
        }
    }

    static func iconName(for kind: AssetKind) -> JadeIconName {
        switch kind {
        case .image: .image
        case .link: .link
        case .file: .document
        case .text: .text
        }
    }
}

/// Sculpted obsidian-gold medallion hosting a kind glyph or image thumbnail with subtle inner luminance.
struct SystemKindMedallion: View {
    let kind: AssetKind
    let thumbnail: NSImage?
    let isCopied: Bool
    let isHovered: Bool
    let boxSize: CGFloat
    let iconSize: CGFloat
    let cornerRadius: CGFloat

    var body: some View {
        let accent = isCopied ? ObsidianGoldPalette.champagne : SystemBentoOptics.accentColor(for: kind)
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        if let thumbnail, !isCopied {
            Image(nsImage: thumbnail)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: boxSize, height: boxSize)
                .clipShape(shape)
                .overlay(
                    shape.strokeBorder(
                        ObsidianGoldPalette.champagne.opacity(isHovered ? 0.42 : 0.22),
                        lineWidth: 0.65
                    )
                )
        } else {
            JadeIcon(
                name: isCopied ? .checkCircle : SystemBentoOptics.iconName(for: kind),
                size: iconSize,
                style: .duoJade,
                material: .obsidianGold,
                active: isCopied || isHovered
            )
            .frame(width: boxSize, height: boxSize)
            .background(
                LinearGradient(
                    colors: [
                        accent.opacity(isCopied || isHovered ? 0.22 : 0.14),
                        accent.opacity(isCopied || isHovered ? 0.09 : 0.05)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                in: shape
            )
            .overlay(
                shape.strokeBorder(
                    accent.opacity(isCopied || isHovered ? 0.36 : 0.18),
                    lineWidth: 0.6
                )
            )
        }
    }
}

/// Shared obsidian recessed surface for interactive list rows inside `.inset` system widgets.
struct SystemInteractiveRowBackground: View {
    let isCopied: Bool
    let isHovered: Bool
    let radius: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if isCopied {
            JadeSelectionLozenge(radius: radius, material: .obsidianGold)
        } else {
            shape
                .fill(isHovered ? ObsidianGoldPalette.warmWashHover : SystemBentoOptics.subtleRowFill)
                .overlay(
                    shape.strokeBorder(
                        isHovered ? SystemBentoOptics.hoverRowStroke : SystemBentoOptics.subtleRowStroke,
                        lineWidth: 0.6
                    )
                )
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

// MARK: - 1. 剪贴灵匣 (`builtin.system.clipboard`) — `1×1 / 2×1 / 1×2 / 2×2`

struct IslandSystemClipboardBentoTile: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @Bindable var host: IslandStageHost
    let slotSize: IslandWidgetSize
    let isPreview: Bool

    @State private var copiedItemID: String?
    @State private var hoveredItemID: String?
    @State private var isHeaderHovered = false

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
        Group {
            if displayItems.isEmpty {
                emptyState
            } else {
                switch slotSize {
                case .small1x1:
                    if let first = displayItems.first {
                        smallFocusLayout(for: first)
                    }
                case .wide2x1:
                    wideTwoRowLayout
                case .tall1x2:
                    tallHistoryLayout
                case .canvas2x2:
                    canvasSpotlightLayout
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityLabel(host.text("island.v4.widget.clipboard"))
    }

    // MARK: Empty

    private var emptyState: some View {
        Button {
            host.triggerShortcut(.showClipboard)
        } label: {
            VStack(spacing: 6) {
                Spacer(minLength: 0)
                ZStack {
                    if !reduceTransparency {
                        Circle()
                            .fill(
                                RadialGradient(
                                    colors: [ObsidianGoldPalette.goldWash, .clear],
                                    center: .center,
                                    startRadius: 2,
                                    endRadius: 20
                                )
                            )
                            .frame(width: 38, height: 38)
                    }
                    JadeIcon(name: .goldenWeft, size: 19, style: .duoJade, material: .obsidianGold)
                }
                Text(host.text("island.action.clipboard"))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(ObsidianGoldPalette.secondaryText)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(JadePressableStyle(scale: 0.96))
        .jadeCursor(.pointer)
        .focusEffectDisabled()
    }

    // MARK: 1×1 Direct Focus (`124 × 80`)

    private func smallFocusLayout(for item: IslandShelfItem) -> some View {
        let isCopied = copiedItemID == item.id
        let isHovered = hoveredItemID == item.id
        let thumb = thumbnail(for: item)

        return Button {
            triggerCopy(item)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 5) {
                    SystemKindMedallion(
                        kind: item.kind,
                        thumbnail: nil,
                        isCopied: isCopied,
                        isHovered: isHovered,
                        boxSize: 20,
                        iconSize: 11.5,
                        cornerRadius: 6
                    )
                    if item.isPinned && !isCopied {
                        JadeIcon(name: .pin, size: 9.5, style: .engraved, monochromeColor: ObsidianGoldPalette.champagne.opacity(0.78))
                    }
                    Spacer(minLength: 4)
                    if effectiveCount > 0 {
                        Text("\(effectiveCount)")
                            .font(.system(size: 11, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(ObsidianGoldPalette.champagne.opacity(0.92))
                            .contentTransition(.numericText())
                    }
                }

                HStack(alignment: .center, spacing: 7) {
                    if let thumb {
                        SystemKindMedallion(
                            kind: item.kind,
                            thumbnail: thumb,
                            isCopied: isCopied,
                            isHovered: isHovered,
                            boxSize: 32,
                            iconSize: 14,
                            cornerRadius: 6.5
                        )
                    }

                    Text(displayTitle(for: item))
                        .font(.system(size: 11.5, weight: isCopied ? .semibold : .medium))
                        .foregroundStyle(
                            isCopied
                                ? ObsidianGoldPalette.champagne
                                : ObsidianGoldPalette.primaryText.opacity(isHovered ? 0.99 : 0.92)
                        )
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                Spacer(minLength: 0)
            }
            .padding(5)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background {
                if isCopied {
                    JadeSelectionLozenge(radius: 10, material: .obsidianGold)
                } else if isHovered {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(ObsidianGoldPalette.warmWash)
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(SystemBentoOptics.hoverRowStroke, lineWidth: 0.6)
                        )
                }
            }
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

    // MARK: 2×1 Dual-Row Fast Copy Strip (`282 × 80`)

    private var wideTwoRowLayout: some View {
        VStack(spacing: 6) {
            ForEach(displayItems) { item in
                clipboardRow(
                    item,
                    compact: false,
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

    // MARK: 1×2 Vertical History Stack (`124 × 190`)

    private var tallHistoryLayout: some View {
        VStack(alignment: .leading, spacing: 4) {
            clipboardHeaderButton
            JadeDivider()
            VStack(spacing: 3.5) {
                ForEach(displayItems) { item in
                    clipboardRow(
                        item,
                        compact: true,
                        showThumbnail: false,
                        maxRowHeight: .infinity
                    )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: 2×2 Spotlight + Recent List (`282 × 190`)

    private var canvasSpotlightLayout: some View {
        VStack(alignment: .leading, spacing: 4) {
            clipboardHeaderButton

            if let lead = displayItems.first {
                spotlightHeroCard(for: lead)
            }

            if displayItems.count > 1 {
                JadeDivider()

                VStack(spacing: 4) {
                    ForEach(Array(displayItems.dropFirst().prefix(3))) { item in
                        clipboardRow(
                            item,
                            compact: true,
                            showThumbnail: false,
                            maxRowHeight: 30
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

    private var clipboardHeaderButton: some View {
        Button {
            host.triggerShortcut(.showClipboard)
        } label: {
            HStack(spacing: 6) {
                JadeIcon(
                    name: .clipboard,
                    size: 12.5,
                    style: .duoJade,
                    material: .obsidianGold,
                    active: isHeaderHovered
                )
                Text(host.text("island.v4.widget.clipboard"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(ObsidianGoldPalette.primaryText.opacity(isHeaderHovered ? 0.99 : 0.86))
                    .lineLimit(1)
                Spacer(minLength: 4)
                if effectiveCount > 0 {
                    Text("\(effectiveCount)")
                        .font(.system(size: 11, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(ObsidianGoldPalette.champagne.opacity(0.92))
                        .contentTransition(.numericText())
                }
            }
            .frame(height: 18)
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

    private func spotlightHeroCard(for item: IslandShelfItem) -> some View {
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
                    iconSize: 15,
                    cornerRadius: 7.5
                )

                VStack(alignment: .leading, spacing: 2) {
                    Text(displayTitle(for: item))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(isCopied ? ObsidianGoldPalette.champagne : ObsidianGoldPalette.primaryText)
                        .lineLimit(excerpt == nil ? 2 : 1)

                    if let excerpt {
                        Text(excerpt)
                            .font(.system(size: 10, weight: .regular))
                            .foregroundStyle(ObsidianGoldPalette.secondaryText)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if isCopied || isHovered {
                    JadeIcon(
                        name: isCopied ? .checkCircle : .copy,
                        size: 12.5,
                        style: .duoJade,
                        material: .obsidianGold,
                        active: true
                    )
                }
            }
            .padding(.horizontal, 9)
            .frame(height: 48)
            .frame(maxWidth: .infinity, alignment: .leading)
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
        .buttonStyle(JadePressableStyle(scale: 0.97))
        .jadeCursor(.pointer)
        .focusEffectDisabled()
        .onHover { hovering in
            withAnimation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion)) {
                hoveredItemID = hovering ? item.id : (hoveredItemID == item.id ? nil : hoveredItemID)
            }
        }
    }

    private func clipboardRow(
        _ item: IslandShelfItem,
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
            HStack(spacing: compact ? 6.5 : 8) {
                SystemKindMedallion(
                    kind: item.kind,
                    thumbnail: thumb,
                    isCopied: isCopied,
                    isHovered: isHovered,
                    boxSize: compact ? 18 : 22,
                    iconSize: compact ? 10.5 : 12.5,
                    cornerRadius: compact ? 5 : 6
                )

                Text(displayTitle(for: item))
                    .font(.system(size: compact ? 11 : 11.5, weight: isCopied ? .semibold : .medium))
                    .foregroundStyle(
                        isCopied
                            ? ObsidianGoldPalette.champagne
                            : ObsidianGoldPalette.primaryText.opacity(isHovered ? 0.99 : 0.91)
                    )
                    .lineLimit(1)

                Spacer(minLength: 4)

                if isCopied || isHovered {
                    JadeIcon(
                        name: isCopied ? .checkCircle : .copy,
                        size: compact ? 10.5 : 11.5,
                        style: .duoJade,
                        material: .obsidianGold,
                        active: true
                    )
                }
            }
            .padding(.horizontal, compact ? 6.5 : 8)
            .frame(minHeight: compact ? 22 : 30, maxHeight: maxRowHeight)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                SystemInteractiveRowBackground(
                    isCopied: isCopied,
                    isHovered: isHovered,
                    radius: compact ? 8 : 9.5
                )
            }
            .contentShape(RoundedRectangle(cornerRadius: compact ? 8 : 9.5, style: .continuous))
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

// MARK: - 2. 瞬截控制簇 (`builtin.system.captureCluster`) — `1×1 / 2×1 / 1×2 / 2×2`

struct IslandSystemCaptureClusterTile: View {
    @Bindable var host: IslandStageHost
    let slotSize: IslandWidgetSize

    private struct CapturePadItem: Identifiable {
        let id: String
        let icon: JadeIconName
        let title: String
        let shortcutHint: String?
        let accentColor: Color
        let activeMaterial: JadeMaterial?
        let action: @MainActor () -> Void
    }

    private var padItems: [CapturePadItem] {
        [
            CapturePadItem(
                id: "capture.region",
                icon: .capture,
                title: host.text("island.action.capture"),
                shortcutHint: host.shortcutHint(for: .captureRegion),
                accentColor: ObsidianGoldPalette.champagne,
                activeMaterial: nil
            ) {
                host.executeQuickAction(.captureRegion)
            },
            CapturePadItem(
                id: "capture.scroll",
                icon: .scrollCapture,
                title: host.text("capture.scroll.short"),
                shortcutHint: host.shortcutHint(for: .captureScrolling),
                accentColor: SystemBentoOptics.celadonGlow,
                activeMaterial: nil
            ) {
                host.executeQuickAction(.captureScroll)
            },
            CapturePadItem(
                id: "capture.record",
                icon: .screenRecord,
                title: host.text("capture.record.startShort"),
                shortcutHint: host.shortcutHint(for: .captureQuickRecord),
                accentColor: ObsidianGoldPalette.cinnabar,
                activeMaterial: host.isScreenRecordingActive ? .cinnabarRed : nil
            ) {
                host.executeQuickAction(.captureQuickRecord)
            },
            CapturePadItem(
                id: "capture.mist",
                icon: .mistVeil,
                title: host.text("island.action.mist"),
                shortcutHint: host.shortcutHint(for: .toggleMist),
                accentColor: SystemBentoOptics.amberGlow,
                activeMaterial: host.mistEnabled ? .obsidianGold : nil
            ) {
                host.executeQuickAction(.toggleMist)
            }
        ]
    }

    var body: some View {
        let items = padItems
        Group {
            switch slotSize {
            case .small1x1:
                twoByTwoMatrix(items: items, style: .iconOnly, spacing: 6)
            case .wide2x1:
                twoByTwoMatrix(items: items, style: .wideCompact, spacing: 6)
            case .tall1x2:
                VStack(spacing: 6) {
                    ForEach(items) { item in
                        CaptureInsetPadButton(item: item, style: .tallStrip)
                    }
                }
            case .canvas2x2:
                twoByTwoMatrix(items: items, style: .heroDeck, spacing: 7)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityLabel(host.text("island.v4.widget.captureCluster"))
    }

    private func twoByTwoMatrix(
        items: [CapturePadItem],
        style: CapturePadStyle,
        spacing: CGFloat
    ) -> some View {
        VStack(spacing: spacing) {
            HStack(spacing: spacing) {
                CaptureInsetPadButton(item: items[0], style: style)
                CaptureInsetPadButton(item: items[1], style: style)
            }
            HStack(spacing: spacing) {
                CaptureInsetPadButton(item: items[2], style: style)
                CaptureInsetPadButton(item: items[3], style: style)
            }
        }
    }

    private enum CapturePadStyle {
        case iconOnly
        case wideCompact
        case tallStrip
        case heroDeck
    }

    private struct CaptureInsetPadButton: View {
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

        let item: CapturePadItem
        let style: CapturePadStyle

        @State private var isHovered = false

        var body: some View {
            let isActive = item.activeMaterial != nil
            let isCinnabar = item.activeMaterial == .cinnabarRed
            let effectiveMaterial = item.activeMaterial ?? .obsidianGold
            let accentTint = isCinnabar ? ObsidianGoldPalette.cinnabar : item.accentColor
            let padRadius: CGFloat = style == .heroDeck ? 11.5 : 9.5

            Button(action: item.action) {
                Group {
                    switch style {
                    case .iconOnly:
                        ZStack(alignment: .topTrailing) {
                            ZStack {
                                if !reduceTransparency && (isHovered || isActive) {
                                    Circle()
                                        .fill(
                                            RadialGradient(
                                                colors: [accentTint.opacity(isActive ? 0.24 : 0.16), .clear],
                                                center: .center,
                                                startRadius: 2,
                                                endRadius: 16
                                            )
                                        )
                                        .frame(width: 28, height: 28)
                                }
                                JadeIcon(
                                    name: item.icon,
                                    size: 18.5,
                                    style: .duoJade,
                                    material: effectiveMaterial,
                                    active: isActive || isHovered
                                )
                                .scaleEffect(isHovered && !reduceMotion ? 1.07 : 1.0)
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)

                            if isActive {
                                Circle()
                                    .fill(accentTint)
                                    .frame(width: 5, height: 5)
                                    .padding(5)
                            }
                        }

                    case .wideCompact, .tallStrip:
                        HStack(spacing: style == .tallStrip ? 8 : 7) {
                            JadeIcon(
                                name: item.icon,
                                size: style == .tallStrip ? 14 : 13,
                                style: .duoJade,
                                material: effectiveMaterial,
                                active: isActive || isHovered
                            )
                            .scaleEffect(isHovered && !reduceMotion ? 1.06 : 1.0)
                            .frame(width: style == .tallStrip ? 24 : 22, height: style == .tallStrip ? 24 : 22)
                            .background(
                                LinearGradient(
                                    colors: [
                                        accentTint.opacity(isActive || isHovered ? 0.22 : 0.13),
                                        accentTint.opacity(0.05)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                in: RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                                    .strokeBorder(accentTint.opacity(isActive || isHovered ? 0.36 : 0.18), lineWidth: 0.55)
                            )

                            Text(item.title)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(
                                    isActive
                                        ? (isCinnabar ? ObsidianGoldPalette.cinnabar : ObsidianGoldPalette.champagne)
                                        : ObsidianGoldPalette.primaryText.opacity(isHovered ? 0.99 : 0.91)
                                )
                                .lineLimit(1)

                            Spacer(minLength: 2)

                            if isActive {
                                Circle()
                                    .fill(accentTint)
                                    .frame(width: 5.5, height: 5.5)
                            }
                        }
                        .padding(.horizontal, style == .tallStrip ? 8 : 7.5)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                    case .heroDeck:
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(alignment: .top) {
                                JadeIcon(
                                    name: item.icon,
                                    size: 19,
                                    style: .duoJade,
                                    material: effectiveMaterial,
                                    active: isActive || isHovered
                                )
                                .scaleEffect(isHovered && !reduceMotion ? 1.07 : 1.0)
                                .frame(width: 32, height: 32)
                                .background(
                                    LinearGradient(
                                        colors: [
                                            accentTint.opacity(isActive || isHovered ? 0.24 : 0.14),
                                            accentTint.opacity(0.05)
                                        ],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    ),
                                    in: RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                                        .strokeBorder(accentTint.opacity(isActive || isHovered ? 0.38 : 0.20), lineWidth: 0.6)
                                )

                                Spacer(minLength: 4)

                                if isActive {
                                    Circle()
                                        .fill(accentTint)
                                        .frame(width: 6, height: 6)
                                        .padding(.top, 4)
                                } else if let hint = item.shortcutHint, !hint.isEmpty {
                                    Text(hint)
                                        .font(.system(size: 9, weight: .medium, design: .rounded).monospacedDigit())
                                        .foregroundStyle(ObsidianGoldPalette.secondaryText.opacity(0.88))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.85)
                                        .padding(.horizontal, 5.5)
                                        .frame(height: 17)
                                        .background(Color.white.opacity(0.045), in: Capsule(style: .circular))
                                        .overlay(
                                            Capsule(style: .circular)
                                                .strokeBorder(ObsidianGoldPalette.champagne.opacity(0.12), lineWidth: 0.5)
                                        )
                                }
                            }

                            Spacer(minLength: 2)

                            Text(item.title)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(
                                    isActive
                                        ? (isCinnabar ? ObsidianGoldPalette.cinnabar : ObsidianGoldPalette.champagne)
                                        : ObsidianGoldPalette.primaryText.opacity(isHovered ? 0.99 : 0.92)
                                )
                                .lineLimit(1)
                        }
                        .padding(9.5)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    }
                }
                .background {
                    if isActive && !isCinnabar {
                        JadeSelectionLozenge(radius: padRadius, material: .obsidianGold)
                    } else if isCinnabar {
                        RoundedRectangle(cornerRadius: padRadius, style: .continuous)
                            .fill(ObsidianGoldPalette.cinnabar.opacity(0.18))
                            .overlay(
                                RoundedRectangle(cornerRadius: padRadius, style: .continuous)
                                    .strokeBorder(ObsidianGoldPalette.cinnabar.opacity(0.55), lineWidth: 0.9)
                            )
                    }
                }
                .jadeSurface(
                    .inset,
                    radius: padRadius,
                    selected: isActive,
                    hovered: isHovered
                )
                .contentShape(RoundedRectangle(cornerRadius: padRadius, style: .continuous))
            }
            .buttonStyle(JadePressableStyle(scale: 0.94))
            .jadeCursor(.pointer)
            .focusEffectDisabled()
            .onHover { hovering in
                withAnimation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion)) {
                    isHovered = hovering
                }
            }
            .jadeTooltip(item.title, icon: item.icon)
            .accessibilityLabel(item.title)
        }
    }
}
