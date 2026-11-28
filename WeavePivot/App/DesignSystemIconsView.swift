import AppKit
import SwiftUI

struct DesignSystemIconsView: View {
    let text: (String) -> String
    @State private var styleIndex = 0
    @State private var query = ""
    @State private var filter = ""

    private let columns = [GridItem(.adaptive(minimum: 94), spacing: 8, alignment: .top)]

    private var style: JadeIconStyle { JadeIconStyle.allCases[styleIndex] }

    var body: some View {
        let jade = JadeIconName.allCases.filter { matches("designSystem.icon.\($0.rawValue)", id: $0.rawValue) }
        let features = WeaveFeatureIcon.allCases.filter { matches("designSystem.feature.\($0.rawValue)", id: $0.assetName) }
        let brands = DesignSystemBrandAsset.allCases.filter { matches("designSystem.brand.\($0.rawValue)", id: $0.rawValue) }
        let badges = DesignSystemBadge.allCases.filter { matches($0.titleKey, id: $0.searchIdentifier) }
        let empty = jade.isEmpty && features.isEmpty && brands.isEmpty && badges.isEmpty

        LazyVStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top, spacing: 12) {
                WeaveSearchField(
                    query: $query,
                    placeholder: text("designSystem.iconSearch"),
                    clearAccessibilityLabel: text("component.search.clear"),
                    noResultsMessage: empty ? text("designSystem.iconSearch.empty") : nil,
                    presentation: .jade
                ) {
                    filter = $0.trimmingCharacters(in: .whitespacesAndNewlines)
                }
                .accessibilityIdentifier("designSystem.iconSearch")

                if !jade.isEmpty {
                    JadeSegmentedControl(
                        titles: JadeIconStyle.allCases.map { text("designSystem.iconStyle.\($0.rawValue)") },
                        selection: $styleIndex,
                        style: .celadon,
                        height: 31,
                        fontSize: 14
                    )
                    .frame(maxWidth: 276)
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel(text("designSystem.iconStyle"))
                    .accessibilityIdentifier("designSystem.iconStyle")
                }
            }

            ForEach(JadeIconName.Category.allCases) { category in
                gallerySection(category.titleKey, items: jade.filter { $0.category == category }) { icon in
                    let key = "designSystem.icon.\(icon.rawValue)"
                    specimen(title: text(key), identifier: key) {
                        if style == .relief {
                            JadeGlyph(icon, size: 48)
                        } else {
                            JadeIcon(name: icon, size: 40, style: style, useSemanticMaterial: true,
                                     monochromeColor: style == .engraved ? JadePalette.deep : nil)
                        }
                    }
                    .jadeHoverTrigger()
                    .jadeTooltip(text(key), detail: "\(icon.rawValue) · \(icon.artifactMotif)", icon: icon)
                }
            }

            gallerySection("designSystem.featureIcons", items: features) { icon in
                let key = "designSystem.feature.\(icon.rawValue)"
                specimen(title: text(key), identifier: key) {
                    WeaveIcons.feature(icon)
                        .resizable()
                        .scaledToFit()
                        .foregroundStyle(JadePalette.deep)
                        .frame(width: 30, height: 30)
                }
                .jadeTooltip(text(key), detail: icon.assetName)
            }

            gallerySection("designSystem.brandAssets", items: brands) { asset in
                let key = "designSystem.brand.\(asset.rawValue)"
                specimen(title: text(key), identifier: key) {
                    asset.image
                        .resizable()
                        .scaledToFit()
                        .foregroundStyle(JadePalette.ink)
                        .frame(maxWidth: 92, maxHeight: 40)
                }
                .jadeTooltip(text(key), detail: asset.rawValue)
            }

