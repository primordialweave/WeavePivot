import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

/// Native Liquid Celadon Jade renderer for `JadeDeclarativeViewSnapshot` trees (`ADR-016`, `ADR-022`).
/// Used by dynamic Hub sidebar plugins, Toolbox micro-tools, and `JavaScriptCore` / `ExtensionKit` extensions
/// so every plugin inherits WCAG contrast, Jade materials, Reduce Motion, and Reduce Transparency automatically.
public struct JadeDeclarativeViewRenderer: View {
    public let pluginID: String
    public let surfaceID: String
    public let snapshot: JadeDeclarativeViewSnapshot
    /// When `false` (e.g. inside `JadeControlCardContainer`), Deck nodes render borderless to avoid double frames and fixed `minHeight` clipping.
    public let embedDeckFrame: Bool
    public let resolveText: (String) -> String
    public let onAction: @MainActor (JadeDeclarativeActionEvent) -> Void

    @Environment(\.jadeSurfacePalette) private var surfacePalette
    @State private var fieldValues: [String: PluginSettingValue] = [:]

    public init(
        pluginID: String,
        surfaceID: String,
        snapshot: JadeDeclarativeViewSnapshot,
        embedDeckFrame: Bool = true,
        resolveText: @escaping (String) -> String,
        onAction: @escaping @MainActor (JadeDeclarativeActionEvent) -> Void
    ) {
        self.pluginID = pluginID
        self.surfaceID = surfaceID
        self.snapshot = snapshot
        self.embedDeckFrame = embedDeckFrame
        self.resolveText = resolveText
        self.onAction = onAction
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(snapshot.nodes) { node in
                renderNode(node)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private func renderNode(_ node: JadeDeclarativeNode) -> AnyView {
        switch node {
        case .vstack(_, let spacing, let children):
            return AnyView(
                VStack(alignment: .leading, spacing: CGFloat(max(0, min(32, spacing)))) {
                    ForEach(children) { child in
                        renderNode(child)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            )

        case .hstack(_, let spacing, let children):
            return AnyView(
                HStack(alignment: .center, spacing: CGFloat(max(0, min(28, spacing)))) {
                    ForEach(children) { child in
                        renderNode(child)
                    }
                }
            )

        case .section(_, let title, let children):
            return AnyView(
                VStack(alignment: .leading, spacing: 8) {
                    JadeSectionHeader(resolveText(title), showsRule: true)
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(children) { child in
                            renderNode(child)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            )

        case .card(_, let title, let subtitle, let iconName, let children):
            return AnyView(
                VStack(alignment: .leading, spacing: 10) {
                    if title != nil || subtitle != nil || iconName != nil {
                        HStack(spacing: 8) {
                            if let iconName {
                                JadeIcon(
                                    name: JadeIconName.resolve(iconName, fallback: .plugins),
                                    size: 20,
                                    style: .relief,
                                    useSemanticMaterial: true
                                )
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                if let title {
                                    Text(resolveText(title))
                                        .font(JadeTypography.sectionHeader)
                                        .foregroundStyle(JadePalette.ink(for: surfacePalette))
                                }
                                if let subtitle {
                                    Text(resolveText(subtitle))
                                        .font(JadeTypography.caption)
                                        .foregroundStyle(JadePalette.secondaryInk(for: surfacePalette))
                                }
                            }
                            Spacer(minLength: 0)
                        }
                    }
                    ForEach(children) { child in
                        renderNode(child)
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .jadeSurface(.card, radius: 16, filigree: embedDeckFrame)
            )

        case .text(_, let content, let style):
            return AnyView(
                Text(resolveText(content))
                    .font(font(for: style))
                    .foregroundStyle(style == .caption ? JadePalette.secondaryInk(for: surfacePalette) : JadePalette.ink(for: surfacePalette))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            )

        case .keyValue(_, let label, let value, let monospaced):
            return AnyView(
                HStack(spacing: 10) {
                    Text(resolveText(label))
                        .font(JadeTypography.caption)
                        .foregroundStyle(JadePalette.secondaryInk(for: surfacePalette))
                    Spacer(minLength: 8)
                    Text(value)
                        .font(monospaced ? JadeTypography.code : JadeTypography.label)
                        .foregroundStyle(JadePalette.ink(for: surfacePalette))
                        .textSelection(.enabled)
                        .lineLimit(2)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .jadeSurface(.inset, radius: 10, filigree: embedDeckFrame)
            )

        case .badge(_, let title, let iconName, let tone):
            return AnyView(
                JadeTagPill(
                    title: resolveText(title),
                    icon: iconName.flatMap { $0.isEmpty ? nil : JadeIconName.resolve($0, fallback: .plugins) },
                    material: material(for: tone),
                    emphasis: .soft
                )
            )

        case .progress(_, let label, let fraction):
            let clamped = min(1.0, max(0.0, fraction))
            let isObsidian = surfacePalette == .obsidianGold
            return AnyView(
                VStack(alignment: .leading, spacing: 5) {
                    if let label {
                        HStack {
                            Text(resolveText(label))
                                .font(JadeTypography.caption)
                                .foregroundStyle(JadePalette.secondaryInk(for: surfacePalette))
                            Spacer()
                            Text("\(Int((clamped * 100).rounded()))%")
                                .font(JadeTypography.caption.monospacedDigit())
                                .foregroundStyle(JadePalette.muted(for: surfacePalette))
                        }
                    }
                    GeometryReader { proxy in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(isObsidian ? JadeObsidianPalette.warmWash : JadePalette.deep.opacity(0.14))
                            Capsule()
                                .fill(isObsidian ? JadeObsidianPalette.champagne : JadePalette.gemMid)
                                .frame(width: max(4, proxy.size.width * clamped))
                        }
                    }
                    .frame(height: 6)
                }
            )

        case .actionButton(_, let title, let iconName, let actionID, let emphasis):
            return AnyView(
                JadePill(
                    resolveText(title),
                    icon: iconName.flatMap { $0.isEmpty ? nil : JadeIconName.resolve($0, fallback: .plugins) },
                    selected: emphasis == .primary,
                    emphasis: emphasis == .subtle ? .soft : .regular,
                    height: 34,
                    horizontalPadding: 13
                ) {
                    onAction(
                        JadeDeclarativeActionEvent(
                            pluginID: pluginID,
                            surfaceID: surfaceID,
                            actionID: actionID,
                            fieldValues: fieldValues
                        )
                    )
                }
            )

        case .textInput(_, let fieldID, let label, let placeholder, let defaultValue, let monospaced):
            return AnyView(
                VStack(alignment: .leading, spacing: 5) {
                    if let label {
                        Text(resolveText(label))
                            .font(JadeTypography.captionMedium)
                            .foregroundStyle(JadePalette.secondaryInk(for: surfacePalette))
                    }
                    JadeTextField(
                        placeholder: resolveText(placeholder),
                        text: Binding(
                            get: { fieldValues[fieldID]?.stringValue ?? defaultValue },
                            set: { fieldValues[fieldID] = .string($0) }
                        ),
                        monospaced: monospaced,
                        height: 34
                    )
                }
            )

        case .toggleInput(_, let fieldID, let title, let defaultOn):
            return AnyView(
                HStack {
                    Text(resolveText(title))
                        .font(JadeTypography.label)
                        .foregroundStyle(JadePalette.ink(for: surfacePalette))
                    Spacer(minLength: 8)
                    Toggle(resolveText(title), isOn: Binding(
                        get: { fieldValues[fieldID]?.boolValue ?? defaultOn },
                        set: { fieldValues[fieldID] = .bool($0) }
                    ))
                    .toggleStyle(.jadeSwitch)
                    .labelsHidden()
                }
            )

        case .divider:
            return AnyView(JadeDivider())

        case .emptyState(_, let iconName, let title, let subtitle):
            return AnyView(
                VStack(spacing: 8) {
                    JadeIcon(
                        name: iconName.map { JadeIconName.resolve($0, fallback: .plugins) } ?? .plugins,
                        size: 30,
                        style: .relief,
                        useSemanticMaterial: true
                    )
                    Text(resolveText(title))
                        .font(JadeTypography.sectionHeader)
                        .foregroundStyle(JadePalette.ink(for: surfacePalette))
                    if let subtitle {
                        Text(resolveText(subtitle))
                            .font(JadeTypography.caption)
                            .foregroundStyle(JadePalette.secondaryInk(for: surfacePalette))
                            .multilineTextAlignment(.center)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 160)
                .padding(16)
                .jadeSurface(.inset, radius: 14, filigree: embedDeckFrame)
            )

        case .metric(_, let value, let label, let detail, let iconName, let tone):
            let toneMaterial = material(for: tone)
            let toneColor = surfacePalette == .obsidianGold
                ? JadeObsidianPalette.accentColor(for: toneMaterial)
                : toneMaterial.spec.crown
            return AnyView(
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        if let iconName, !iconName.isEmpty {
                            JadeIcon(
                                name: JadeIconName.resolve(iconName, fallback: .plugins),
                                size: 15,
                                style: .duoJade,
                                monochromeColor: toneColor
                            )
                        }
                        Text(resolveText(value))
                            .font(.system(size: 20, weight: .bold).monospacedDigit())
                            .foregroundStyle(JadePalette.ink(for: surfacePalette))
                            .lineLimit(1)
                    }
                    if let label, !label.isEmpty {
                        Text(resolveText(label))
                            .font(JadeTypography.caption)
                            .foregroundStyle(JadePalette.secondaryInk(for: surfacePalette))
                            .lineLimit(1)
                    }
                    if let detail, !detail.isEmpty {
                        Text(resolveText(detail))
                            .font(JadeTypography.caption)
                            .foregroundStyle(toneColor)
                            .lineLimit(1)
                    }
                }
            )

        case .grid(_, let columns, let spacing, let children):
            let count = min(4, max(1, columns))
            let gridColumns = Array(repeating: GridItem(.flexible(), spacing: CGFloat(spacing)), count: count)
            return AnyView(
                LazyVGrid(columns: gridColumns, alignment: .leading, spacing: CGFloat(spacing)) {
                    ForEach(children) { child in
                        renderNode(child)
                    }
                }
            )

        case .spacer:
            return AnyView(Spacer(minLength: 0))

        case .mediaDeck(_, let model):
            if !embedDeckFrame {
                return AnyView(
                    JadeObsidianMediaDeckView(
                        pluginID: pluginID,
                        surfaceID: surfaceID,
                        model: model,
                        compactControlCenterCard: true,
                        resolveText: resolveText,
                        onAction: onAction
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                )
            }
            return AnyView(
                JadeObsidianMediaDeckView(
                    pluginID: pluginID,
                    surfaceID: surfaceID,
                    model: model,
                    resolveText: resolveText,
                    onAction: onAction
                )
                .padding(12)
                .frame(maxWidth: .infinity, minHeight: 168)
                .modifier(DeckRendererSurfaceModifier(surfacePalette: surfacePalette, showsBackground: true))
            )

        case .noteDeck(_, let model):
            if !embedDeckFrame {
                return AnyView(
                    JadeObsidianNoteDeckView(
                        pluginID: pluginID,
                        surfaceID: surfaceID,
                        model: model,
                        compactControlCenterCard: true,
                        resolveText: resolveText,
                        onAction: onAction
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                )
            }
            return AnyView(
                JadeObsidianNoteDeckView(
                    pluginID: pluginID,
                    surfaceID: surfaceID,
                    model: model,
                    resolveText: resolveText,
                    onAction: onAction
                )
                .padding(12)
                .frame(maxWidth: .infinity, minHeight: 168)
                .modifier(DeckRendererSurfaceModifier(surfacePalette: surfacePalette, showsBackground: true))
            )

        case .menuBarDeck(_, let model):
            if !embedDeckFrame {
                return AnyView(
                    JadeObsidianMenuBarDeckView(
                        pluginID: pluginID,
                        surfaceID: surfaceID,
                        model: model,
                        compactControlCenterCard: true,
                        resolveText: resolveText,
                        onAction: onAction
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                )
            }
            return AnyView(
                JadeObsidianMenuBarDeckView(
                    pluginID: pluginID,
                    surfaceID: surfaceID,
                    model: model,
                    resolveText: resolveText,
                    onAction: onAction
                )
                .frame(maxWidth: .infinity)
            )

        case .calendarDeck(_, let model):
            if !embedDeckFrame {
                return AnyView(
                    JadeObsidianCalendarDeckView(
                        pluginID: pluginID,
                        surfaceID: surfaceID,
                        model: model,
                        compactControlCenterCard: true,
                        resolveText: resolveText,
                        onAction: onAction
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                )
            }
            let framed = embedDeckFrame && model.layout != .compartment
            return AnyView(
                JadeObsidianCalendarDeckView(
                    pluginID: pluginID,
                    surfaceID: surfaceID,
                    model: model,
                    resolveText: resolveText,
                    onAction: onAction
                )
                .padding(framed ? 12 : 0)
                .frame(
                    maxWidth: .infinity,
                    minHeight: model.layout == .compartment ? 196 : 168
                )
                .modifier(DeckRendererSurfaceModifier(surfacePalette: surfacePalette, showsBackground: framed))
            )

        case .weatherDeck(_, let model):
            let framedModel = JadeWeatherDeckModel(
                layout: model.layout,
                status: model.status,
                locationName: model.locationName,
                regionSubtitle: model.regionSubtitle,
                condition: model.condition,
                conditionLabel: model.conditionLabel,
                temperatureLabel: model.temperatureLabel,
                feelsLikeLabel: model.feelsLikeLabel,
                highLowLabel: model.highLowLabel,
                statusBadge: model.statusBadge,
                updatedLabel: model.updatedLabel,
                solarProgress: model.solarProgress,
                sunriseLabel: model.sunriseLabel,
                sunsetLabel: model.sunsetLabel,
                hourly: model.hourly,
                daily: model.daily,
                metrics: model.metrics,
                cities: model.cities,
                refreshActionID: model.refreshActionID,
                nextCityActionID: model.nextCityActionID,
                cycleSceneActionID: model.cycleSceneActionID,
                toggleUnitActionID: model.toggleUnitActionID,
                locateActionID: model.locateActionID,
                addCityActionID: model.addCityActionID,
                addCityFieldID: model.addCityFieldID,
                addCityPlaceholder: model.addCityPlaceholder,
                removeCityActionID: model.removeCityActionID,
                citySuggestions: model.citySuggestions,
                showsCardFrame: embedDeckFrame
            )
            return AnyView(
                JadeObsidianWeatherDeckView(
                    pluginID: pluginID,
                    surfaceID: surfaceID,
                    model: framedModel,
                    resolveText: resolveText,
                    onAction: onAction
                )
                .frame(maxWidth: .infinity, maxHeight: embedDeckFrame ? nil : .infinity)
            )

        case .livePulseDeck(_, let model):
            if !embedDeckFrame {
                return AnyView(
                    JadeObsidianLivePulseDeckView(
                        pluginID: pluginID,
                        surfaceID: surfaceID,
                        model: model,
                        compactControlCenterCard: true,
                        resolveText: resolveText,
                        onAction: onAction
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                )
            }
            return AnyView(
                JadeObsidianLivePulseDeckView(
                    pluginID: pluginID,
                    surfaceID: surfaceID,
                    model: model,
                    resolveText: resolveText,
                    onAction: onAction
                )
                .padding(model.layout == .compartment ? 0 : 12)
                .frame(maxWidth: .infinity, minHeight: 168)
                .modifier(DeckRendererSurfaceModifier(surfacePalette: surfacePalette, showsBackground: model.layout != .compartment))
            )

        case .flowDeck(_, let model):
            if !embedDeckFrame {
                return AnyView(
                    JadeObsidianFlowDeckView(
                        pluginID: pluginID,
                        surfaceID: surfaceID,
                        model: model,
                        compactControlCenterCard: true,
                        resolveText: resolveText,
                        onAction: onAction
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                )
            }
            return AnyView(
                JadeObsidianFlowDeckView(
                    pluginID: pluginID,
                    surfaceID: surfaceID,
                    model: model,
                    resolveText: resolveText,
                    onAction: onAction
                )
                .padding(model.layout == .compartment ? 0 : 12)
                .frame(maxWidth: .infinity, minHeight: 168)
                .modifier(DeckRendererSurfaceModifier(surfacePalette: surfacePalette, showsBackground: model.layout != .compartment))
            )

        case .translateDeck(_, let model):
            if !embedDeckFrame {
                return AnyView(
                    JadeObsidianTranslateDeckView(
                        pluginID: pluginID,
                        surfaceID: surfaceID,
                        model: model,
                        compactControlCenterCard: true,
                        resolveText: resolveText,
                        onAction: onAction
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                )
            }
            return AnyView(
                JadeObsidianTranslateDeckView(
                    pluginID: pluginID,
                    surfaceID: surfaceID,
                    model: model,
                    resolveText: resolveText,
                    onAction: onAction
                )
                .padding(model.layout == .compartment ? 0 : 12)
                .frame(maxWidth: .infinity, minHeight: 168)
                .modifier(DeckRendererSurfaceModifier(surfacePalette: surfacePalette, showsBackground: model.layout != .compartment))
            )
        }
    }

    private struct DeckRendererSurfaceModifier: ViewModifier {
        let surfacePalette: JadeSurfacePalette
        let showsBackground: Bool

        func body(content: Content) -> some View {
            if !showsBackground {
                content
            } else if surfacePalette == .obsidianGold {
                content.background(
                    Color(red: 0.06, green: 0.065, blue: 0.062),
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                )
            } else {
                content.jadeSurface(.card, radius: 16)
            }
        }
    }

    private func font(for style: JadeDeclarativeTextStyle) -> Font {
        switch style {
        case .title: JadeTypography.panelTitle
        case .sectionHeader: JadeTypography.sectionHeader
        case .body: JadeTypography.label
        case .caption: JadeTypography.caption
        case .code: JadeTypography.code
        }
    }

    private func material(for tone: JadeDeclarativeTone) -> JadeMaterial {
        switch tone {
        case .jade: .celadonJade
        case .emerald: .imperialEmerald
        case .amber: .amberHoney
        case .blue: .blueWater
        case .muted: .muttonFatWhite
        case .destructive: .cinnabarRed
        }
    }
}
