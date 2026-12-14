import AppKit
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - Sculpted 3D Jade Pill Button

/// Capsule button carved in three distinct jade finishes:
/// - `.prominent`: Luminous 3D cabochon accent jade (`帝王绿翡翠` by default)
/// - `.soft`: Translucent ice celadon jade (`冰种青玉`)
/// - `.regular`: Plump waxy mutton-fat white jade (`羊脂白玉`)
public struct JadePill: View {
    public enum Emphasis {
        case regular
        case prominent
        case soft
    }

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.jadeTypography) private var typography
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false
    @FocusState private var isFocused: Bool

    private let title: String
    private let icon: JadeIconName?
    private let emphasis: Emphasis
    private let materialOverride: JadeMaterial?
    private let height: CGFloat
    private let horizontalPadding: CGFloat
    private let fullWidth: Bool
    private let fontSize: CGFloat?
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
        action: @escaping () -> Void = {}
    ) {
        self.title = title
        self.icon = icon
        self.emphasis = selected ? .prominent : (emphasis ?? .regular)
        self.materialOverride = material
        self.height = height
        self.horizontalPadding = horizontalPadding
        self.fullWidth = fullWidth
        self.fontSize = fontSize
        self.action = action
    }

    private var isSelected: Bool { emphasis == .prominent }
    private var activeMaterial: JadeMaterial { materialOverride ?? accentMaterial }

    private var labelFont: Font {
        if let fontSize {
            return .system(size: fontSize, weight: isSelected ? .semibold : .medium)
        }
        if height <= 30 {
            let compactSize = max(11.5, min(13.5, height * 0.46))
            return .system(size: compactSize, weight: isSelected ? .semibold : .medium)
        }
        return isSelected ? .system(size: 15.5 * typography.uiScale, weight: .semibold) : typography.control
    }

    private var iconSize: CGFloat {
        height <= 32 ? max(14, min(18, height * 0.56)) : 21
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: height <= 30 ? 5 : 7) {
                if let icon {
                    JadeIcon(
                        name: icon,
                        size: iconSize,
                        style: isSelected ? .engraved : .duoJade,
                        material: activeMaterial,
                        monochromeColor: isSelected ? activeMaterial.resolvedSpec(for: colorScheme).foreground : nil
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
        }
        .buttonStyle(JadePressableStyle())
        .focused($isFocused)
        .jadeFocusRing(isFocused, in: Capsule(), outset: 2)
        .onHover { JadeScrollActivity.shared.applyHover($0, to: &isHovered) }
        .animation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion), value: isHovered)
        .animation(JadeMotion.resolve(JadeMotion.interactive, reduceMotion: reduceMotion), value: emphasis)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var foregroundColor: Color {
        switch emphasis {
        case .prominent: activeMaterial.resolvedSpec(for: colorScheme).foreground
        case .soft: activeMaterial.resolvedSoftSelectionSpec(for: colorScheme).foreground
        case .regular: JadePalette.ink
        }
    }

    @ViewBuilder
    private var backgroundSurface: some View {
        switch emphasis {
        case .prominent:
            JadeStoneSurface(
                shape: Capsule(),
                material: activeMaterial,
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
                    HStack(spacing: 5) {
                        if let iconName = iconForIndex(index) {
                            JadeIcon(
                                name: iconName,
                                size: fontSize >= 14.5 ? 20 : 17.5,
                                style: isSelected ? (style == .gem ? .engraved : .relief) : .duoJade,
                                useSemanticMaterial: !isSelected || style != .gem,
                                monochromeColor: isSelected && style == .gem ? accentMaterial.resolvedSpec(for: colorScheme).foreground : nil
                            )
                        }
                        Text(titles[index])
                            .font(.system(size: fontSize, weight: isSelected ? .semibold : .regular))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.80)
                    }
                    .padding(.horizontal, 10)
                    .foregroundStyle(foreground(isSelected: isSelected))
                    .frame(maxWidth: .infinity)
                    .frame(height: height)
                    .contentShape(Capsule())
                    .environment(\.jadeIconHovered, isHovered)
                }
                .buttonStyle(.plain)
                .jadeCursor(.pointer)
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
        .padding(3)
        .frame(maxWidth: maxWidth)
        .jadeSurface(.inset, radius: (height + 6) / 2)
    }

    private func foreground(isSelected: Bool) -> Color {
        guard isSelected else { return JadePalette.secondaryInk }
        return style == .gem
            ? accentMaterial.resolvedSpec(for: colorScheme).foreground
            : accentMaterial.resolvedSoftSelectionSpec(for: colorScheme).foreground
    }
}