            gallerySection("designSystem.badges", items: badges) { badge in
                specimen(title: text(badge.titleKey), identifier: badge.titleKey) {
                    badge.graphic
                }
                .jadeTooltip(text(badge.titleKey), detail: badge.searchIdentifier)
            }
        }
    }

    private func matches(_ key: String, id: String) -> Bool {
        filter.isEmpty || id.localizedStandardContains(filter) || key.localizedStandardContains(filter)
            || text(key).localizedStandardContains(filter)
    }

    @ViewBuilder private func gallerySection<Item: Hashable>(
        _ titleKey: String, items: [Item], @ViewBuilder item: @escaping (Item) -> some View
    ) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    JadeSectionHeader(text(titleKey), showsRule: true)
                    JadeBadge(count: items.count, compact: true)
                }
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(items, id: \.self, content: item)
                }
            }
            .padding(16)
            .jadeSurface(.card, radius: 18)
        }
    }

    private func specimen(
        title: String, identifier: String, @ViewBuilder graphic: () -> some View
    ) -> some View {
        IconSpecimenTile(title: title, identifier: identifier, graphic: graphic())
    }
}

private struct IconSpecimenTile<Graphic: View>: View {
    let title: String
    let identifier: String
    let graphic: Graphic
    @State private var isHovered = false

