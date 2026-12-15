import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

/// Native Obsidian Gold (`鎏金墨玉`) × Liquid Celadon Jade atmospheric weather observatory
/// for `JadeDeclarativeNode.weatherDeck` (`晴岚` & third-party climate plugins).
///
/// Renders five purpose-built footprints (`1×1`, `2×1`, `1×2`, `2×2`, and `compartment` / Hub / Menu Bar Popover)
/// with GPU-composited atmospheric sky animations across 8 weather conditions, Mercury-style proportional
/// thermal range bars, a champagne-gold sunrise-to-sunset solar arc, and full Reduce Motion / Reduce Transparency /
/// Mist Shield compliance (`JUI-01..15`, `MOT-01..12`).
public struct JadeObsidianWeatherDeckView: View {
    public let pluginID: String
    public let surfaceID: String
    public let model: JadeWeatherDeckModel
    public let crownColor: Color
    public let resolveText: (String) -> String
    public let onAction: @MainActor (JadeDeclarativeActionEvent) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @State private var ambientRunning = false

    public init(
        pluginID: String,
        surfaceID: String,
        model: JadeWeatherDeckModel,
        crownColor: Color = Color(red: 0.902, green: 0.812, blue: 0.627),
        resolveText: @escaping (String) -> String,
        onAction: @escaping @MainActor (JadeDeclarativeActionEvent) -> Void
    ) {
        self.pluginID = pluginID
        self.surfaceID = surfaceID
        self.model = model
        self.crownColor = crownColor
        self.resolveText = resolveText
        self.onAction = onAction
    }

    // MARK: - Obsidian Gold Palette

    private var champagne: Color { Color(red: 0.902, green: 0.812, blue: 0.627) }
    private var champagneBright: Color { Color(red: 0.965, green: 0.902, blue: 0.761) }
    private var celadonGlow: Color { Color(red: 0.388, green: 0.761, blue: 0.659) }
    private var aquaRain: Color { Color(red: 0.455, green: 0.776, blue: 0.929) }
    private var amberGlow: Color { Color(red: 0.945, green: 0.745, blue: 0.388) }
    private var cinnabarSoft: Color { Color(red: 0.878, green: 0.490, blue: 0.435) }
    private var primaryInk: Color { Color(red: 0.976, green: 0.964, blue: 0.938) }
    private var secondaryInk: Color { Color(red: 0.780, green: 0.765, blue: 0.735) }
    private var tertiaryInk: Color { Color(red: 0.610, green: 0.598, blue: 0.576) }
    private var hairline: Color { Color.white.opacity(0.14) }
    private var glassFill: Color {
        reduceTransparency ? Color(red: 0.08, green: 0.10, blue: 0.12).opacity(0.92) : Color.black.opacity(0.24)
    }

    private var statusAccent: Color {
        switch model.status {
        case .live: celadonGlow
        case .preview: champagne
        case .offline: secondaryInk
        case .error: cinnabarSoft
        case .mistRedacted: celadonGlow
        }
    }

