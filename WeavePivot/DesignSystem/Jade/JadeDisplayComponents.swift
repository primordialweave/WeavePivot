import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - Carved 3D Jade Icon Medallion

/// Plump mutton-fat jade halo medallion hosting a lush 3-layer Liquid-Glass Jade animated icon (`JadeIcon`).
public struct JadeGlyph: View {
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.jadeIconHovered) private var parentHovered
    @Environment(\.jadeIconSuppressLocalHover) private var suppressLocalHover
    @State private var localHovered = false

    private let icon: JadeIconName
    private let size: CGFloat
    private let materialOverride: JadeMaterial?
    private let useSemanticMaterial: Bool
    private let active: Bool
    private let pulse: Int

    public init(
        _ icon: JadeIconName,
        size: CGFloat = 34,
        material: JadeMaterial? = nil,
        useSemanticMaterial: Bool = true,
        active: Bool = false,
        pulse: Int = 0
    ) {
        self.icon = icon
        self.size = size
        self.materialOverride = material
        self.useSemanticMaterial = useSemanticMaterial
        self.active = active
        self.pulse = pulse
    }

    private var resolvedMaterial: JadeMaterial {
        if let materialOverride { return materialOverride }
        if useSemanticMaterial, let semantic = icon.semanticMaterial { return semantic }
        return accentMaterial
    }

    public var body: some View {
        let stone = resolvedMaterial
        let isHovered = localHovered || parentHovered
        let isLit = isHovered || active
        let shape = RoundedRectangle(cornerRadius: size * 0.30, style: .continuous)

        JadeIcon(
            name: icon,
            size: size * 0.84,
            style: .relief,
            material: stone,
            active: active,
            pulse: pulse
        )
        .environment(\.jadeIconHovered, isHovered)
        .environment(\.jadeIconSuppressLocalHover, true)
        .frame(width: size, height: size)
        .background {
            ZStack {
                JadeStoneSurface(shape: shape, material: .muttonFatWhite, hovered: isLit, elevation: 0.56)
                shape
                    .fill(stone.softSelectionSpec.crown.opacity(isLit ? 0.38 : 0.22))
                    .padding(1)
            }
        }
        .modifier(JadeOptionalHoverModifier(enabled: !suppressLocalHover) {
            JadeScrollActivity.shared.applyHover($0, to: &localHovered)
        })
        .accessibilityHidden(true)
    }
}

// MARK: - 3D Cabochon Jade Selection Check Badge

