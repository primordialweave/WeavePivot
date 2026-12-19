import AppKit
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - Sculpted 3D Jade Pill Button

/// Capsule button carved in five semantic jade finishes:
/// - `.prominent`: Primary CTA — luminous 3D cabochon accent jade (`帝王绿翡翠` by default; max 1 per panel/dialog)
/// - `.regular`: Secondary action — plump waxy mutton-fat white jade (`羊脂白玉`, e.g. Cancel / Close / secondary CTA)
/// - `.soft`: Quiet utility action — translucent ice celadon jade (`冰种青玉`, e.g. Copy / Paste / inline tools)
/// - `.destructiveSoft`: Destructive entry — translucent cinnabar wash (`淡朱砂`, e.g. Clear / Reset / Uninstall trigger)
/// - `.destructive`: Destructive confirmation — solid 3D cabochon cinnabar jade (`朱砂红`, e.g. Confirm Delete / Confirm Reset)
public struct JadePill: View {
    public enum Emphasis {
        case regular
        case prominent
        case soft
        case destructiveSoft
        case destructive
    }

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.jadeSurfacePalette) private var surfacePalette
    @Environment(\.jadeTypography) private var typography
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false
    @FocusState private var isFocused: Bool

    private let title: String
    private let icon: JadeIconName?
    private let isToggleSelected: Bool
    private let emphasis: Emphasis
    private let materialOverride: JadeMaterial?
    private let height: CGFloat
    private let horizontalPadding: CGFloat
    private let fullWidth: Bool
    private let fontSize: CGFloat?
    private let rendersSelectionBackground: Bool
    private let action: () -> Void

    public init(
        _ title: String,
        icon: JadeIconName? = nil,
        selected: Bool = false,
        emphasis: Emphasis? = nil,
        material: JadeMaterial? = nil,
        height: CGFloat = 39,
        horizontalPadding: CGFloat = 16,
        fullWidth: Bool = false,
        fontSize: CGFloat? = nil,
        rendersSelectionBackground: Bool = true,
        action: @escaping () -> Void = {}
    ) {
        self.title = title
        self.icon = icon
        self.isToggleSelected = selected
        self.emphasis = selected ? .prominent : (emphasis ?? .regular)
        self.materialOverride = material
        self.height = height
        self.horizontalPadding = horizontalPadding
        self.fullWidth = fullWidth
        self.fontSize = fontSize
        self.rendersSelectionBackground = rendersSelectionBackground
        self.action = action
    }

    private var isSolidCabochon: Bool { emphasis == .prominent || emphasis == .destructive }
    private var isDestructiveTone: Bool { emphasis == .destructive || emphasis == .destructiveSoft }
    private var activeMaterial: JadeMaterial {
        if isDestructiveTone { return .cinnabarRed }
        return materialOverride ?? accentMaterial
    }

    private var labelFont: Font {
        if let fontSize {
            return .system(size: fontSize, weight: isSolidCabochon ? .semibold : .medium)
        }
        if height <= 30 {
            let compactSize = max(11.5, min(13.5, height * 0.46))
            return .system(size: compactSize, weight: isSolidCabochon ? .semibold : .medium)
        }
        return isSolidCabochon ? .system(size: 15.5 * typography.uiScale, weight: .semibold) : typography.control
    }

    private var iconSize: CGFloat {
        if height <= 24 { return max(10.5, height * 0.50) }
        return height <= 32 ? max(13.5, min(18, height * 0.56)) : 21
    }

    private var usesMonochromeEngravedIcon: Bool {
        isSolidCabochon || (surfacePalette == .obsidianGold && emphasis == .regular)
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: height <= 24 ? 4 : (height <= 30 ? 5 : 7)) {
                if let icon {
                    JadeIcon(
                        name: icon,
                        size: iconSize,
                        style: usesMonochromeEngravedIcon ? .engraved : .duoJade,
                        material: activeMaterial,
                        monochromeColor: usesMonochromeEngravedIcon ? foregroundColor : nil
                    )
                }
                Text(title)
                    .font(labelFont)
                    .monospacedDigit()
                    .lineLimit(1)
                    .fixedSize(horizontal: !fullWidth, vertical: false)
            }
            .foregroundStyle(foregroundColor)
            .padding(.horizontal, horizontalPadding)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .frame(height: height)
            .background { backgroundSurface }
            .contentShape(Capsule())
            .environment(\.jadeIconHovered, isHovered)
            .environment(\.jadeIconSuppressLocalHover, true)
        }
        .buttonStyle(JadePressableStyle())
        .focused($isFocused)
        .jadeFocusRing(isFocused, in: Capsule(), outset: 2)
        .onHover { JadeScrollActivity.shared.applyHover($0, to: &isHovered) }
        .animation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion), value: isHovered)
        .animation(JadeMotion.resolve(JadeMotion.interactive, reduceMotion: reduceMotion), value: emphasis)
        .accessibilityAddTraits(isToggleSelected ? .isSelected : [])
    }

    private var foregroundColor: Color {
        if surfacePalette == .obsidianGold {
            let tone: JadeObsidianSculptedSurface<Capsule>.Tone = switch emphasis {
            case .prominent, .destructive: .prominent
            case .soft, .destructiveSoft: .soft
            case .regular: .regular
            }
            return JadeObsidianSculptedSurface<Capsule>.foregroundColor(
                for: tone,
                tint: isDestructiveTone ? .cinnabarRed : materialOverride,
                hovered: isHovered
            )
        }
        switch emphasis {
        case .prominent: return activeMaterial.resolvedSpec(for: colorScheme).foreground
        case .destructive: return JadeMaterial.cinnabarRed.resolvedSpec(for: colorScheme).foreground
        case .soft: return activeMaterial.resolvedSoftSelectionSpec(for: colorScheme).foreground
        case .destructiveSoft: return JadeMaterial.cinnabarRed.resolvedSoftSelectionSpec(for: colorScheme).foreground
        case .regular: return JadePalette.ink
        }
    }

    @ViewBuilder
    private var backgroundSurface: some View {
        if isToggleSelected && !rendersSelectionBackground {
            Color.clear
        } else if surfacePalette == .obsidianGold {
            let tone: JadeObsidianSculptedSurface<Capsule>.Tone = switch emphasis {
            case .prominent, .destructive: .prominent
            case .soft, .destructiveSoft: .soft
            case .regular: .regular
            }
            JadeObsidianSculptedSurface(
                shape: Capsule(),
                tone: tone,
                tint: isDestructiveTone ? .cinnabarRed : materialOverride,
                hovered: isHovered
            )
        } else {
            switch emphasis {
            case .prominent:
                JadeStoneSurface(
                    shape: Capsule(),
                    material: activeMaterial,
                    hovered: isHovered,
                    elevation: 1.05
                )

            case .destructive:
                JadeStoneSurface(
                    shape: Capsule(),
                    material: .cinnabarRed,
                    hovered: isHovered,
                    elevation: 1.05
                )

            case .soft:
                JadeStoneSurface(
                    shape: Capsule(),
                    spec: activeMaterial.resolvedSoftSelectionSpec(for: colorScheme),
                    hovered: isHovered,
                    elevation: 0.90
                )

            case .destructiveSoft:
                JadeStoneSurface(
                    shape: Capsule(),
                    spec: JadeMaterial.cinnabarRed.resolvedSoftSelectionSpec(for: colorScheme),
                    hovered: isHovered,
                    elevation: 0.88
                )

            case .regular:
                JadeStoneSurface(
                    shape: Capsule(),
                    material: .muttonFatWhite,
                    hovered: isHovered,
                    elevation: 0.80
                )
            }
        }
    }
}

