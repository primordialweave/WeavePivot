import SwiftUI

// MARK: - Sculpted 3D Jade Pill Button

/// Capsule button carved in three distinct jade finishes:
/// - `.prominent`: Luminous 3D cabochon accent jade (`帝王绿翡翠` by default)
/// - `.soft`: Translucent ice celadon jade (`冰种青玉`)
/// - `.regular`: Plump waxy mutton-fat white jade (`羊脂白玉`)
struct JadePill: View {
    enum Emphasis {
        case regular
        case prominent
        case soft
    }

    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    private let title: String
    private let icon: JadeIconName?
    private let emphasis: Emphasis
    private let materialOverride: JadeMaterial?
    private let height: CGFloat
    private let horizontalPadding: CGFloat
    private let fullWidth: Bool
    private let action: () -> Void

    init(
        _ title: String,
        icon: JadeIconName? = nil,
        selected: Bool = false,
        emphasis: Emphasis? = nil,
        material: JadeMaterial? = nil,
        height: CGFloat = 39,
        horizontalPadding: CGFloat = 16,
        fullWidth: Bool = false,
        action: @escaping () -> Void = {}
    ) {
        self.title = title
        self.icon = icon
        self.emphasis = emphasis ?? (selected ? .prominent : .regular)
        self.materialOverride = material
        self.height = height
        self.horizontalPadding = horizontalPadding
        self.fullWidth = fullWidth
        self.action = action
    }

    init(
        _ title: String,
        icon legacySymbol: String,
        selected: Bool = false,
        emphasis: Emphasis? = nil,
        material: JadeMaterial? = nil,
        height: CGFloat = 39,
        horizontalPadding: CGFloat = 16,
        fullWidth: Bool = false,
        action: @escaping () -> Void = {}
    ) {
        self.init(
            title,
            icon: JadeIconName.fromLegacySymbol(legacySymbol),
            selected: selected,
            emphasis: emphasis,
            material: material,
            height: height,
            horizontalPadding: horizontalPadding,
            fullWidth: fullWidth,
            action: action
        )
    }

