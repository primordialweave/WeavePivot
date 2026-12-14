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
        .accessibilityLabel("\(resolveText(model.locationName)) \(model.temperatureLabel) \(resolveText(model.conditionLabel))")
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
            Text(resolveText(model.conditionLabel))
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
                    microIconButton(icon: .regexSparkles, actionID: actionID, size: 19)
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
                                .frame(width: 24, alignment: .leading)
                                .lineLimit(1)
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
                                .frame(width: 22, alignment: .trailing)
                                .lineLimit(1)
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
                            microIconButton(icon: .regexSparkles, actionID: actionID, size: 21)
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
                    microIconButton(icon: .regexSparkles, actionID: actionID, size: 24)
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
                        sunriseLabel: model.sunriseLabel ?? "06:12",
                        sunsetLabel: model.sunsetLabel ?? "18:04",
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

    private func microIconButton(icon: JadeIconName, actionID: String, size: CGFloat) -> some View {
        Button {
            fireAction(actionID)
        } label: {
            JadeIcon(name: icon, size: size * 0.54, style: .engraved, monochromeColor: champagneBright)
                .frame(width: size, height: size)
                .background(glassFill, in: Circle())
                .overlay(Circle().strokeBorder(hairline, lineWidth: 0.55))
        }
        .buttonStyle(JadePressableStyle(scale: 0.92))
        .focusEffectDisabled()
        .accessibilityLabel(resolveText("designSystem.icon.\(icon.rawValue)"))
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
            let startX = totalWidth * clampedLow
            let fillW = max(6, totalWidth * (clampedHigh - clampedLow))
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

// MARK: - GPU-Composited Atmospheric Sky Backdrop (Zero TimelineView / Zero Timer)

private struct WeatherAtmosphericSkyView: View {
    let condition: JadeWeatherCondition
    let ambientRunning: Bool
    let reduceMotion: Bool
    let reduceTransparency: Bool
    let compact: Bool

    @State private var driftPhase = false
    @State private var swayPhase = false
    @State private var fallPhase = false
    @State private var farFallPhase = false
    @State private var spinPhase = false
    @State private var shimmerPhase = false

    private var skyGradientColors: [Color] {
        switch condition {
        case .clearDay:
            return [
                Color(red: 0.068, green: 0.168, blue: 0.255),
                Color(red: 0.118, green: 0.258, blue: 0.322),
                Color(red: 0.152, green: 0.242, blue: 0.228)
            ]
        case .clearNight:
            return [
                Color(red: 0.028, green: 0.044, blue: 0.102),
                Color(red: 0.056, green: 0.092, blue: 0.178),
                Color(red: 0.068, green: 0.126, blue: 0.175)
            ]
        case .partlyCloudy:
            return [
                Color(red: 0.084, green: 0.168, blue: 0.226),
                Color(red: 0.126, green: 0.224, blue: 0.268),
                Color(red: 0.102, green: 0.158, blue: 0.180)
            ]
        case .cloudy:
            return [
                Color(red: 0.085, green: 0.122, blue: 0.152),
                Color(red: 0.128, green: 0.176, blue: 0.205),
                Color(red: 0.094, green: 0.132, blue: 0.152)
            ]
        case .fog:
            return [
                Color(red: 0.076, green: 0.138, blue: 0.150),
                Color(red: 0.128, green: 0.214, blue: 0.218),
                Color(red: 0.095, green: 0.156, blue: 0.164)
            ]
        case .rain:
            return [
                Color(red: 0.048, green: 0.098, blue: 0.155),
                Color(red: 0.082, green: 0.152, blue: 0.212),
                Color(red: 0.062, green: 0.118, blue: 0.158)
            ]
        case .snow:
            return [
                Color(red: 0.078, green: 0.145, blue: 0.205),
                Color(red: 0.132, green: 0.212, blue: 0.278),
                Color(red: 0.108, green: 0.172, blue: 0.222)
            ]
        case .thunderstorm:
            return [
                Color(red: 0.046, green: 0.056, blue: 0.126),
                Color(red: 0.092, green: 0.098, blue: 0.198),
                Color(red: 0.064, green: 0.078, blue: 0.132)
            ]
        }
    }

    var body: some View {
        ZStack {
            LinearGradient(
                colors: skyGradientColors,
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            if !reduceTransparency {
                atmosphericEffectsLayer
                    .allowsHitTesting(false)
            }

            // Subtle obsidian lower vignette to guarantee crisp WCAG ink contrast on telemetry rows.
            LinearGradient(
                colors: [Color.clear, Color.black.opacity(0.28)],
                startPoint: .center,
                endPoint: .bottom
            )
            .allowsHitTesting(false)
        }
        .clipped()
        .onAppear {
            syncAnimationLoops()
        }
        .onChange(of: ambientRunning) { _, _ in
            syncAnimationLoops()
        }
        .onChange(of: condition) { _, _ in
            restartLoopsForConditionChange()
        }
    }

    private func syncAnimationLoops() {
        guard ambientRunning && !reduceMotion else {
            driftPhase = false
            swayPhase = false
            fallPhase = false
            farFallPhase = false
            spinPhase = false
            shimmerPhase = false
            return
        }

        let nearFallDuration: Double = switch condition {
        case .snow: 5.2
        case .thunderstorm: 0.72
        case .rain: 0.96
        case .clearNight: 4.8
        default: 2.4
        }

        let farFallDuration: Double = switch condition {
        case .snow: 8.2
        case .thunderstorm: 1.15
        case .rain: 1.55
        default: 3.8
        }

        withAnimation(.easeInOut(duration: 7.2).repeatForever(autoreverses: true)) {
            driftPhase = true
        }
        withAnimation(.easeInOut(duration: 4.4).repeatForever(autoreverses: true)) {
            swayPhase = true
        }
        withAnimation(.linear(duration: nearFallDuration).repeatForever(autoreverses: false)) {
            fallPhase = true
        }
        withAnimation(.linear(duration: farFallDuration).repeatForever(autoreverses: false)) {
            farFallPhase = true
        }
        withAnimation(.linear(duration: 28.0).repeatForever(autoreverses: false)) {
            spinPhase = true
        }
        withAnimation(.easeInOut(duration: condition == .thunderstorm ? 2.6 : 3.1).repeatForever(autoreverses: true)) {
            shimmerPhase = true
        }
    }

    private func restartLoopsForConditionChange() {
        driftPhase = false
        swayPhase = false
        fallPhase = false
        farFallPhase = false
        spinPhase = false
        shimmerPhase = false
        guard ambientRunning && !reduceMotion else { return }
        DispatchQueue.main.async {
            syncAnimationLoops()
        }
    }

    @ViewBuilder
    private var atmosphericEffectsLayer: some View {
        switch condition {
        case .clearDay:
            clearDayAura
        case .clearNight:
            clearNightStarfield
        case .partlyCloudy:
            ZStack {
                clearDayAura.opacity(0.68)
                driftingClouds(opacity: 0.26, tint: Color(red: 0.88, green: 0.95, blue: 0.94))
            }
        case .cloudy:
            ZStack {
                driftingClouds(opacity: 0.32, tint: Color(red: 0.78, green: 0.87, blue: 0.90))
                mistRibbonsLayer(count: 2, maxOpacity: 0.14)
            }
        case .fog:
            mistRibbonsLayer(count: 4, maxOpacity: 0.28)
        case .rain:
            ZStack {
                driftingClouds(opacity: 0.20, tint: Color(red: 0.62, green: 0.80, blue: 0.90))
                parallaxRainCurtains(nearCount: compact ? 10 : 18, farCount: compact ? 7 : 13, storm: false)
                rainHorizonMist
            }
        case .snow:
            ZStack {
                driftingClouds(opacity: 0.16, tint: Color(red: 0.88, green: 0.94, blue: 0.99))
                parallaxSnowCurtains(nearCount: compact ? 9 : 16, farCount: compact ? 8 : 14)
            }
        case .thunderstorm:
            ZStack {
                driftingClouds(opacity: 0.28, tint: Color(red: 0.56, green: 0.60, blue: 0.84))
                parallaxRainCurtains(nearCount: compact ? 12 : 20, farCount: compact ? 8 : 14, storm: true)
                thunderstormLightningLayer
                rainHorizonMist
            }
        }
    }

    // MARK: - Clear Day (Rotating Volumetric Sunbeams + Solar Corona + Jade Bokeh)

    private var clearDayAura: some View {
        GeometryReader { proxy in
            let w = max(80, proxy.size.width)
            let h = max(60, proxy.size.height)
            let sunCenter = CGPoint(x: w * 0.84, y: h * 0.16)
            let raySpan = max(w, h) * (compact ? 0.85 : 0.95)

            ZStack {
                // Rotating volumetric champagne-gold sunbeams
                ZStack {
                    ForEach(0..<8, id: \.self) { idx in
                        Capsule(style: .circular)
                            .fill(
                                LinearGradient(
                                    colors: [
                                        Color(red: 0.99, green: 0.89, blue: 0.60).opacity(shimmerPhase ? 0.20 : 0.11),
                                        Color.clear
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .frame(width: compact ? 10 : 18, height: raySpan * 0.65)
                            .blur(radius: compact ? 5 : 9)
                            .offset(y: raySpan * 0.34)
                            .rotationEffect(.degrees(Double(idx) * 45))
                    }
                }
                .rotationEffect(.degrees(spinPhase ? 360 : 0))
                .position(sunCenter)

                // Breathing solar corona halo
                RadialGradient(
                    colors: [
                        Color(red: 1.00, green: 0.91, blue: 0.66).opacity(shimmerPhase ? 0.54 : 0.34),
                        Color(red: 0.94, green: 0.76, blue: 0.44).opacity(shimmerPhase ? 0.22 : 0.13),
                        Color.clear
                    ],
                    center: UnitPoint(x: 0.84, y: 0.16),
                    startRadius: 3,
                    endRadius: compact ? 96 : 190
                )
                .scaleEffect(shimmerPhase ? 1.08 : 0.96, anchor: .topTrailing)

                // Floating celadon-jade atmospheric bokeh motes
                Circle()
                    .fill(Color(red: 0.39, green: 0.78, blue: 0.68).opacity(0.16))
                    .frame(width: compact ? 92 : 175, height: compact ? 92 : 175)
                    .blur(radius: compact ? 18 : 32)
                    .position(
                        x: w * 0.22 + (driftPhase ? 26 : -18),
                        y: h * 0.74 + (swayPhase ? -12 : 10)
                    )

                Circle()
                    .fill(Color(red: 0.96, green: 0.84, blue: 0.55).opacity(0.12))
                    .frame(width: compact ? 54 : 110, height: compact ? 54 : 110)
                    .blur(radius: compact ? 12 : 22)
                    .position(
                        x: w * 0.56 + (swayPhase ? -18 : 22),
                        y: h * 0.34 + (driftPhase ? 12 : -10)
                    )
            }
        }
    }

    // MARK: - Clear Night (Multi-Tier Twinkling Starfield + Moonlight Halo + Shooting Star)

    private var clearNightStarfield: some View {
        GeometryReader { proxy in
            let w = max(60, proxy.size.width)
            let h = max(60, proxy.size.height)
            let stars: [(CGFloat, CGFloat, CGFloat, Int)] = [
                (0.10, 0.16, 2.3, 0), (0.20, 0.36, 1.5, 1),
                (0.31, 0.14, 2.5, 2), (0.42, 0.28, 1.6, 0),
                (0.53, 0.12, 2.1, 1), (0.64, 0.25, 1.8, 2),
                (0.75, 0.15, 2.4, 0), (0.88, 0.32, 1.7, 1),
                (0.16, 0.56, 1.5, 2), (0.37, 0.48, 1.9, 1),
                (0.58, 0.44, 1.6, 0), (0.79, 0.50, 2.0, 2),
                (0.26, 0.22, 1.4, 0), (0.69, 0.38, 1.5, 1)
            ]
            ZStack {
                // Soft silver-jade lunar aura
                RadialGradient(
                    colors: [
                        Color(red: 0.74, green: 0.86, blue: 0.98).opacity(shimmerPhase ? 0.30 : 0.17),
                        Color(red: 0.40, green: 0.65, blue: 0.78).opacity(0.08),
                        Color.clear
                    ],
                    center: UnitPoint(x: 0.86, y: 0.16),
                    startRadius: 3,
                    endRadius: compact ? 82 : 165
                )

                // Deep indigo-celadon aurora ribbon
                Capsule(style: .circular)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color.clear,
                                Color(red: 0.36, green: 0.76, blue: 0.68).opacity(swayPhase ? 0.16 : 0.08),
                                Color(red: 0.52, green: 0.64, blue: 0.92).opacity(0.12),
                                Color.clear
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: w * 0.96, height: max(18, h * 0.22))
                    .blur(radius: compact ? 14 : 24)
                    .rotationEffect(.degrees(-8))
                    .position(
                        x: w * 0.48 + (driftPhase ? 24 : -24),
                        y: h * 0.26 + (swayPhase ? -6 : 6)
                    )

                // Three-group staggered twinkling stars
                ForEach(Array(stars.enumerated()), id: \.offset) { _, star in
                    let isBright: Bool = switch star.3 {
                    case 0: shimmerPhase
                    case 1: swayPhase
                    default: !shimmerPhase
                    }
                    Circle()
                        .fill(Color(red: 0.96, green: 0.94, blue: 0.86))
                        .frame(width: star.2, height: star.2)
                        .opacity(isBright ? 0.95 : 0.22)
                        .scaleEffect(isBright ? 1.24 : 0.74)
                        .position(x: w * star.0, y: h * star.1)
                }

                // Periodic diagonal meteor gliding across upper sky
                if !reduceMotion {
                    Capsule(style: .circular)
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color.clear,
                                    Color(red: 0.96, green: 0.94, blue: 0.82).opacity(0.75),
                                    Color.white.opacity(0.95)
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: compact ? 28 : 48, height: 1.5)
                        .rotationEffect(.degrees(24))
                        .opacity(fallPhase ? 0.0 : 0.85)
                        .position(
                            x: fallPhase ? w * 1.15 : -w * 0.15,
                            y: fallPhase ? h * 0.52 : h * 0.08
                        )
                }
            }
        }
    }

    // MARK: - Parallax Multi-Strata Drifting Clouds

    private func driftingClouds(opacity: Double, tint: Color) -> some View {
        GeometryReader { proxy in
            let w = max(80, proxy.size.width)
            let h = max(60, proxy.size.height)
            ZStack {
                // Upper bright ridge cloud
                Capsule(style: .circular)
                    .fill(tint.opacity(opacity))
                    .frame(width: w * 0.62, height: max(22, h * 0.25))
                    .blur(radius: compact ? 10 : 18)
                    .position(
                        x: w * 0.52 + (driftPhase ? w * 0.20 : -w * 0.14),
                        y: h * 0.16 + (swayPhase ? -4 : 4)
                    )

                // Mid celadon-slate canopy moving in counter-phase
                Capsule(style: .circular)
                    .fill(tint.opacity(opacity * 0.82))
                    .frame(width: w * 0.52, height: max(18, h * 0.21))
                    .blur(radius: compact ? 9 : 15)
                    .position(
                        x: w * 0.36 + (driftPhase ? -w * 0.18 : w * 0.16),
                        y: h * 0.34 + (swayPhase ? 5 : -5)
                    )

                // Soft lower silver-lining cloud veil
                Capsule(style: .circular)
                    .fill(tint.opacity(opacity * 0.55))
                    .frame(width: w * 0.72, height: max(16, h * 0.17))
                    .blur(radius: compact ? 12 : 20)
                    .position(
                        x: w * 0.64 + (swayPhase ? -w * 0.12 : w * 0.12),
                        y: h * 0.52
                    )
            }
        }
    }

    // MARK: - Layered Celadon Mist Ribbons (Fog / Cloudy)

    private func mistRibbonsLayer(count: Int, maxOpacity: Double) -> some View {
        GeometryReader { proxy in
            let w = max(80, proxy.size.width)
            let h = max(60, proxy.size.height)
            ZStack {
                ForEach(0..<count, id: \.self) { idx in
                    let frac = CGFloat(idx + 1) / CGFloat(count + 1)
                    let dir: CGFloat = idx.isMultiple(of: 2) ? 1 : -1
                    let useDrift = idx.isMultiple(of: 2)
                    let active = useDrift ? driftPhase : swayPhase
                    let travel = compact ? 16.0 : 30.0
                    Capsule(style: .circular)
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color.clear,
                                    Color(red: 0.74, green: 0.92, blue: 0.89).opacity(maxOpacity - Double(idx) * 0.03),
                                    Color(red: 0.86, green: 0.96, blue: 0.94).opacity((maxOpacity - Double(idx) * 0.03) * 0.85),
                                    Color.clear
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: w * 1.05, height: max(14, h * 0.18))
                        .blur(radius: compact ? 8 : 13)
                        .opacity(shimmerPhase == idx.isMultiple(of: 2) ? 1.0 : 0.72)
                        .position(
                            x: w * 0.5 + (active ? dir * travel : -dir * travel),
                            y: h * frac
                        )
                }
            }
        }
    }

    // MARK: - Seamless Dual-Band Parallax Slanted Rain Curtains

    private func parallaxRainCurtains(nearCount: Int, farCount: Int, storm: Bool) -> some View {
        GeometryReader { proxy in
            let w = max(80, proxy.size.width)
            let h = max(60, proxy.size.height)
            let bandW = w * 1.42
            let bandH = h * 1.42
            let slant: Double = storm ? 18 : 13

            ZStack {
                // Far depth rain curtain (slower, finer)
                dualBandScrollingCurtain(bandW: bandW, bandH: bandH, phase: farFallPhase, swayOffset: 0) {
                    rainBand(count: farCount, width: bandW, height: bandH, streakHeight: compact ? 11 : 15, streakWidth: 0.95, maxOpacity: storm ? 0.34 : 0.28, seedShift: 19)
                }
                .rotationEffect(.degrees(slant))

                // Near crisp rain curtain (faster, brighter)
                dualBandScrollingCurtain(bandW: bandW, bandH: bandH, phase: fallPhase, swayOffset: 0) {
                    rainBand(count: nearCount, width: bandW, height: bandH, streakHeight: compact ? 16 : 24, streakWidth: 1.4, maxOpacity: storm ? 0.68 : 0.56, seedShift: 53)
                }
                .rotationEffect(.degrees(slant))
            }
            .frame(width: w, height: h)
        }
    }

    private func rainBand(
        count: Int,
        width: CGFloat,
        height: CGFloat,
        streakHeight: CGFloat,
        streakWidth: CGFloat,
        maxOpacity: Double,
        seedShift: Int
    ) -> some View {
        ZStack {
            ForEach(0..<count, id: \.self) { idx in
                let xFrac = (CGFloat(idx) + 0.5) / CGFloat(count)
                let jitter = CGFloat(((idx * 29 + seedShift) % 17) - 8) / 140.0
                let yFrac = CGFloat((idx * 41 + seedShift * 7) % 100) / 100.0
                Capsule(style: .circular)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color.clear,
                                Color(red: 0.64, green: 0.87, blue: 0.98).opacity(idx.isMultiple(of: 2) ? maxOpacity : maxOpacity * 0.62)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: streakWidth, height: streakHeight)
                    .position(
                        x: width * min(0.98, max(0.02, xFrac + jitter)),
                        y: height * yFrac
                    )
            }
        }
        .frame(width: width, height: height)
    }

    private var rainHorizonMist: some View {
        VStack {
            Spacer(minLength: 0)
            LinearGradient(
                colors: [
                    Color.clear,
                    Color(red: 0.52, green: 0.80, blue: 0.92).opacity(shimmerPhase ? 0.16 : 0.08)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: compact ? 22 : 38)
        }
    }

    // MARK: - Seamless Dual-Band Parallax Drifting Snow Curtains

    private func parallaxSnowCurtains(nearCount: Int, farCount: Int) -> some View {
        GeometryReader { proxy in
            let w = max(80, proxy.size.width)
            let h = max(60, proxy.size.height)
            let bandW = w + 36
            let bandH = max(72, h)

            ZStack {
                // Far soft snow dust
                dualBandScrollingCurtain(
                    bandW: bandW,
                    bandH: bandH,
                    phase: farFallPhase,
                    swayOffset: reduceMotion ? 0 : (swayPhase ? -9 : 9)
                ) {
                    snowBand(count: farCount, width: bandW, height: bandH, minSize: 1.8, maxSize: 2.8, maxOpacity: 0.52, seedShift: 13)
                }

                // Near luminous snowflakes
                dualBandScrollingCurtain(
                    bandW: bandW,
                    bandH: bandH,
                    phase: fallPhase,
                    swayOffset: reduceMotion ? 0 : (swayPhase ? 12 : -12)
                ) {
                    snowBand(count: nearCount, width: bandW, height: bandH, minSize: 2.8, maxSize: 4.8, maxOpacity: 0.88, seedShift: 47)
                }
            }
            .frame(width: w, height: h)
        }
    }

    private func snowBand(
        count: Int,
        width: CGFloat,
        height: CGFloat,
        minSize: CGFloat,
        maxSize: CGFloat,
        maxOpacity: Double,
        seedShift: Int
    ) -> some View {
        ZStack {
            ForEach(0..<count, id: \.self) { idx in
                let xFrac = (CGFloat(idx) + 0.5) / CGFloat(count)
                let yFrac = CGFloat((idx * 37 + seedShift * 5) % 100) / 100.0
                let sizeRatio = CGFloat((idx * 19 + seedShift) % 10) / 9.0
                let flakeSize = minSize + (maxSize - minSize) * sizeRatio
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                Color.white.opacity(maxOpacity),
                                Color(red: 0.82, green: 0.93, blue: 1.0).opacity(maxOpacity * 0.25)
                            ],
                            center: .center,
                            startRadius: 0,
                            endRadius: flakeSize * 0.65
                        )
                    )
                    .frame(width: flakeSize, height: flakeSize)
                    .position(x: width * xFrac, y: height * yFrac)
            }
        }
        .frame(width: width, height: height)
    }

    /// Seamless infinite vertical scroll: stacks two identical particle bands at `-bandH` and `0`
    /// and translates both downward by `+bandH` so loop-wrap positions are pixel-identical (zero pop).
    private func dualBandScrollingCurtain<Content: View>(
        bandW: CGFloat,
        bandH: CGFloat,
        phase: Bool,
        swayOffset: CGFloat,
        @ViewBuilder content: () -> Content
    ) -> some View {
        let travelY: CGFloat = reduceMotion ? 0 : (phase ? bandH : 0)
        return ZStack {
            content()
                .offset(y: -bandH)
            content()
        }
        .frame(width: bandW, height: bandH)
        .offset(x: swayOffset, y: travelY)
    }

    // MARK: - Thunderstorm Forked Lightning + Cloud Illumination

    private var thunderstormLightningLayer: some View {
        GeometryReader { proxy in
            let w = max(80, proxy.size.width)
            let h = max(60, proxy.size.height)
            ZStack {
                // Atmospheric cloud flash illumination
                RadialGradient(
                    colors: [
                        Color(red: 0.99, green: 0.90, blue: 0.64).opacity(shimmerPhase ? 0.34 : 0.02),
                        Color(red: 0.68, green: 0.74, blue: 0.98).opacity(shimmerPhase ? 0.16 : 0.0),
                        Color.clear
                    ],
                    center: UnitPoint(x: 0.74, y: 0.18),
                    startRadius: 4,
                    endRadius: compact ? 86 : 175
                )

                // Forked atmospheric sky bolt
                ForkedSkyLightningShape()
                    .stroke(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.95),
                                Color(red: 0.99, green: 0.88, blue: 0.56).opacity(0.85),
                                Color.clear
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        style: StrokeStyle(lineWidth: compact ? 1.4 : 1.9, lineCap: .round, lineJoin: .round)
                    )
                    .frame(width: compact ? 28 : 54, height: compact ? 52 : 108)
                    .blur(radius: 0.4)
                    .opacity(shimmerPhase ? 0.88 : 0.0)
                    .position(x: w * 0.74, y: h * 0.30)
            }
        }
    }
}