// MARK: - Sculpted 3D Jade Segmented Control

/// Unified segmented control featuring a carved recessed jade track and a plump 3D sliding jade thumb.
public struct JadeSegmentedControl: View {
    public enum Style {
        /// Cabochon accent jade thumb (`帝王绿翡翠` / active accent stone).
        case gem
        /// Translucent ice celadon jade thumb (`冰种青玉`).
        case celadon
    }

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.jadeSurfacePalette) private var surfacePalette
    @State private var hoveredIndex: Int? = nil

    public let titles: [String]
    public var jadeIcons: [JadeIconName] = []
    @Binding public var selection: Int
    public var style: Style = .gem
    public var height: CGFloat = 38
    public var fontSize: CGFloat = 15
    public var maxWidth: CGFloat? = nil
    public var accessibilityIdentifiers: [String] = []
    public var disabledIndices: Set<Int> = []

    public init(
        titles: [String],
        jadeIcons: [JadeIconName] = [],
        selection: Binding<Int>,
        style: Style = .gem,
        height: CGFloat = 38,
        fontSize: CGFloat = 15,
        maxWidth: CGFloat? = nil,
        accessibilityIdentifiers: [String] = [],
        disabledIndices: Set<Int> = []
    ) {
        self.titles = titles
        self.jadeIcons = jadeIcons
        self._selection = selection
        self.style = style
        self.height = height
        self.fontSize = fontSize
        self.maxWidth = maxWidth
        self.accessibilityIdentifiers = accessibilityIdentifiers
        self.disabledIndices = disabledIndices
    }

    private func iconForIndex(_ index: Int) -> JadeIconName? {
        jadeIcons.indices.contains(index) ? jadeIcons[index] : nil
    }

    public var body: some View {
        HStack(spacing: 2) {
            ForEach(titles.indices, id: \.self) { index in
                let isSelected = selection == index
                let isHovered = hoveredIndex == index
                Button {
                    withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion)) {
                        selection = index
                    }
                } label: {
                    HStack(spacing: height <= 26 ? 3.5 : 5) {
                        if let iconName = iconForIndex(index) {
                            JadeIcon(
                                name: iconName,
                                size: fontSize >= 14.5 ? 20 : (fontSize >= 12 ? 16 : 12),
                                style: isSelected ? (style == .gem ? .engraved : .relief) : .duoJade,
                                useSemanticMaterial: !isSelected || style != .gem,
                                monochromeColor: isSelected && style == .gem ? foreground(isSelected: true, isHovered: isHovered) : nil
                            )
                        }
                        Text(titles[index])
                            .font(.system(size: fontSize, weight: isSelected ? .semibold : .regular))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.80)
                    }
                    .padding(.horizontal, height <= 26 ? 6 : 10)
                    .foregroundStyle(foreground(isSelected: isSelected, isHovered: isHovered))
                    .frame(maxWidth: .infinity)
                    .frame(height: height)
                    .contentShape(Capsule())
                    .environment(\.jadeIconHovered, isHovered)
                    .environment(\.jadeIconSuppressLocalHover, true)
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
                .disabled(disabledIndices.contains(index))
                .opacity(disabledIndices.contains(index) ? 0.48 : 1)
                .onHover { hovering in
                    if hovering {
                        guard !JadeScrollActivity.shared.isScrolling else { return }
                        hoveredIndex = index
                    } else if hoveredIndex == index {
                        hoveredIndex = nil
                    }
                }
                .accessibilityIdentifier(
                    accessibilityIdentifiers.indices.contains(index) ? accessibilityIdentifiers[index] : "",
                    isEnabled: accessibilityIdentifiers.indices.contains(index)
                )
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .background {
            // Pure GPU-offset sliding thumb replaces `.matchedGeometryEffect` to eliminate
            // cross-sibling layout reconciliation hitches in dense Settings forms.
            if titles.indices.contains(selection), !titles.isEmpty {
                GeometryReader { proxy in
                    let count = CGFloat(titles.count)
                    let spacing: CGFloat = 2
                    let totalSpacing = spacing * CGFloat(max(0, titles.count - 1))
                    let segmentWidth = max(0, (proxy.size.width - totalSpacing) / count)
                    let xOffset = CGFloat(selection) * (segmentWidth + spacing)
                    Group {
                        switch style {
                        case .gem:
                            JadeGemSurface(shape: Capsule())
                        case .celadon:
                            JadeSelectionLozenge(radius: height / 2)
                        }
                    }
                    .frame(width: segmentWidth, height: height)
                    .offset(x: xOffset)
                    .animation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion), value: selection)
                }
                .allowsHitTesting(false)
            }
        }
        .padding(height <= 26 ? 2 : 3)
        .frame(maxWidth: maxWidth)
        .jadeSurface(.inset, radius: (height + (height <= 26 ? 4 : 6)) / 2, filigree: height >= 30)
    }

    private func foreground(isSelected: Bool, isHovered: Bool = false) -> Color {
        if surfacePalette == .obsidianGold {
            guard isSelected else {
                return isHovered ? JadeObsidianPalette.primaryInk : JadeObsidianPalette.secondaryInk
            }
            return style == .gem
                ? JadeObsidianPalette.obsidianGlyph
                : JadeObsidianPalette.champagneBright
        }
        guard isSelected else { return JadePalette.secondaryInk }
        return style == .gem
            ? accentMaterial.resolvedSpec(for: colorScheme).foreground
            : accentMaterial.resolvedSoftSelectionSpec(for: colorScheme).foreground
    }
}