    private var isSelected: Bool { emphasis == .prominent }
    private var activeMaterial: JadeMaterial { materialOverride ?? accentMaterial }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                if let icon {
                    JadeIcon(
                        name: icon,
                        size: 21,
                        style: isSelected ? .engraved : .duoJade,
                        material: activeMaterial,
                        monochromeColor: isSelected ? activeMaterial.spec.foreground : nil,
                        active: isHovered
                    )
                }
                Text(title)
                    .font(isSelected ? .system(size: 15.5, weight: .semibold) : JadeTypography.control)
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
        }
        .buttonStyle(JadePressableStyle())
        .onHover { isHovered = $0 }
        .animation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion), value: isHovered)
        .animation(JadeMotion.resolve(JadeMotion.interactive, reduceMotion: reduceMotion), value: emphasis)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var foregroundColor: Color {
        switch emphasis {
        case .prominent: activeMaterial.spec.foreground
        case .soft: activeMaterial.softSelectionSpec.foreground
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
                spec: activeMaterial.softSelectionSpec,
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
struct JadeSegmentedControl: View {
    enum Style {
        /// Cabochon accent jade thumb (`帝王绿翡翠` / active accent stone).
        case gem
        /// Translucent ice celadon jade thumb (`冰种青玉`).
        case celadon
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Namespace private var thumbNamespace
    @State private var hoveredIndex: Int? = nil

    let titles: [String]
    var icons: [String] = []
    var jadeIcons: [JadeIconName] = []
    @Binding var selection: Int
    var style: Style = .gem
    var height: CGFloat = 38
    var fontSize: CGFloat = 15
    var accessibilityIdentifiers: [String] = []
    var disabledIndices: Set<Int> = []

    private func iconForIndex(_ index: Int) -> JadeIconName? {
        if jadeIcons.indices.contains(index) { return jadeIcons[index] }
        if icons.indices.contains(index) { return JadeIconName.fromLegacySymbol(icons[index]) }
        return nil
    }

    var body: some View {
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
                                monochromeColor: isSelected && style == .gem ? accentMaterial.spec.foreground : nil,
                                active: isHovered
                            )
                        }
                        Text(titles[index])
                            .font(.system(size: fontSize, weight: isSelected ? .semibold : .regular))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                    }
                    .foregroundStyle(foreground(isSelected: isSelected))
                    .frame(maxWidth: .infinity)
                    .frame(height: height)
                    .background {
                        if isSelected {
                            Group {
                                switch style {
                                case .gem:
                                    JadeGemSurface(shape: Capsule())
                                case .celadon:
                                    JadeSelectionLozenge(radius: height / 2)
                                }
                            }
                            .matchedGeometryEffect(id: "jade-segment-thumb", in: thumbNamespace)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
                .disabled(disabledIndices.contains(index))
                .opacity(disabledIndices.contains(index) ? 0.48 : 1)
                .onHover { hovering in
                    hoveredIndex = hovering ? index : (hoveredIndex == index ? nil : hoveredIndex)
                }
                .accessibilityIdentifier(
                    accessibilityIdentifiers.indices.contains(index) ? accessibilityIdentifiers[index] : "",
                    isEnabled: accessibilityIdentifiers.indices.contains(index)
                )
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(3)
        .jadeSurface(.inset, radius: (height + 6) / 2)
    }

    private func foreground(isSelected: Bool) -> Color {
        guard isSelected else { return JadePalette.secondaryInk }
        return style == .gem ? accentMaterial.spec.foreground : accentMaterial.softSelectionSpec.foreground
    }
}

// MARK: - Floating Liquid Glass Circle & Compact Jade Icon Buttons

/// Floating circular macOS 26 Liquid Glass + rounded jade bevel button.
struct JadeCircleButton: View {
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    let icon: JadeIconName
    let label: String
    var size: CGFloat = 36
    var selected = false
    let action: () -> Void

    init(icon: JadeIconName, label: String, size: CGFloat = 36, selected: Bool = false, action: @escaping () -> Void) {
        self.icon = icon
        self.label = label
        self.size = size
        self.selected = selected
        self.action = action
    }

    init(symbol: String, label: String, size: CGFloat = 36, selected: Bool = false, action: @escaping () -> Void) {
        self.init(icon: JadeIconName.fromLegacySymbol(symbol), label: label, size: size, selected: selected, action: action)
    }

    var body: some View {
        Button(action: action) {
            JadeIcon(
                name: icon,
                size: size * 0.62,
                style: selected ? .engraved : .relief,
                monochromeColor: selected ? accentMaterial.spec.foreground : nil,
                active: isHovered
            )
            .frame(width: size, height: size)
            .background {
                if selected {
                    JadeGemSurface(shape: Circle(), hovered: isHovered)
                }
            }
            .modifier(ConditionalCircleGlass(active: !selected, hovered: isHovered))
            .contentShape(Circle())
        }
        .buttonStyle(JadePressableStyle(scale: 0.94))
        .onHover { isHovered = $0 }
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
struct JadeIconButton: View {
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    let icon: JadeIconName
    let title: String
    var selected = false
    var size: CGFloat = 29
    var standAlone = true
    var shortcut: String? = nil
    var tooltipPlacement: JadeTooltipPlacement = .automatic
    let action: () -> Void

    init(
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

    init(
        symbol: String,
        title: String,
        selected: Bool = false,
        size: CGFloat = 29,
        standAlone: Bool = true,
        shortcut: String? = nil,
        tooltipPlacement: JadeTooltipPlacement = .automatic,
        action: @escaping () -> Void
    ) {
        self.init(
            icon: JadeIconName.fromLegacySymbol(symbol),
            title: title,
            selected: selected,
            size: size,
            standAlone: standAlone,
            shortcut: shortcut,
            tooltipPlacement: tooltipPlacement,
            action: action
        )
    }

    var body: some View {
        Button(action: action) {
            JadeIcon(
                name: icon,
                size: min(24, size * 0.68),
                style: selected ? .engraved : (isHovered ? .relief : .duoJade),
                monochromeColor: selected ? accentMaterial.spec.foreground : nil,
                active: isHovered
            )
            .frame(width: size, height: size)
            .background {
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
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(JadePressableStyle(scale: 0.94))
        .onHover { isHovered = $0 }
        .animation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion), value: isHovered)
        .animation(JadeMotion.resolve(JadeMotion.interactive, reduceMotion: reduceMotion), value: selected)
        .jadeTooltip(title, icon: icon, shortcut: shortcut, placement: tooltipPlacement)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Unified carved mutton-fat jade pill housing a horizontal group of icon buttons.
struct JadeIconGroup<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        HStack(spacing: 2) {
            content
        }
        .padding(2.5)
        .jadeSurface(.inset, radius: 17)
    }
}

// MARK: - Sculpted Vertical Caption Action Button

/// Vertical icon + caption tactile mutton-fat jade button for inspector footers and filmstrips.
struct JadeCaptionAction: View {
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    let icon: JadeIconName
    let title: String
    var height: CGFloat = 40
    var elevated = true
    var selected = false
    var showsTitle = true
    var tooltipPlacement: JadeTooltipPlacement = .top
    let action: () -> Void

    init(
        icon: JadeIconName,
        title: String,
        height: CGFloat = 40,
        elevated: Bool = true,
        selected: Bool = false,
        showsTitle: Bool = true,
        tooltipPlacement: JadeTooltipPlacement = .top,
        action: @escaping () -> Void
    ) {
        self.icon = icon
        self.title = title
        self.height = height
        self.elevated = elevated
        self.selected = selected
        self.showsTitle = showsTitle
        self.tooltipPlacement = tooltipPlacement
        self.action = action
    }

    init(
        symbol: String,
        title: String,
        height: CGFloat = 40,
        elevated: Bool = true,
        selected: Bool = false,
        showsTitle: Bool = true,
        tooltipPlacement: JadeTooltipPlacement = .top,
        action: @escaping () -> Void
    ) {
        self.init(
            icon: JadeIconName.fromLegacySymbol(symbol),
            title: title,
            height: height,
            elevated: elevated,
            selected: selected,
            showsTitle: showsTitle,
            tooltipPlacement: tooltipPlacement,
            action: action
        )
    }

    var body: some View {
        let highlighted = selected || isHovered
        Button(action: action) {
            VStack(spacing: showsTitle ? 3.5 : 0) {
                JadeIcon(
                    name: icon,
                    size: showsTitle ? (elevated ? 23 : 26) : 23,
                    style: highlighted ? .relief : .duoJade,
                    useSemanticMaterial: icon == .starFilled,
                    active: isHovered
                )
                if showsTitle {
                    Text(title)
                        .font(.system(size: elevated ? 13 : 14, weight: selected ? .semibold : .medium))
                        .foregroundStyle(highlighted ? accentMaterial.softSelectionSpec.foreground : JadePalette.secondaryInk)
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
                        spec: highlighted ? accentMaterial.softSelectionSpec : JadeMaterial.muttonFatWhite.spec,
                        hovered: isHovered,
                        elevation: selected ? 0.78 : 0.62
                    )
                } else if highlighted {
                    JadeSelectionLozenge(radius: 10, hovered: isHovered)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
        .buttonStyle(JadePressableStyle(scale: 0.96))
        .onHover { isHovered = $0 }
        .animation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion), value: isHovered)
        .animation(JadeMotion.resolve(JadeMotion.interactive, reduceMotion: reduceMotion), value: selected)
        .jadeTooltip(showsTitle ? "" : title, icon: icon, placement: tooltipPlacement)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - Custom 3D Carved Jade-Pearl Slider

/// Sculpted slider with a carved recessed jade channel, glowing cabochon fill bar,
/// and a plump 3D mutton-fat white jade pearl thumb.
struct JadeSlider: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.jadeForceOpaqueFallback) private var forceOpaqueFallback
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @State private var isDragging = false
    @State private var isHovered = false
    @FocusState private var isTrackFocused: Bool

    let label: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double = 1
    let display: String
    var readoutWidth: CGFloat = 58
    var showsReadout: Bool = true

    private var normalized: CGFloat {
        let span = range.upperBound - range.lowerBound
        guard span > 0 else { return 0 }
        return CGFloat(min(1, max(0, (value - range.lowerBound) / span)))
    }

    var body: some View {
        let flat = forceOpaqueFallback || reduceTransparency || contrast == .increased
        let spec = accentMaterial.spec
        let trackFocused = isTrackFocused

        HStack(spacing: 11) {
            GeometryReader { proxy in
                let thumbDiameter: CGFloat = isDragging || isHovered ? 21 : 19.5
                let usableWidth = max(1, proxy.size.width - thumbDiameter)
                let thumbCenterX = thumbDiameter / 2 + normalized * usableWidth

                ZStack(alignment: .leading) {
                    // Carved recessed porcelain-jade channel
                    Capsule()
                        .fill(
                            (flat ? JadePalette.celadonMist : JadePalette.recessedWell.opacity(0.92))
                                .shadow(.inner(color: JadePalette.deep.opacity(flat ? 0 : 0.22), radius: 2, x: 0, y: 1.5))
                                .shadow(.inner(color: .white.opacity(flat ? 0 : 0.85), radius: 1, x: 0, y: -1))
                        )
                        .frame(height: 8)
                        .overlay {
                            Capsule().strokeBorder(JadePalette.deep.opacity(flat ? 0.35 : 0.14), lineWidth: 0.7)
                        }

                    // Rounded translucent jade fill bar
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [spec.crown, spec.body, spec.deepEdge],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                            .shadow(.inner(color: spec.rimLight.opacity(flat ? 0 : 0.65), radius: 1.2, x: 0, y: 1))
                        )
                        .frame(width: max(8, thumbCenterX), height: 8)
                        .shadow(color: spec.castShadow.opacity(flat ? 0 : 0.24), radius: 3, y: 1.5)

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
                        .onChanged { gesture in
                            isDragging = true
                            let clamped = min(max(0, gesture.location.x - thumbDiameter / 2), usableWidth)
                            let fraction = Double(clamped / usableWidth)
                            let raw = range.lowerBound + fraction * (range.upperBound - range.lowerBound)
                            let stepped = (raw / step).rounded() * step
                            value = min(range.upperBound, max(range.lowerBound, stepped))
                        }
                        .onEnded { _ in
                            isDragging = false
                        }
                )
            }
            .frame(height: 22)
            .onHover { isHovered = $0 }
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
        value = min(range.upperBound, max(range.lowerBound, value + delta))
    }
}

// MARK: - Custom 3D Jade Switch & Checkbox Toggle Styles

struct JadeSwitchToggleStyle: ToggleStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.jadeForceOpaqueFallback) private var forceOpaqueFallback

    func makeBody(configuration: Configuration) -> some View {
        let flat = forceOpaqueFallback || reduceTransparency || contrast == .increased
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
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: flat
                                    ? [JadePalette.celadonMist, JadePalette.pearl]
                                    : [JadePalette.recessedWell.opacity(0.95), JadePalette.milky.opacity(0.88)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                            .shadow(.inner(color: JadePalette.deep.opacity(flat ? 0 : 0.18), radius: 2.6, x: 0, y: 1.8))
                            .shadow(.inner(color: .white.opacity(flat ? 0 : 0.80), radius: 1.5, x: 0, y: -1.2))
                        )
                        .frame(width: 46, height: 26)
                        .overlay {
                            Capsule().strokeBorder(JadePalette.deep.opacity(flat ? 0.45 : 0.22), lineWidth: 0.9)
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
        .focusEffectDisabled()
        .accessibilityLabel { _ in configuration.label }
        .accessibilityValue(configuration.isOn ? "开启" : "关闭")
    }
}

struct JadeCheckboxToggleStyle: ToggleStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.jadeAccentMaterial) private var accentMaterial

    func makeBody(configuration: Configuration) -> some View {
        Button {
            withAnimation(JadeMotion.resolve(JadeMotion.interactive, reduceMotion: reduceMotion)) {
                configuration.isOn.toggle()
            }
        } label: {
            HStack(spacing: 8) {
                ZStack {
                    if configuration.isOn {
                        JadeGemSurface(shape: RoundedRectangle(cornerRadius: 6.5, style: .continuous))
                    } else {
                        RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                            .fill(
                                JadePalette.milky
                                    .shadow(.inner(color: JadePalette.deep.opacity(0.18), radius: 2, x: 0, y: 1.5))
                            )
                            .overlay {
                                RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                                    .strokeBorder(JadePalette.deep.opacity(0.32), lineWidth: 1)
                            }
                    }
                    JadeIcon(name: .check, size: 15, style: .engraved, monochromeColor: accentMaterial.spec.foreground, strokeScale: 1.15)
                        .scaleEffect(configuration.isOn ? 1 : (reduceMotion ? 1 : 0.58))
                        .opacity(configuration.isOn ? 1 : 0)
                }
                .frame(width: 22, height: 22)

                configuration.label
                    .foregroundStyle(JadePalette.ink)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .accessibilityAddTraits(configuration.isOn ? .isSelected : [])
    }
}

extension ToggleStyle where Self == JadeSwitchToggleStyle {
    static var jadeSwitch: JadeSwitchToggleStyle { JadeSwitchToggleStyle() }
}

extension ToggleStyle where Self == JadeCheckboxToggleStyle {
    static var jadeCheckbox: JadeCheckboxToggleStyle { JadeCheckboxToggleStyle() }
}

// MARK: - Sculpted 3D Mutton-Fat Jade Dropdown Menu

/// Plump mutton-fat white jade dropdown pill with native popover selection list.
struct JadeDropdown: View {
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false
    @State private var isPresented = false

    let label: String
    @Binding var value: String
    let options: [String]
    var height: CGFloat = 35
    var radius: CGFloat = 17.5
    var fontSize: CGFloat = 15
    var horizontalPadding: CGFloat = 12
    var fixedWidth: CGFloat? = nil
    var onSelect: (() -> Void)? = nil

    var body: some View {
        Button {
            isPresented.toggle()
        } label: {
            HStack(spacing: 6) {
                Text(value)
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
            .frame(maxWidth: fixedWidth == nil ? .infinity : nil)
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
        .buttonStyle(JadePressableStyle(scale: 0.98))
        .onHover { isHovered = $0 }
        .animation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion), value: isHovered)
        .accessibilityLabel(label)
        .accessibilityValue(value)
        .jadePopover(isPresented: $isPresented, edge: .bottom) {
            VStack(alignment: .leading, spacing: 3) {
                ForEach(options, id: \.self) { option in
                    let isSelected = option == value
                    Button {
                        value = option
                        onSelect?()
                        isPresented = false
                    } label: {
                        HStack(spacing: 8) {
                            JadeIcon(name: .check, size: 14, style: .engraved, monochromeColor: accentMaterial.softSelectionSpec.foreground)
                                .opacity(isSelected ? 1 : 0)
                                .frame(width: 16)
                            Text(option)
                                .font(.system(size: 14, weight: isSelected ? .semibold : .regular))
                                .foregroundStyle(isSelected ? accentMaterial.softSelectionSpec.foreground : JadePalette.ink)
                                .lineLimit(1)
                            Spacer(minLength: 8)
                        }
                        .padding(.horizontal, 8)
                        .frame(height: 32)
                        .background {
                            if isSelected {
                                JadeSelectionLozenge(radius: 9)
                            }
                        }
                        .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .focusEffectDisabled()
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(6)
            .frame(minWidth: max(124, fixedWidth ?? 136))
        }
    }
}

// MARK: - Unified Liquid Celadon Jade Text Input Primitives (P1)

/// Sculpted single-line text input with recessed celadon well, Jade focus ring, and optional clear button.
struct JadeTextField: View {
    let placeholder: String
    @Binding var text: String
    var prompt: String? = nil
    var icon: JadeIconName? = nil
    var monospaced: Bool = false
    var height: CGFloat = 34
    var radius: CGFloat = 10
    var clearLabel: String? = nil
    var onSubmit: (() -> Void)? = nil

    @FocusState private var isFocused: Bool

    var body: some View {
        let focused = isFocused
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)

        HStack(spacing: 6.5) {
            if let icon {
                JadeIcon(name: icon, size: 15, style: .duoJade, active: focused)
            }
            if let prompt {
                TextField(placeholder, text: $text, prompt: Text(verbatim: prompt))
                    .textFieldStyle(.plain)
                    .focusEffectDisabled()
                    .focused($isFocused)
                    .font(monospaced ? JadeTypography.code : JadeTypography.controlCompact)
                    .foregroundStyle(JadePalette.ink)
                    .onSubmit { onSubmit?() }
            } else {
                TextField(placeholder, text: $text)
                    .textFieldStyle(.plain)
                    .focusEffectDisabled()
                    .focused($isFocused)
                    .font(monospaced ? JadeTypography.code : JadeTypography.controlCompact)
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
                .focusEffectDisabled()
                .jadeTooltip(clearLabel, icon: .xmark)
                .accessibilityLabel(clearLabel)
            }
        }
        .padding(.horizontal, 10)
        .frame(minHeight: height)
        .jadeSurface(.inset, radius: radius, selected: focused)
        .jadeFocusRing(focused, in: shape, outset: 1.5)
    }
}

/// Sculpted multi-line text area with recessed celadon well and Jade focus ring.
struct JadeTextArea: View {
    @Binding var text: String
    var monospaced: Bool = false
    var minHeight: CGFloat = 140
    var radius: CGFloat = 12

    @FocusState private var isFocused: Bool

    var body: some View {
        let focused = isFocused
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)

        TextEditor(text: $text)
            .font(monospaced ? JadeTypography.code : JadeTypography.body)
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