// MARK: - Bespoke Pure-SwiftUI Animated Weather Emblem (`JUI-07` / Zero SF Symbols)

private struct WeatherGlyphView: View {
    let condition: JadeWeatherCondition
    let size: CGFloat
    let ambientRunning: Bool
    let reduceMotion: Bool

    @State private var spinning = false
    @State private var pulse = false
    @State private var dropCycle = false

    private var sunGold: Color { Color(red: 0.972, green: 0.816, blue: 0.455) }
    private var sunCore: Color { Color(red: 0.996, green: 0.918, blue: 0.690) }
    private var cloudTop: Color { Color(red: 0.925, green: 0.955, blue: 0.950) }
    private var cloudBase: Color { Color(red: 0.675, green: 0.785, blue: 0.805) }
    private var rainCyan: Color { Color(red: 0.485, green: 0.825, blue: 0.960) }
    private var moonSilver: Color { Color(red: 0.935, green: 0.915, blue: 0.815) }

    private var animated: Bool { ambientRunning && !reduceMotion }

    var body: some View {
        ZStack {
            switch condition {
            case .clearDay:
                sunEmblem(scale: 1.0)
            case .clearNight:
                crescentMoonEmblem
            case .partlyCloudy:
                ZStack {
                    sunEmblem(scale: 0.66)
                        .offset(x: size * 0.16, y: -size * 0.14)
                    cloudSilhouette(scale: 0.84)
                        .offset(x: -size * 0.06 + (pulse ? size * 0.04 : -size * 0.03), y: size * 0.12)
                }
            case .cloudy:
                ZStack {
                    cloudSilhouette(scale: 0.72)
                        .opacity(0.68)
                        .offset(x: size * 0.14 + (pulse ? -size * 0.05 : size * 0.04), y: -size * 0.10)
                    cloudSilhouette(scale: 0.88)
                        .offset(x: -size * 0.06 + (pulse ? size * 0.04 : -size * 0.04), y: size * 0.08)
                }
            case .fog:
                VStack(spacing: size * 0.08) {
                    cloudSilhouette(scale: 0.76)
                        .offset(x: pulse ? size * 0.03 : -size * 0.03)
                    VStack(spacing: size * 0.07) {
                        Capsule()
                            .fill(cloudTop.opacity(0.78))
                            .frame(width: size * 0.76, height: max(1.4, size * 0.075))
                            .offset(x: pulse ? -size * 0.06 : size * 0.06)
                        Capsule()
                            .fill(cloudBase.opacity(0.64))
                            .frame(width: size * 0.56, height: max(1.4, size * 0.075))
                            .offset(x: pulse ? size * 0.07 : -size * 0.07)
                    }
                }
            case .rain:
                VStack(spacing: size * 0.04) {
                    cloudSilhouette(scale: 0.84)
                        .offset(y: pulse ? -size * 0.025 : size * 0.015)
                    HStack(spacing: size * 0.13) {
                        ForEach(0..<3, id: \.self) { idx in
                            let travel = size * 0.20
                            let phaseY: CGFloat = animated
                                ? (dropCycle ? travel : -travel * 0.45)
                                : (idx == 1 ? size * 0.05 : 0)
                            Capsule()
                                .fill(rainCyan)
                                .frame(width: max(1.5, size * 0.08), height: max(3.5, size * 0.21))
                                .rotationEffect(.degrees(15))
                                .offset(y: phaseY + (idx == 1 ? size * 0.04 : 0))
                                .opacity(animated ? (dropCycle ? 0.25 : 0.96) : 0.92)
                        }
                    }
                    .frame(height: size * 0.30)
                    .clipped()
                }
            case .snow:
                VStack(spacing: size * 0.05) {
                    cloudSilhouette(scale: 0.82)
                        .offset(y: pulse ? -size * 0.02 : size * 0.02)
                    HStack(spacing: size * 0.14) {
                        ForEach(0..<3, id: \.self) { idx in
                            let dir: CGFloat = idx.isMultiple(of: 2) ? 1 : -1
                            Circle()
                                .fill(Color.white.opacity(0.94))
                                .frame(width: max(2.2, size * 0.13), height: max(2.2, size * 0.13))
                                .offset(
                                    x: animated ? (pulse ? dir * size * 0.04 : -dir * size * 0.04) : 0,
                                    y: animated ? (dropCycle ? size * 0.14 : -size * 0.08) : (idx == 1 ? size * 0.06 : 0)
                                )
                                .opacity(animated ? (dropCycle ? 0.35 : 0.98) : 0.92)
                        }
                    }
                    .frame(height: size * 0.30)
                    .clipped()
                }
            case .thunderstorm:
                VStack(spacing: size * 0.02) {
                    cloudSilhouette(scale: 0.84)
                        .offset(y: pulse ? -size * 0.02 : size * 0.02)
                    ZStack {
                        LightningBoltShape()
                            .fill(sunCore.opacity(pulse ? 0.55 : 0.08))
                            .frame(width: size * 0.34, height: size * 0.38)
                            .blur(radius: 2.5)
                        LightningBoltShape()
                            .fill(pulse ? sunCore : sunGold)
                            .frame(width: size * 0.30, height: size * 0.34)
                            .scaleEffect(pulse ? 1.09 : 0.94)
                    }
                }
            }
        }
        .frame(width: size, height: size)
        .onAppear { syncAnimations() }
        .onChange(of: ambientRunning) { _, _ in syncAnimations() }
        .onChange(of: condition) { _, _ in restartAnimations() }
    }

