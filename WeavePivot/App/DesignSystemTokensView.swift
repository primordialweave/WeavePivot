#if DEBUG || WEAVE_DEV_UI
import SwiftUI
import WeavePluginKit
import WeaveDesignSystem

/// The Jade namespace exposes named constants to its callers. These lists reference the same
/// values and retain meaningful identifiers for a palette that includes aliases such as jade.
enum DesignSystemTokenCatalog {
    static let palette: [(name: String, value: Color)] = [
        ("ink", JadePalette.ink), ("secondaryInk", JadePalette.secondaryInk), ("muted", JadePalette.muted),
        ("gemTop", JadePalette.gemTop), ("gemMid", JadePalette.gemMid), ("gemBottom", JadePalette.gemBottom),
        ("gemInnerGlow", JadePalette.gemInnerGlow), ("gemShadow", JadePalette.gemShadow),
        ("jade", JadePalette.jade), ("deep", JadePalette.deep), ("highlight", JadePalette.highlight),
        ("selectionTop", JadePalette.selectionTop), ("selectionBottom", JadePalette.selectionBottom),
        ("selectionStroke", JadePalette.selectionStroke), ("selectedCardTop", JadePalette.selectedCardTop),
        ("selectedCardBottom", JadePalette.selectedCardBottom), ("milky", JadePalette.milky),
        ("pearl", JadePalette.pearl), ("celadonMist", JadePalette.celadonMist),
        ("recessedWell", JadePalette.recessedWell), ("divider", JadePalette.divider),
        ("starGold", JadePalette.starGold), ("linkBlue", JadePalette.linkBlue),
        ("zipTop", JadePalette.zipTop), ("zipBottom", JadePalette.zipBottom), ("pdfRed", JadePalette.pdfRed)
    ]

    static let typography: [(name: String, value: Font)] = [
        ("brandTitle", JadeTypography.brandTitle), ("brandSubtitle", JadeTypography.brandSubtitle),
        ("panelTitle", JadeTypography.panelTitle), ("sectionHeader", JadeTypography.sectionHeader),
        ("navItem", JadeTypography.navItem), ("navItemSelected", JadeTypography.navItemSelected),
        ("cardTitle", JadeTypography.cardTitle), ("cardTitleProminent", JadeTypography.cardTitleProminent),
        ("body", JadeTypography.body), ("label", JadeTypography.label),
        ("control", JadeTypography.control), ("controlCompact", JadeTypography.controlCompact),
        ("caption", JadeTypography.caption), ("captionMedium", JadeTypography.captionMedium),
        ("micro", JadeTypography.micro), ("code", JadeTypography.code)
    ]

    static let layoutPoints: [(name: String, value: CGFloat)] = [
        ("windowDefaultWidth", JadeLayout.windowDefaultWidth), ("windowDefaultHeight", JadeLayout.windowDefaultHeight),
        ("windowMinWidth", JadeLayout.windowMinWidth), ("windowMinHeight", JadeLayout.windowMinHeight),
        ("sidebarWidth", JadeLayout.sidebarWidth), ("windowInset", JadeLayout.windowInset),
        ("columnSpacing", JadeLayout.columnSpacing)
    ]

    static let layoutRatios: [(name: String, value: CGFloat)] = [
        ("leadingColumnRatio", JadeLayout.leadingColumnRatio), ("trailingColumnRatio", JadeLayout.trailingColumnRatio)
    ]
}

