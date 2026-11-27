import SwiftUI

// MARK: - Carved 3D Jade Icon Medallion

/// Plump mutton-fat jade halo medallion hosting a lush 3-layer Liquid-Glass Jade animated icon (`JadeIcon`).
struct JadeGlyph: View {
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.jadeIconHovered) private var parentHovered
    @State private var localHovered = false

    private let icon: JadeIconName
    private let size: CGFloat
    private let materialOverride: JadeMaterial?
    private let useSemanticMaterial: Bool

    init(_ icon: JadeIconName, size: CGFloat = 34, material: JadeMaterial? = nil, useSemanticMaterial: Bool = true) {
        self.icon = icon
        self.size = size
        self.materialOverride = material
        self.useSemanticMaterial = useSemanticMaterial
    }

    init(_ legacySymbol: String, size: CGFloat = 34, tint: Color? = nil, material: JadeMaterial? = nil) {
        self.icon = JadeIconName.fromLegacySymbol(legacySymbol)
        self.size = size
        if let material {
            self.materialOverride = material
        } else if tint == JadePalette.linkBlue {
            self.materialOverride = .blueWater
        } else {
            self.materialOverride = nil
        }
        self.useSemanticMaterial = true
    }

    private var resolvedMaterial: JadeMaterial {
        if let materialOverride { return materialOverride }
        if useSemanticMaterial, let semantic = icon.semanticMaterial { return semantic }
        return accentMaterial
    }

    var body: some View {
        let stone = resolvedMaterial
        let isHovered = localHovered || parentHovered
        let shape = RoundedRectangle(cornerRadius: size * 0.30, style: .continuous)

        JadeIcon(
            name: icon,
            size: size * 0.84,
            style: .relief,
            material: stone,
            active: isHovered
        )
        .frame(width: size, height: size)
        .background {
            ZStack {
                JadeStoneSurface(shape: shape, material: .muttonFatWhite, hovered: isHovered, elevation: 0.56)
                shape
                    .fill(stone.softSelectionSpec.crown.opacity(isHovered ? 0.38 : 0.22))
                    .padding(1)
            }
        }
        .onHover { localHovered = $0 }
        .accessibilityHidden(true)
    }
}

// MARK: - 3D Cabochon Jade Selection Check Badge

/// Plump cabochon jade check orb with crisp outer white jade rim when selected,
/// or softly carved concave porcelain dimple when unselected.
struct JadeCheckBadge: View {
    enum UnselectedShape {
        case circle
        case roundedSquare
    }

    @Environment(\.jadeAccentMaterial) private var accentMaterial

    let selected: Bool
    var size: CGFloat = 22
    var unselectedShape: UnselectedShape = .circle