    public var body: some View {
        Group {
            if model.status == .mistRedacted {
                mistRedactedBody
            } else if model.layout == .compartment || model.showsCardFrame {
                selfFramedDeckBody
            } else {
                bentoDeckBody
            }
        }
        .animation(JadeMotion.resolve(JadeMotion.spatial, reduceMotion: reduceMotion), value: model.condition)
        .animation(JadeMotion.resolve(JadeMotion.spatial, reduceMotion: reduceMotion), value: model.locationName)
        .onAppear {
            ambientRunning = !reduceMotion
        }
        .onDisappear {
            ambientRunning = false
        }
        .onChange(of: reduceMotion) { _, newValue in
            ambientRunning = !newValue
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(
            model.status == .mistRedacted
                ? resolveText("island.action.mist")
                : "\(resolveText(model.locationName)) \(model.temperatureLabel) \(resolveText(model.conditionLabel))"
        )
    }

    // MARK: - Containers

    private var bentoDeckBody: some View {
        Group {
            switch model.layout {
            case .compact1x1:
                compact1x1Layout
            case .wide2x1:
                wide2x1Layout
            case .tall1x2:
                tall1x2Layout
            case .canvas2x2:
                canvas2x2Layout
            case .compartment:
                compartmentLayout
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            // Bleeds edge-to-edge under the Bento slot's padding while cleanly clipped by the parent cardShape.
            WeatherAtmosphericSkyView(
                condition: model.condition,
                ambientRunning: ambientRunning,
                reduceMotion: reduceMotion,
                reduceTransparency: reduceTransparency,
                compact: model.layout == .compact1x1 || model.layout == .wide2x1
            )
            .padding(-16)
        }
    }

    private var selfFramedDeckBody: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return Group {
            switch model.layout {
            case .compact1x1:
                compact1x1Layout.padding(11)
            case .wide2x1:
                wide2x1Layout.padding(11)
            case .tall1x2:
                tall1x2Layout.padding(12)
            case .canvas2x2:
                canvas2x2Layout.padding(12)
            case .compartment:
                compartmentLayout.padding(14)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background {
            WeatherAtmosphericSkyView(
                condition: model.condition,
                ambientRunning: ambientRunning,
                reduceMotion: reduceMotion,
                reduceTransparency: reduceTransparency,
                compact: false
            )
        }
        .clipShape(shape)
        .overlay(
            shape.strokeBorder(
                LinearGradient(
                    colors: [champagne.opacity(0.32), Color.white.opacity(0.08), champagne.opacity(0.14)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: 0.85
            )
        )
    }

    // MARK: - Mist Shield Redacted Body

    private var mistRedactedBody: some View {
        let shape = RoundedRectangle(cornerRadius: 15, style: .continuous)
        return VStack(spacing: 6) {
            JadeIcon(name: .mistVeil, size: 18, style: .engraved, monochromeColor: celadonGlow)
            Text(resolveText("island.action.mist"))
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(primaryInk.opacity(0.86))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(12)
        .background(Color(red: 0.06, green: 0.08, blue: 0.09).opacity(0.92), in: shape)
    }

    // MARK: - 1×1 Compact Atmospheric Stamp (`~148 × 96 pt`)

    private var compact1x1Layout: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                cityTriggerButton(fontSize: 10.5)
                Spacer(minLength: 2)
                WeatherGlyphView(
                    condition: model.condition,
                    size: 18,
                    ambientRunning: ambientRunning,
                    reduceMotion: reduceMotion
                )
            }

            Spacer(minLength: 2)

            Text(model.temperatureLabel)
                .font(.system(size: 24, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(primaryInk)
                .lineLimit(1)
                .minimumScaleFactor(0.72)
                .contentTransition(.numericText())

            Spacer(minLength: 2)

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(resolveText(model.conditionLabel))
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(secondaryInk)
                    .lineLimit(1)
                Spacer(minLength: 2)
                if let hl = model.highLowLabel, !hl.isEmpty {
                    Text(hl)
                        .font(.system(size: 9, weight: .medium, design: .rounded).monospacedDigit())
                        .foregroundStyle(champagne.opacity(0.90))
                        .lineLimit(1)
                }
            }
        }
    }

    // MARK: - 2×1 Horizon Sky Strip (`~308 × 96 pt`)

    private var wide2x1Layout: some View {
        let slots = Array(model.hourly.prefix(4))
        return HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    Circle()
                        .fill(statusAccent)
                        .frame(width: 5, height: 5)
                    cityTriggerButton(fontSize: 10.5)
                }

                HStack(alignment: .center, spacing: 6) {
                    Text(model.temperatureLabel)
                        .font(.system(size: 24, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(primaryInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)
                        .contentTransition(.numericText())
                    WeatherGlyphView(
                        condition: model.condition,
                        size: 19,
                        ambientRunning: ambientRunning,
                        reduceMotion: reduceMotion
                    )
                }

                HStack(spacing: 5) {
                    Text(resolveText(model.conditionLabel))
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(secondaryInk)
                        .lineLimit(1)
                    if let hl = model.highLowLabel, !hl.isEmpty {
                        Text(hl)
                            .font(.system(size: 9, weight: .medium, design: .rounded).monospacedDigit())
                            .foregroundStyle(champagne.opacity(0.88))
                            .lineLimit(1)
                    }
                }
            }
            .frame(maxWidth: 118, alignment: .leading)

            if !slots.isEmpty {
                HStack(spacing: 2) {
                    ForEach(slots) { slot in
                        VStack(spacing: 3) {
                            Text(slot.timeLabel)
                                .font(.system(size: 8.5, weight: .medium).monospacedDigit())
                                .foregroundStyle(tertiaryInk)
                                .lineLimit(1)
                            WeatherGlyphView(
                                condition: slot.condition,
                                size: 13,
                                ambientRunning: false,
                                reduceMotion: true
                            )
                            Text(slot.temperatureLabel)
                                .font(.system(size: 10.5, weight: .semibold, design: .rounded).monospacedDigit())
                                .foregroundStyle(primaryInk)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 6)
                .background(glassFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(hairline, lineWidth: 0.5)
                )
            }
        }
    }

    // MARK: - 1×2 Vertical Almanac Column (`~156 × 200 pt`)

    private var tall1x2Layout: some View {
        let days = Array(model.daily.prefix(3))
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Circle()
                    .fill(statusAccent)
                    .frame(width: 5, height: 5)
                cityTriggerButton(fontSize: 10.5)
                Spacer(minLength: 2)
                if let actionID = model.cycleSceneActionID {
                    microIconButton(
                        icon: .regexSparkles,
                        actionID: actionID,
                        size: 19,
                        labelKey: "plugin.weather.action.cycleScene"
                    )
                }
            }

            HStack(alignment: .center, spacing: 6) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(model.temperatureLabel)
                        .font(.system(size: 27, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(primaryInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)
                        .contentTransition(.numericText())
                    Text(resolveText(model.conditionLabel))
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(secondaryInk)
                        .lineLimit(1)
                }
                Spacer(minLength: 2)
                WeatherGlyphView(
                    condition: model.condition,
                    size: 28,
                    ambientRunning: ambientRunning,
                    reduceMotion: reduceMotion
                )
            }

            if let hl = model.highLowLabel, !hl.isEmpty {
                Text(hl)
                    .font(.system(size: 9.5, weight: .medium, design: .rounded).monospacedDigit())
                    .foregroundStyle(champagne.opacity(0.92))
                    .lineLimit(1)
            }

            Rectangle()
                .fill(hairline)
                .frame(height: 0.6)

            if !days.isEmpty {
                VStack(spacing: 5) {
                    ForEach(days) { day in
                        HStack(spacing: 5) {
                            Text(resolveText(day.dayLabel))
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(secondaryInk)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                                .frame(minWidth: 24, maxWidth: 34, alignment: .leading)
                                .layoutPriority(1)
                            WeatherGlyphView(
                                condition: day.condition,
                                size: 11,
                                ambientRunning: false,
                                reduceMotion: true
                            )
                            thermalRangeBar(low: day.lowFraction, high: day.highFraction, height: 3.5)
                            Text(day.highLabel)
                                .font(.system(size: 9.5, weight: .semibold, design: .rounded).monospacedDigit())
                                .foregroundStyle(primaryInk)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                                .frame(minWidth: 22, maxWidth: 34, alignment: .trailing)
                                .layoutPriority(1)
                        }
                    }
                }
            }

            Spacer(minLength: 0)

            if let metric = model.metrics.first {
                HStack(spacing: 4) {
                    Circle()
                        .fill(toneColor(metric.tone))
                        .frame(width: 4.5, height: 4.5)
                    Text(resolveText(metric.label))
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(tertiaryInk)
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    Text(metric.value)
                        .font(.system(size: 9.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(primaryInk.opacity(0.92))
                        .lineLimit(1)
                }
            }
        }
    }

    // MARK: - 2×2 Bento Weather Observatory (`~316 × 200 pt`)

    private var canvas2x2Layout: some View {
        let slots = Array(model.hourly.prefix(5))
        let topMetrics = Array(model.metrics.prefix(3))
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(statusAccent)
                            .frame(width: 5.5, height: 5.5)
                        cityTriggerButton(fontSize: 11.5)
                        if let badge = model.statusBadge, !badge.isEmpty {
                            statusPill(badge)
                        }
                    }

                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        Text(model.temperatureLabel)
                            .font(.system(size: 31, weight: .semibold, design: .rounded).monospacedDigit())
                            .foregroundStyle(primaryInk)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .contentTransition(.numericText())
                        VStack(alignment: .leading, spacing: 1) {
                            Text(resolveText(model.conditionLabel))
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(primaryInk.opacity(0.92))
                                .lineLimit(1)
                            if let hl = model.highLowLabel, !hl.isEmpty {
                                Text(hl)
                                    .font(.system(size: 9.5, weight: .medium, design: .rounded).monospacedDigit())
                                    .foregroundStyle(champagne.opacity(0.90))
                                    .lineLimit(1)
                            }
                        }
                    }
                }

                Spacer(minLength: 4)

                VStack(alignment: .trailing, spacing: 6) {
                    HStack(spacing: 4) {
                        if let actionID = model.cycleSceneActionID {
                            microIconButton(
                                icon: .regexSparkles,
                                actionID: actionID,
                                size: 21,
                                labelKey: "plugin.weather.action.cycleScene"
                            )
                        }
                        if let actionID = model.refreshActionID {
                            microIconButton(icon: .refresh, actionID: actionID, size: 21)
                        }
                    }
                    WeatherGlyphView(
                        condition: model.condition,
                        size: 30,
                        ambientRunning: ambientRunning,
                        reduceMotion: reduceMotion
                    )
                }
            }

            if !slots.isEmpty {
                HStack(spacing: 4) {
                    ForEach(slots) { slot in
                        VStack(spacing: 3) {
                            Text(slot.timeLabel)
                                .font(.system(size: 8.5, weight: .medium).monospacedDigit())
                                .foregroundStyle(tertiaryInk)
                                .lineLimit(1)
                            WeatherGlyphView(
                                condition: slot.condition,
                                size: 13,
                                ambientRunning: false,
                                reduceMotion: true
                            )
                            Text(slot.temperatureLabel)
                                .font(.system(size: 10.5, weight: .semibold, design: .rounded).monospacedDigit())
                                .foregroundStyle(primaryInk)
                                .lineLimit(1)
                            if let chance = slot.precipChance, chance >= 20 {
                                Text("\(chance)%")
                                    .font(.system(size: 8, weight: .semibold).monospacedDigit())
                                    .foregroundStyle(aquaRain)
                                    .lineLimit(1)
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 6)
                .background(glassFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(hairline, lineWidth: 0.5)
                )
            }

            if !topMetrics.isEmpty {
                HStack(spacing: 6) {
                    ForEach(topMetrics) { item in
                        VStack(alignment: .leading, spacing: 1.5) {
                            HStack(spacing: 3.5) {
                                Circle()
                                    .fill(toneColor(item.tone))
                                    .frame(width: 4.5, height: 4.5)
                                Text(resolveText(item.label))
                                    .font(.system(size: 8.5, weight: .medium))
                                    .foregroundStyle(tertiaryInk)
                                    .lineLimit(1)
                            }
                            Text(item.value)
                                .font(.system(size: 11, weight: .semibold, design: .rounded).monospacedDigit())
                                .foregroundStyle(primaryInk)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 5)
                        .background(glassFill, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(hairline, lineWidth: 0.5)
                        )
                    }
                }
            }
        }
    }

    // MARK: - Full Observatory Compartment / Menu Bar Popover / Hub Hero

    private var compartmentLayout: some View {
        let slots = Array(model.hourly.prefix(6))
        let days = Array(model.daily.prefix(5))
        let gridMetrics = Array(model.metrics.prefix(4))

        return VStack(alignment: .leading, spacing: 11) {
            // Top control strip: horizontally scrollable city pills + compact interactive toolbar
            HStack(spacing: 6) {
                if !model.cities.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 4) {
                            ForEach(model.cities) { city in
                                Button {
                                    fireAction(city.actionID)
                                } label: {
                                    HStack(spacing: 3) {
                                        if city.isLocated {
                                            JadeIcon(
                                                name: .locationPin,
                                                size: 9.5,
                                                style: .engraved,
                                                monochromeColor: city.isSelected
                                                    ? Color(red: 0.08, green: 0.07, blue: 0.05)
                                                    : champagneBright
                                            )
                                        }
                                        Text(resolveText(city.name))
                                            .font(.system(size: 10.5, weight: city.isSelected ? .semibold : .medium))
                                            .foregroundStyle(city.isSelected ? Color(red: 0.08, green: 0.07, blue: 0.05) : primaryInk.opacity(0.84))
                                            .lineLimit(1)
                                    }
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3.5)
                                    .background(
                                        city.isSelected
                                            ? AnyShapeStyle(LinearGradient(colors: [champagneBright, champagne], startPoint: .top, endPoint: .bottom))
                                            : AnyShapeStyle(glassFill),
                                        in: Capsule(style: .circular)
                                    )
                                    .overlay(
                                        Capsule(style: .circular)
                                            .strokeBorder(city.isSelected ? Color.clear : hairline, lineWidth: 0.5)
                                    )
                                }
                                .buttonStyle(JadePressableStyle(scale: 0.95))
                                .focusEffectDisabled()
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    Text(resolveText(model.locationName))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(primaryInk)
                    Spacer(minLength: 4)
                }

                if let badge = model.statusBadge, !badge.isEmpty {
                    statusPill(badge)
                }
                if let actionID = model.locateActionID {
                    microIconButton(icon: .locationPin, actionID: actionID, size: 24)
                }
                if let actionID = model.toggleUnitActionID {
                    microTextButton(
                        title: model.temperatureLabel.contains("°F") ? "°F" : "°C",
                        actionID: actionID
                    )
                }
                if let actionID = model.cycleSceneActionID {
                    microIconButton(
                        icon: .regexSparkles,
                        actionID: actionID,
                        size: 24,
                        labelKey: "plugin.weather.action.cycleScene"
                    )
                }
                if let actionID = model.refreshActionID {
                    microIconButton(icon: .refresh, actionID: actionID, size: 24)
                }
            }

            // Hero atmospheric temperature + Solar Arc
            HStack(alignment: .center, spacing: 14) {
                HStack(alignment: .center, spacing: 11) {
                    WeatherGlyphView(
                        condition: model.condition,
                        size: 44,
                        ambientRunning: ambientRunning,
                        reduceMotion: reduceMotion
                    )
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(model.temperatureLabel)
                                .font(.system(size: 36, weight: .semibold, design: .rounded).monospacedDigit())
                                .foregroundStyle(primaryInk)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                                .contentTransition(.numericText())
                            Text(resolveText(model.conditionLabel))
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(champagneBright)
                                .lineLimit(1)
                        }
                        HStack(spacing: 8) {
                            if let hl = model.highLowLabel, !hl.isEmpty {
                                Text(hl)
                                    .font(.system(size: 10.5, weight: .medium, design: .rounded).monospacedDigit())
                                    .foregroundStyle(secondaryInk)
                            }
                            if let feels = model.feelsLikeLabel, !feels.isEmpty {
                                Text(feels)
                                    .font(.system(size: 10.5, weight: .medium))
                                    .foregroundStyle(tertiaryInk)
                            }
                            if let updated = model.updatedLabel, !updated.isEmpty {
                                Text(updated)
                                    .font(.system(size: 10, weight: .medium).monospacedDigit())
                                    .foregroundStyle(tertiaryInk)
                            }
                        }
                    }
                }

                Spacer(minLength: 6)

                if let progress = model.solarProgress {
                    SolarArcProgressView(
                        progress: progress,
                        sunriseLabel: model.sunriseLabel ?? "--:--",
                        sunsetLabel: model.sunsetLabel ?? "--:--",
                        champagne: champagne,
                        amber: amberGlow,
                        ink: tertiaryInk,
                        ambientRunning: ambientRunning,
                        reduceMotion: reduceMotion
                    )
                    .frame(width: 108, height: 50)
                }
            }

            // 6-hour translucent ribbon
            if !slots.isEmpty {
                HStack(spacing: 4) {
                    ForEach(slots) { slot in
                        VStack(spacing: 4) {
                            Text(slot.timeLabel)
                                .font(.system(size: 9.5, weight: .medium).monospacedDigit())
                                .foregroundStyle(tertiaryInk)
                                .lineLimit(1)
                            WeatherGlyphView(
                                condition: slot.condition,
                                size: 15,
                                ambientRunning: false,
                                reduceMotion: true
                            )
                            Text(slot.temperatureLabel)
                                .font(.system(size: 11.5, weight: .semibold, design: .rounded).monospacedDigit())
                                .foregroundStyle(primaryInk)
                                .lineLimit(1)
                            if let chance = slot.precipChance, chance >= 15 {
                                Text("\(chance)%")
                                    .font(.system(size: 8.5, weight: .semibold).monospacedDigit())
                                    .foregroundStyle(aquaRain)
                                    .lineLimit(1)
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 8)
                .background(glassFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(hairline, lineWidth: 0.55)
                )
            }

            // Lower split: 5-day Mercury-style thermal bars + 2×2 telemetry grid
            if !days.isEmpty || !gridMetrics.isEmpty {
                HStack(alignment: .top, spacing: 10) {
                    if !days.isEmpty {
                        VStack(spacing: 6) {
                            ForEach(days) { day in
                                HStack(spacing: 6) {
                                    Text(resolveText(day.dayLabel))
                                        .font(.system(size: 10.5, weight: .medium))
                                        .foregroundStyle(primaryInk.opacity(0.88))
                                        .frame(width: 34, alignment: .leading)
                                        .lineLimit(1)
                                    WeatherGlyphView(
                                        condition: day.condition,
                                        size: 13,
                                        ambientRunning: false,
                                        reduceMotion: true
                                    )
                                    Text(day.lowLabel)
                                        .font(.system(size: 10, weight: .medium, design: .rounded).monospacedDigit())
                                        .foregroundStyle(tertiaryInk)
                                        .frame(width: 26, alignment: .trailing)
                                        .lineLimit(1)
                                    thermalRangeBar(low: day.lowFraction, high: day.highFraction, height: 4.5)
                                    Text(day.highLabel)
                                        .font(.system(size: 10.5, weight: .semibold, design: .rounded).monospacedDigit())
                                        .foregroundStyle(primaryInk)
                                        .frame(width: 26, alignment: .trailing)
                                        .lineLimit(1)
                                }
                            }
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                        .background(glassFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(hairline, lineWidth: 0.55)
                        )
                    }

                    if !gridMetrics.isEmpty {
                        let columns = [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)]
                        LazyVGrid(columns: columns, spacing: 6) {
                            ForEach(gridMetrics) { item in
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 4) {
                                        Circle()
                                            .fill(toneColor(item.tone))
                                            .frame(width: 5, height: 5)
                                        Text(resolveText(item.label))
                                            .font(.system(size: 9.5, weight: .medium))
                                            .foregroundStyle(tertiaryInk)
                                            .lineLimit(1)
                                    }
                                    Text(item.value)
                                        .font(.system(size: 13.5, weight: .semibold, design: .rounded).monospacedDigit())
                                        .foregroundStyle(primaryInk)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.8)
                                    if let detail = item.detail, !detail.isEmpty {
                                        Text(resolveText(detail))
                                            .font(.system(size: 9, weight: .medium))
                                            .foregroundStyle(secondaryInk)
                                            .lineLimit(1)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 8)
                                .background(glassFill, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                                        .strokeBorder(hairline, lineWidth: 0.55)
                                )
                            }
                        }
                        .frame(maxWidth: 196)
                    }
                }
            }
        }
    }

    // MARK: - Subcomponents

    @ViewBuilder
    private func cityTriggerButton(fontSize: CGFloat) -> some View {
        let label = Text(resolveText(model.locationName))
            .font(.system(size: fontSize, weight: .semibold))
            .foregroundStyle(primaryInk.opacity(0.95))
            .lineLimit(1)
        if let actionID = model.nextCityActionID {
            Button {
                fireAction(actionID)
            } label: {
                label
            }
            .buttonStyle(.plain)
            .jadeCursor(.pointer)
            .focusEffectDisabled()
        } else {
            label
        }
    }

    private func statusPill(_ title: String) -> some View {
        HStack(spacing: 3.5) {
            Circle()
                .fill(statusAccent)
                .frame(width: 4.5, height: 4.5)
            Text(resolveText(title))
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(statusAccent)
                .lineLimit(1)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 2.5)
        .background(statusAccent.opacity(0.16), in: Capsule(style: .circular))
    }

    private func microIconButton(
        icon: JadeIconName,
        actionID: String,
        size: CGFloat,
        labelKey: String? = nil
    ) -> some View {
        let label = resolveText(labelKey ?? "designSystem.icon.\(icon.rawValue)")
        return Button {
            fireAction(actionID)
        } label: {
            JadeIcon(name: icon, size: size * 0.54, style: .engraved, monochromeColor: champagneBright)
                .frame(width: size, height: size)
                .background(glassFill, in: Circle())
                .overlay(Circle().strokeBorder(hairline, lineWidth: 0.55))
        }
        .buttonStyle(JadePressableStyle(scale: 0.92))
        .focusEffectDisabled()
        .jadeTooltip(label)
        .accessibilityLabel(label)
    }

    private func microTextButton(title: String, actionID: String) -> some View {
        Button {
            fireAction(actionID)
        } label: {
            Text(title)
                .font(.system(size: 9.5, weight: .bold).monospacedDigit())
                .foregroundStyle(champagneBright)
                .padding(.horizontal, 7)
                .frame(height: 24)
                .background(glassFill, in: Capsule(style: .circular))
                .overlay(Capsule(style: .circular).strokeBorder(hairline, lineWidth: 0.55))
        }
        .buttonStyle(JadePressableStyle(scale: 0.94))
        .focusEffectDisabled()
    }

    private func thermalRangeBar(low: Double, high: Double, height: CGFloat) -> some View {
        let clampedLow = min(0.95, max(0.0, low))
        let clampedHigh = min(1.0, max(clampedLow + 0.08, high))
        return GeometryReader { proxy in
            let totalWidth = max(12, proxy.size.width)
            let fillW = min(totalWidth, max(6, totalWidth * (clampedHigh - clampedLow)))
            let startX = min(clampedLow * totalWidth, max(0, totalWidth - fillW))
            ZStack(alignment: .leading) {
                Capsule(style: .circular)
                    .fill(Color.white.opacity(0.14))
                Capsule(style: .circular)
                    .fill(
                        LinearGradient(
                            colors: [celadonGlow, champagne, amberGlow, cinnabarSoft],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: fillW)
                    .offset(x: startX)
            }
            .clipped()
        }
        .frame(height: height)
    }

    private func toneColor(_ tone: JadeDeclarativeTone) -> Color {
        switch tone {
        case .jade, .emerald: celadonGlow
        case .amber: amberGlow
        case .blue: aquaRain
        case .destructive: cinnabarSoft
        case .muted: secondaryInk
        }
    }

    private func fireAction(_ actionID: String) {
        onAction(
            JadeDeclarativeActionEvent(
                pluginID: pluginID,
                surfaceID: surfaceID,
                actionID: actionID
            )
        )
    }
}