// MARK: - Floating Liquid Glass Circle & Compact Jade Icon Buttons

/// Floating circular macOS 26 Liquid Glass / sculpted Obsidian Gold bevel button.
public struct JadeCircleButton: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.jadeSurfacePalette) private var surfacePalette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false
    @FocusState private var isFocused: Bool

    public let icon: JadeIconName
    public let label: String
    public var size: CGFloat = 36
    public var selected = false
    public var tint: JadeMaterial? = nil
    public let action: () -> Void

    public init(
        icon: JadeIconName,
        label: String,
        size: CGFloat = 36,
        selected: Bool = false,
        tint: JadeMaterial? = nil,
        action: @escaping () -> Void
    ) {
        self.icon = icon
        self.label = label
        self.size = size
        self.selected = selected
        self.tint = tint
        self.action = action
    }

    private var isObsidianGold: Bool { surfacePalette == .obsidianGold }
    private var activeMaterial: JadeMaterial { tint ?? accentMaterial }

    public var body: some View {
        let selectedGlyphColor: Color = isObsidianGold
            ? JadeObsidianSculptedSurface<Circle>.foregroundColor(for: .prominent, tint: tint)
            : activeMaterial.resolvedSpec(for: colorScheme).foreground
        let obsidianGlyphColor: Color = selected
            ? selectedGlyphColor
            : (isHovered ? JadeObsidianPalette.primaryInk : JadeObsidianPalette.secondaryInk)
        Button(action: action) {
            JadeIcon(
                name: icon,
                size: size * (isObsidianGold && size <= 28 ? 0.52 : 0.62),
                style: (selected || isObsidianGold) ? .engraved : .relief,
                material: activeMaterial,
                monochromeColor: isObsidianGold ? obsidianGlyphColor : (selected ? selectedGlyphColor : nil)
            )
            .frame(width: size, height: size)
            .background {
                if isObsidianGold {
                    JadeObsidianSculptedSurface(
                        shape: Circle(),
                        tone: selected ? .prominent : .regular,
                        tint: tint,
                        hovered: isHovered
                    )
                } else if selected {
                    JadeGemSurface(shape: Circle(), material: tint, hovered: isHovered)
                }
            }
            .modifier(ConditionalCircleGlass(active: !selected && !isObsidianGold, hovered: isHovered))
            .contentShape(Circle())
            .environment(\.jadeIconHovered, isHovered)
            .environment(\.jadeIconSuppressLocalHover, true)
        }
        .buttonStyle(JadePressableStyle(scale: 0.94))
        .focused($isFocused)
        .jadeFocusRing(isFocused, in: Circle(), outset: 1.5)
        .onHover { JadeScrollActivity.shared.applyHover($0, to: &isHovered) }
        .animation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion), value: isHovered)
        .animation(JadeMotion.resolve(JadeMotion.interactive, reduceMotion: reduceMotion), value: selected)
        .jadeTooltip(label, icon: icon)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct ConditionalCircleGlass: ViewModifier {
    let active: Bool
    let hovered: Bool

    func body(content: Content) -> some View {
        if active {
            content.nativeJadeGlass(
                in: Circle(),
                tint: hovered ? JadePalette.highlight.opacity(0.32) : JadePalette.milky.opacity(0.26),
                interactive: true
            )
        } else {
            content
        }
    }
}

