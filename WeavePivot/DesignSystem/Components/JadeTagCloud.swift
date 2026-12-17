import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

/// Horizontal flow-wrap `Layout` that places children left-to-right, wraps onto new lines when
/// exceeding available width, vertically centers mixed-height items within each row, and
/// overrides `explicitAlignment` to avoid redundant double `placeSubviews` passes.
public struct JadeWrapLayout: Layout {
    public var horizontalSpacing: CGFloat
    public var verticalSpacing: CGFloat

    public init(horizontalSpacing: CGFloat = 6, verticalSpacing: CGFloat = 6) {
        self.horizontalSpacing = horizontalSpacing
        self.verticalSpacing = verticalSpacing
    }

    public func explicitAlignment(
        of guide: HorizontalAlignment,
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGFloat? {
        nil
    }

    public func explicitAlignment(
        of guide: VerticalAlignment,
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGFloat? {
        nil
    }

    public func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        guard !subviews.isEmpty else { return .zero }
        let maxWidth = proposal.width ?? .infinity
        let rows = computeRows(maxWidth: maxWidth, subviews: subviews)
        let totalHeight = rows.reduce(CGFloat(0)) { partial, row in
            partial + row.height
        } + CGFloat(max(0, rows.count - 1)) * verticalSpacing
        let measuredWidth = rows.map(\.width).max() ?? 0
        return CGSize(width: min(maxWidth, measuredWidth), height: totalHeight)
    }

    public func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        guard !subviews.isEmpty else { return }
        let rows = computeRows(maxWidth: bounds.width, subviews: subviews)
        var currentY = bounds.minY

        for row in rows {
            var currentX = bounds.minX
            for item in row.items {
                let itemY = currentY + (row.height - item.size.height) / 2
                subviews[item.index].place(
                    at: CGPoint(x: currentX, y: itemY),
                    anchor: .topLeading,
                    proposal: ProposedViewSize(width: item.size.width, height: item.size.height)
                )
                currentX += item.size.width + horizontalSpacing
            }
            currentY += row.height + verticalSpacing
        }
    }

    private struct RowItem {
        let index: Int
        let size: CGSize
    }

    private struct Row {
        var items: [RowItem] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func computeRows(maxWidth: CGFloat, subviews: Subviews) -> [Row] {
        let itemProposalWidth: CGFloat? = maxWidth.isFinite ? max(1, maxWidth) : nil
        let itemProposal = ProposedViewSize(width: itemProposalWidth, height: nil)
        var rows: [Row] = []
        var current = Row()

        for (index, subview) in subviews.enumerated() {
            let measured = subview.sizeThatFits(itemProposal)
            let clampedWidth = maxWidth.isFinite ? min(measured.width, maxWidth) : measured.width
            let itemSize = CGSize(width: clampedWidth, height: measured.height)
            let nextWidth = current.items.isEmpty ? itemSize.width : (current.width + horizontalSpacing + itemSize.width)

            if !current.items.isEmpty && nextWidth > maxWidth {
                rows.append(current)
                current = Row(items: [RowItem(index: index, size: itemSize)], width: itemSize.width, height: itemSize.height)
            } else {
                current.items.append(RowItem(index: index, size: itemSize))
                current.width = nextWidth
                current.height = max(current.height, itemSize.height)
            }
        }

        if !current.items.isEmpty {
            rows.append(current)
        }
        return rows
    }
}

#if canImport(WeavePluginKit)
/// Multi-select jade tag cloud (`青玉标签云`) displaying frequency-weighted filter pills inside a
/// bounded recessed jade well (`L4 .inset`), designed for the bottom-right inspector region of
/// Weave Desk and Clipboard.
public struct JadeTagCloud: View {
    public let title: String
    public let tags: [AssetTagCount]
    public let selectedTags: [String]
    public let clearTitle: String
    public var maxCloudHeight: CGFloat
    public let onToggleTag: (String) -> Void
    public let onClearTags: () -> Void

    @State private var contentHeight: CGFloat = 0

    public init(
        title: String,
        tags: [AssetTagCount],
        selectedTags: [String],
        clearTitle: String,
        maxCloudHeight: CGFloat = 128,
        onToggleTag: @escaping (String) -> Void,
        onClearTags: @escaping () -> Void
    ) {
        self.title = title
        self.tags = tags
        self.selectedTags = selectedTags
        self.clearTitle = clearTitle
        self.maxCloudHeight = maxCloudHeight
        self.onToggleTag = onToggleTag
        self.onClearTags = onClearTags
    }

    /// Maps an entry's usage frequency into a 3-tier organic cloud weight (`0 = base`, `1 = mid`, `2 = high`).
    /// When all tags share the same count, returns uniform tier `1` for balanced visual rhythm.
    public static func weightTier(count: Int, minCount: Int, maxCount: Int) -> Int {
        guard maxCount > minCount else { return 1 }
        let ratio = Double(count - minCount) / Double(maxCount - minCount)
        if ratio >= 0.67 { return 2 }
        if ratio >= 0.33 { return 1 }
        return 0
    }

