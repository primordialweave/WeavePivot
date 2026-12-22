import AppKit
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - Wanxiang (万象) 4-Size Full-Bleed Horological Bento Matrix (`1×1 · 2×1 · 1×2 · 2×2`)

extension JadeObsidianWeatherDeckView {

    @ViewBuilder
    var bentoObservatoryMatrix: some View {
        let p = activePalette
        let c = chroma

        GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height
            let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
            let usesChamferCrown = !p.isCeladon && (model.layout == .canvas2x2 || model.layout == .tall1x2) && model.refreshActionID != nil

            ZStack(alignment: .topTrailing) {
                if p.isCeladon {
                    JadeInstrumentCeladonShell(
                        shape: shape,
                        palette: p,
                        isHighlighted: isDeckHovered,
                        brushedGoldOutline: true,
                        rimThickness: 4.4
                    )
                } else {
                    JadeInstrumentObsidianShell(
                        palette: p,
                        cornerRadius: 20,
                        chamferTopRight: usesChamferCrown ? 18 : 0,
                        showsCornerScrews: true,
                        grainSeed: 0x7765_6174_0808
                    )
                }

                CelestialZenithAtmosphereView(chroma: c, reduceTransparency: reduceTransparency)
                    .clipShape(shape)

                if usesChamferCrown, let refreshID = model.refreshActionID {
                    JadeInstrumentKnurledWheel(
                        width: 15,
                        height: 6.5,
                        pattern: .verticalRibs,
                        showsStemCollar: true,
                        palette: p,
                        tooltip: resolveText("plugin.weather.action.refresh")
                    ) {
                        fireAction(refreshID)
                    }
                    .rotationEffect(.degrees(45))
                    .offset(x: -2.0, y: 3.4)
                    .zIndex(3)
                }

                Group {
                    switch model.layout {
                    case .compact1x1:
                        compact1x1SundialView(palette: p, chroma: c, size: proxy.size)
                    case .wide2x1:
                        wide2x1SundialView(palette: p, chroma: c, height: h)
                    case .tall1x2:
                        tall1x2SundialView(palette: p, chroma: c)
                    case .canvas2x2:
                        canvas2x2ObservatoryView(palette: p, chroma: c, compactH: h < 230)
                    case .compartment:
                        EmptyView()
                    }
                }
                .padding(.horizontal, min(w, h) < 115 ? 7 : 11)
                .padding(.vertical, min(w, h) < 115 ? 7 : 10)
                .frame(width: w, height: h, alignment: .topLeading)
            }
            .frame(width: w, height: h)
            .clipShape(shape)
        }
    }

    // MARK: - 1×1 Pocket Celestial Sundial (3D Flip to 4-Quadrant Telemetry Cross)

    private func compact1x1SundialView(palette p: JadeInstrumentPalette, chroma c: WeatherConditionChroma, size: CGSize) -> some View {
        CelestialFlipDeckContainer(
            isFlipped: isCompactFlipped,
            reduceMotion: reduceMotion
        ) {
            compact1x1FrontFace(palette: p, chroma: c, compact: min(size.width, size.height) < 116)
        } back: {
            compact1x1BackFace(palette: p, chroma: c, compact: min(size.width, size.height) < 116)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture {
            guard Self.compact1x1AllowsFlip(model: model) else { return }
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            withAnimation(JadeMotion.resolve(JadeMotion.spatial, reduceMotion: reduceMotion)) {
                isCompactFlipped.toggle()
            }
        }
    }

    private func compact1x1FrontFace(palette p: JadeInstrumentPalette, chroma c: WeatherConditionChroma, compact: Bool) -> some View {
        ZStack {
            CelestialSundialVaultRing(
                progress: resolvedSolarProgress,
                palette: p,
                arcStartColor: c.accent,
                arcEndColor: c.secondaryAccent,
                dashedTrackOnly: isOfflineOrError
            )
            .padding(compact ? 0 : 1)

            VStack(spacing: compact ? 0.5 : 1.5) {
                HStack(spacing: 3.5) {
                    JadeInstrumentJewel(tone: statusJewelTone, palette: p, diameter: 4.5, lit: !isOfflineOrError, colletRing: false)
                    Text(resolveText(model.locationName))
                        .font(.system(size: compact ? 8.6 : 9.4, weight: .semibold, design: .rounded))
                        .foregroundStyle(p.secondaryInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.74)
                }

                Text(model.temperatureLabel)
                    .font(.system(size: compact ? 20 : 24, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(p.isCeladon && !p.isDark ? p.primaryInk : p.goldCream)
                    .lineLimit(1)
                    .minimumScaleFactor(0.56)
                    .contentTransition(.numericText())

                compact1x1BottomCaption(chroma: c, compact: compact)
            }
            .padding(compact ? 11 : 14)
        }
    }

    private func compact1x1BottomCaption(chroma c: WeatherConditionChroma, compact: Bool) -> some View {
        let conditionText = resolveText(model.conditionLabel)
        let summary: String = {
            if let compactRange = compactHighLow, !compactRange.isEmpty {
                return "\(conditionText) · \(compactRange)"
            }
            return conditionText
        }()
        return Text(summary)
            .font(.system(size: compact ? 7.6 : 8.4, weight: .semibold, design: .rounded).monospacedDigit())
            .foregroundStyle(c.accent)
            .lineLimit(1)
            .minimumScaleFactor(0.66)
    }

    private func compact1x1BackFace(palette p: JadeInstrumentPalette, chroma c: WeatherConditionChroma, compact: Bool) -> some View {
        let quadMetrics = Array(model.metrics.prefix(4))
        return VStack(spacing: compact ? 3 : 4.5) {
            HStack(spacing: 4) {
                Text(resolveText(model.locationName))
                    .font(.system(size: 9.2, weight: .bold, design: .rounded))
                    .foregroundStyle(p.isCeladon && !p.isDark ? p.primaryInk : p.goldCream)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Spacer(minLength: 2)
                JadeInstrumentJewel(tone: statusJewelTone, palette: p, diameter: 4.5, lit: !isOfflineOrError, colletRing: true)
            }

            Rectangle().fill(p.silkRule).frame(height: 0.6)

            if !quadMetrics.isEmpty {
                let columns = [GridItem(.flexible(), spacing: 4), GridItem(.flexible(), spacing: 4)]
                LazyVGrid(columns: columns, alignment: .leading, spacing: compact ? 2.5 : 4) {
                    ForEach(quadMetrics) { item in
                        VStack(alignment: .leading, spacing: 0.5) {
                            Text(resolveText(item.label))
                                .font(.system(size: 7.2, weight: .medium, design: .rounded))
                                .foregroundStyle(p.tertiaryInk)
                                .lineLimit(1)
                            Text(item.value)
                                .font(.system(size: 9.2, weight: .bold, design: .rounded).monospacedDigit())
                                .foregroundStyle(p.primaryInk)
                                .lineLimit(1)
                                .minimumScaleFactor(0.72)
                        }
                    }
                }
            } else {
                Spacer(minLength: 0)
                Text(resolveText(model.conditionLabel))
                    .font(.system(size: 9.6, weight: .medium))
                    .foregroundStyle(p.secondaryInk)
                    .lineLimit(1)
            }

            Spacer(minLength: 0)

            compact1x1BackActionBar(palette: p)
        }
        .padding(.horizontal, 2)
        .padding(.vertical, 1)
    }

    @ViewBuilder
    private func compact1x1BackActionBar(palette p: JadeInstrumentPalette) -> some View {
        let primaryID = isOfflineOrError
            ? (model.refreshActionID ?? model.nextCityActionID)
            : (model.nextCityActionID ?? model.refreshActionID)
        let primaryIcon: JadeIconName = isOfflineOrError ? .refresh : .swapHorizontal
        let primaryLabelKey = isOfflineOrError ? "designSystem.icon.refresh" : "designSystem.icon.swapHorizontal"

        if let actionID = primaryID {
            Button {
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                fireAction(actionID)
            } label: {
                HStack(spacing: 3.5) {
                    JadeIcon(name: primaryIcon, size: 8.8, style: .engraved, monochromeColor: p.goldBronzeShadow)
                    Text(resolveText(primaryLabelKey))
                        .font(.system(size: 8.2, weight: .bold, design: .rounded))
                        .foregroundStyle(p.goldBronzeShadow)
                        .lineLimit(1)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(
                    Capsule(style: .continuous)
                        .fill(p.brushedGoldVertical)
                        .overlay(Capsule(style: .continuous).strokeBorder(p.goldCream.opacity(0.82), lineWidth: 0.55))
                )
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()
        }
    }

    // MARK: - 2×1 Horizon Sundial & Golden Mercury Filaments

    private func wide2x1SundialView(palette p: JadeInstrumentPalette, chroma c: WeatherConditionChroma, height: CGFloat) -> some View {
        let slots = Array(model.hourly.prefix(4))
        let fractions = Self.hourlyFilamentFractions(for: slots)
        let compactH = height < 120

        return HStack(alignment: .center, spacing: 7) {
            VStack(alignment: .leading, spacing: compactH ? 1.5 : 3) {
                HStack(spacing: 4) {
                    JadeInstrumentJewel(tone: statusJewelTone, palette: p, diameter: 4.8, lit: !isOfflineOrError, colletRing: true)
                    cityTriggerButton(fontSize: 10.2, palette: p)
                }

                HStack(alignment: .center, spacing: 4.5) {
                    Text(model.temperatureLabel)
                        .font(.system(size: compactH ? 21 : 25, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(p.isCeladon && !p.isDark ? p.primaryInk : p.goldCream)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .contentTransition(.numericText())

                    CelestialWeatherGlyphView(
                        condition: model.condition,
                        size: compactH ? 15.5 : 18.5,
                        accent: c.accent,
                        cloudStroke: c.cloudStroke,
                        cloudFill: c.cloudFill
                    )
                }

                HStack(spacing: 3.5) {
                    Text(resolveText(model.conditionLabel))
                        .font(.system(size: 8.8, weight: .medium))
                        .foregroundStyle(p.secondaryInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    if let range = compactHighLow, !range.isEmpty {
                        Text(range)
                            .font(.system(size: 8.4, weight: .semibold, design: .rounded).monospacedDigit())
                            .foregroundStyle(c.accent)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }
            }
            .frame(width: 82, alignment: .leading)

            // Vertical brushed-gold meridian bridge
            Rectangle()
                .fill(
                    LinearGradient(
                        colors: [p.goldDeep.opacity(0.30), p.goldLight.opacity(0.85), p.goldDeep.opacity(0.30)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: 1.1)
                .padding(.vertical, 4)

            if !slots.isEmpty {
                HStack(alignment: .bottom, spacing: 1.5) {
                    ForEach(Array(slots.enumerated()), id: \.element.id) { index, slot in
                        let frac = index < fractions.count ? fractions[index] : 0.55
                        let maxBar: CGFloat = compactH ? 24 : 34
                        let filamentH = max(9, min(maxBar, CGFloat(9.0 + frac * Double(maxBar - 9))))
                        VStack(spacing: 2.5) {
                            Spacer(minLength: 0)
                            Text(slot.temperatureLabel)
                                .font(.system(size: 9.0, weight: .bold, design: .rounded).monospacedDigit())
                                .foregroundStyle(p.primaryInk)
                                .lineLimit(1)
                                .minimumScaleFactor(0.78)

                            ZStack(alignment: .top) {
                                Capsule(style: .circular)
                                    .fill(
                                        LinearGradient(
                                            colors: [c.accent, c.accent.opacity(0.24)],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        )
                                    )
                                    .frame(width: 2.2, height: filamentH)

                                Circle()
                                    .fill(p.goldCream)
                                    .frame(width: 4.5, height: 4.5)
                                    .offset(y: -1.5)
                            }
                            .frame(height: maxBar + 2, alignment: .bottom)

                            Text(slot.timeLabel)
                                .font(.system(size: 7.4, weight: .medium, design: .rounded).monospacedDigit())
                                .foregroundStyle(p.tertiaryInk)
                                .lineLimit(1)
                                .minimumScaleFactor(0.72)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    }
                }
                .padding(.horizontal, 4)
                .padding(.vertical, 5)
                .background {
                    JadeInstrumentRecessedWell(shape: RoundedRectangle(cornerRadius: 10, style: .continuous), palette: p, overhangHeight: 3.0)
                }
            } else {
                Spacer(minLength: 0)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            hoverCornerActionBar(compact: true, palette: p)
        }
    }

    // MARK: - 1×2 Vertical Observatory Slip

    private func tall1x2SundialView(palette p: JadeInstrumentPalette, chroma c: WeatherConditionChroma) -> some View {
        let days = Array(model.daily.prefix(3))
        return VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 5) {
                JadeInstrumentJewel(tone: statusJewelTone, palette: p, diameter: 5, lit: !isOfflineOrError, colletRing: true)
                cityTriggerButton(fontSize: 10.6, palette: p)
                Spacer(minLength: 2)
                CelestialWeatherGlyphView(
                    condition: model.condition,
                    size: 18,
                    accent: c.accent,
                    cloudStroke: c.cloudStroke,
                    cloudFill: c.cloudFill
                )
            }
            .padding(.trailing, model.refreshActionID != nil ? 16 : 0)

            VStack(alignment: .leading, spacing: 2) {
                Text(model.temperatureLabel)
                    .font(.system(size: 28, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(p.isCeladon && !p.isDark ? p.primaryInk : p.goldCream)
                    .lineLimit(1)
                    .minimumScaleFactor(0.70)
                    .contentTransition(.numericText())
                HStack(spacing: 4) {
                    Text(resolveText(model.conditionLabel))
                        .font(.system(size: 9.8, weight: .medium))
                        .foregroundStyle(p.secondaryInk)
                        .lineLimit(1)
                    if let range = compactHighLow, !range.isEmpty {
                        Text(range)
                            .font(.system(size: 9.2, weight: .semibold, design: .rounded).monospacedDigit())
                            .foregroundStyle(c.accent)
                            .lineLimit(1)
                    }
                }
            }

            Rectangle().fill(p.silkRule).frame(height: 0.7)

            if !days.isEmpty {
                VStack(spacing: 6) {
                    ForEach(days) { day in
                        HStack(spacing: 3) {
                            Text(resolveText(day.dayLabel))
                                .font(.system(size: 8.4, weight: .semibold, design: .rounded))
                                .foregroundStyle(p.secondaryInk)
                                .lineLimit(1)
                                .frame(width: 20, alignment: .leading)
                            CelestialWeatherGlyphView(
                                condition: day.condition,
                                size: 10.5,
                                accent: c.accent,
                                cloudStroke: c.cloudStroke,
                                cloudFill: c.cloudFill
                            )
                            WanxiangMercuryThermalBar(low: day.lowFraction, high: day.highFraction, height: 3.4, palette: p)
                            Text(day.highLabel)
                                .font(.system(size: 8.6, weight: .bold, design: .rounded).monospacedDigit())
                                .foregroundStyle(p.primaryInk)
                                .lineLimit(1)
                                .frame(width: 19, alignment: .trailing)
                        }
                    }
                }
                .padding(.horizontal, 5)
                .padding(.vertical, 6.5)
                .background {
                    JadeInstrumentRecessedWell(shape: RoundedRectangle(cornerRadius: 10, style: .continuous), palette: p, overhangHeight: 3.2)
                }
            }

            Spacer(minLength: 0)

            if let metric = model.metrics.first {
                HStack(spacing: 5) {
                    JadeInstrumentJewel(tone: toneJewel(metric.tone), palette: p, diameter: 4.8, lit: true, colletRing: true)
                    Text(resolveText(metric.label))
                        .font(.system(size: 8.8, weight: .medium, design: .rounded))
                        .foregroundStyle(p.tertiaryInk)
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    Text(metric.value)
                        .font(.system(size: 9.6, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(p.goldCream)
                        .lineLimit(1)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background {
                    JadeInstrumentRecessedWell(shape: Capsule(style: .continuous), palette: p, overhangHeight: 2.2)
                }
            }
        }
    }

    // MARK: - 2×2 Master Celestial Observatory Console

    private func canvas2x2ObservatoryView(palette p: JadeInstrumentPalette, chroma c: WeatherConditionChroma, compactH: Bool) -> some View {
        let slots = Array(model.hourly.prefix(5))
        let days = Array(model.daily.prefix(3))
        let topMetrics = Array(model.metrics.prefix(3))

        return VStack(alignment: .leading, spacing: compactH ? 6 : 8) {
            // Top Hero: City + Temperature + Wide Solar Vault Arc
            HStack(alignment: .center, spacing: 6) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        JadeInstrumentJewel(tone: statusJewelTone, palette: p, diameter: 5.2, lit: !isOfflineOrError, colletRing: true)
                        cityTriggerButton(fontSize: 11.0, palette: p)
                        Text("· \(resolveText(model.conditionLabel))")
                            .font(.system(size: 9.4, weight: .medium))
                            .foregroundStyle(p.secondaryInk)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }

                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(model.temperatureLabel)
                            .font(.system(size: compactH ? 24 : 26, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(p.isCeladon && !p.isDark ? p.primaryInk : p.goldCream)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .contentTransition(.numericText())
                        if let range = compactHighLow, !range.isEmpty {
                            Text(range)
                                .font(.system(size: 8.8, weight: .semibold, design: .rounded).monospacedDigit())
                                .foregroundStyle(c.accent)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                    }
                }
                .layoutPriority(1)

                Spacer(minLength: 2)

                if model.solarProgress != nil || model.sunriseLabel != nil || model.sunsetLabel != nil {
                    CelestialSolarVaultArc(
                        progress: resolvedSolarProgress,
                        sunriseLabel: model.sunriseLabel ?? "06:00",
                        sunsetLabel: model.sunsetLabel ?? "18:00",
                        palette: p,
                        accentStart: c.accent,
                        accentEnd: c.secondaryAccent
                    )
                    .frame(width: 72, height: 39)
                    .padding(.trailing, (!p.isCeladon && model.refreshActionID != nil) ? 10 : 0)
                } else {
                    CelestialWeatherGlyphView(
                        condition: model.condition,
                        size: 26,
                        accent: c.accent,
                        cloudStroke: c.cloudStroke,
                        cloudFill: c.cloudFill
                    )
                    .padding(.trailing, (!p.isCeladon && model.refreshActionID != nil) ? 10 : 0)
                }
            }

            // Recessed 5-hour telemetry ribbon
            if !slots.isEmpty {
                HStack(spacing: 3) {
                    ForEach(slots) { slot in
                        VStack(spacing: 2.5) {
                            Text(slot.timeLabel)
                                .font(.system(size: 8.2, weight: .medium, design: .rounded).monospacedDigit())
                                .foregroundStyle(p.tertiaryInk)
                                .lineLimit(1)
                            CelestialWeatherGlyphView(
                                condition: slot.condition,
                                size: 12.5,
                                accent: c.accent,
                                cloudStroke: c.cloudStroke,
                                cloudFill: c.cloudFill
                            )
                            Text(slot.temperatureLabel)
                                .font(.system(size: 10.2, weight: .bold, design: .rounded).monospacedDigit())
                                .foregroundStyle(p.primaryInk)
                                .lineLimit(1)
                            if let chance = slot.precipChance, chance >= 20 {
                                Text("\(chance)%")
                                    .font(.system(size: 7.4, weight: .bold, design: .rounded).monospacedDigit())
                                    .foregroundStyle(c.rainWater)
                                    .lineLimit(1)
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 6)
                .background {
                    JadeInstrumentRecessedWell(shape: RoundedRectangle(cornerRadius: 10, style: .continuous), palette: p, overhangHeight: 3.0)
                }
            }

            // 3-day Mercury range rows
            if !days.isEmpty {
                VStack(spacing: 5) {
                    ForEach(days) { day in
                        HStack(spacing: 6) {
                            Text(resolveText(day.dayLabel))
                                .font(.system(size: 9.4, weight: .semibold, design: .rounded))
                                .foregroundStyle(p.secondaryInk)
                                .frame(width: 30, alignment: .leading)
                                .lineLimit(1)
                            Text(day.lowLabel)
                                .font(.system(size: 8.8, weight: .medium, design: .rounded).monospacedDigit())
                                .foregroundStyle(p.tertiaryInk)
                                .frame(width: 24, alignment: .trailing)
                                .lineLimit(1)
                            WanxiangMercuryThermalBar(low: day.lowFraction, high: day.highFraction, height: 3.6, palette: p)
                            Text(day.highLabel)
                                .font(.system(size: 9.4, weight: .bold, design: .rounded).monospacedDigit())
                                .foregroundStyle(p.primaryInk)
                                .frame(width: 24, alignment: .trailing)
                                .lineLimit(1)
                        }
                    }
                }
            }

            Spacer(minLength: 0)

            // Bottom telemetry jewel rail
            if !topMetrics.isEmpty {
                HStack(spacing: 6) {
                    ForEach(Array(topMetrics.enumerated()), id: \.element.id) { idx, item in
                        if idx > 0 {
                            Rectangle().fill(p.silkRule).frame(width: 0.6, height: 11)
                        }
                        HStack(spacing: 4) {
                            JadeInstrumentJewel(tone: toneJewel(item.tone), palette: p, diameter: 4.5, lit: true, colletRing: true)
                            Text(item.value)
                                .font(.system(size: 9.4, weight: .bold, design: .rounded).monospacedDigit())
                                .foregroundStyle(p.primaryInk)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 4.5)
                .background {
                    JadeInstrumentRecessedWell(shape: Capsule(style: .continuous), palette: p, overhangHeight: 2.2)
                }
            }
        }
        .overlay(alignment: .bottomTrailing) {
            hoverCornerActionBar(compact: false, palette: p)
        }
    }

    // MARK: - Shared Bento Micro Controls

    @ViewBuilder
    func cityTriggerButton(fontSize: CGFloat, palette p: JadeInstrumentPalette) -> some View {
        let label = Text(resolveText(model.locationName))
            .font(.system(size: fontSize, weight: .bold, design: .rounded))
            .foregroundStyle(p.isCeladon && !p.isDark ? p.primaryInk : p.goldCream)
            .lineLimit(1)
        if let actionID = model.nextCityActionID {
            Button {
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                fireAction(actionID)
            } label: {
                label
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()
            .jadeCursor(.pointer)
        } else {
            label
        }
    }

    @ViewBuilder
    private func hoverCornerActionBar(compact: Bool, palette p: JadeInstrumentPalette) -> some View {
        let hasRefresh = compact && model.refreshActionID != nil
        let hasCycle = !compact && model.cycleSceneActionID != nil
        let hasNextCity = compact && model.nextCityActionID != nil

        if hasRefresh || hasCycle || hasNextCity {
            HStack(spacing: 4) {
                if hasCycle, let actionID = model.cycleSceneActionID {
                    hoverMicroPillButton(icon: .regexSparkles, labelKey: "plugin.weather.action.cycleScene", actionID: actionID, palette: p)
                }
                if hasNextCity, let actionID = model.nextCityActionID, !isOfflineOrError {
                    hoverMicroPillButton(icon: .swapHorizontal, labelKey: "designSystem.icon.swapHorizontal", actionID: actionID, palette: p)
                }
                if hasRefresh, let actionID = model.refreshActionID {
                    hoverMicroPillButton(icon: .refresh, labelKey: "designSystem.icon.refresh", actionID: actionID, palette: p)
                }
            }
            .opacity(isDeckHovered ? 1.0 : 0.0)
            .allowsHitTesting(isDeckHovered)
            .animation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion), value: isDeckHovered)
        }
    }

    private func hoverMicroPillButton(
        icon: JadeIconName,
        labelKey: String,
        actionID: String,
        palette p: JadeInstrumentPalette
    ) -> some View {
        Button {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            fireAction(actionID)
        } label: {
            ZStack {
                Circle()
                    .fill(p.brushedGoldVertical)
                    .frame(width: 20, height: 20)
                    .overlay(Circle().strokeBorder(p.goldCream.opacity(0.85), lineWidth: 0.6))
                    .shadow(color: p.dropShadow.opacity(0.55), radius: 2, y: 1)
                JadeIcon(name: icon, size: 9.5, style: .engraved, monochromeColor: p.goldBronzeShadow)
            }
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .jadeCursor(.pointer)
        .accessibilityLabel(resolveText(labelKey))
    }
}
