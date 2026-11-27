import SwiftUI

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
    @State private var appearance: WeaveAppearance = .light
    @State private var previewsIncreasedContrast = false

    var body: some View {
        LazyVStack(alignment: .leading, spacing: WeaveSpacing.lg.rawValue) {
            semanticColors
            section("jadePalette") {
                ForEach(DesignSystemTokenCatalog.palette, id: \.name) { field in
                    swatch(
                        field.name, id: "JadePalette.\(field.name)", color: field.value,
                        value: field.value.designSystemHex(in: EnvironmentValues())
                    )
                }
            }
            section("type") {
                ForEach(WeaveTypography.allCases, id: \.self) { token in
                    let metrics = token.metrics
                    typeSpecimen(token.rawValue, id: token.rawValue, font: token.font, lineHeight: metrics.lineHeight)
                }
            }
            section("jadeType") {
                ForEach(DesignSystemTokenCatalog.typography, id: \.name) { field in
                    typeSpecimen(field.name, id: "JadeTypography.\(field.name)", font: field.value)
                }
            }
            layout
            motion
            surfaces
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("designSystem.tokens")
    }

    private var semanticColors: some View {
        VStack(alignment: .leading, spacing: WeaveSpacing.sm.rawValue) {
            HStack {
                heading("colors")
                Spacer()
                Toggle(text("design.tokens.highContrast"), isOn: Binding(
                    get: { previewsIncreasedContrast || contrast == .increased },
                    set: { previewsIncreasedContrast = $0 }
                ))
                .toggleStyle(.checkbox)
                .disabled(contrast == .increased)
                .accessibilityIdentifier("designSystem.tokens.highContrast")
                Picker(text("design.tokens.appearance"), selection: $appearance) {
                    Text(text("design.tokens.light")).tag(WeaveAppearance.light)
                    Text(text("design.tokens.dark")).tag(WeaveAppearance.dark)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .fixedSize()
                .accessibilityIdentifier("designSystem.tokens.appearance")
            }
            grid {
                ForEach(WeaveColorToken.allCases, id: \.self) { token in
                    semanticSwatch(token)
                }
            }
        }
    }

    private func semanticSwatch(_ token: WeaveColorToken) -> some View {
        let contrast: WeaveContrast = self.contrast == .increased || previewsIncreasedContrast ? .increased : .standard
        let fallback = WeaveColorToken.glassSurfaceFallback(reduceTransparency: reduceTransparency, contrast: contrast)
        let fill = token == .jadeGlassTint ? fallback.fill : token
        let rgba = fill.value(appearance, contrast: contrast)
        let focusRing = token.increasedContrastRule == .systemFocusIndicator && contrast == .increased
        let hex = String(format: "#%06X", rgba.hex)
        let value = focusRing ? text("design.tokens.systemFocus")
            : (rgba.alpha == 1 ? hex : "\(hex) · \(rgba.alpha.formatted(.percent))")
        let border = token == .jadeGlassTint ? fallback.border?.value(appearance, contrast: contrast).swiftUIColor : nil
        return swatch(
            token.rawValue, id: token.rawValue, color: Color(nsColor: fill.nsColor(appearance, contrast: contrast)),
            value: value, border: border, backdrop: WeaveColorToken.surfaceCanvas.value(appearance, contrast: contrast).swiftUIColor
        )
        .environment(\.colorScheme, appearance == .dark ? .dark : .light)
    }

    private func swatch(
        _ name: String, id: String, color: Color, value: String, border: Color? = nil, backdrop: Color = .clear
    ) -> some View {
        HStack(spacing: WeaveSpacing.xs.rawValue) {
            let shape = RoundedRectangle(cornerRadius: WeaveRadius.xs.value)
            shape.fill(color)
                .background(backdrop, in: shape)
                .overlay { shape.strokeBorder(border ?? JadePalette.muted.opacity(0.45), lineWidth: 1) }
                .frame(width: 32, height: 32)
                .accessibilityHidden(true)
            keyValue(name, value)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("designSystem.token.\(id)")
    }

    private func typeSpecimen(_ name: String, id: String, font: Font, lineHeight: Double? = nil) -> some View {
        let resolved = font.resolve(in: fontContext)
        let size = resolved.pointSize.formatted()
        let dimensions = lineHeight.map { "\(size) / \($0.formatted()) pt" } ?? "\(size) pt"
        let weight: String = switch resolved.weight {
        case .semibold: text("design.tokens.semibold")
        case .medium: text("design.tokens.medium")
        default: text("design.tokens.regular")
        }
        return VStack(alignment: .leading, spacing: WeaveSpacing.xxs.rawValue) {
            Text(verbatim: text("design.tokens.sample"))
                .font(font)
                .foregroundStyle(JadePalette.ink)
                .frame(height: WeaveSpacing.xl.rawValue, alignment: .bottomLeading)
                .accessibilityHidden(true)
            keyValue(name, "\(dimensions) · \(weight)")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("designSystem.token.\(id)")
    }

    @ViewBuilder
    private var layout: some View {
        section("spacing") {
            ForEach(WeaveSpacing.allCases, id: \.self) { token in
                let id = "spacing.\(token)"
                HStack(spacing: WeaveSpacing.sm.rawValue) {
                    HStack(spacing: token.rawValue) {
                        Rectangle().frame(width: 2)
                        Rectangle().frame(width: 2)
                    }
                    .foregroundStyle(JadePalette.deep)
                    .background(JadePalette.selectionTop)
                    .frame(width: 46, height: 20, alignment: .leading)
                    .accessibilityHidden(true)
                    keyValue(id, "\(token.rawValue.formatted()) pt")
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("designSystem.token.\(id)")
            }
        }
        section("radii") {
            ForEach(WeaveRadius.allCases, id: \.self) { token in
                radius("radius.\(token)", value: "\(token.value.formatted()) pt", shape: RoundedRectangle(cornerRadius: token.value))
            }
            radius("radius.pill", value: text("design.tokens.capsule"), shape: Capsule())
        }
        section("layout") {
            ForEach(DesignSystemTokenCatalog.layoutPoints, id: \.name) { field in
                keyValue(field.name, "\(field.value.formatted()) pt")
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("designSystem.token.JadeLayout.\(field.name)")
            }
            ForEach(DesignSystemTokenCatalog.layoutRatios, id: \.name) { field in
                keyValue(field.name, Double(field.value).formatted(.percent.precision(.fractionLength(1))))
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("designSystem.token.JadeLayout.\(field.name)")
            }
        }
    }

    private func radius<S: InsettableShape>(_ id: String, value: String, shape: S) -> some View {
        HStack(spacing: WeaveSpacing.sm.rawValue) {
            shape.fill(JadePalette.selectionTop)
                .overlay { shape.strokeBorder(JadePalette.deep, lineWidth: 1) }
                .frame(width: 66, height: 52)
                .accessibilityHidden(true)
            keyValue(id, value)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("designSystem.token.\(id)")
    }

    private var motion: some View {
        section("motion") {
            ForEach(WeaveMotion.allCases, id: \.self) { token in
                motionRow(token.rawValue, id: token.rawValue, duration: token.milliseconds,
                          reduced: token.reducedMotionMilliseconds, curve: token.curve)
            }
            ForEach(JadeMotion.Preset.allCases, id: \.self) { preset in
                motionRow(preset.rawValue, id: "JadeMotion.\(preset.rawValue)", duration: preset.milliseconds,
                          reduced: 0, curve: preset.bounce.map { .spring(bounce: $0) } ?? .easeOut)
            }
        }
    }

    private func motionRow(_ name: String, id: String, duration: Int, reduced: Int, curve: WeaveMotion.Curve) -> some View {
        let curveName: String = switch curve {
        case .easeIn: "easeIn"
        case .easeOut: "easeOut"
        case .hold: text("design.tokens.hold")
        case .spring(let bounce): "spring(\(bounce.formatted()))"
        }
        let reducedLabel = String(format: text("design.tokens.reducedDuration"), reduced)
        return keyValue(name, "\(duration) ms · \(curveName)\n\(reducedLabel)")
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("designSystem.token.\(id)")
    }

    private var surfaces: some View {
        section("surfaces") {
            ForEach(JadeSurfaceTier.allCases, id: \.self) { tier in
                Text(verbatim: tier.rawValue)
                    .font(JadeTypography.controlCompact)
                    .foregroundStyle(JadePalette.ink)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .jadeSurface(tier, radius: WeaveRadius.sm.value)
                    .accessibilityIdentifier("designSystem.token.JadeSurfaceTier.\(tier.rawValue)")
            }
        }
    }

    private func section<Content: View>(_ key: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: WeaveSpacing.sm.rawValue) {
            heading(key)
            grid(content: content)
        }
    }

    private func heading(_ key: String) -> some View {
        JadeSectionHeader(text("design.tokens.\(key)"), showsRule: true)
            .accessibilityAddTraits(.isHeader)
    }

    private func grid<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 210), spacing: WeaveSpacing.md.rawValue, alignment: .leading)],
            alignment: .leading, spacing: WeaveSpacing.md.rawValue, content: content
        )
    }

    private func keyValue(_ name: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: name)
                .font(WeaveTypography.body.font)
                .foregroundStyle(JadePalette.ink)
            Text(verbatim: value)
                .font(WeaveTypography.caption.monospacedDigitFont)
                .foregroundStyle(JadePalette.muted)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}