struct DesignSystemTokensView: View {
    let text: (String) -> String

    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.fontResolutionContext) private var fontContext
    @Environment(\.jadeLanguage) private var language
    @State private var appearance: WeaveAppearance = .light
    @State private var previewsIncreasedContrast = false
    @State private var query = ""
    @State private var filter = ""
    @State private var catalogCache = TokenCatalogCache()

    private struct CatalogCacheKey: Equatable {
        let appearance: WeaveAppearance
        let highContrast: Bool
        let reduceTransparency: Bool
        let language: ShellLanguage
    }

    @MainActor
    private final class TokenCatalogCache {
        var key: CatalogCacheKey?
        var groups: [TokenGroup] = []
    }

    private struct Entry: Identifiable {
        enum Sample {
            case swatch(Color, border: Color?, backdrop: Color)
            case typography(Font)
            case gap(Double)
            case radius(Double)
            case capsule
            case surface(JadeSurfaceTier)
            case metric
        }

        let id: String
        let name: String
        let value: String
        let sample: Sample

        init(_ id: String, name: String? = nil, value: String, sample: Sample = .metric) {
            self.id = id
            self.name = name ?? id
            self.value = value
            self.sample = sample
        }
    }

    private struct TokenGroup: Identifiable {
        let id: String
        let entries: [Entry]
        let minimumWidth: CGFloat

        init(_ id: String, _ entries: [Entry], width: CGFloat) {
            self.id = id
            self.entries = entries
            self.minimumWidth = width
        }
    }

    var body: some View {
        let groups = matchingGroups
        VStack(alignment: .leading, spacing: WeaveSpacing.lg.rawValue) {
            WeaveSearchField(
                query: $query,
                placeholder: text("design.tokens.search"),
                clearAccessibilityLabel: text("component.search.clear"),
                noResultsMessage: groups.isEmpty ? text("design.tokens.search.empty") : nil,
                presentation: .jade
            ) { filter = $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .accessibilityIdentifier("designSystem.tokenSearch")

            ForEach(groups) { group in
                section(group)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("designSystem.tokens")
    }

    private var cachedGroups: [TokenGroup] {
        let key = CatalogCacheKey(
            appearance: appearance,
            highContrast: contrast == .increased || previewsIncreasedContrast,
            reduceTransparency: reduceTransparency,
            language: language
        )
        if catalogCache.key == key {
            return catalogCache.groups
        }
        let built = buildGroups()
        catalogCache.key = key
        catalogCache.groups = built
        return built
    }

    private var matchingGroups: [TokenGroup] {
        let baseGroups = cachedGroups
        guard !filter.isEmpty else { return baseGroups }
        return baseGroups.compactMap { group in
            if text("design.tokens.\(group.id)").localizedStandardContains(filter) { return group }
            let entries = group.entries.filter { entry in
                entry.id.localizedStandardContains(filter) || entry.value.localizedStandardContains(filter)
            }
            return entries.isEmpty ? nil : TokenGroup(group.id, entries, width: group.minimumWidth)
        }
    }

    private func buildGroups() -> [TokenGroup] {
        let palette = DesignSystemTokenCatalog.palette.map { name, color in
            Entry("JadePalette.\(name)", name: name, value: color.designSystemHex(in: EnvironmentValues()),
                  sample: .swatch(color, border: nil, backdrop: .clear))
        }
        let semanticType = WeaveTypography.allCases.map { token in
            typeEntry(token.rawValue, font: token.font, lineHeight: token.metrics.lineHeight)
        }
        let jadeType = DesignSystemTokenCatalog.typography.map { name, font in
            typeEntry("JadeTypography.\(name)", name: name, font: font)
        }
        let spacing = WeaveSpacing.allCases.map { token in
            Entry("spacing.\(token)", value: "\(token.rawValue.formatted()) pt", sample: .gap(token.rawValue))
        }
        let radii = WeaveRadius.allCases.map { token in
            Entry("radius.\(token)", value: "\(token.value.formatted()) pt", sample: .radius(token.value))
        } + [Entry("radius.pill", value: text("design.tokens.capsule"), sample: .capsule)]
        let layout = DesignSystemTokenCatalog.layoutPoints.map { name, value in
            Entry("JadeLayout.\(name)", name: name, value: "\(value.formatted()) pt")
        } + DesignSystemTokenCatalog.layoutRatios.map { name, value in
            Entry("JadeLayout.\(name)", name: name, value: Double(value).formatted(.percent.precision(.fractionLength(1))))
        }
        let motion = WeaveMotion.allCases.map { token in
            motionEntry(token.rawValue, duration: token.milliseconds, reduced: token.reducedMotionMilliseconds, curve: token.curve)
        } + JadeMotion.Preset.allCases.map { preset in
            motionEntry("JadeMotion.\(preset.rawValue)", name: preset.rawValue, duration: preset.milliseconds,
                        reduced: 0, curve: .spring(bounce: preset.bounce))
        }
        let surfaces = JadeSurfaceTier.allCases.map { tier in
            Entry("JadeSurfaceTier.\(tier.rawValue)", name: tier.rawValue, value: "", sample: .surface(tier))
        }
        return [
            TokenGroup("colors", WeaveColorToken.allCases.map(semanticColor), width: 150),
            TokenGroup("jadePalette", palette, width: 150),
            TokenGroup("type", semanticType, width: 188),
            TokenGroup("jadeType", jadeType, width: 188),
            TokenGroup("spacing", spacing, width: 150),
            TokenGroup("radii", radii, width: 150),
            TokenGroup("layout", layout, width: 150),
            TokenGroup("motion", motion, width: 188),
            TokenGroup("surfaces", surfaces, width: 150)
        ]
    }

    private func semanticColor(_ token: WeaveColorToken) -> Entry {
        let contrast: WeaveContrast = self.contrast == .increased || previewsIncreasedContrast ? .increased : .standard
        let fallback = WeaveColorToken.glassSurfaceFallback(reduceTransparency: reduceTransparency, contrast: contrast)
        let fill = token == .jadeGlassTint ? fallback.fill : token
        let rgba = fill.value(appearance, contrast: contrast)
        let focusRing = token.increasedContrastRule == .systemFocusIndicator && contrast == .increased
        let hex = String(format: "#%06X", rgba.hex)
        let value = focusRing ? text("design.tokens.systemFocus")
            : (rgba.alpha == 1 ? hex : "\(hex) · \(rgba.alpha.formatted(.percent))")
        let border = token == .jadeGlassTint ? fallback.border?.value(appearance, contrast: contrast).swiftUIColor : nil
        let backdrop = WeaveColorToken.surfaceCanvas.value(appearance, contrast: contrast).swiftUIColor
        return Entry(token.rawValue, value: value, sample: .swatch(Color(nsColor: fill.nsColor(appearance, contrast: contrast)),
                                                                  border: border, backdrop: backdrop))
    }

    private func typeEntry(_ id: String, name: String? = nil, font: Font, lineHeight: Double? = nil) -> Entry {
        let resolved = font.resolve(in: fontContext)
        let size = resolved.pointSize.formatted()
        let dimensions = lineHeight.map { "\(size) / \($0.formatted()) pt" } ?? "\(size) pt"
        let weight: String = switch resolved.weight {
        case .semibold: text("design.tokens.semibold")
        case .medium: text("design.tokens.medium")
        default: text("design.tokens.regular")
        }
        return Entry(id, name: name, value: "\(dimensions) · \(weight)", sample: .typography(font))
    }

    private func motionEntry(_ id: String, name: String? = nil, duration: Int, reduced: Int, curve: WeaveMotion.Curve) -> Entry {
        let curveName: String = switch curve {
        case .easeIn: "easeIn"
        case .easeOut: "easeOut"
        case .hold: text("design.tokens.hold")
        case .spring(let bounce): "spring(\(bounce.formatted()))"
        }
        let reducedLabel = String(format: text("design.tokens.reducedDuration"), reduced)
        return Entry(id, name: name, value: "\(duration) ms · \(curveName)\n\(reducedLabel)")
    }

    private func section(_ group: TokenGroup) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            let title = JadeSectionHeader(text("design.tokens.\(group.id)"), showsRule: true)
                .accessibilityAddTraits(.isHeader)
            if group.id == "colors" {
                JadeAdaptiveTwoColumnLayout(
                    breakpoint: 520,
                    horizontalSpacing: 14,
                    verticalSpacing: 8,
                    verticalAlignment: .center,
                    trailingAlignedWhenSideBySide: true
                ) {
                    title
                    colorOptions
                }
            } else {
                title
            }

            JadeUniformGridLayout(
                .adaptive(minWidth: group.minimumWidth),
                columnSpacing: 16,
                rowSpacing: 18
            ) {
                ForEach(group.entries) { entry in
                    specimen(entry)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Text(verbatim: entry.id))
                        .accessibilityValue(Text(verbatim: entry.value))
                        .accessibilityIdentifier("designSystem.token.\(entry.id)")
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .jadeSurface(.card, radius: 18)
    }

    private var colorOptions: some View {
        HStack(spacing: WeaveSpacing.sm.rawValue) {
            Toggle(text("design.tokens.highContrast"), isOn: Binding(
                get: { previewsIncreasedContrast || contrast == .increased },
                set: { previewsIncreasedContrast = $0 }
            ))
            .font(JadeTypography.micro)
            .toggleStyle(.jadeCheckbox)
            .fixedSize()
            .disabled(contrast == .increased)
            .accessibilityIdentifier("designSystem.tokens.highContrast")

            JadeSegmentedControl(
                titles: [text("design.tokens.light"), text("design.tokens.dark")],
                selection: Binding(get: { appearance == .light ? 0 : 1 }, set: { appearance = $0 == 0 ? .light : .dark }),
                style: .celadon, height: 27, fontSize: 13
            )
            .frame(width: 120)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(text("design.tokens.appearance"))
            .accessibilityIdentifier("designSystem.tokens.appearance")
        }
    }

    @ViewBuilder
    private func specimen(_ entry: Entry) -> some View {
        switch entry.sample {
        case .swatch(let color, let border, let backdrop):
            VStack(alignment: .leading, spacing: 7) {
                let shape = RoundedRectangle(cornerRadius: WeaveRadius.xs.value)
                shape.fill(color)
                    .background(backdrop, in: shape)
                    .overlay { shape.strokeBorder(border ?? JadePalette.muted.opacity(0.36), lineWidth: 1) }
                    .frame(height: 32)
                    .environment(\.colorScheme, appearance == .dark ? .dark : .light)
                keyValue(entry)
            }
        case .typography(let font):
            VStack(alignment: .leading, spacing: 8) {
                Text(verbatim: text("design.tokens.sample"))
                    .font(font)
                    .lineLimit(1)
                    .foregroundStyle(JadePalette.ink)
                    .frame(height: 34, alignment: .bottomLeading)
                keyValue(entry)
            }
        case .gap(let width):
            HStack(spacing: 10) {
                HStack(spacing: width) {
                    Rectangle().frame(width: 2)
                    Rectangle().frame(width: 2)
                }
                .foregroundStyle(JadePalette.deep)
                .background(JadePalette.selectionTop)
                .frame(width: 42, height: 22, alignment: .leading)
                keyValue(entry)
            }
        case .radius(let value):
            radius(entry, shape: RoundedRectangle(cornerRadius: value))
        case .capsule:
            radius(entry, shape: Capsule())
        case .surface(let tier):
            ZStack {
                if tier == .floatingGlass {
                    JadeWallpaper()
                        .clipShape(RoundedRectangle(cornerRadius: WeaveRadius.sm.value, style: .continuous))
                }
                Text(verbatim: entry.name)
                    .font(JadeTypography.controlCompact)
                    .foregroundStyle(JadePalette.ink)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .jadeSurface(tier, radius: WeaveRadius.sm.value)
                    .padding(tier == .floatingGlass ? 6 : 0)
            }
        case .metric:
            keyValue(entry)
        }
    }

    private func radius<S: InsettableShape>(_ entry: Entry, shape: S) -> some View {
        HStack(spacing: 10) {
            shape.fill(JadePalette.selectionTop)
                .overlay { shape.strokeBorder(JadePalette.deep, lineWidth: 1) }
                .frame(width: 54, height: 50)
            keyValue(entry)
        }
    }

    private func keyValue(_ entry: Entry) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: entry.name)
                .font(JadeTypography.micro)
                .foregroundStyle(JadePalette.ink)
            Text(verbatim: entry.value)
                .font(WeaveTypography.caption.monospacedDigitFont)
                .foregroundStyle(JadePalette.muted)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}
#endif