/// Compact sculpted jade icon button for toolbars and grouped icon rails.
public struct JadeIconButton: View {
    public enum Size: CGFloat, Sendable {
        case small = 24
        case regular = 29
        case large = 38
    }

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.jadeSurfacePalette) private var surfacePalette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false
    @FocusState private var isFocused: Bool

    public let icon: JadeIconName
    public let title: String
    public var selected = false
    public var size: CGFloat = 29
    public var standAlone = true
    public var tint: JadeMaterial? = nil
    public var shortcut: String? = nil
    public var tooltipPlacement: JadeTooltipPlacement = .automatic
    public let action: () -> Void

    public init(
        icon: JadeIconName,
        title: String,
        selected: Bool = false,
        size: CGFloat = 29,
        standAlone: Bool = true,
        tint: JadeMaterial? = nil,
        shortcut: String? = nil,
        tooltipPlacement: JadeTooltipPlacement = .automatic,
        action: @escaping () -> Void
    ) {
        self.icon = icon
        self.title = title
        self.selected = selected
        self.size = size
        self.standAlone = standAlone
        self.tint = tint
        self.shortcut = shortcut
        self.tooltipPlacement = tooltipPlacement
        self.action = action
    }

    public init(
        icon: JadeIconName,
        title: String,
        selected: Bool = false,
        size: Size,
        standAlone: Bool = true,
        tint: JadeMaterial? = nil,
        shortcut: String? = nil,
        tooltipPlacement: JadeTooltipPlacement = .automatic,
        action: @escaping () -> Void
    ) {
        self.init(
            icon: icon,
            title: title,
            selected: selected,
            size: size.rawValue,
            standAlone: standAlone,
            tint: tint,
            shortcut: shortcut,
            tooltipPlacement: tooltipPlacement,
            action: action
        )
    }

    public var body: some View {
        let isObsidianGold = surfacePalette == .obsidianGold
        let activeMaterial = tint ?? accentMaterial
        let selectedGlyphColor: Color = isObsidianGold
            ? JadeObsidianSculptedSurface<Capsule>.foregroundColor(for: .prominent, tint: tint)
            : activeMaterial.resolvedSpec(for: colorScheme).foreground
        let obsidianGlyphColor: Color = selected
            ? selectedGlyphColor
            : (isHovered ? JadeObsidianPalette.primaryInk : JadeObsidianPalette.secondaryInk)
        Button(action: action) {
            JadeIcon(
                name: icon,
                size: min(24, size * (isObsidianGold && size <= 24 ? 0.56 : 0.68)),
                style: (selected || isObsidianGold) ? .engraved : (isHovered ? .relief : .duoJade),
                material: activeMaterial,
                monochromeColor: isObsidianGold ? obsidianGlyphColor : (selected ? selectedGlyphColor : nil)
            )
            .frame(width: size, height: size)
            .background {
                ZStack {
                    if isObsidianGold {
                        if selected {
                            JadeObsidianSculptedSurface(shape: Capsule(), tone: .prominent, tint: tint, hovered: isHovered)
                        } else if standAlone {
                            JadeObsidianSculptedSurface(shape: Capsule(), tone: .regular, tint: tint, hovered: isHovered)
                        } else {
                            JadeObsidianSculptedSurface(shape: Capsule(), tone: .quiet, tint: tint, hovered: isHovered)
                        }
                    } else if selected {
                        JadeGemSurface(shape: Capsule(), material: tint, hovered: isHovered)
                    } else if standAlone {
                        JadeStoneSurface(
                            shape: Capsule(),
                            material: .muttonFatWhite,
                            hovered: isHovered,
                            elevation: 0.72
                        )
                    } else if isHovered {
                        JadeStoneSurface(
                            shape: Capsule(),
                            material: .muttonFatWhite,
                            hovered: true,
                            elevation: 0.40
                        )
                        .transition(.opacity)
                    }
                }
                .animation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion), value: isHovered)
            }
            .contentShape(Capsule())
            .environment(\.jadeIconHovered, isHovered)
            .environment(\.jadeIconSuppressLocalHover, true)
        }
        .buttonStyle(JadePressableStyle(scale: 0.94))
        .focused($isFocused)
        .jadeFocusRing(isFocused, in: Capsule(), outset: 1.5)
        .onHover { JadeScrollActivity.shared.applyHover($0, to: &isHovered) }
        .jadeTooltip(title, icon: icon, shortcut: shortcut, placement: tooltipPlacement)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Unified carved mutton-fat jade pill housing a horizontal group of icon buttons.
public struct JadeIconGroup<Content: View>: View {
    private let radius: CGFloat
    private let content: Content

    public init(radius: CGFloat = 17, @ViewBuilder content: () -> Content) {
        self.radius = radius
        self.content = content()
    }

    public var body: some View {
        HStack(spacing: 2) {
            content
        }
        .padding(2.5)
        .jadeSurface(.inset, radius: radius)
    }
}

// MARK: - Sculpted Vertical Caption Action Button

/// Vertical icon + caption tactile mutton-fat jade button for inspector footers and filmstrips.
public struct JadeCaptionAction: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    public let icon: JadeIconName
    public let title: String
    public var height: CGFloat = 40
    public var elevated = true
    public var selected = false
    public var showsTitle = true
    public var circular = false
    public var tooltipPlacement: JadeTooltipPlacement = .top
    public let action: () -> Void

    public init(
        icon: JadeIconName,
        title: String,
        height: CGFloat = 40,
        elevated: Bool = true,
        selected: Bool = false,
        showsTitle: Bool = true,
        circular: Bool = false,
        tooltipPlacement: JadeTooltipPlacement = .top,
        action: @escaping () -> Void
    ) {
        self.icon = icon
        self.title = title
        self.height = height
        self.elevated = elevated
        self.selected = selected
        self.showsTitle = showsTitle
        self.circular = circular
        self.tooltipPlacement = tooltipPlacement
        self.action = action
    }

    public var body: some View {
        let highlighted = selected || isHovered
        let isCircularIconOnly = circular && !showsTitle
        let iconSize: CGFloat = isCircularIconOnly
            ? max(18, (height * 0.56).rounded())
            : (showsTitle ? (elevated ? 23 : 26) : 23)
        Button(action: action) {
            Group {
                if isCircularIconOnly {
                    JadeIcon(
                        name: icon,
                        size: iconSize,
                        style: highlighted ? .relief : .duoJade,
                        useSemanticMaterial: icon == .starFilled
                    )
                    .frame(width: height, height: height)
                    .background {
                        if elevated {
                            JadeStoneSurface(
                                shape: Circle(),
                                spec: highlighted
                                    ? accentMaterial.resolvedSoftSelectionSpec(for: colorScheme)
                                    : JadeMaterial.muttonFatWhite.resolvedSpec(for: colorScheme),
                                hovered: isHovered,
                                elevation: selected ? 0.78 : 0.62
                            )
                        } else if highlighted {
                            JadeStoneSurface(
                                shape: Circle(),
                                spec: accentMaterial.resolvedSoftSelectionSpec(for: colorScheme),
                                hovered: isHovered,
                                elevation: 0.45
                            )
                        }
                    }
                    .contentShape(Circle())
                    .frame(maxWidth: elevated ? .infinity : nil)
                } else {
                    VStack(spacing: showsTitle ? 3.5 : 0) {
                        JadeIcon(
                            name: icon,
                            size: iconSize,
                            style: highlighted ? .relief : .duoJade,
                            useSemanticMaterial: icon == .starFilled
                        )
                        if showsTitle {
                            Text(title)
                                .font(.system(size: elevated ? 13 : 14, weight: selected ? .semibold : .medium))
                                .foregroundStyle(
                                    highlighted
                                        ? accentMaterial.resolvedSoftSelectionSpec(for: colorScheme).foreground
                                        : JadePalette.secondaryInk
                                )
                                .lineLimit(1)
                                .minimumScaleFactor(0.84)
                        }
                    }
                    .frame(maxWidth: elevated ? .infinity : nil)
                    .frame(width: elevated ? nil : 74, height: height)
                    .background {
                        if elevated {
                            JadeStoneSurface(
                                shape: RoundedRectangle(cornerRadius: 11, style: .continuous),
                                spec: highlighted
                                    ? accentMaterial.resolvedSoftSelectionSpec(for: colorScheme)
                                    : JadeMaterial.muttonFatWhite.resolvedSpec(for: colorScheme),
                                hovered: isHovered,
                                elevation: selected ? 0.78 : 0.62
                            )
                        } else if highlighted {
                            JadeSelectionLozenge(radius: 10, hovered: isHovered)
                        }
                    }
                    .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                }
            }
            .environment(\.jadeIconHovered, isHovered)
        }
        .buttonStyle(JadePressableStyle(scale: isCircularIconOnly ? 0.94 : 0.96))
        .onHover { JadeScrollActivity.shared.applyHover($0, to: &isHovered) }
        .animation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion), value: isHovered)
        .animation(JadeMotion.resolve(JadeMotion.interactive, reduceMotion: reduceMotion), value: selected)
        .jadeTooltip(showsTitle ? "" : title, icon: icon, placement: tooltipPlacement)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Unified recessed capsule jade dock housing circular icon-only inspector actions.