    private func syncAnimations() {
        guard animated else {
            spinning = false
            pulse = false
            dropCycle = false
            return
        }
        if condition == .clearDay || condition == .partlyCloudy {
            withAnimation(.linear(duration: 22).repeatForever(autoreverses: false)) {
                spinning = true
            }
        } else {
            spinning = false
        }
        withAnimation(.easeInOut(duration: condition == .thunderstorm ? 1.35 : 2.6).repeatForever(autoreverses: true)) {
            pulse = true
        }
        if condition == .rain || condition == .snow {
            withAnimation(.linear(duration: condition == .rain ? 0.82 : 1.75).repeatForever(autoreverses: false)) {
                dropCycle = true
            }
        } else {
            dropCycle = false
        }
    }

    private func restartAnimations() {
        spinning = false
        pulse = false
        dropCycle = false
        guard animated else { return }
        DispatchQueue.main.async {
            syncAnimations()
        }
    }

    private func sunEmblem(scale: CGFloat) -> some View {
        let s = size * scale
        return ZStack {
            Circle()
                .fill(sunGold.opacity(pulse ? 0.30 : 0.14))
                .frame(width: s * 0.86, height: s * 0.86)
                .blur(radius: max(2, s * 0.10))
                .scaleEffect(pulse ? 1.08 : 0.94)

            ZStack {
                ForEach(0..<8, id: \.self) { idx in
                    Capsule()
                        .fill(sunGold.opacity(0.86))
                        .frame(width: max(1.2, s * 0.075), height: max(2.4, s * 0.17))
                        .offset(y: -s * 0.39)
                        .rotationEffect(.degrees(Double(idx) * 45))
                }
            }
            .rotationEffect(.degrees(spinning ? 360 : 0))

            Circle()
                .fill(
                    RadialGradient(
                        colors: [sunCore, sunGold],
                        center: .topLeading,
                        startRadius: 1,
                        endRadius: s * 0.34
                    )
                )
                .frame(width: s * 0.48, height: s * 0.48)
                .scaleEffect(pulse ? 1.04 : 0.97)
        }
        .frame(width: s, height: s)
    }