// MARK: - Floating Liquid Glass Circle & Compact Jade Icon Buttons

/// Floating circular macOS 26 Liquid Glass + rounded jade bevel button.
public struct JadeCircleButton: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    public let icon: JadeIconName
    public let label: String
    public var size: CGFloat = 36
    public var selected = false
    public let action: () -> Void

    public init(icon: JadeIconName, label: String, size: CGFloat = 36, selected: Bool = false, action: @escaping () -> Void) {
        self.icon = icon
        self.label = label
        self.size = size
        self.selected = selected
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            JadeIcon(
                name: icon,
                size: size * 0.62,
                style: selected ? .engraved : .relief,
                monochromeColor: selected ? accentMaterial.resolvedSpec(for: colorScheme).foreground : nil
            )
            .frame(width: size, height: size)
            .background {
                if selected {
                    JadeGemSurface(shape: Circle(), hovered: isHovered)
                }
            }
            .modifier(ConditionalCircleGlass(active: !selected, hovered: isHovered))
            .contentShape(Circle())
            .environment(\.jadeIconHovered, isHovered)
        }
        .buttonStyle(JadePressableStyle(scale: 0.94))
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    public let icon: JadeIconName
    public let title: String
    public var selected = false
    public var size: CGFloat = 29
    public var standAlone = true
    public var shortcut: String? = nil
    public var tooltipPlacement: JadeTooltipPlacement = .automatic
    public let action: () -> Void

    public init(
        icon: JadeIconName,
        title: String,
        selected: Bool = false,
        size: CGFloat = 29,
        standAlone: Bool = true,
        shortcut: String? = nil,
        tooltipPlacement: JadeTooltipPlacement = .automatic,
        action: @escaping () -> Void
    ) {
        self.icon = icon
        self.title = title
        self.selected = selected
        self.size = size
        self.standAlone = standAlone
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
            shortcut: shortcut,
            tooltipPlacement: tooltipPlacement,
            action: action
        )
    }

    public var body: some View {
        Button(action: action) {
            JadeIcon(
                name: icon,
                size: min(24, size * 0.68),
                style: selected ? .engraved : (isHovered ? .relief : .duoJade),
                monochromeColor: selected ? accentMaterial.resolvedSpec(for: colorScheme).foreground : nil
            )
            .frame(width: size, height: size)
            .background {
                ZStack {
                    if selected {
                        JadeGemSurface(shape: Capsule(), hovered: isHovered)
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
        }
        .buttonStyle(JadePressableStyle(scale: 0.94))
        .onHover { JadeScrollActivity.shared.applyHover($0, to: &isHovered) }
        .jadeTooltip(title, icon: icon, shortcut: shortcut, placement: tooltipPlacement)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Unified carved mutton-fat jade pill housing a horizontal group of icon buttons.
public struct JadeIconGroup<Content: View>: View {
    private let content: Content

    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    public var body: some View {
        HStack(spacing: 2) {
            content
        }
        .padding(2.5)
        .jadeSurface(.inset, radius: 17)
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
        let spec = accentMaterial.spec
        let trackFocused = isTrackFocused

        HStack(spacing: 11) {
            GeometryReader { proxy in
                let thumbDiameter: CGFloat = isDragging || isHovered ? 21 : 19.5
                let usableWidth = max(1, proxy.size.width - thumbDiameter)
                let thumbCenterX = thumbDiameter / 2 + normalized * usableWidth

                ZStack(alignment: .leading) {
                    // Carved recessed porcelain-jade channel (pure-GPU multi-stop bevel, zero `.shadow(.inner)`)
                    Capsule()
                        .fill(
                            flat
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
                                )
                        )
                        .frame(height: 8)
                        .overlay {
                            Capsule().strokeBorder(JadePalette.deep.opacity(flat ? 0.35 : 0.16), lineWidth: 0.75)
                        }

                    // Rounded translucent jade fill bar (pure-GPU multi-stop cabochon gradient)
                    let fillGradient = LinearGradient(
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

                    // 3D sculpted mutton-fat white jade pearl bead
                    JadeStoneSurface(
                        shape: Circle(),
                        material: .muttonFatWhite,
                        hovered: isHovered || isDragging,
                        elevation: isDragging ? 1.15 : 0.90
                    )
                    .frame(width: thumbDiameter, height: thumbDiameter)
                    .overlay {
                        Circle()
                            .strokeBorder(
                                isDragging ? spec.body : spec.crown.opacity(0.75),
                                lineWidth: isDragging ? 1.6 : 1.1
                            )
                    }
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
            .jadeCursor(isDragging ? .grabbing : .grab)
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
                    .foregroundStyle(JadePalette.secondaryInk)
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
        @Environment(\.jadeLanguage) private var jadeLanguage
        @Environment(\.locale) private var locale
        @FocusState private var isFocused: Bool

        var body: some View {
            let flat = forceOpaqueFallback || reduceTransparency || contrast == .increased
            let isDark = colorScheme == .dark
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
                            colors: flat
                                ? (isDark
                                    ? [JadePalette.recessedWell, JadePalette.celadonMist]
                                    : [JadePalette.celadonMist, JadePalette.pearl])
                                : [JadePalette.recessedWell.opacity(0.95), JadePalette.milky.opacity(0.88)],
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
                                        colors: flat
                                            ? [JadePalette.deep.opacity(0.45), JadePalette.deep.opacity(0.45)]
                                            : [JadePalette.deep.opacity(isDark ? 0.36 : 0.24), Color.white.opacity(isDark ? 0.14 : 0.78)],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    ),
                                    lineWidth: 0.95
                                )
                            }
                    }

                    // Plump 3D mutton-fat white jade pearl knob
                    JadeStoneSurface(
                        shape: Circle(),
                        material: .muttonFatWhite,
                        elevation: 0.80
                    )
                    .frame(width: 21, height: 21)
                    .padding(.horizontal, 2.5)
                }
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .jadeCursor(.pointer)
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
                                .fill(Color.white.opacity(0.06))
                                .overlay {
                                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                                        .strokeBorder(Color.white.opacity(0.42), lineWidth: 1)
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
                            monochromeColor: accentMaterial.resolvedSpec(for: colorScheme).foreground,
                            strokeScale: 1.15
                        )
                            .scaleEffect(configuration.isOn ? 1 : (reduceMotion ? 1 : 0.58))
                            .opacity(configuration.isOn ? 1 : 0)
                    }
                    .frame(width: boxSize, height: boxSize)

                    if isObsidian {
                        configuration.label
                    } else {
                        configuration.label
                            .foregroundStyle(JadePalette.ink)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .jadeCursor(.pointer)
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
        Button {
            isPresented.toggle()
        } label: {
            HStack(spacing: 6) {
                Text(displayText ?? value)
                    .font(.system(size: fontSize, weight: .medium))
                    .foregroundStyle(JadePalette.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Spacer(minLength: 4)
                JadeIcon(name: .chevronDown, size: 14.5, style: .engraved, monochromeColor: JadePalette.muted, active: isHovered || isPresented)
                    .rotationEffect(.degrees(isPresented ? 180 : 0))
                    .animation(JadeMotion.resolve(JadeMotion.interactive, reduceMotion: reduceMotion), value: isPresented)
            }
            .padding(.horizontal, horizontalPadding)
            .frame(maxWidth: fixedWidth == nil ? (maxWidth ?? .infinity) : nil)
            .frame(width: fixedWidth)
            .frame(height: height)
            .background {
                JadeStoneSurface(
                    shape: RoundedRectangle(cornerRadius: radius, style: .continuous),
                    material: .muttonFatWhite,
                    hovered: isHovered || isPresented,
                    elevation: 0.72
                )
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
        .jadePopover(isPresented: $isPresented, edge: .bottom) {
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
        let softSpec = accentMaterial.resolvedSoftSelectionSpec(for: colorScheme)
        let isDark = colorScheme == .dark
        VStack(alignment: .leading, spacing: 3) {
            ForEach(options, id: \.self) { option in
                let isSelected = option == selection
                let isHovered = hoveredOption == option
                Button {
                    onChoose(option)
                } label: {
                    HStack(spacing: 8) {
                        JadeIcon(name: .check, size: 14, style: .engraved, monochromeColor: softSpec.foreground)
                            .opacity(isSelected ? 1 : 0)
                            .frame(width: 16)
                        Text(option)
                            .font(.system(size: 14, weight: isSelected ? .semibold : .regular))
                            .foregroundStyle(isSelected ? softSpec.foreground : JadePalette.ink)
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
                                    flat
                                        ? softSpec.body.opacity(0.16)
                                        : softSpec.crown.opacity(isDark ? 0.24 : 0.44)
                                )
                        }
                    }
                    .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                .buttonStyle(.plain)
                .jadeCursor(.pointer)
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

// MARK: - Unified Liquid Celadon Jade Text Input Primitives (P1)

/// Sculpted single-line text input with recessed celadon well, Jade focus ring, and optional clear button.
public struct JadeTextField: View {
    public let placeholder: String
    @Binding public var text: String
    public var prompt: String? = nil
    public var icon: JadeIconName? = nil
    public var monospaced: Bool = false
    public var isSecure: Bool = false
    public var height: CGFloat = 34
    public var radius: CGFloat = 10
    public var clearLabel: String? = nil
    public var autoFocusOnAppear: Bool = false
    public var onSubmit: (() -> Void)? = nil
    /// An enclosing capsule can supply the surface while keeping the same shared field.
    public var showsSurface: Bool = true
    private let externalFocus: FocusState<Bool>.Binding?

    public init(
        placeholder: String,
        text: Binding<String>,
        prompt: String? = nil,
        icon: JadeIconName? = nil,
        monospaced: Bool = false,
        isSecure: Bool = false,
        height: CGFloat = 34,
        radius: CGFloat = 10,
        clearLabel: String? = nil,
        autoFocusOnAppear: Bool = false,
        showsSurface: Bool = true,
        focus: FocusState<Bool>.Binding? = nil,
        onSubmit: (() -> Void)? = nil
    ) {
        self.placeholder = placeholder
        self._text = text
        self.prompt = prompt
        self.icon = icon
        self.monospaced = monospaced
        self.isSecure = isSecure
        self.height = height
        self.radius = radius
        self.clearLabel = clearLabel
        self.autoFocusOnAppear = autoFocusOnAppear
        self.onSubmit = onSubmit
        self.showsSurface = showsSurface
        self.externalFocus = focus
    }

    @Environment(\.jadeTypography) private var typography
    @FocusState private var isFocused: Bool

    public var body: some View {
        let focus = externalFocus ?? $isFocused
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        Group {
            if showsSurface {
                field(focus: focus)
                    .padding(.horizontal, 10)
                    .frame(minHeight: height)
                    .jadeSurface(.inset, radius: radius, selected: focus.wrappedValue)
                    .jadeFocusRing(focus.wrappedValue, in: shape, outset: 1.5)
                    .jadeCursor(.text)
            } else {
                field(focus: focus)
            }
        }
        .onAppear {
            if autoFocusOnAppear {
                DispatchQueue.main.async {
                    focus.wrappedValue = true
                }
            }
        }
    }

    private func field(focus: FocusState<Bool>.Binding) -> some View {
        let fieldPrompt = prompt.map(Text.init(verbatim:))
        let font = monospaced ? typography.code : (showsSurface ? typography.controlCompact : typography.body)
        return HStack(spacing: 6.5) {
            if let icon {
                JadeIcon(name: icon, size: 15, style: .duoJade, active: focus.wrappedValue)
            }
            if isSecure {
                SecureField(placeholder, text: $text, prompt: fieldPrompt)
                    .textFieldStyle(.plain)
                    .focusEffectDisabled()
                    .focused(focus)
                    .font(font)
                    .foregroundStyle(JadePalette.ink)
                    .onSubmit { onSubmit?() }
            } else {
                TextField(placeholder, text: $text, prompt: fieldPrompt)
                    .textFieldStyle(.plain)
                    .focusEffectDisabled()
                    .focused(focus)
                    .font(font)
                    .foregroundStyle(JadePalette.ink)
                    .onSubmit { onSubmit?() }
            }

            if let clearLabel, !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    JadeIcon(name: .xmark, size: 11.5, style: .engraved, monochromeColor: JadePalette.muted)
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.plain)
                .jadeCursor(.pointer)
                .focusEffectDisabled()
                .jadeTooltip(clearLabel, icon: .xmark)
                .accessibilityLabel(clearLabel)
            }
        }
    }
}

/// Sculpted multi-line text area with recessed celadon well and Jade focus ring.
public struct JadeTextArea: View {
    @Binding public var text: String
    public var monospaced: Bool = false
    public var minHeight: CGFloat = 140
    public var radius: CGFloat = 12

    public init(
        text: Binding<String>,
        monospaced: Bool = false,
        minHeight: CGFloat = 140,
        radius: CGFloat = 12
    ) {
        self._text = text
        self.monospaced = monospaced
        self.minHeight = minHeight
        self.radius = radius
    }

    @Environment(\.jadeTypography) private var typography
    @FocusState private var isFocused: Bool

    public var body: some View {
        let focused = isFocused
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)

        TextEditor(text: $text)
            .font(monospaced ? typography.code : typography.body)
            .foregroundStyle(JadePalette.ink)
            .scrollContentBackground(.hidden)
            .focusEffectDisabled()
            .focused($isFocused)
            .padding(10)
            .frame(minHeight: minHeight)
            .jadeSurface(.inset, radius: radius, selected: focused)
            .jadeFocusRing(focused, in: shape, outset: 1.5)
    }
}

// MARK: - Borderless Direct-On-Canvas Inline Text Editor (Zero Input Chrome)

/// Transparent, zero-chrome AppKit `NSTextView` wrapper for typing directly inside a dashed
/// bounding rectangle on a screenshot canvas (supports live font size, live color, Chinese IME
/// composition, `Shift/Option+Return` newlines, plain `Return` commit, and `Escape` exit).
public struct JadeCanvasInlineTextEditor: NSViewRepresentable {
    @Binding public var text: String
    public let fontSize: CGFloat
    public let textColor: NSColor
    public let castsShadow: Bool
    public var onCommit: () -> Void
    public var onCancelOrCommit: () -> Void
    public var onRequestWindowFocus: (() -> Void)? = nil

    public init(
        text: Binding<String>,
        fontSize: CGFloat,
        textColor: NSColor,
        castsShadow: Bool,
        onCommit: @escaping () -> Void,
        onCancelOrCommit: @escaping () -> Void,
        onRequestWindowFocus: (() -> Void)? = nil
    ) {
        self._text = text
        self.fontSize = fontSize
        self.textColor = textColor
        self.castsShadow = castsShadow
        self.onCommit = onCommit
        self.onCancelOrCommit = onCancelOrCommit
        self.onRequestWindowFocus = onRequestWindowFocus
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    public func makeNSView(context: Context) -> InlineCanvasNSTextView {
        let tv = InlineCanvasNSTextView()
        tv.delegate = context.coordinator
        tv.drawsBackground = false
        tv.backgroundColor = .clear
        tv.isRichText = false
        tv.importsGraphics = false
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticTextReplacementEnabled = false
        tv.allowsUndo = true
        tv.focusRingType = .none
        tv.textContainerInset = .zero
        tv.textContainer?.lineFragmentPadding = 0
        tv.textContainer?.widthTracksTextView = true
        tv.isHorizontallyResizable = false
        tv.isVerticallyResizable = false
        tv.string = text
        applyTypography(to: tv)
        tv.onDidMoveToWindow = { [weak tv] in
            onRequestWindowFocus?()
            DispatchQueue.main.async {
                guard let tv, let win = tv.window else { return }
                win.makeKey()
                win.makeFirstResponder(tv)
                tv.setSelectedRange(NSRange(location: (tv.string as NSString).length, length: 0))
            }
        }
        return tv
    }

    public func updateNSView(_ tv: InlineCanvasNSTextView, context: Context) {
        context.coordinator.parent = self
        if !tv.hasMarkedText(), tv.string != text {
            let sel = tv.selectedRange()
            tv.string = text
            let len = (text as NSString).length
            tv.setSelectedRange(NSRange(location: min(sel.location, len), length: 0))
        }
        applyTypography(to: tv)
    }

    private func applyTypography(to tv: InlineCanvasNSTextView) {
        let font = NSFont.systemFont(ofSize: fontSize, weight: .semibold)
        tv.font = font
        tv.textColor = textColor
        tv.insertionPointColor = textColor
        var attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: textColor
        ]
        if castsShadow {
            let shadow = NSShadow()
            shadow.shadowColor = NSColor.black.withAlphaComponent(0.55)
            shadow.shadowOffset = NSSize(width: 0, height: -1)
            shadow.shadowBlurRadius = 2.5
            attrs[.shadow] = shadow
        }
        tv.typingAttributes = attrs
        if !tv.hasMarkedText(), let storage = tv.textStorage, storage.length > 0 {
            storage.setAttributes(attrs, range: NSRange(location: 0, length: storage.length))
        }
    }

    public final class InlineCanvasNSTextView: NSTextView {
        public var onDidMoveToWindow: (() -> Void)?

        public override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window != nil {
                onDidMoveToWindow?()
            }
        }

        public override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
            true
        }
    }

    @MainActor
    public final class Coordinator: NSObject, NSTextViewDelegate {
        public var parent: JadeCanvasInlineTextEditor

        public init(parent: JadeCanvasInlineTextEditor) {
            self.parent = parent
        }

        public func textDidChange(_ notification: Notification) {
            guard let tv = notification.object as? NSTextView else { return }
            if parent.text != tv.string {
                parent.text = tv.string
            }
        }

        public func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            // Respect active IME composition (e.g. Chinese Pinyin candidate selection) first.
            if textView.hasMarkedText() {
                return false
            }
            if commandSelector == #selector(NSResponder.insertNewline(_:)) {
                let flags = NSApp?.currentEvent?.modifierFlags ?? []
                if flags.contains(.shift) || flags.contains(.option) {
                    textView.insertNewlineIgnoringFieldEditor(nil)
                    return true
                }
                parent.onCommit()
                return true
            }
            if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
                parent.onCancelOrCommit()
                return true
            }
            return false
        }
    }
}

/// Circular Jade swatch button for selecting colors or jade materials with focus/selection ring.
public struct JadeColorSwatchButton: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @FocusState private var isFocused: Bool

    public let color: Color
    public let selected: Bool
    public let size: CGFloat
    public let accessibilityLabel: String
    public let tooltip: String?
    public let action: () -> Void

    public init(
        color: Color,
        selected: Bool = false,
        size: CGFloat = 24,
        accessibilityLabel: String,
        tooltip: String? = nil,
        action: @escaping () -> Void
    ) {
        self.color = color
        self.selected = selected
        self.size = size
        self.accessibilityLabel = accessibilityLabel
        self.tooltip = tooltip
        self.action = action
    }

    public var body: some View {
        let base = Button(action: action) {
            Circle()
                .fill(color)
                .frame(width: size, height: size)
                .overlay {
                    Circle().strokeBorder(JadePalette.divider.opacity(0.32), lineWidth: 0.8)
                }
                .overlay {
                    if selected {
                        Circle()
                            .strokeBorder(accentMaterial.resolvedSpec(for: colorScheme).body, lineWidth: 2.2)
                            .padding(-3)
                    }
                }
        }
        .buttonStyle(JadePressableStyle(scale: 0.92))
        .jadeCursor(.pointer)
        .focused($isFocused)
        .jadeFocusRing(isFocused, in: Circle(), outset: 3)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(selected ? .isSelected : [])

        if let tooltip {
            base.jadeTooltip(tooltip)
        } else {
            base
        }
    }
}
