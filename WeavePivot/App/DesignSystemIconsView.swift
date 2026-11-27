import AppKit
import SwiftUI

struct DesignSystemIconsView: View {
    let text: (String) -> String
    @State private var style: JadeIconStyle = .relief
    @State private var query = ""
    @State private var filter = ""

    private let columns = [GridItem(.adaptive(minimum: 100), spacing: 8, alignment: .top)]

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
                    noResultsMessage: empty ? text("designSystem.iconSearch.empty") : nil
                ) {
                    filter = $0.trimmingCharacters(in: .whitespacesAndNewlines)
                }
                .accessibilityIdentifier("designSystem.iconSearch")

                if !jade.isEmpty {
                    Picker(text("designSystem.iconStyle"), selection: $style) {
                        ForEach(JadeIconStyle.allCases, id: \.self) { style in
                            Text(text("designSystem.iconStyle.\(style.rawValue)")).tag(style)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                    .frame(minHeight: 30)
                    .accessibilityIdentifier("designSystem.iconStyle")
                }
            }

            ForEach(JadeIconName.Category.allCases) { category in
                gallerySection(category.titleKey, items: jade.filter { $0.category == category }) { icon in
                    let key = "designSystem.icon.\(icon.rawValue)"
                    specimen(title: text(key), identifier: key) {
                        JadeIcon(
                            name: icon, size: 42, style: style, useSemanticMaterial: true,
                            monochromeColor: style == .engraved ? JadePalette.deep : nil
                        )
                    }
                    .jadeHoverTrigger()
                    .help(icon.rawValue)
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
                .help(icon.assetName)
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
                .help(asset.rawValue)
            }

            gallerySection("designSystem.badges", items: badges) { badge in
                specimen(title: text(badge.titleKey), identifier: badge.titleKey) {
                    badge.graphic
                }
                .help(badge.searchIdentifier)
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
            JadeSectionHeader(text(titleKey), showsRule: true)
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(items, id: \.self, content: item)
            }
        }
    }

    private func specimen(
        title: String, identifier: String, @ViewBuilder graphic: () -> some View
    ) -> some View {
        VStack(spacing: 5) {
            graphic()
                .frame(maxWidth: .infinity)
                .frame(height: 48)
                .accessibilityHidden(true)
            Text(title)
                .font(JadeTypography.caption)
                .foregroundStyle(JadePalette.secondaryInk)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 3)
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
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
        VStack(alignment: .leading, spacing: 16) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 129), spacing: 9)], spacing: 9) {
                ForEach(JadeMaterial.allCases) { stone in
                    let title = text("jade.material.\(stone.rawValue)")
                    let isSelected = material == stone
                    Button {
                        selected = stone
                    } label: {
                        HStack(spacing: 8) {
                            JadeStoneSurface(shape: Circle(), material: stone)
                                .frame(width: 28, height: 28)
                            Text(title)
                                .font(JadeTypography.captionMedium)
                                .fixedSize(horizontal: false, vertical: true)
                                .multilineTextAlignment(.leading)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                        .background(isSelected ? JadePalette.selectedCardTop : JadePalette.milky,
                                    in: .rect(cornerRadius: 9))
                        .overlay {
                            RoundedRectangle(cornerRadius: 9)
                                .strokeBorder(isSelected ? JadePalette.deep : JadePalette.divider.opacity(0.20),
                                              lineWidth: isSelected ? 1.5 : 1)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(title)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                    .accessibilityIdentifier("designSystem.material.\(stone.rawValue)")
                }
            }

            JadeSectionHeader(text("jade.material.\(material.rawValue)"), showsRule: true)
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 9) {
                GridRow {
                    Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                    Text(text("designSystem.optics.base"))
                    Text(text("designSystem.optics.soft"))
                }
                .font(JadeTypography.captionMedium)
                .foregroundStyle(JadePalette.secondaryInk)

                opticalColor("crown", \.crown)
                opticalColor("body", \.body)
                opticalColor("deepEdge", \.deepEdge)
                opticalColor("caustic", \.caustic)
                opticalColor("rimLight", \.rimLight)
                opticalColor("castShadow", \.castShadow)
                opticalColor("foreground", \.foreground)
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
    }

    private func opticalRow<Content: View>(
        _ field: String, @ViewBuilder value: (JadeMaterial.OpticalSpec) -> Content
    ) -> some View {
        GridRow {
            Text(text("designSystem.optics.\(field)"))
                .foregroundStyle(JadePalette.secondaryInk)
            value(material.spec)
            value(material.softSelectionSpec)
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