    var body: some View {
        Group {
            if selected {
                ZStack {
                    JadeGemSurface(shape: Circle())
                    Circle()
                        .strokeBorder(.white.opacity(0.92), lineWidth: 1.45)
                    JadeIcon(
                        name: .check,
                        size: size * 0.56,
                        style: .engraved,
                        monochromeColor: accentMaterial.spec.foreground,
                        strokeScale: 1.15
                    )
                }
                .frame(width: size, height: size)
            } else {
                switch unselectedShape {
                case .circle:
                    Circle()
                        .fill(
                            JadePalette.milky.opacity(0.90)
                                .shadow(.inner(color: JadePalette.deep.opacity(0.18), radius: 2, x: 0, y: 1.5))
                        )
                        .overlay {
                            Circle().strokeBorder(JadePalette.deep.opacity(0.32), lineWidth: 1.1)
                        }
                        .frame(width: size * 0.86, height: size * 0.86)
                        .shadow(color: .black.opacity(0.08), radius: 2, y: 1)

                case .roundedSquare:
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(
                            JadePalette.milky.opacity(0.92)
                                .shadow(.inner(color: JadePalette.deep.opacity(0.18), radius: 2, x: 0, y: 1.5))
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(JadePalette.deep.opacity(0.36), lineWidth: 1.1)
                        }
                        .frame(width: size * 0.84, height: size * 0.84)
                        .shadow(color: .black.opacity(0.08), radius: 2, y: 1)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Section Heading with Sculpted Jade Pillar

/// Signature 3D cabochon jade vertical pillar + crisp heading + optional subtitle & hairline rule.
struct JadeSectionHeader: View {
    @Environment(\.jadeAccentMaterial) private var accentMaterial

    let title: String
    var subtitle: String? = nil
    var showsRule = false

    init(_ title: String, subtitle: String? = nil, showsRule: Bool = false) {
        self.title = title
        self.subtitle = subtitle
        self.showsRule = showsRule
    }

    var body: some View {
        let spec = accentMaterial.spec
        HStack(spacing: 8) {
            Capsule()
                .fill(
                    LinearGradient(
                        colors: [spec.crown, spec.body, spec.deepEdge],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: 5, height: 18.5)
                .shadow(color: spec.castShadow.opacity(0.34), radius: 2.5, y: 1)
                .accessibilityHidden(true)

            Text(title)
                .font(JadeTypography.sectionHeader)
                .foregroundStyle(JadePalette.ink)
                .fixedSize()

            if let subtitle {
                Text(subtitle)
                    .font(JadeTypography.caption)
                    .foregroundStyle(JadePalette.muted)
                    .lineLimit(1)
            }

            if showsRule {
                Rectangle()
                    .fill(
                        LinearGradient(
                            colors: [JadePalette.divider.opacity(0.16), JadePalette.divider.opacity(0.03)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(height: 1)
            }
        }
        .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - Selectable Row (Sidebar / Category / Tool Rail)

/// Reusable row with tactile hover and plump 3D translucent jade selection lozenge.
struct JadeSelectableRow<Leading: View, Trailing: View>: View {
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @State private var isHovered = false

    let title: String
    let selected: Bool
    var height: CGFloat = 34
    var radius: CGFloat = 11
    var fontSize: CGFloat = 13
    var horizontalPadding: CGFloat = 10
    var spacing: CGFloat = 9
    var raised = false
    let action: () -> Void
    let leading: Leading
    let trailing: Trailing

    init(
        _ title: String,
        selected: Bool,
        height: CGFloat = 34,
        radius: CGFloat = 11,
        fontSize: CGFloat = 13,
        horizontalPadding: CGFloat = 10,
        spacing: CGFloat = 9,
        raised: Bool = false,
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
        self.raised = raised
        self.action = action
        self.leading = leading()
        self.trailing = trailing()
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: spacing) {
                leading
                Text(title)
                    .font(.system(size: fontSize, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? accentMaterial.softSelectionSpec.foreground : JadePalette.ink)
                    .lineLimit(1)
                Spacer(minLength: 2)
                trailing
            }
            .padding(.horizontal, horizontalPadding)
            .frame(height: height)
            .background {
                if selected {
                    JadeSelectionLozenge(radius: radius, hovered: isHovered)
                } else if raised {
                    JadeStoneSurface(
                        shape: RoundedRectangle(cornerRadius: radius, style: .continuous),
                        material: .muttonFatWhite,
                        hovered: isHovered,
                        elevation: 0.65
                    )
                } else if isHovered {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .fill(.white.opacity(0.48))
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .environment(\.jadeIconHovered, isHovered)
        }
        .buttonStyle(JadePressableStyle(scale: 0.985))
        .onHover { isHovered = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - Floating Liquid Glass Action Bar

/// Floating macOS 26 Liquid Glass container bar with rounded jade bevel.
struct JadeFloatingBar<Content: View>: View {
    let radius: CGFloat
    let height: CGFloat?
    let horizontalPadding: CGFloat
    private let content: Content

    init(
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

    var body: some View {
        GlassEffectContainer(spacing: 12) {
            content
                .padding(.horizontal, horizontalPadding)
                .frame(maxWidth: .infinity)
                .frame(height: height)
                .nativeJadeGlass(
                    in: RoundedRectangle(cornerRadius: radius, style: .continuous),
                    tint: .white.opacity(0.46)
                )
        }
    }
}

// MARK: - Detail Metadata Row, Sculpted Jade Tags & Status Pill

struct JadeDetailRow: View {
    let title: String
    let value: String
    var icon: String? = nil

    var body: some View {
        HStack(spacing: 8) {
            if let icon {
                JadeIcon(
                    name: JadeIconName.fromLegacySymbol(icon),
                    size: 20,
                    style: .duoJade
                )
                .frame(width: 22)
            }
            Text(title)
                .foregroundStyle(JadePalette.muted)
            Spacer(minLength: 4)
            Text(value)
                .foregroundStyle(JadePalette.ink)
                .monospacedDigit()
                .lineLimit(1)
        }
        .font(JadeTypography.label)
        .frame(height: 35)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(JadePalette.divider.opacity(0.10))
                .frame(height: 0.6)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Plump miniature ice-jade pebble tag pill.
struct JadeTagPill: View {
    @Environment(\.jadeAccentMaterial) private var accentMaterial

    let title: String
    var material: JadeMaterial? = nil

    var body: some View {
        let spec = (material ?? accentMaterial).softSelectionSpec
        Text(title)
            .font(JadeTypography.micro)
            .foregroundStyle(spec.foreground)
            .padding(.horizontal, 9.5)
            .padding(.vertical, 4)
            .background {
                JadeStoneSurface(shape: Capsule(), spec: spec, elevation: 0.50)
            }
    }
}

struct JadeStatusPill: View {
    @Environment(\.jadeAccentMaterial) private var accentMaterial

    let text: String
    var active = true

    var body: some View {
        HStack(spacing: 6.5) {
            if active {
                JadeGemSurface(shape: Circle())
                    .frame(width: 9, height: 9)
            } else {
                Circle()
                    .fill(JadePalette.muted)
                    .frame(width: 8, height: 8)
            }
            Text(text)
                .font(JadeTypography.micro.monospacedDigit())
                .foregroundStyle(JadePalette.secondaryInk)
                .lineLimit(1)
        }
        .padding(.horizontal, 11)
        .frame(height: 30)
        .background {
            JadeStoneSurface(shape: Capsule(), material: .muttonFatWhite, elevation: 0.55)
        }
    }
}

// MARK: - 3D Cabochon Jade Material Swatch

/// Sculpted spherical cabochon jade orb representing each real jade variety
/// (帝王绿翡翠 / 晴水蓝玉 / 黄沁蜜玉 / 芙蓉粉玉 / 春彩紫玉).
struct JadeColorSwatch: View {
    let material: JadeMaterial
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            JadeStoneSurface(
                shape: Circle(),
                material: material,
                hovered: selected,
                elevation: selected ? 1.15 : 0.85
            )
            .frame(width: 30, height: 30)
            .padding(3.5)
            .overlay {
                Circle()
                    .strokeBorder(selected ? material.spec.body : .clear, lineWidth: 1.9)
            }
        }
        .buttonStyle(JadePressableStyle(scale: 0.90))
        .help(material.displayName)
        .accessibilityLabel(material.displayName)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - Sculpted 3D Jade Folder & Material-Mapped File Badges

/// Animated translucent Liquid-Glass celadon jade folio folder (`青玉书匣`) that opens smoothly on hover.
struct JadeFolderGlyph: View {
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.jadeIconHovered) private var parentHovered
    @State private var localHovered = false

    var width: CGFloat = 48
    var height: CGFloat = 39

    var body: some View {
        JadeIcon(
            name: .files,
            size: max(width, height) * 1.05,
            style: .relief,
            material: accentMaterial,
            active: localHovered || parentHovered
        )
        .frame(width: width, height: height)
        .onHover { localHovered = $0 }
        .accessibilityHidden(true)
    }
}

/// Sculpted 3D jade file badge mapped to authentic jade stone varieties
/// (PDF -> 朱砂红玉, W -> 晴水蓝玉, Ai -> 玄墨玉, etc.).
struct JadeFileBadge: View {
    let symbol: String
    let code: String
    let material: JadeMaterial
    var size: CGFloat = 44

    init(symbol: String, code: String, material: JadeMaterial, size: CGFloat = 44) {
        self.symbol = symbol
        self.code = code
        self.material = material
        self.size = size
    }

    init(symbol: String, code: String, color: Color, size: CGFloat = 44) {
        self.symbol = symbol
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

    var body: some View {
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
struct JadeArchiveBadge: View {
    var width: CGFloat = 54
    var height: CGFloat = 58

    var body: some View {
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