/// Plump cabochon jade check orb with crisp outer white jade rim when selected,
/// or softly carved concave porcelain dimple when unselected.
public struct JadeCheckBadge: View {
    public enum UnselectedShape: Sendable {
        case circle
        case roundedSquare
    }

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.jadeSurfacePalette) private var surfacePalette

    public let selected: Bool
    public var size: CGFloat = 22
    public var unselectedShape: UnselectedShape = .circle

    public init(selected: Bool, size: CGFloat = 22, unselectedShape: UnselectedShape = .circle) {
        self.selected = selected
        self.size = size
        self.unselectedShape = unselectedShape
    }

    public var body: some View {
        let isObsidian = surfacePalette == .obsidianGold
        Group {
            if selected {
                ZStack {
                    JadeGemSurface(shape: Circle())
                    Circle()
                        .strokeBorder(
                            isObsidian ? JadeObsidianPalette.champagneBright.opacity(0.85) : .white.opacity(0.92),
                            lineWidth: isObsidian ? 1.15 : 1.45
                        )
                    JadeIcon(
                        name: .check,
                        size: size * 0.56,
                        style: .engraved,
                        monochromeColor: isObsidian
                            ? JadeObsidianPalette.obsidianGlyph
                            : accentMaterial.resolvedSpec(for: colorScheme).foreground,
                        strokeScale: 1.15
                    )
                }
                .frame(width: size, height: size)
            } else {
                switch unselectedShape {
                case .circle:
                    Circle()
                        .fill(
                            isObsidian
                                ? LinearGradient(
                                    colors: [JadeObsidianPalette.wellBottom, JadeObsidianPalette.wellTop],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                                : LinearGradient(
                                    colors: [JadePalette.recessedWell.opacity(0.70), JadePalette.milky.opacity(0.92)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                        )
                        .overlay {
                            Circle().strokeBorder(
                                isObsidian ? JadeObsidianPalette.champagne.opacity(0.42) : JadePalette.deep.opacity(0.34),
                                lineWidth: 1.1
                            )
                        }
                        .frame(width: size * 0.86, height: size * 0.86)

                case .roundedSquare:
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(
                            isObsidian
                                ? LinearGradient(
                                    colors: [JadeObsidianPalette.wellBottom, JadeObsidianPalette.wellTop],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                                : LinearGradient(
                                    colors: [JadePalette.recessedWell.opacity(0.70), JadePalette.milky.opacity(0.94)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(
                                isObsidian ? JadeObsidianPalette.champagne.opacity(0.42) : JadePalette.deep.opacity(0.36),
                                lineWidth: 1.1
                            )
                        }
                        .frame(width: size * 0.84, height: size * 0.84)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Section Heading with Sculpted Jade Pillar

/// Signature 3D cabochon jade vertical pillar + crisp heading + optional subtitle & hairline rule.
public struct JadeSectionHeader: View {
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.jadeSurfacePalette) private var surfacePalette

    public let title: String
    public var subtitle: String? = nil
    public var showsRule = false

    public init(_ title: String, subtitle: String? = nil, showsRule: Bool = false) {
        self.title = title
        self.subtitle = subtitle
        self.showsRule = showsRule
    }

    public var body: some View {
        let isObsidianGold = surfacePalette == .obsidianGold
        let spec = accentMaterial.spec
        HStack(spacing: 8) {
            Capsule()
                .fill(
                    LinearGradient(
                        colors: isObsidianGold
                            ? [JadeObsidianPalette.champagneBright, JadeObsidianPalette.champagne, JadeObsidianPalette.burnishedGold]
                            : [spec.crown, spec.body, spec.deepEdge],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: 5, height: 18.5)
                .shadow(color: (isObsidianGold ? JadeObsidianPalette.burnishedGold : spec.castShadow).opacity(0.34), radius: 2.5, y: 1)
                .accessibilityHidden(true)

            Text(title)
                .font(JadeTypography.sectionHeader)
                .foregroundStyle(JadePalette.ink(for: surfacePalette))
                .fixedSize()

            if let subtitle {
                Text(subtitle)
                    .font(JadeTypography.caption)
                    .foregroundStyle(JadePalette.muted(for: surfacePalette))
                    .lineLimit(1)
            }

            if showsRule {
                JadeDivider(style: .filigree, opacity: 0.24)
            }
        }
        .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - Selectable Row (Sidebar / Category / Tool Rail)

/// Reusable row with tactile hover and plump 3D translucent jade selection lozenge.
public struct JadeSelectableRow<Leading: View, Trailing: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.jadeSurfacePalette) private var surfacePalette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.jadeAppearance) private var appearance
    @State private var isHovered = false

    public let title: String
    public let selected: Bool
    public var height: CGFloat = 34
    public var radius: CGFloat = 11
    public var fontSize: CGFloat = 13
    public var horizontalPadding: CGFloat = 10
    public var spacing: CGFloat = 9
    public var titleLineLimit: Int = 1
    public var subtitle: String? = nil
    public var raised = false
    public var rendersSelectionBackground = true
    public var selectionNamespace: Namespace.ID? = nil
    public var selectionMatchID: String = "jade-row-selection"
    public let action: () -> Void
    public let leading: Leading
    public let trailing: Trailing

    public init(
        _ title: String,
        selected: Bool,
        height: CGFloat = 34,
        radius: CGFloat = 11,
        fontSize: CGFloat = 13,
        horizontalPadding: CGFloat = 10,
        spacing: CGFloat = 9,
        titleLineLimit: Int = 1,
        subtitle: String? = nil,
        raised: Bool = false,
        rendersSelectionBackground: Bool = true,
        selectionNamespace: Namespace.ID? = nil,
        selectionMatchID: String = "jade-row-selection",
        action: @escaping () -> Void,
        @ViewBuilder leading: () -> Leading,
        @ViewBuilder trailing: () -> Trailing = { EmptyView() }
    ) {
        self.title = title
        self.selected = selected
        self.height = height
        self.radius = radius
        self.fontSize = fontSize
        self.horizontalPadding = horizontalPadding
        self.spacing = spacing
        self.titleLineLimit = titleLineLimit
        self.subtitle = subtitle
        self.raised = raised
        self.rendersSelectionBackground = rendersSelectionBackground
        self.selectionNamespace = selectionNamespace
        self.selectionMatchID = selectionMatchID
        self.action = action
        self.leading = leading()
        self.trailing = trailing()
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: spacing) {
                leading
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: fontSize * JadeTypography.currentUIScale, weight: selected ? .semibold : .regular))
                        .foregroundStyle(
                            selected
                                ? (surfacePalette == .obsidianGold
                                    ? JadeObsidianPalette.champagneBright
                                    : accentMaterial.resolvedSoftSelectionSpec(for: colorScheme).foreground)
                                : JadePalette.ink(for: surfacePalette)
                        )
                        .lineLimit(titleLineLimit)
                        .multilineTextAlignment(.leading)
                    if let subtitle {
                        Text(subtitle)
                            .font(JadeTypography.micro.monospacedDigit())
                            .foregroundStyle(JadePalette.muted(for: surfacePalette))
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                Spacer(minLength: 2)
                trailing
            }
            .padding(.horizontal, horizontalPadding)
            .frame(height: max(24, height + CGFloat(appearance.density.rowHeightDelta)))
            .background {
                if selected {
                    if rendersSelectionBackground {
                        JadeSelectionLozenge(radius: radius, hovered: isHovered)
                    }
                } else if raised {
                    if surfacePalette == .obsidianGold {
                        JadeObsidianSculptedSurface(
                            shape: RoundedRectangle(cornerRadius: radius, style: .continuous),
                            tone: .regular,
                            hovered: isHovered
                        )
                    } else {
                        JadeStoneSurface(
                            shape: RoundedRectangle(cornerRadius: radius, style: .continuous),
                            material: .muttonFatWhite,
                            hovered: isHovered,
                            elevation: 0.65
                        )
                    }
                } else if isHovered {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .fill(surfacePalette == .obsidianGold ? JadeObsidianPalette.warmWashHover : .white.opacity(0.48))
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .environment(\.jadeIconHovered, isHovered)
            .environment(\.jadeIconSuppressLocalHover, true)
        }
        .buttonStyle(JadePressableStyle(scale: 0.985))
        .onHover { JadeScrollActivity.shared.applyHover($0, to: &isHovered) }
        .animation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion), value: isHovered)
        // Intentionally omit `.animation(..., value: selected)` on the whole row (mirrors
        // `ShellSidebarNavItem`): animating `Text` font weight + `foregroundStyle` forces SwiftUI
        // into 120 Hz CPU `RBInterpolatedDisplayListContents` CJK glyph path tessellation and
        // `CABackingStoreSynchronize` WindowServer stalls; selection motion is driven on GPU by
        // `JadeGlidingSelectionRail`.
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - Floating Liquid Glass Action Bar

/// Floating macOS 26 Liquid Glass container bar with rounded jade bevel.
public struct JadeFloatingBar<Content: View>: View {
    public let radius: CGFloat
    public let height: CGFloat?
    public let horizontalPadding: CGFloat
    private let content: Content

    public init(
        radius: CGFloat = 19,
        height: CGFloat? = 46,
        horizontalPadding: CGFloat = 14,
        @ViewBuilder content: () -> Content
    ) {
        self.radius = radius
        self.height = height
        self.horizontalPadding = horizontalPadding
        self.content = content()
    }

    public var body: some View {
        ZStack {
            Color.clear
                .jadeSurface(.floatingGlass, radius: radius)
                .allowsHitTesting(false)
                .accessibilityHidden(true)

            content
                .padding(.horizontal, horizontalPadding)
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
    }
}

// MARK: - Detail Metadata Row, Sculpted Jade Tags & Status Pill

public struct JadeDetailRow: View {
    @Environment(\.jadeSurfacePalette) private var surfacePalette

    public let title: String
    public let value: String?
    public var jadeIcon: JadeIconName? = nil
    public var valueImage: NSImage? = nil
    public var wrapsValue = false
    public var emptyPlaceholder = ""
    public var copy: (label: String, perform: (String) -> Void)?

    public init(
        title: String,
        value: String?,
        jadeIcon: JadeIconName? = nil,
        valueImage: NSImage? = nil,
        wrapsValue: Bool = false,
        emptyPlaceholder: String = "",
        copy: (label: String, perform: (String) -> Void)? = nil
    ) {
        self.title = title
        self.value = value
        self.jadeIcon = jadeIcon
        self.valueImage = valueImage
        self.wrapsValue = wrapsValue
        self.emptyPlaceholder = emptyPlaceholder
        self.copy = copy
    }

    public var body: some View {
        let display = value.flatMap { $0.isEmpty ? nil : $0 } ?? emptyPlaceholder
        HStack(spacing: 8) {
            if let jadeIcon {
                JadeIcon(
                    name: jadeIcon,
                    size: 20,
                    style: .duoJade
                )
                .frame(width: 22)
            }
            Text(title)
                .foregroundStyle(JadePalette.muted(for: surfacePalette))
            Spacer(minLength: 4)
            HStack(spacing: 6) {
                if let valueImage {
                    Image(nsImage: valueImage)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 16, height: 16)
                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                        .accessibilityHidden(true)
                }
                Text(verbatim: display)
                    .foregroundStyle(JadePalette.ink(for: surfacePalette))
                    .monospacedDigit()
                    .lineLimit(wrapsValue ? nil : 1)
                    .truncationMode(.middle)
                    .fixedSize(horizontal: false, vertical: wrapsValue)
            }
            if let copy, let value, !value.isEmpty {
                JadeIconButton(icon: .copy, title: copy.label, size: 28, standAlone: false) {
                    copy.perform(value)
                }
            }
        }
        .font(JadeTypography.label)
        .padding(.vertical, wrapsValue ? 4 : 0)
        .frame(minHeight: 35, maxHeight: wrapsValue ? nil : 35)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(surfacePalette == .obsidianGold ? JadeObsidianPalette.champagne.opacity(0.12) : JadePalette.divider.opacity(0.10))
                .frame(height: 0.6)
        }
        .accessibilityElement(children: copy == nil ? .combine : .contain)
    }
}

/// Sculpted 3D jade count badge (`玉珠计数徽标`) for sidebar navigation items, category rails, and queues.
/// - `.subtle`: Plump mutton-fat porcelain-jade pill for resting rows
/// - `.selected`: Crisp luminous white-jade pill with accent-tinted numeral inside selected rows
/// - `.accent`: Cabochon 3D accent jade gem (or semantic stone such as `.cinnabarRed`) for prominent counts
public struct JadeBadge: View {
    public enum Style: Sendable {
        case subtle
        case selected
        case accent
    }

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.jadeSurfacePalette) private var surfacePalette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public let count: Int
    public var style: Style = .subtle
    public var material: JadeMaterial? = nil
    public var compact: Bool = false
    public var maxCount: Int? = 999

    public init(
        count: Int,
        style: Style = .subtle,
        material: JadeMaterial? = nil,
        compact: Bool = false,
        maxCount: Int? = 999
    ) {
        self.count = count
        self.style = style
        self.material = material
        self.compact = compact
        self.maxCount = maxCount
    }

    public static func formatted(_ count: Int, maxCount: Int? = 999) -> String {
        let clamped = max(0, count)
        if let maxCount, clamped > maxCount {
            return "\(maxCount)+"
        }
        return "\(clamped)"
    }

    private var activeMaterial: JadeMaterial {
        material ?? accentMaterial
    }

    public var body: some View {
        let label = Self.formatted(count, maxCount: maxCount)
        let height: CGFloat = compact ? 19 : 21
        let minWidth: CGFloat = compact ? 20 : 23
        let hPad: CGFloat = label.count > 1 ? (compact ? 5.5 : 6.5) : (compact ? 4 : 5)

        Text(label)
            .font(.system(size: compact ? 11.5 : 12.5, weight: style == .subtle ? .medium : .semibold, design: .rounded))
            .monospacedDigit()
            .contentTransition(reduceMotion ? .identity : .numericText(value: Double(count)))
            .foregroundStyle(foregroundColor)
            .lineLimit(1)
            .padding(.horizontal, hPad)
            .frame(minWidth: minWidth, minHeight: height, maxHeight: height)
            .background { backgroundSurface }
            .fixedSize()
            .animation(JadeMotion.resolve(JadeMotion.interactive, reduceMotion: reduceMotion), value: count)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
    }

    private var foregroundColor: Color {
        if surfacePalette == .obsidianGold {
            switch style {
            case .subtle: return JadeObsidianPalette.secondaryInk
            case .selected: return JadeObsidianSculptedSurface<Capsule>.foregroundColor(for: .soft, tint: material)
            case .accent: return JadeObsidianSculptedSurface<Capsule>.foregroundColor(for: .prominent, tint: material)
            }
        }
        switch style {
        case .subtle: return JadePalette.secondaryInk
        case .selected: return activeMaterial.resolvedSoftSelectionSpec(for: colorScheme).foreground
        case .accent: return activeMaterial.resolvedSpec(for: colorScheme).foreground
        }
    }

    @ViewBuilder
    private var backgroundSurface: some View {
        if surfacePalette == .obsidianGold {
            switch style {
            case .subtle:
                JadeObsidianSculptedSurface(shape: Capsule(), tone: .regular, tint: material)
            case .selected:
                JadeObsidianSculptedSurface(shape: Capsule(), tone: .soft, tint: material)
            case .accent:
                JadeObsidianSculptedSurface(shape: Capsule(), tone: .prominent, tint: material)
            }
        } else {
            switch style {
            case .subtle:
                JadeStoneSurface(
                    shape: Capsule(),
                    material: .muttonFatWhite,
                    elevation: 0.42
                )
            case .selected:
                JadeStoneSurface(
                    shape: Capsule(),
                    material: .muttonFatWhite,
                    hovered: true,
                    elevation: 0.62
                )
                .overlay {
                    Capsule()
                        .strokeBorder(activeMaterial.spec.body.opacity(0.32), lineWidth: 0.85)
                        .allowsHitTesting(false)
                }
            case .accent:
                JadeStoneSurface(
                    shape: Capsule(),
                    material: activeMaterial,
                    elevation: 0.82
                )
            }
        }
    }
}

/// Sculpted jade tag component (`青玉佩签`) supporting soft ice-jade, prominent gem, and neutral mutton-fat finishes,
/// optional leading dynamic jade icon, and optional removable close action.
public struct JadeTagPill: View {
    public enum Emphasis: Sendable {
        case soft
        case prominent
        case neutral
    }

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.jadeSurfacePalette) private var surfacePalette

    public let title: String
    public var icon: JadeIconName? = nil
    public var material: JadeMaterial? = nil
    public var emphasis: Emphasis = .soft
    public var compact: Bool = false
    public var maxWidth: CGFloat? = nil
    public var onRemove: (() -> Void)? = nil

    public init(
        title: String,
        icon: JadeIconName? = nil,
        material: JadeMaterial? = nil,
        emphasis: Emphasis = .soft,
        compact: Bool = false,
        maxWidth: CGFloat? = nil,
        onRemove: (() -> Void)? = nil
    ) {
        self.title = title
        self.icon = icon
        self.material = material
        self.emphasis = emphasis
        self.compact = compact
        self.maxWidth = maxWidth
        self.onRemove = onRemove
    }

    private var activeMaterial: JadeMaterial {
        material ?? accentMaterial
    }

    public var body: some View {
        let fg = foregroundColor
        HStack(spacing: compact ? 3.5 : 4.5) {
            if let icon {
                JadeIcon(
                    name: icon,
                    size: compact ? 11.5 : 13.5,
                    style: emphasis == .prominent ? .engraved : .duoJade,
                    material: activeMaterial,
                    monochromeColor: emphasis == .prominent ? fg : nil
                )
            }

            Text(title)
                .font(compact ? .system(size: 10.5, weight: .medium) : JadeTypography.micro)
                .foregroundStyle(fg)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: maxWidth, alignment: .leading)

            if let onRemove {
                Button(action: onRemove) {
                    JadeIcon(
                        name: .xmark,
                        size: compact ? 9.5 : 10.5,
                        style: .engraved,
                        monochromeColor: fg.opacity(0.82)
                    )
                    .frame(width: compact ? 14 : 16, height: compact ? 14 : 16)
                    .background(fg.opacity(0.10), in: Circle())
                    .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
                .accessibilityLabel(title)
            }
        }
        .padding(.leading, icon == nil ? (compact ? 7 : 9.5) : (compact ? 5.5 : 7.5))
        .padding(.trailing, onRemove == nil ? (compact ? 7 : 9.5) : (compact ? 4.5 : 6))
        .padding(.vertical, compact ? 2.5 : 4)
        .background { backgroundSurface }
    }

    private var foregroundColor: Color {
        if surfacePalette == .obsidianGold {
            let tone: JadeObsidianSculptedSurface<Capsule>.Tone = switch emphasis {
            case .soft: .soft
            case .prominent: .prominent
            case .neutral: .regular
            }
            return emphasis == .neutral
                ? JadeObsidianPalette.secondaryInk
                : JadeObsidianSculptedSurface<Capsule>.foregroundColor(for: tone, tint: material)
        }
        switch emphasis {
        case .soft: return activeMaterial.resolvedSoftSelectionSpec(for: colorScheme).foreground
        case .prominent: return activeMaterial.resolvedSpec(for: colorScheme).foreground
        case .neutral: return JadePalette.secondaryInk
        }
    }

    @ViewBuilder
    private var backgroundSurface: some View {
        if surfacePalette == .obsidianGold {
            let tone: JadeObsidianSculptedSurface<Capsule>.Tone = switch emphasis {
            case .soft: .soft
            case .prominent: .prominent
            case .neutral: .regular
            }
            JadeObsidianSculptedSurface(shape: Capsule(), tone: tone, tint: material)
        } else {
            switch emphasis {
            case .soft:
                JadeStoneSurface(shape: Capsule(), spec: activeMaterial.resolvedSoftSelectionSpec(for: colorScheme), elevation: 0.50)
            case .prominent:
                JadeStoneSurface(shape: Capsule(), material: activeMaterial, elevation: 0.72)
            case .neutral:
                JadeStoneSurface(shape: Capsule(), material: .muttonFatWhite, elevation: 0.45)
            }
        }
    }
}

#if canImport(WeavePluginKit)
/// Deterministic jade-stone tag palette for plugin identity pills and capability pills across
/// Privacy & Permissions, Permission Center, and Plugins settings.
/// Ensures identical plugins or capabilities always share the exact same color while different peers stay distinct.
public enum JadePluginTagPalette {
    private static let fallbackMaterials: [JadeMaterial] = [
        .celadonJade,
        .blueWater,
        .roseHibiscus,
        .amberHoney,
        .lavenderViolet,
        .cinnabarRed,
        .obsidianGold,
        .obsidianInk
    ]

    /// Stable color for a plugin identity tag. All 9 built-in plugins have unique stones;
    /// external plugins map deterministically via FNV-1a so colors stay stable across launches.
    public static func material(forPluginID pluginID: String) -> JadeMaterial {
        switch pluginID {
        case BuiltInPluginID.desk:
            return .celadonJade
        case BuiltInPluginID.clipboard:
            return .blueWater
        case BuiltInPluginID.capture:
            return .roseHibiscus
        case BuiltInPluginID.flow:
            return .imperialEmerald
        case BuiltInPluginID.archiveConvert:
            return .amberHoney
        case BuiltInPluginID.quickNote:
            return .obsidianGold
        case BuiltInPluginID.calendar:
            return .cinnabarRed
        case BuiltInPluginID.mediaControl:
            return .lavenderViolet
        case BuiltInPluginID.menuBar:
            return .obsidianInk
        default:
            var hash: UInt64 = 14_695_981_039_346_656_037
            for byte in pluginID.utf8 {
                hash ^= UInt64(byte)
                hash &*= 1_099_511_628_211
            }
            return fallbackMaterials[Int(hash % UInt64(fallbackMaterials.count))]
        }
    }

    /// Stable color for a declared capability tag, independent of required vs. optional status.
    public static func material(for capability: PluginCapability) -> JadeMaterial {
        switch capability {
        case .assetStoreReadWrite:
            return .celadonJade
        case .pasteboardWrite:
            return .amberHoney
        case .pasteboardObserve:
            return .blueWater
        case .accessibilityEventPost:
            return .roseHibiscus
        case .localVision:
            return .lavenderViolet
        case .externalFileBookmark:
            return .obsidianInk
        case .screenCapture:
            return .cinnabarRed
        case .calendarRead:
            return .cinnabarRed
        case .mediaAutomation:
            return .lavenderViolet
        case .networkOutbound:
            return .amberHoney
        case .localTranslation:
            return .blueWater
        case .overlayPinWindow:
            return .obsidianGold
        case .hapticsAndShader:
            return .roseHibiscus
        case .localProcessStatus:
            return .obsidianInk
        }
    }
}
#endif

public struct JadeStatusPill: View {
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.jadeSurfacePalette) private var surfacePalette

    public let text: String
    public var active = true
    public var tint: JadeMaterial? = nil

    public init(text: String, active: Bool = true, tint: JadeMaterial? = nil) {
        self.text = text
        self.active = active
        self.tint = tint
    }

    public var body: some View {
        let isObsidianGold = surfacePalette == .obsidianGold
        HStack(spacing: 6.5) {
            if active {
                JadeGemSurface(shape: Circle(), material: tint)
                    .frame(width: 8.5, height: 8.5)
            } else {
                Circle()
                    .fill(JadePalette.muted(for: surfacePalette))
                    .frame(width: 7.5, height: 7.5)
            }
            Text(text)
                .font(JadeTypography.micro.monospacedDigit())
                .foregroundStyle(JadePalette.secondaryInk(for: surfacePalette))
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .frame(height: isObsidianGold ? 24 : 30)
        .background {
            if isObsidianGold {
                JadeObsidianSculptedSurface(shape: Capsule(), tone: .regular, tint: tint)
            } else {
                JadeStoneSurface(shape: Capsule(), material: .muttonFatWhite, elevation: 0.55)
            }
        }
    }
}

// MARK: - 3D Cabochon Jade Material Swatch

/// Sculpted spherical cabochon jade orb representing each real jade variety
/// (帝王绿翡翠 / 晴水蓝玉 / 黄沁蜜玉 / 芙蓉粉玉 / 春彩紫玉).
public struct JadeColorSwatch: View {
    @Environment(\.colorScheme) private var colorScheme
    public let material: JadeMaterial
    public let selected: Bool
    public var tooltipLabel: String? = nil
    public let action: () -> Void

    public init(
        material: JadeMaterial,
        selected: Bool,
        tooltipLabel: String? = nil,
        action: @escaping () -> Void
    ) {
        self.material = material
        self.selected = selected
        self.tooltipLabel = tooltipLabel
        self.action = action
    }

    public var body: some View {
        let label = tooltipLabel ?? material.displayName
        let isDark = colorScheme == .dark
        let ringColor: Color = {
            if material == .muttonFatWhite {
                return isDark ? Color(red: 0.88, green: 0.92, blue: 0.89) : Color(red: 0.34, green: 0.62, blue: 0.52)
            }
            if material == .obsidianInk {
                return isDark ? Color(red: 0.58, green: 0.82, blue: 0.76) : material.spec.body
            }
            if material == .obsidianGold {
                return Color(red: 0.92, green: 0.75, blue: 0.41)
            }
            return material.spec.body
        }()
        let orbRimColor: Color = {
            if material == .muttonFatWhite && !isDark {
                return Color(red: 0.42, green: 0.62, blue: 0.55).opacity(0.36)
            }
            if material == .obsidianInk && isDark {
                return Color(red: 0.62, green: 0.84, blue: 0.78).opacity(0.42)
            }
            if material == .obsidianGold {
                return Color(red: 0.96, green: 0.82, blue: 0.50).opacity(isDark ? 0.58 : 0.46)
            }
            return .clear
        }()

        Button(action: action) {
            // Render authentic mineral color (`material.spec`) so Mutton-Fat White & Obsidian Ink remain recognizable in both Light & Dark themes.
            JadeStoneSurface(
                shape: Circle(),
                spec: material.spec,
                hovered: selected,
                elevation: selected ? 1.15 : 0.85
            )
            .overlay {
                Circle()
                    .strokeBorder(orbRimColor, lineWidth: 0.9)
            }
            .frame(width: 28, height: 28)
            .padding(3.5)
            .overlay {
                Circle()
                    .strokeBorder(selected ? ringColor : .clear, lineWidth: 1.9)
            }
        }
        .buttonStyle(JadePressableStyle(scale: 0.90))
        .jadeTooltip(label)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - Sculpted 3D Jade Folder & Material-Mapped File Badges

/// Animated translucent Liquid-Glass celadon jade folio folder (`青玉书匣`) that opens smoothly on hover.
public struct JadeFolderGlyph: View {
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.jadeIconHovered) private var parentHovered
    @State private var localHovered = false

    public var width: CGFloat = 48
    public var height: CGFloat = 39

    public init(width: CGFloat = 48, height: CGFloat = 39) {
        self.width = width
        self.height = height
    }

    public var body: some View {
        JadeIcon(
            name: .files,
            size: max(width, height) * 1.05,
            style: .relief,
            material: accentMaterial
        )
        .environment(\.jadeIconHovered, localHovered || parentHovered)
        .frame(width: width, height: height)
        .onHover { JadeScrollActivity.shared.applyHover($0, to: &localHovered) }
        .accessibilityHidden(true)
    }
}

/// Sculpted 3D jade file badge mapped to authentic jade stone varieties
/// (PDF -> 朱砂红玉, W -> 晴水蓝玉, Ai -> 玄墨玉, etc.).
public struct JadeFileBadge: View {
    public let code: String
    public let material: JadeMaterial
    public var size: CGFloat = 44

    public init(symbol: String = "", code: String, material: JadeMaterial, size: CGFloat = 44) {
        self.code = code
        self.material = material
        self.size = size
    }

    public init(symbol: String = "", code: String, color: Color, size: CGFloat = 44) {
        self.code = code
        self.size = size
        switch code {
        case "PDF": self.material = .cinnabarRed
        case "ZIP": self.material = .amberHoney
        case "Ai": self.material = .obsidianInk
        case "W": self.material = .blueWater
        case "M↓", "T": self.material = .celadonJade
        default: self.material = .blueWater
        }
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
        ZStack {
            JadeStoneSurface(shape: shape, material: material, elevation: 0.95)
            Text(code.isEmpty ? "DOC" : code)
                .font(.system(size: code.count > 2 ? size * 0.24 : size * 0.34, weight: .bold, design: .rounded))
                .foregroundStyle(material.spec.foreground)
                .shadow(color: .black.opacity(material.spec.isLight ? 0 : 0.16), radius: 1, y: 1)
        }
        .frame(width: size * 0.86, height: size)
        .accessibilityHidden(true)
    }
}

/// Sculpted 3D honey-amber jade (`黄沁蜜玉`) ZIP archive badge.
public struct JadeArchiveBadge: View {
    public var width: CGFloat = 54
    public var height: CGFloat = 58

    public init(width: CGFloat = 54, height: CGFloat = 58) {
        self.width = width
        self.height = height
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        ZStack {
            JadeStoneSurface(shape: shape, material: .amberHoney, elevation: 1.05)

            VStack(spacing: 4) {
                JadeIcon(
                    name: .archive,
                    size: width * 0.36,
                    style: .engraved,
                    monochromeColor: .white.opacity(0.95)
                )
                Text("ZIP")
                    .font(.system(size: width * 0.24, weight: .heavy, design: .rounded))
                    .foregroundStyle(JadeMaterial.amberHoney.spec.foreground)
            }
        }
        .frame(width: width, height: height)
        .accessibilityHidden(true)
    }
}

// MARK: - Sculpted Liquid Celadon Jade Spinner (P1)

/// Custom celadon-jade arc spinner replacing macOS default grey `ProgressView()`.
/// Respects Reduce Motion (static gentle breathing arc) and consumes zero idle CPU when unmounted.
public struct JadeSpinner: View {
    public var size: CGFloat = 16
    public var lineWidth: CGFloat = 2
    public var tint: Color? = nil

    public init(size: CGFloat = 16, lineWidth: CGFloat = 2, tint: Color? = nil) {
        self.size = size
        self.lineWidth = lineWidth
        self.tint = tint
    }

    @Environment(\.jadeAccentMaterial) private var accent
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.jadeWarmTabActivity) private var warmTabActivity
    @State private var isSurfaceActive = true
    @State private var spinning = false

    private var shouldSpin: Bool {
        isSurfaceActive && !reduceMotion
    }

    public var body: some View {
        let color = tint ?? accent.spec.body
        ZStack {
            Circle()
                .stroke(color.opacity(0.22), lineWidth: lineWidth)

            Circle()
                .trim(from: 0, to: 0.68)
                .stroke(
                    AngularGradient(
                        colors: [color.opacity(0.08), color],
                        center: .center,
                        startAngle: .degrees(0),
                        endAngle: .degrees(245)
                    ),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(spinning ? 360 : 0))
                .animation(
                    spinning ? .linear(duration: 0.85).repeatForever(autoreverses: false) : nil,
                    value: spinning
                )
        }
        .frame(width: size, height: size)
        .onAppear {
            isSurfaceActive = warmTabActivity.isActive
            spinning = shouldSpin
        }
        .onDisappear {
            spinning = false
        }
        .onJadeWarmTabActiveChange(initial: true) { active in
            isSurfaceActive = active
            spinning = active && !reduceMotion
        }
        .onChange(of: reduceMotion) { _, newValue in
            spinning = isSurfaceActive && !newValue
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Sculpted Celadon Porcelain Skeleton Placeholder (P2)

/// Celadon-jade shimmer skeleton placeholder for async previews and thumbnails.
/// Automatically falls back to a calm static surface under Reduce Motion.
public struct JadeSkeleton: View {
    public var width: CGFloat? = nil
    public var height: CGFloat = 14
    public var cornerRadius: CGFloat = 8

    public init(width: CGFloat? = nil, height: CGFloat = 14, cornerRadius: CGFloat = 8) {
        self.width = width
        self.height = height
        self.cornerRadius = cornerRadius
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.jadeForceOpaqueFallback) private var forceOpaqueFallback
    @Environment(\.jadeWarmTabActivity) private var warmTabActivity
    @State private var isSurfaceActive = true
    @State private var animating = false

    private var shouldAnimate: Bool {
        isSurfaceActive && !reduceMotion && !forceOpaqueFallback
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        shape
            .fill(JadePalette.deep.opacity(forceOpaqueFallback ? 0.14 : 0.095))
            .overlay {
                if shouldAnimate {
                    GeometryReader { proxy in
                        let w = max(proxy.size.width, 40)
                        LinearGradient(
                            colors: [.clear, .white.opacity(0.55), JadePalette.celadonMist.opacity(0.45), .clear],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                        .frame(width: w * 0.65)
                        .offset(x: (animating ? 1.2 : -1.0) * w * 1.4)
                        .animation(
                            animating ? .easeInOut(duration: 1.35).repeatForever(autoreverses: false) : nil,
                            value: animating
                        )
                    }
                    .clipShape(shape)
                }
            }
            .overlay {
                shape.strokeBorder(.white.opacity(0.5), lineWidth: 0.6)
            }
            .frame(maxWidth: width == nil ? .infinity : width, minHeight: height, maxHeight: height)
            .onAppear {
                isSurfaceActive = warmTabActivity.isActive
                animating = shouldAnimate
            }
            .onDisappear { animating = false }
            .onJadeWarmTabActiveChange(initial: true) { active in
                isSurfaceActive = active
                animating = active && !reduceMotion && !forceOpaqueFallback
            }
            .onChange(of: reduceMotion) { _, _ in animating = shouldAnimate }
            .onChange(of: forceOpaqueFallback) { _, _ in animating = shouldAnimate }
            .accessibilityHidden(true)
    }
}

// MARK: - Canonical Jade Keycap Badge & Search Debouncer (`P2-22`)

/// Crisp monospaced keycap badge (`⌘F`, `⇧⌘6`, `⌘1`, `⎋`) unified on `JadePalette` and `@Environment(\.jadeTypography)`.
public struct JadeKeycapBadge: View {
    public enum Tone: Sendable {
        case standard
        case onPrimary
        case onDark
        case onSolidPrimary
    }

    @Environment(\.jadeTypography) private var typography
    private let text: String
    private let tone: Tone

    public init(_ text: String, tone: Tone = .standard) {
        self.text = text
        self.tone = tone
    }

    public var body: some View {
        let fg: Color = switch tone {
        case .standard: JadePalette.secondaryInk
        case .onPrimary: JadePalette.ink.opacity(0.76)
        case .onDark: Color.white.opacity(0.78)
        case .onSolidPrimary: JadePalette.milky
        }
        let bg: Color = switch tone {
        case .standard: JadePalette.ink.opacity(0.055)
        case .onPrimary: JadePalette.ink.opacity(0.085)
        case .onDark: Color.white.opacity(0.11)
        case .onSolidPrimary: JadePalette.milky.opacity(0.14)
        }
        let stroke: Color = switch tone {
        case .standard: JadePalette.ink.opacity(0.11)
        case .onPrimary: JadePalette.ink.opacity(0.13)
        case .onDark: Color.white.opacity(0.16)
        case .onSolidPrimary: JadePalette.milky.opacity(0.20)
        }
        Text(text)
            .font(typography.islandCompactDigits)
            .foregroundStyle(fg)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(bg, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(stroke, lineWidth: 0.5)
            )
            .lineLimit(1)
    }
}

/// Pure 150 ms `@MainActor` search debouncer (`SIG-03`) in the canonical `Jade*` namespace.
@MainActor
public final class JadeSearchDebouncer {
    public let delayNanoseconds: UInt64
    private var pendingTask: Task<Void, Never>?
    private var latestGeneration: UInt64 = 0
    public private(set) var committedQuery: String = ""

    public init(delayMilliseconds: UInt64 = 150) {
        self.delayNanoseconds = delayMilliseconds * 1_000_000
    }

    deinit {
        pendingTask?.cancel()
    }

    public func submit(_ query: String, onCommit: @escaping @MainActor (String) -> Void) {
        pendingTask?.cancel()
        latestGeneration &+= 1
        let expected = latestGeneration
        if delayNanoseconds == 0 {
            committedQuery = query
            onCommit(query)
            return
        }
        pendingTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: self?.delayNanoseconds ?? 0)
            guard !Task.isCancelled, let self, self.latestGeneration == expected else { return }
            self.committedQuery = query
            onCommit(query)
        }
    }

    public func flushImmediately(_ query: String, onCommit: @escaping @MainActor (String) -> Void) {
        pendingTask?.cancel()
        latestGeneration &+= 1
        committedQuery = query
        onCommit(query)
    }

    public func cancel() {
        pendingTask?.cancel()
        latestGeneration &+= 1
    }
}