    private var crescentMoonEmblem: some View {
        ZStack {
            CrescentMoonShape()
                .fill(
                    LinearGradient(
                        colors: [moonSilver, Color(red: 0.78, green: 0.82, blue: 0.90)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: size * 0.68, height: size * 0.68)
                .rotationEffect(.degrees(pulse ? 5 : -4))

            Circle()
                .fill(sunCore.opacity(pulse ? 0.98 : 0.35))
                .frame(width: max(2, size * 0.12), height: max(2, size * 0.12))
                .scaleEffect(pulse ? 1.25 : 0.78)
                .offset(x: size * 0.28, y: -size * 0.24)
        }
    }

    private func cloudSilhouette(scale: CGFloat) -> some View {
        let w = size * scale
        let h = w * 0.62
        return ZStack(alignment: .bottom) {
            Circle()
                .fill(cloudTop)
                .frame(width: w * 0.44, height: w * 0.44)
                .offset(x: -w * 0.12, y: -h * 0.16)
            Circle()
                .fill(cloudTop.opacity(0.94))
                .frame(width: w * 0.34, height: w * 0.34)
                .offset(x: w * 0.16, y: -h * 0.10)
            Capsule(style: .circular)
                .fill(
                    LinearGradient(
                        colors: [cloudTop, cloudBase],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: w * 0.86, height: h * 0.56)
        }
        .frame(width: w, height: h)
    }
}

private struct CrescentMoonShape: Shape {
    func path(in rect: CGRect) -> Path {
        let r = min(rect.width, rect.height) * 0.48
        let center = CGPoint(x: rect.midX, y: rect.midY)
        var path = Path()
        path.addArc(
            center: center,
            radius: r,
            startAngle: .degrees(-52),
            endAngle: .degrees(142),
            clockwise: false
        )
        let innerCenter = CGPoint(x: center.x + r * 0.34, y: center.y - r * 0.22)
        path.addArc(
            center: innerCenter,
            radius: r * 0.82,
            startAngle: .degrees(126),
            endAngle: .degrees(-68),
            clockwise: true
        )
        path.closeSubpath()
        return path
    }
}

private struct LightningBoltShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX + rect.width * 0.58, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.minX + rect.width * 0.12, y: rect.minY + rect.height * 0.54))
        p.addLine(to: CGPoint(x: rect.minX + rect.width * 0.48, y: rect.minY + rect.height * 0.54))
        p.addLine(to: CGPoint(x: rect.minX + rect.width * 0.32, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX + rect.width * 0.88, y: rect.minY + rect.height * 0.40))
        p.addLine(to: CGPoint(x: rect.minX + rect.width * 0.54, y: rect.minY + rect.height * 0.40))
        p.closeSubpath()
        return p
    }
}