    public var body: some View {
        let selectedLowerSet = Set(selectedTags.map { $0.lowercased() })
        let minCount = tags.map(\.count).min() ?? 0
        let maxCount = tags.map(\.count).max() ?? 0
        let estimatedInitialHeight = min(maxCloudHeight, max(44, CGFloat((tags.count + 2) / 3) * 32 + 12))
        let resolvedHeight = contentHeight > 0 ? min(contentHeight, maxCloudHeight) : estimatedInitialHeight
        let needsScroll = contentHeight > maxCloudHeight + 0.5

        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                JadeSectionHeader(title, showsRule: true)
                if !selectedLowerSet.isEmpty {
                    JadeIconButton(
                        icon: .xmark,
                        title: clearTitle,
                        size: 22,
                        standAlone: false,
                        action: onClearTags
                    )
                }
            }

            ScrollView {
                JadeWrapLayout(horizontalSpacing: 6, verticalSpacing: 6) {
                    ForEach(tags) { entry in
                        let isSelected = selectedLowerSet.contains(entry.id)
                        let tier = Self.weightTier(count: entry.count, minCount: minCount, maxCount: maxCount)
                        JadeTagCloudChip(
                            entry: entry,
                            isSelected: isSelected,
                            tier: tier
                        ) {
                            onToggleTag(entry.tag)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(8)
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.size.height
                } action: { newHeight in
                    if abs(newHeight - contentHeight) > 0.5 {
                        contentHeight = newHeight
                    }
                }
            }
            .scrollIndicators(.hidden)
            .scrollDisabled(!needsScroll)
            .frame(maxWidth: .infinity)
            .frame(height: resolvedHeight)
            .jadeSurface(.inset, radius: 14)
        }
    }
}

private struct JadeTagCloudChip: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.jadeSurfacePalette) private var surfacePalette
    @State private var isHovered = false
    @FocusState private var isFocused: Bool

    let entry: AssetTagCount
    let isSelected: Bool
    let tier: Int
    let action: () -> Void

    private var fontSize: CGFloat {
        switch tier {
        case 2: 13.5
        case 1: 12.5
        default: 11.5
        }
    }

    private var chipHeight: CGFloat {
        switch tier {
        case 2: 28
        case 1: 26
        default: 24
        }
    }

    private var horizontalPadding: CGFloat {
        switch tier {
        case 2: 11
        case 1: 10
        default: 9
        }
    }

    private var fontWeight: Font.Weight {
        tier == 2 ? .semibold : .medium
    }

    var body: some View {
        let fg = foregroundColor
        Button(action: action) {
            Text("#\(entry.tag)")
                .font(.system(size: fontSize, weight: fontWeight))
                .foregroundStyle(fg)
                .lineLimit(1)
                .truncationMode(.tail)
                .padding(.horizontal, horizontalPadding)
                .frame(height: chipHeight)
                .background { backgroundSurface }
                .overlay {
                    if isSelected && (contrast == .increased || reduceTransparency) {
                        Capsule()
                            .strokeBorder(fg.opacity(0.65), lineWidth: 1.0)
                            .allowsHitTesting(false)
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(JadePressableStyle(scale: 0.96))
        .focused($isFocused)
        .jadeFocusRing(isFocused, in: Capsule(), outset: 1.5)
        .onHover { JadeScrollActivity.shared.applyHover($0, to: &isHovered) }
        .animation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion), value: isHovered)
        .animation(JadeMotion.resolve(JadeMotion.interactive, reduceMotion: reduceMotion), value: isSelected)
        .jadeTooltip("#\(entry.tag) · \(entry.count)")
        .accessibilityLabel("#\(entry.tag)")
        .accessibilityValue("\(entry.count)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var foregroundColor: Color {
        if surfacePalette == .obsidianGold {
            return JadeObsidianSculptedSurface<Capsule>.foregroundColor(
                for: isSelected ? .prominent : .soft,
                hovered: isHovered
            )
        }
        return isSelected
            ? accentMaterial.resolvedSpec(for: colorScheme).foreground
            : accentMaterial.resolvedSoftSelectionSpec(for: colorScheme).foreground
    }

    @ViewBuilder
    private var backgroundSurface: some View {
        if surfacePalette == .obsidianGold {
            JadeObsidianSculptedSurface(
                shape: Capsule(),
                tone: isSelected ? .prominent : .soft,
                hovered: isHovered
            )
        } else if isSelected {
            JadeStoneSurface(
                shape: Capsule(),
                material: accentMaterial,
                hovered: isHovered,
                elevation: 1.0
            )
        } else {
            JadeStoneSurface(
                shape: Capsule(),
                spec: accentMaterial.resolvedSoftSelectionSpec(for: colorScheme),
                hovered: isHovered,
                elevation: 0.72
            )
        }
    }
}

/// Styled metadata header placed at the top of inspector preview cards:
/// highlights the asset's custom alias in a warm honey-jade plaque ahead of sculpted `#tag`
/// pills (`JadeTagPill`), visually distinguishing metadata from the content body below.
public struct JadeAssetPreviewMetadataHeader: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.jadeSurfacePalette) private var surfacePalette

    public let alias: String?
    public let tags: [String]
    public var compact: Bool
    public var maxTags: Int?
    public var showsDivider: Bool

    public init(
        alias: String?,
        tags: [String],
        compact: Bool = false,
        maxTags: Int? = nil,
        showsDivider: Bool = true
    ) {
        self.alias = alias
        self.tags = tags
        self.compact = compact
        self.maxTags = maxTags
        self.showsDivider = showsDivider
    }

    public static func trimmedAlias(_ alias: String?) -> String? {
        guard let trimmed = alias?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    public static func hasVisibleMetadata(alias: String?, tags: [String]) -> Bool {
        trimmedAlias(alias) != nil || !tags.isEmpty
    }

    public var body: some View {
        let cleanAlias = Self.trimmedAlias(alias)
        let visibleTags = maxTags.map { Array(tags.prefix($0)) } ?? tags
        let overflowCount = max(0, tags.count - visibleTags.count)

        if cleanAlias != nil || !visibleTags.isEmpty {
            let isDark = surfacePalette == .obsidianGold || colorScheme == .dark
            let dividerColor = surfacePalette == .obsidianGold
                ? JadeObsidianPalette.champagne.opacity(0.24)
                : (isDark ? JadePalette.jade.opacity(0.24) : JadePalette.deep.opacity(0.14))

            VStack(alignment: .leading, spacing: compact ? 5 : 7) {
                JadeWrapLayout(horizontalSpacing: compact ? 4 : 5, verticalSpacing: compact ? 4 : 5) {
                    if let cleanAlias {
                        JadeAliasHighlightPlaque(title: cleanAlias, compact: compact)
                    }
                    ForEach(visibleTags, id: \.self) { tag in
                        JadeTagPill(
                            title: "#\(tag)",
                            emphasis: .soft,
                            compact: compact,
                            maxWidth: compact ? 96 : nil
                        )
                    }
                    if overflowCount > 0 {
                        JadeTagPill(
                            title: "+\(overflowCount)",
                            emphasis: .neutral,
                            compact: compact
                        )
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if showsDivider {
                    Rectangle()
                        .fill(dividerColor)
                        .frame(height: 0.65)
                        .accessibilityHidden(true)
                }
            }
        }
    }
}

private struct JadeAliasHighlightPlaque: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.jadeSurfacePalette) private var surfacePalette

    let title: String
    let compact: Bool

    var body: some View {
        let isObsidian = surfacePalette == .obsidianGold
        let isDark = isObsidian || colorScheme == .dark
        let spec = JadeMaterial.amberHoney.resolvedSoftSelectionSpec(for: colorScheme)
        let accentSpec = JadeMaterial.amberHoney.resolvedSpec(for: colorScheme)
        let foreground = isObsidian ? JadeObsidianPalette.champagneBright : spec.foreground
        let barColor = isObsidian ? JadeObsidianPalette.champagne : accentSpec.body
        let shape = RoundedRectangle(cornerRadius: compact ? 5.5 : 6.5, style: .continuous)

        HStack(spacing: compact ? 4 : 5) {
            Capsule()
                .fill(barColor)
                .frame(width: compact ? 2.5 : 3, height: compact ? 10.5 : 12)
                .accessibilityHidden(true)
            Text(title)
                .font(.system(size: compact ? 10.5 : 12, weight: .semibold))
                .foregroundStyle(foreground)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .padding(.leading, compact ? 5.5 : 7)
        .padding(.trailing, compact ? 7 : 8.5)
        .padding(.vertical, compact ? 2.5 : 3.5)
        .background {
            if isObsidian {
                JadeObsidianSculptedSurface(shape: shape, tone: .soft, tint: .amberHoney, elevation: 0.55)
            } else {
                shape
                    .fill(
                        LinearGradient(
                            colors: [
                                spec.crown.opacity(isDark ? 0.92 : 0.96),
                                spec.body.opacity(isDark ? 0.85 : 0.62)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .overlay {
                        shape.strokeBorder(
                            spec.deepEdge.opacity(isDark ? 0.55 : 0.36),
                            lineWidth: 0.7
                        )
                    }
            }
        }
        .accessibilityLabel(title)
    }
}
#endif