public struct JadeInspectorActionDock<Content: View>: View {
    private let spacing: CGFloat
    private let content: Content

    public init(spacing: CGFloat = 4, @ViewBuilder content: () -> Content) {
        self.spacing = spacing
        self.content = content()
    }

    public var body: some View {
        HStack(spacing: spacing) {
            content
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 5)
        .jadeSurface(.inset, radius: 23)
    }
}

// MARK: - Custom 3D Carved Jade-Pearl Slider

/// Sculpted slider with a carved recessed jade channel, glowing cabochon fill bar,
/// and a plump 3D mutton-fat white jade pearl thumb.
public struct JadeSlider: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.jadeForceOpaqueFallback) private var forceOpaqueFallback
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.jadeSurfacePalette) private var surfacePalette
    @State private var isDragging = false
    @GestureState private var isGestureActive = false
    @State private var isHovered = false
    @FocusState private var isTrackFocused: Bool

    public let label: String
    @Binding public var value: Double
    public let range: ClosedRange<Double>
    public var step: Double = 1
    public let display: String
    public var readoutWidth: CGFloat = 58
    public var showsReadout: Bool = true
    public var onEditingChanged: ((Bool) -> Void)? = nil

    public init(
        label: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        step: Double = 1,
        display: String,
        readoutWidth: CGFloat = 58,
        showsReadout: Bool = true,
        onEditingChanged: ((Bool) -> Void)? = nil
    ) {
        self.label = label
        self._value = value
        self.range = range
        self.step = step
        self.display = display
        self.readoutWidth = readoutWidth
        self.showsReadout = showsReadout
        self.onEditingChanged = onEditingChanged
    }

    private var normalized: CGFloat {
        let span = range.upperBound - range.lowerBound
        guard span > 0 else { return 0 }
        return CGFloat(min(1, max(0, (value - range.lowerBound) / span)))
    }

    public var body: some View {
        let flat = forceOpaqueFallback || reduceTransparency || contrast == .increased
        let isObsidianGold = surfacePalette == .obsidianGold
        let spec = accentMaterial.spec
        let trackFocused = isTrackFocused

        HStack(spacing: 11) {
            GeometryReader { proxy in
                let thumbDiameter: CGFloat = isDragging || isHovered ? 21 : 19.5
                let usableWidth = max(1, proxy.size.width - thumbDiameter)
                let thumbCenterX = thumbDiameter / 2 + normalized * usableWidth

                ZStack(alignment: .leading) {
                    // Carved recessed channel (pure-GPU multi-stop bevel, zero `.shadow(.inner)`)
                    Capsule()
                        .fill(
                            isObsidianGold
                                ? (flat
                                    ? AnyShapeStyle(JadeObsidianPalette.wellBottom)
                                    : AnyShapeStyle(
                                        LinearGradient(
                                            stops: [
                                                .init(color: Color.black.opacity(0.62), location: 0.0),
                                                .init(color: JadeObsidianPalette.wellBottom, location: 0.38),
                                                .init(color: JadeObsidianPalette.wellTop, location: 1.0)
                                            ],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        )
                                    ))
                                : (flat
                                    ? AnyShapeStyle(colorScheme == .dark ? JadePalette.recessedWell : JadePalette.celadonMist)
                                    : AnyShapeStyle(
                                        LinearGradient(
                                            stops: [
                                                .init(color: JadePalette.deep.opacity(colorScheme == .dark ? 0.34 : 0.16), location: 0.0),
                                                .init(color: JadePalette.recessedWell.opacity(0.94), location: 0.32),
                                                .init(color: JadePalette.recessedWell.opacity(0.88), location: 0.78),
                                                .init(color: Color.white.opacity(colorScheme == .dark ? 0.12 : 0.72), location: 1.0)
                                            ],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        )
                                    ))
                        )
                        .frame(height: 8)
                        .overlay {
                            Capsule().strokeBorder(
                                isObsidianGold
                                    ? JadeObsidianPalette.champagne.opacity(flat ? 0.40 : 0.22)
                                    : JadePalette.deep.opacity(flat ? 0.35 : 0.16),
                                lineWidth: 0.75
                            )
                        }

                    // Rounded translucent jade / 3D cabochon imperial gold fill bar
                    let goldSpec = JadeObsidianPalette.prominentGoldSpec
                    let fillGradient: LinearGradient = isObsidianGold
                        ? LinearGradient(
                            stops: flat
                                ? [
                                    .init(color: goldSpec.crown, location: 0.0),
                                    .init(color: goldSpec.body, location: 0.52),
                                    .init(color: goldSpec.deepEdge, location: 1.0)
                                ]
                                : [
                                    .init(color: goldSpec.rimLight.opacity(0.95), location: 0.0),
                                    .init(color: goldSpec.crown, location: 0.24),
                                    .init(color: goldSpec.body, location: 0.65),
                                    .init(color: goldSpec.deepEdge, location: 1.0)
                                ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        : LinearGradient(
                            stops: flat
                                ? [
                                    .init(color: spec.crown, location: 0.0),
                                    .init(color: spec.body, location: 0.5),
                                    .init(color: spec.deepEdge, location: 1.0)
                                ]
                                : [
                                    .init(color: spec.rimLight.opacity(0.92), location: 0.0),
                                    .init(color: spec.crown, location: 0.22),
                                    .init(color: spec.body, location: 0.62),
                                    .init(color: spec.deepEdge, location: 1.0)
                                ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    Capsule()
                        .fill(fillGradient)
                        .frame(width: max(8, thumbCenterX), height: 8)

                    // Plump 3D sculpted pearl bead thumb (`羊脂金珠` on Obsidian Gold, `羊脂白玉珠` on Celadon)
                    Group {
                        if isObsidianGold {
                            JadeStoneSurface(
                                shape: Circle(),
                                spec: JadeObsidianPalette.pearlGoldKnobSpec,
                                hovered: isHovered || isDragging,
                                pressed: isDragging,
                                elevation: isDragging ? 1.15 : 0.92
                            )
                            .overlay {
                                Circle()
                                    .strokeBorder(
                                        isDragging ? goldSpec.body : goldSpec.crown.opacity(0.72),
                                        lineWidth: isDragging ? 1.5 : 1.0
                                    )
                            }
                        } else {
                            JadeStoneSurface(
                                shape: Circle(),
                                material: .muttonFatWhite,
                                hovered: isHovered || isDragging,
                                elevation: isDragging ? 1.15 : 0.90
                            )
                            .overlay {
                                Circle()
                                    .strokeBorder(
                                        isDragging ? spec.body : spec.crown.opacity(0.75),
                                        lineWidth: isDragging ? 1.6 : 1.1
                                    )
                            }
                        }
                    }
                    .frame(width: thumbDiameter, height: thumbDiameter)
                    .position(x: thumbCenterX, y: proxy.size.height / 2)
                    .animation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion), value: isHovered)
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .updating($isGestureActive) { _, state, _ in
                            state = true
                        }
                        .onChanged { gesture in
                            if !isDragging {
                                isDragging = true
                                onEditingChanged?(true)
                            }
                            let clamped = min(max(0, gesture.location.x - thumbDiameter / 2), usableWidth)
                            let fraction = Double(clamped / usableWidth)
                            let raw = range.lowerBound + fraction * (range.upperBound - range.lowerBound)
                            let stepped = (raw / step).rounded() * step
                            value = min(range.upperBound, max(range.lowerBound, stepped))
                        }
                        .onEnded { _ in
                            if isDragging {
                                isDragging = false
                                onEditingChanged?(false)
                            }
                        }
                )
                .onChange(of: isGestureActive) { _, active in
                    if !active, isDragging {
                        isDragging = false
                        onEditingChanged?(false)
                    }
                }
                .onDisappear {
                    if isDragging {
                        isDragging = false
                        onEditingChanged?(false)
                    }
                }
            }
            .frame(height: 22)
            .jadeCursor(.grabbing, isActive: isDragging)
            .onHover { JadeScrollActivity.shared.applyHover($0, to: &isHovered) }
            .focusable()
            .focused($isTrackFocused)
            .jadeFocusRing(trackFocused, in: Capsule(), outset: 2)
            .onKeyPress(.leftArrow) {
                adjust(by: -step)
                return .handled
            }
            .onKeyPress(.rightArrow) {
                adjust(by: step)
                return .handled
            }
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityValue(display)
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment:
                    adjust(by: step)
                case .decrement:
                    adjust(by: -step)
                @unknown default:
                    break
                }
            }

            if showsReadout {
                Text(display)
                    .font(JadeTypography.captionMedium.monospacedDigit())
                    .foregroundStyle(JadePalette.secondaryInk(for: surfacePalette))
                    .lineLimit(1)
                    .frame(width: readoutWidth, alignment: .trailing)
            }
        }
    }

    private func adjust(by delta: Double) {
        let next = min(range.upperBound, max(range.lowerBound, value + delta))
        onEditingChanged?(true)
        value = next
        onEditingChanged?(false)
    }
}