private struct ForkedSkyLightningShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        // Main jagged sky bolt
        p.move(to: CGPoint(x: rect.minX + rect.width * 0.56, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.minX + rect.width * 0.36, y: rect.minY + rect.height * 0.28))
        p.addLine(to: CGPoint(x: rect.minX + rect.width * 0.54, y: rect.minY + rect.height * 0.46))
        p.addLine(to: CGPoint(x: rect.minX + rect.width * 0.28, y: rect.minY + rect.height * 0.78))
        p.addLine(to: CGPoint(x: rect.minX + rect.width * 0.40, y: rect.maxY))
        // Secondary side fork
        p.move(to: CGPoint(x: rect.minX + rect.width * 0.54, y: rect.minY + rect.height * 0.46))
        p.addLine(to: CGPoint(x: rect.minX + rect.width * 0.76, y: rect.minY + rect.height * 0.68))
        return p
    }
}

// MARK: - Sculptural Sunrise -> Sunset Solar Arc

private struct SolarArcProgressView: View {
    let progress: Double
    let sunriseLabel: String
    let sunsetLabel: String
    let champagne: Color
    let amber: Color
    let ink: Color
    let ambientRunning: Bool
    let reduceMotion: Bool

    @State private var glowPulse = false

    var body: some View {
        let clamped = min(1.0, max(0.0, progress))
        VStack(spacing: 3) {
            GeometryReader { proxy in
                let w = max(40, proxy.size.width)
                let h = max(20, proxy.size.height)
                let radius = min(w * 0.44, h * 0.86)
                let center = CGPoint(x: w * 0.5, y: h - 3)
                let angle = Double.pi * (1.0 - clamped)
                let sunX = center.x + CGFloat(cos(angle)) * radius
                let sunY = center.y - CGFloat(sin(angle)) * radius

                ZStack {
                    // Horizon line
                    Path { p in
                        p.move(to: CGPoint(x: center.x - radius - 4, y: center.y))
                        p.addLine(to: CGPoint(x: center.x + radius + 4, y: center.y))
                    }
                    .stroke(Color.white.opacity(0.18), lineWidth: 0.7)

                    // Full dashed solar trajectory
                    Path { p in
                        p.addArc(
                            center: center,
                            radius: radius,
                            startAngle: .degrees(180),
                            endAngle: .degrees(0),
                            clockwise: false
                        )
                    }
                    .stroke(
                        Color.white.opacity(0.22),
                        style: StrokeStyle(lineWidth: 1.2, lineCap: .round, dash: [2.5, 3])
                    )

                    // Elapsed champagne-amber arc
                    Path { p in
                        p.addArc(
                            center: center,
                            radius: radius,
                            startAngle: .degrees(180),
                            endAngle: .degrees(180 + 180 * clamped),
                            clockwise: false
                        )
                    }
                    .stroke(
                        LinearGradient(colors: [champagne, amber], startPoint: .leading, endPoint: .trailing),
                        style: StrokeStyle(lineWidth: 1.8, lineCap: .round)
                    )

                    // Breathing solar bead halo
                    Circle()
                        .fill(amber.opacity(glowPulse ? 0.44 : 0.22))
                        .frame(width: 12, height: 12)
                        .scaleEffect(glowPulse ? 1.22 : 0.90)
                        .position(x: sunX, y: sunY)
                    Circle()
                        .fill(champagne)
                        .frame(width: 5.5, height: 5.5)
                        .position(x: sunX, y: sunY)
                }
            }
            .frame(height: 34)

            HStack {
                Text(sunriseLabel)
                    .font(.system(size: 8.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(ink)
                Spacer(minLength: 4)
                Text(sunsetLabel)
                    .font(.system(size: 8.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(ink)
            }
        }
        .onAppear { syncGlow() }
        .onChange(of: ambientRunning) { _, _ in syncGlow() }
    }

    private func syncGlow() {
        guard ambientRunning && !reduceMotion else {
            glowPulse = false
            return
        }
        withAnimation(.easeInOut(duration: 2.8).repeatForever(autoreverses: true)) {
            glowPulse = true
        }
    }
}