    var body: some View {
        VStack(spacing: 6) {
            graphic
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .accessibilityHidden(true)
            Text(title)
                .font(JadeTypography.caption)
                .foregroundStyle(isHovered ? JadePalette.ink : JadePalette.secondaryInk)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity)
        .background {
            if isHovered {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(JadePalette.celadonMist.opacity(0.68))
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onHover { isHovered = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityAddTraits(.isImage)
        .accessibilityIdentifier(identifier)
    }
}

private extension JadeIconName.Category {
    var titleKey: String {
        switch self {
        case .modules: "designSystem.icons.modules"
        case .actions: "designSystem.icons.actions"
        case .content: "designSystem.icons.content"
        case .tools: "designSystem.icons.tools"
        case .settings: "designSystem.icons.settings"
        case .editor: "designSystem.icons.editor"
        }
    }
}

private enum DesignSystemBadge: String, CaseIterable {
    case file, archive, check, seal

    var titleKey: String { "designSystem.badge.\(rawValue)" }

    var searchIdentifier: String {
        switch self {
        case .file: "JadeFileBadge · PDF"
        case .archive: "JadeArchiveBadge · ZIP"
        case .check: "JadeCheckBadge"
        case .seal: "CinnabarSealBadge"
        }
    }

    @MainActor @ViewBuilder var graphic: some View {
        switch self {
        case .file: JadeFileBadge(symbol: "doc.fill", code: "PDF", material: .cinnabarRed, size: 40)
        case .archive: JadeArchiveBadge(width: 38, height: 40)
        case .check: JadeCheckBadge(selected: true, size: 31)
        case .seal: CinnabarSealBadge(size: 34)
        }
    }
}

enum DesignSystemBrandAsset: String, CaseIterable {
    case appIcon = "AppIcon"
    case menuIcon = "icon-weavepivot-menu-bar-template"
    case jadeMark = "brand-jade-mark"
    case primaryMark = "brand-weavepivot-mark-primary"
    case seal = "brand-weavepivot-seal-vermilion"
    case chineseWordmark = "brand-weavepivot-wordmark-zh"
    case englishWordmark = "brand-weavepivot-wordmark-en"

    @MainActor var image: Image {
        switch self {
        case .appIcon: Image(nsImage: NSApplication.shared.applicationIconImage)
        case .menuIcon: Image(rawValue).renderingMode(.template)
        default: Image(rawValue).renderingMode(.original)
        }
    }
}

struct DesignSystemMaterialsView: View {
    let text: (String) -> String
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.self) private var environment
    @State private var selected: JadeMaterial?

    private var material: JadeMaterial { selected ?? accentMaterial }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 14) {
                stonePicker(columns: [GridItem(.flexible())])
                    .frame(width: 194)
                inspector.frame(minWidth: 390)
            }
            VStack(alignment: .leading, spacing: 14) {
                stonePicker(columns: [GridItem(.adaptive(minimum: 154), spacing: 6)])
                inspector
            }
        }
    }

    private func stonePicker(columns: [GridItem]) -> some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 4) {
            ForEach(JadeMaterial.allCases) { stone in
                let title = text("jade.material.\(stone.rawValue)")
                JadeSelectableRow(
                    title, selected: material == stone,
                    height: 46, radius: 12, fontSize: 14.5, horizontalPadding: 8,
                    spacing: 8, titleLineLimit: 2
                ) {
                    selected = stone
                } leading: {
                    JadeStoneSurface(shape: Circle(), material: stone)
                        .frame(width: 28, height: 28)
                        .accessibilityHidden(true)
                }
                .environment(\.jadeAccentMaterial, stone)
                .accessibilityLabel(title)
                .accessibilityIdentifier("designSystem.material.\(stone.rawValue)")
            }
        }
        .padding(9)
        .jadeSurface(.card, radius: 16)
    }

    private var inspector: some View {
        VStack(alignment: .leading, spacing: 14) {
            JadeSectionHeader(text("jade.material.\(material.rawValue)"), showsRule: true)

            HStack(spacing: 14) {
                JadeStoneSurface(shape: Circle(), material: material, elevation: 1.05)
                    .frame(width: 44, height: 44)
                    .accessibilityHidden(true)
                JadeGlyph(.sketchGem, size: 44, material: material)
                    .accessibilityHidden(true)
                JadePill(
                    text("designSystem.optics.base"),
                    emphasis: .prominent,
                    material: material,
                    height: 32,
                    horizontalPadding: 13
                )
                .allowsHitTesting(false)
                JadeTagPill(
                    title: text("designSystem.optics.soft"),
                    icon: .sketchGem,
                    material: material,
                    emphasis: .soft
                )
                Spacer(minLength: 0)
            }
            .padding(12)
            .jadeSurface(.inset, radius: 14)

            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
                GridRow {
                    Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                    JadeTagPill(title: text("designSystem.optics.base"), material: material, emphasis: .prominent)
                    JadeTagPill(title: text("designSystem.optics.soft"), material: material, emphasis: .soft)
                }

                opticalColor("crown", \.crown)
                opticalColor("body", \.body)
                opticalColor("deepEdge", \.deepEdge)
                opticalColor("caustic", \.caustic)
                opticalColor("rimLight", \.rimLight)
                opticalColor("castShadow", \.castShadow)
                opticalColor("foreground", \.foreground)

                JadeDivider().gridCellUnsizedAxes(.horizontal)

                opticalRow("luster") { spec in
                    Text(spec.luster, format: .percent.precision(.fractionLength(0)))
                        .monospacedDigit()
                }
                opticalRow("isLight") { spec in
                    Text(text(spec.isLight ? "designSystem.optics.light" : "designSystem.optics.dark"))
                }
            }
            .font(JadeTypography.caption)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .jadeSurface(.card, radius: 16)
    }

    private func opticalRow<Content: View>(
        _ field: String, @ViewBuilder value: (JadeMaterial.OpticalSpec) -> Content
    ) -> some View {
        GridRow {
            Text(text("designSystem.optics.\(field)"))
                .foregroundStyle(JadePalette.secondaryInk)
                .frame(maxWidth: .infinity, alignment: .leading)
            value(material.spec)
                .frame(maxWidth: .infinity, alignment: .leading)
            value(material.softSelectionSpec)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("designSystem.optics.\(field)")
    }

    private func opticalColor(
        _ field: String, _ color: KeyPath<JadeMaterial.OpticalSpec, Color>
    ) -> some View {
        opticalRow(field) { spec in
            let swatch = spec[keyPath: color]
            HStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 4)
                    .fill(swatch)
                    .overlay {
                        RoundedRectangle(cornerRadius: 4)
                            .strokeBorder(JadePalette.muted.opacity(0.45), lineWidth: 0.75)
                    }
                    .frame(width: 18, height: 18)
                    .accessibilityHidden(true)
                Text(verbatim: swatch.designSystemHex(in: environment))
                    .font(JadeTypography.micro.monospaced())
                    .textSelection(.enabled)
            }
        }
    }
}

extension Color {
    func designSystemHex(in environment: EnvironmentValues) -> String {
        let resolved = resolve(in: environment)
        func byte(_ component: Float) -> Int {
            Int((min(1, max(0, component)) * 255).rounded())
        }
        let rgb = String(format: "#%02X%02X%02X", byte(resolved.red), byte(resolved.green), byte(resolved.blue))
        return resolved.opacity < 1 ? rgb + String(format: "%02X", byte(resolved.opacity)) : rgb
    }
}