// MARK: - Custom 3D Jade Switch & Checkbox Toggle Styles

public struct JadeSwitchToggleStyle: ToggleStyle {
    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        SwitchBody(configuration: configuration)
    }

    public static func localizedAccessibilityValue(
        isOn: Bool,
        language: ShellLanguage,
        locale: Locale = .current,
        bundle: Bundle = .main
    ) -> String {
        let key = isOn ? "a11y.switch.on" : "a11y.switch.off"
        let code: String? = switch language {
        case .en: "en"
        case .zhHans: "zh-Hans"
        case .system:
            if let lang = locale.language.languageCode?.identifier.lowercased() {
                lang.hasPrefix("zh") ? "zh-Hans" : (lang.hasPrefix("en") ? "en" : nil)
            } else {
                nil
            }
        }
        let selectedBundle = code
            .flatMap { bundle.path(forResource: $0, ofType: "lproj") }
            .flatMap(Bundle.init(path:)) ?? bundle
        return NSLocalizedString(key, bundle: selectedBundle, comment: "Jade switch accessibility state")
    }

    private struct SwitchBody: View {
        let configuration: Configuration

        @Environment(\.colorScheme) private var colorScheme
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
        @Environment(\.colorSchemeContrast) private var contrast
        @Environment(\.jadeForceOpaqueFallback) private var forceOpaqueFallback
        @Environment(\.jadeSurfacePalette) private var surfacePalette
        @Environment(\.jadeLanguage) private var jadeLanguage
        @Environment(\.locale) private var locale
        @FocusState private var isFocused: Bool

        var body: some View {
            let flat = forceOpaqueFallback || reduceTransparency || contrast == .increased
            let isObsidianGold = surfacePalette == .obsidianGold
            let isDark = isObsidianGold || colorScheme == .dark
            Button {
                withAnimation(JadeMotion.resolve(JadeMotion.interactive, reduceMotion: reduceMotion)) {
                    configuration.isOn.toggle()
                }
            } label: {
                ZStack(alignment: configuration.isOn ? .trailing : .leading) {
                    if configuration.isOn {
                        JadeGemSurface(shape: Capsule())
                            .frame(width: 46, height: 26)
                    } else {
                        let offTrackGradient = LinearGradient(
                            colors: isObsidianGold
                                ? [JadeObsidianPalette.wellBottom, JadeObsidianPalette.wellTop]
                                : (flat
                                    ? (isDark
                                        ? [JadePalette.recessedWell, JadePalette.celadonMist]
                                        : [JadePalette.celadonMist, JadePalette.pearl])
                                    : [JadePalette.recessedWell.opacity(0.95), JadePalette.milky.opacity(0.88)]),
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        // Pure-GPU carved recessed channel (zero `.shadow(.inner)` offscreen blur)
                        Capsule()
                            .fill(offTrackGradient)
                            .frame(width: 46, height: 26)
                            .overlay {
                                Capsule().strokeBorder(
                                    LinearGradient(
                                        colors: isObsidianGold
                                            ? [
                                                JadeObsidianPalette.champagne.opacity(flat ? 0.44 : 0.28),
                                                Color.white.opacity(0.08)
                                            ]
                                            : (flat
                                                ? [JadePalette.deep.opacity(0.45), JadePalette.deep.opacity(0.45)]
                                                : [JadePalette.deep.opacity(isDark ? 0.36 : 0.24), Color.white.opacity(isDark ? 0.14 : 0.78)]),
                                        startPoint: .top,
                                        endPoint: .bottom
                                    ),
                                    lineWidth: 0.95
                                )
                            }
                    }

                    // Plump 3D pearl knob (`羊脂金珠` on Obsidian Gold, `羊脂白玉珠` on Celadon)
                    Group {
                        if isObsidianGold {
                            JadeStoneSurface(
                                shape: Circle(),
                                spec: JadeObsidianPalette.pearlGoldKnobSpec,
                                elevation: 0.85
                            )
                        } else {
                            JadeStoneSurface(
                                shape: Circle(),
                                material: .muttonFatWhite,
                                elevation: 0.80
                            )
                        }
                    }
                    .frame(width: 21, height: 21)
                    .padding(.horizontal, 2.5)
                }
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .focused($isFocused)
            .jadeFocusRing(isFocused, in: Capsule(), outset: 2)
            .accessibilityLabel { _ in configuration.label }
            .accessibilityValue(
                JadeSwitchToggleStyle.localizedAccessibilityValue(
                    isOn: configuration.isOn,
                    language: jadeLanguage,
                    locale: locale
                )
            )
        }
    }
}

public struct JadeCheckboxToggleStyle: ToggleStyle {
    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        CheckboxBody(configuration: configuration)
    }

    private struct CheckboxBody: View {
        let configuration: Configuration

        @Environment(\.colorScheme) private var colorScheme
        @Environment(\.controlSize) private var controlSize
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.jadeAccentMaterial) private var accentMaterial
        @Environment(\.jadeSurfacePalette) private var surfacePalette
        @FocusState private var isFocused: Bool

        var body: some View {
            let isMini = controlSize == .mini
            let isObsidian = surfacePalette == .obsidianGold
            let boxSize: CGFloat = isMini ? 14 : 22
            let cornerRadius: CGFloat = isMini ? 4 : 6.5
            let iconSize: CGFloat = isMini ? 9.5 : 15
            Button {
                withAnimation(JadeMotion.resolve(JadeMotion.interactive, reduceMotion: reduceMotion)) {
                    configuration.isOn.toggle()
                }
            } label: {
                HStack(spacing: isMini ? 6 : 8) {
                    ZStack {
                        if configuration.isOn {
                            JadeGemSurface(shape: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                        } else if isObsidian {
                            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                                .fill(JadeObsidianPalette.wellTop.opacity(0.92))
                                .overlay {
                                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                                        .strokeBorder(JadeObsidianPalette.champagne.opacity(0.42), lineWidth: 0.95)
                                }
                        } else {
                            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                                .fill(
                                    LinearGradient(
                                        colors: [JadePalette.recessedWell.opacity(0.65), JadePalette.milky],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                                .overlay {
                                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                                        .strokeBorder(JadePalette.deep.opacity(0.32), lineWidth: 1)
                                }
                        }
                        JadeIcon(
                            name: .check,
                            size: iconSize,
                            style: .engraved,
                            monochromeColor: isObsidian
                                ? JadeObsidianPalette.obsidianGlyph
                                : accentMaterial.resolvedSpec(for: colorScheme).foreground,
                            strokeScale: 1.15
                        )
                            .scaleEffect(configuration.isOn ? 1 : (reduceMotion ? 1 : 0.58))
                            .opacity(configuration.isOn ? 1 : 0)
                    }
                    .frame(width: boxSize, height: boxSize)

                    configuration.label
                        .foregroundStyle(JadePalette.ink(for: surfacePalette))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focused($isFocused)
            .jadeFocusRing(isFocused, in: RoundedRectangle(cornerRadius: 8, style: .continuous), outset: 2)
            .accessibilityAddTraits(configuration.isOn ? .isSelected : [])
        }
    }
}

extension ToggleStyle where Self == JadeSwitchToggleStyle {
    public static var jadeSwitch: JadeSwitchToggleStyle { JadeSwitchToggleStyle() }
}

extension ToggleStyle where Self == JadeCheckboxToggleStyle {
    public static var jadeCheckbox: JadeCheckboxToggleStyle { JadeCheckboxToggleStyle() }
}

// MARK: - Sculpted 3D Mutton-Fat Jade Dropdown Menu

/// Plump mutton-fat white jade dropdown pill with native popover selection list.
public struct JadeDropdown: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.jadeSurfacePalette) private var surfacePalette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false
    @State private var isPresented = false

    public let label: String
    @Binding public var value: String
    public let options: [String]
    public var displayText: String? = nil
    public var height: CGFloat = 35
    public var radius: CGFloat = 17.5
    public var fontSize: CGFloat = 15
    public var horizontalPadding: CGFloat = 12
    public var fixedWidth: CGFloat? = nil
    public var maxWidth: CGFloat? = nil
    public var onSelect: (() -> Void)? = nil

    public init(
        label: String,
        value: Binding<String>,
        options: [String],
        displayText: String? = nil,
        height: CGFloat = 35,
        radius: CGFloat = 17.5,
        fontSize: CGFloat = 15,
        horizontalPadding: CGFloat = 12,
        fixedWidth: CGFloat? = nil,
        maxWidth: CGFloat? = nil,
        onSelect: (() -> Void)? = nil
    ) {
        self.label = label
        self._value = value
        self.options = options
        self.displayText = displayText
        self.height = height
        self.radius = radius
        self.fontSize = fontSize
        self.horizontalPadding = horizontalPadding
        self.fixedWidth = fixedWidth
        self.maxWidth = maxWidth
        self.onSelect = onSelect
    }

    public var body: some View {
        let isObsidianGold = surfacePalette == .obsidianGold
        Button {
            isPresented.toggle()
        } label: {
            HStack(spacing: 6) {
                Text(displayText ?? value)
                    .font(.system(size: fontSize, weight: .medium))
                    .foregroundStyle(JadePalette.ink(for: surfacePalette))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Spacer(minLength: 4)
                JadeIcon(
                    name: .chevronDown,
                    size: min(14.5, height * 0.44),
                    style: .engraved,
                    monochromeColor: isObsidianGold ? JadeObsidianPalette.champagne : JadePalette.muted,
                    active: isHovered || isPresented
                )
                    .rotationEffect(.degrees(isPresented ? 180 : 0))
                    .animation(JadeMotion.resolve(JadeMotion.interactive, reduceMotion: reduceMotion), value: isPresented)
            }
            .padding(.horizontal, horizontalPadding)
            .frame(maxWidth: fixedWidth == nil ? (maxWidth ?? .infinity) : nil)
            .frame(width: fixedWidth)
            .frame(height: height)
            .background {
                if isObsidianGold {
                    JadeObsidianSculptedSurface(
                        shape: RoundedRectangle(cornerRadius: radius, style: .continuous),
                        tone: .regular,
                        hovered: isHovered || isPresented
                    )
                } else {
                    JadeStoneSurface(
                        shape: RoundedRectangle(cornerRadius: radius, style: .continuous),
                        material: .muttonFatWhite,
                        hovered: isHovered || isPresented,
                        elevation: 0.72
                    )
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        }
        // MOTION_STANDARD V3.0: Popover anchor triggers respond via subtle tint/brightness only (`scale: 1.0`)
        // so the anchored popover geometry never jumps on press.
        .buttonStyle(JadePressableStyle(scale: 1.0))
        .onHover { JadeScrollActivity.shared.applyHover($0, to: &isHovered) }
        .animation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion), value: isHovered)
        .accessibilityLabel(label)
        .accessibilityValue(value)
        .jadePopover(isPresented: $isPresented, edge: .bottom, colorScheme: isObsidianGold ? .dark : nil) {
            JadeDropdownMenuList(
                options: options,
                selection: value,
                minWidth: max(124, fixedWidth ?? maxWidth ?? 136)
            ) { option in
                value = option
                onSelect?()
                isPresented = false
            }
        }
    }
}

/// Hosted option list inside `JadeDropdown`'s callout popover so hover highlights animate locally
/// without re-rendering or re-measuring the parent trigger.
private struct JadeDropdownMenuList: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.jadeSurfacePalette) private var surfacePalette
    @Environment(\.jadeForceOpaqueFallback) private var forceOpaqueFallback
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var hoveredOption: String?

    let options: [String]
    let selection: String
    let minWidth: CGFloat
    let onChoose: (String) -> Void

    private var flat: Bool {
        forceOpaqueFallback || reduceTransparency || contrast == .increased
    }

    var body: some View {
        let isObsidianGold = surfacePalette == .obsidianGold
        let softSpec = accentMaterial.resolvedSoftSelectionSpec(for: isObsidianGold ? .dark : colorScheme)
        let isDark = isObsidianGold || colorScheme == .dark
        let selectedInk = isObsidianGold ? JadeObsidianPalette.champagneBright : softSpec.foreground
        let normalInk = JadePalette.ink(for: surfacePalette)
        VStack(alignment: .leading, spacing: 3) {
            ForEach(options, id: \.self) { option in
                let isSelected = option == selection
                let isHovered = hoveredOption == option
                Button {
                    onChoose(option)
                } label: {
                    HStack(spacing: 8) {
                        JadeIcon(name: .check, size: 14, style: .engraved, monochromeColor: selectedInk)
                            .opacity(isSelected ? 1 : 0)
                            .frame(width: 16)
                        Text(option)
                            .font(.system(size: 14, weight: isSelected ? .semibold : .regular))
                            .foregroundStyle(isSelected ? selectedInk : normalInk)
                            .lineLimit(1)
                        Spacer(minLength: 8)
                    }
                    .padding(.horizontal, 8)
                    .frame(height: 32)
                    .background {
                        if isSelected {
                            JadeSelectionLozenge(radius: 9, hovered: isHovered)
                        } else if isHovered {
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(
                                    isObsidianGold
                                        ? JadeObsidianPalette.warmWashHover
                                        : (flat
                                            ? softSpec.body.opacity(0.16)
                                            : softSpec.crown.opacity(isDark ? 0.24 : 0.44))
                                )
                        }
                    }
                    .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
                .onHover { hovering in
                    hoveredOption = hovering ? option : (hoveredOption == option ? nil : hoveredOption)
                }
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(6)
        .frame(minWidth: minWidth)
    }
}
