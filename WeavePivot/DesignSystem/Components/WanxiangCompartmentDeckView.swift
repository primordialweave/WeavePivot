import AppKit
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - Wanxiang (万象) Observatory Compartment & Song Celadon Menu-Bar Popover Deck (`Horology/` SSOT)

extension JadeObsidianWeatherDeckView {

    var compartmentObservatoryDeck: some View {
        let p = activePalette
        let c = chroma
        let slots = Array(model.hourly.prefix(6))
        let days = Array(model.daily.prefix(5))
        let gridMetrics = Array(model.metrics.prefix(4))
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        let isNarrowPopover = !model.showsCardFrame || p.isCeladon

        let bodyContent = VStack(alignment: .leading, spacing: isNarrowPopover ? 9 : 10) {
            // Top Instrument Rail: Recessed CNC City Pills + Machined Tool Studs
            HStack(spacing: 6) {
                if !model.cities.isEmpty {
                    let chipRow = HStack(spacing: isNarrowPopover ? 3.5 : 4.5) {
                        ForEach(model.cities) { city in
                            cityMedallionChip(city, compact: isNarrowPopover, palette: p)
                        }
                    }
                    if model.cities.count <= 4 {
                        chipRow
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        ScrollView(.horizontal, showsIndicators: false) {
                            chipRow
                        }
                        .frame(height: 24)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                } else {
                    HStack(spacing: 5.5) {
                        JadeInstrumentJewel(tone: statusJewelTone, palette: p, diameter: 6, lit: !isOfflineOrError, colletRing: true)
                        Text(resolveText(model.locationName))
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .foregroundStyle(p.isCeladon && !p.isDark ? p.primaryInk : p.goldCream)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    Spacer(minLength: 4)
                }

                if !isNarrowPopover {
                    JadeInstrumentJewel(tone: statusJewelTone, palette: p, diameter: 6, lit: !isOfflineOrError, colletRing: true)
                }

                HStack(spacing: isNarrowPopover ? 2.5 : 4) {
                    if model.addCityActionID != nil {
                        observatoryToolStud(
                            icon: isAddCityExpanded ? .xmark : .plus,
                            tooltip: resolveText("plugin.weather.action.addCity"),
                            selected: isAddCityExpanded,
                            compact: isNarrowPopover,
                            palette: p
                        ) {
                            toggleAddCityInput()
                        }

                        if isAddCityExpanded {
                            inlineAddCityInputSlot(palette: p)
                                .transition(
                                    reduceMotion
                                        ? .opacity
                                        : .asymmetric(
                                            insertion: .move(edge: .leading).combined(with: .opacity),
                                            removal: .move(edge: .leading).combined(with: .opacity)
                                        )
                                )
                        }
                    }
                    if let removeActionID = model.removeCityActionID {
                        observatoryToolStud(
                            icon: .trash,
                            tooltip: resolveText("plugin.weather.action.removeCity"),
                            compact: isNarrowPopover,
                            palette: p
                        ) {
                            fireAction(removeActionID)
                        }
                    }
                    if let actionID = model.locateActionID {
                        observatoryToolStud(
                            icon: .locationPin,
                            tooltip: resolveText("plugin.weather.action.locate"),
                            compact: isNarrowPopover,
                            palette: p
                        ) {
                            fireAction(actionID)
                        }
                    }
                    if let actionID = model.toggleUnitActionID {
                        observatoryUnitStud(
                            title: model.temperatureLabel.contains("°F") ? "°F" : "°C",
                            tooltip: resolveText("plugin.weather.action.toggleUnit"),
                            compact: isNarrowPopover,
                            palette: p
                        ) {
                            fireAction(actionID)
                        }
                    }
                    if let actionID = model.cycleSceneActionID {
                        observatoryToolStud(
                            icon: .regexSparkles,
                            tooltip: resolveText("plugin.weather.action.cycleScene"),
                            compact: isNarrowPopover,
                            palette: p
                        ) {
                            fireAction(actionID)
                        }
                    }
                    if let actionID = model.refreshActionID {
                        observatoryToolStud(
                            icon: .refresh,
                            tooltip: resolveText("plugin.weather.action.refresh"),
                            compact: isNarrowPopover,
                            palette: p
                        ) {
                            fireAction(actionID)
                        }
                    }
                }
                .animation(JadeMotion.resolve(JadeMotion.enter, reduceMotion: reduceMotion), value: isAddCityExpanded)
            }

            // Hero Row: CNC Celestial Dial Medallion + Temperature + Wide Solar Vault Arc
            HStack(alignment: .center, spacing: isNarrowPopover ? 8 : 14) {
                HStack(alignment: .center, spacing: isNarrowPopover ? 8 : 11) {
                    ZStack {
                        JadeInstrumentBezelRing(
                            palette: p,
                            diameter: isNarrowPopover ? 44 : 54,
                            tickCount: 48,
                            coronaTone: isOfflineOrError ? .amber : nil
                        )
                        CelestialWeatherGlyphView(
                            condition: model.condition,
                            size: isNarrowPopover ? 20 : 24,
                            accent: c.accent,
                            cloudStroke: c.cloudStroke,
                            cloudFill: c.cloudFill
                        )
                    }
                    .frame(width: isNarrowPopover ? 44 : 54, height: isNarrowPopover ? 44 : 54)

                    VStack(alignment: .leading, spacing: 2.5) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(model.temperatureLabel)
                                .font(.system(size: isNarrowPopover ? 26 : 34, weight: .bold, design: .rounded).monospacedDigit())
                                .foregroundStyle(p.isCeladon && !p.isDark ? p.primaryInk : p.goldCream)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .contentTransition(.numericText())
                            Text(resolveText(model.conditionLabel))
                                .font(.system(size: isNarrowPopover ? 11.4 : 12.6, weight: .bold, design: .rounded))
                                .foregroundStyle(c.accent)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                        HStack(spacing: isNarrowPopover ? 5 : 8) {
                            if let range = compactHighLow, !range.isEmpty {
                                Text(range)
                                    .font(.system(size: isNarrowPopover ? 9.6 : 10.4, weight: .semibold, design: .rounded).monospacedDigit())
                                    .foregroundStyle(p.secondaryInk)
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                            }
                            if let feels = model.feelsLikeLabel, !feels.isEmpty {
                                Text(feels)
                                    .font(.system(size: isNarrowPopover ? 9.2 : 10.2, weight: .medium))
                                    .foregroundStyle(p.tertiaryInk)
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                            }
                            if !isNarrowPopover, let updated = model.updatedLabel, !updated.isEmpty {
                                Text(updated)
                                    .font(.system(size: 9.8, weight: .medium, design: .rounded).monospacedDigit())
                                    .foregroundStyle(p.tertiaryInk)
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                            }
                        }
                    }
                }
                .layoutPriority(1)

                Spacer(minLength: 4)

                if model.solarProgress != nil || model.sunriseLabel != nil || model.sunsetLabel != nil {
                    CelestialSolarVaultArc(
                        progress: resolvedSolarProgress,
                        sunriseLabel: model.sunriseLabel ?? "--:--",
                        sunsetLabel: model.sunsetLabel ?? "--:--",
                        palette: p,
                        accentStart: c.accent,
                        accentEnd: c.secondaryAccent
                    )
                    .frame(width: isNarrowPopover ? 84 : 126, height: isNarrowPopover ? 42 : 48)
                }
            }

            // Recessed 6-Hour Astronomical Strip
            if !slots.isEmpty {
                HStack(spacing: 4) {
                    ForEach(slots) { slot in
                        VStack(spacing: 3.5) {
                            Text(slot.timeLabel)
                                .font(.system(size: 9.2, weight: .medium, design: .rounded).monospacedDigit())
                                .foregroundStyle(p.tertiaryInk)
                                .lineLimit(1)
                            CelestialWeatherGlyphView(
                                condition: slot.condition,
                                size: 15,
                                accent: c.accent,
                                cloudStroke: c.cloudStroke,
                                cloudFill: c.cloudFill
                            )
                            Text(slot.temperatureLabel)
                                .font(.system(size: 11.2, weight: .bold, design: .rounded).monospacedDigit())
                                .foregroundStyle(p.primaryInk)
                                .lineLimit(1)
                            if let chance = slot.precipChance, chance >= 15 {
                                Text("\(chance)%")
                                    .font(.system(size: 8.2, weight: .bold, design: .rounded).monospacedDigit())
                                    .foregroundStyle(c.rainWater)
                                    .lineLimit(1)
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 8)
                .background {
                    JadeInstrumentRecessedWell(shape: RoundedRectangle(cornerRadius: 11, style: .continuous), palette: p, overhangHeight: 3.5)
                }
            }

            // Lower Section: Wide Observatory 2-Column Split vs. Compact Popover Stacked Full-Width Panels
            if !days.isEmpty || !gridMetrics.isEmpty {
                let dailyForecastWell = Group {
                    if !days.isEmpty {
                        VStack(spacing: 6) {
                            ForEach(days) { day in
                                HStack(spacing: 6) {
                                    Text(resolveText(day.dayLabel))
                                        .font(.system(size: 10.2, weight: .semibold, design: .rounded))
                                        .foregroundStyle(p.primaryInk)
                                        .frame(width: 34, alignment: .leading)
                                        .lineLimit(1)
                                    CelestialWeatherGlyphView(
                                        condition: day.condition,
                                        size: 13,
                                        accent: c.accent,
                                        cloudStroke: c.cloudStroke,
                                        cloudFill: c.cloudFill
                                    )
                                    Text(day.lowLabel)
                                        .font(.system(size: 9.8, weight: .medium, design: .rounded).monospacedDigit())
                                        .foregroundStyle(p.tertiaryInk)
                                        .frame(width: 26, alignment: .trailing)
                                        .lineLimit(1)
                                    WanxiangMercuryThermalBar(low: day.lowFraction, high: day.highFraction, height: 4.0, palette: p)
                                    Text(day.highLabel)
                                        .font(.system(size: 10.2, weight: .bold, design: .rounded).monospacedDigit())
                                        .foregroundStyle(p.primaryInk)
                                        .frame(width: 26, alignment: .trailing)
                                        .lineLimit(1)
                                }
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                        .background {
                            JadeInstrumentRecessedWell(shape: RoundedRectangle(cornerRadius: 11, style: .continuous), palette: p, overhangHeight: 3.5)
                        }
                    }
                }

                let telemetryGrid = Group {
                    if !gridMetrics.isEmpty {
                        let columns = [GridItem(.flexible(), spacing: 7), GridItem(.flexible(), spacing: 7)]
                        LazyVGrid(columns: columns, alignment: .leading, spacing: 7) {
                            ForEach(gridMetrics) { item in
                                VStack(alignment: .leading, spacing: 2.5) {
                                    HStack(spacing: 4) {
                                        JadeInstrumentJewel(tone: toneJewel(item.tone), palette: p, diameter: 4.8, lit: true, colletRing: true)
                                        Text(resolveText(item.label))
                                            .font(.system(size: 9.0, weight: .semibold, design: .rounded))
                                            .foregroundStyle(p.tertiaryInk)
                                            .lineLimit(1)
                                    }
                                    Text(item.value)
                                        .font(.system(size: 13.0, weight: .bold, design: .rounded).monospacedDigit())
                                        .foregroundStyle(p.isCeladon && !p.isDark ? p.primaryInk : p.goldCream)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.78)
                                    if let detail = item.detail, !detail.isEmpty {
                                        Text(resolveText(detail))
                                            .font(.system(size: 8.6, weight: .medium))
                                            .foregroundStyle(p.secondaryInk)
                                            .lineLimit(1)
                                    }
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 6.5)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background {
                                    JadeInstrumentRecessedWell(shape: RoundedRectangle(cornerRadius: 9.5, style: .continuous), palette: p, overhangHeight: 2.8)
                                }
                            }
                        }
                    }
                }

                if isNarrowPopover {
                    VStack(alignment: .leading, spacing: 8) {
                        dailyForecastWell
                        telemetryGrid
                    }
                } else {
                    HStack(alignment: .top, spacing: 12) {
                        dailyForecastWell
                        telemetryGrid
                            .frame(maxWidth: 196)
                    }
                }
            }
        }
        .overlay(alignment: .topTrailing) {
            if isAddCityExpanded, model.addCityActionID != nil {
                cityAutocompleteDropdown(palette: p, chroma: c)
                    .padding(.top, 28)
                    .zIndex(40)
                    .transition(
                        reduceMotion
                            ? .opacity
                            : .opacity.combined(with: .move(edge: .top))
                    )
            }
        }
        .animation(JadeMotion.resolve(JadeMotion.enter, reduceMotion: reduceMotion), value: isAddCityExpanded)

        return Group {
            if model.showsCardFrame {
                bodyContent
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .background {
                        ZStack {
                            if p.isCeladon {
                                JadeInstrumentCeladonShell(shape: shape, palette: p, brushedGoldOutline: true, rimThickness: 4.6)
                            } else {
                                JadeInstrumentObsidianShell(
                                    palette: p,
                                    cornerRadius: 20,
                                    showsCornerScrews: true,
                                    doubleGoldRim: true,
                                    grainSeed: 0x7765_6174_9999
                                )
                            }
                            CelestialZenithAtmosphereView(chroma: c, reduceTransparency: reduceTransparency)
                                .clipShape(shape)
                        }
                    }
                    .clipShape(shape)
            } else {
                bodyContent
                    .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
    }

    // MARK: - City Chips, Tool Studs & Instant Autocomplete Engraver

    private func cityMedallionChip(_ city: JadeWeatherCityChip, compact: Bool = false, palette p: JadeInstrumentPalette) -> some View {
        let shape = Capsule(style: .continuous)
        return Button {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            fireAction(city.actionID)
        } label: {
            HStack(spacing: compact ? 2.5 : 4) {
                if city.isLocated {
                    JadeIcon(
                        name: .locationPin,
                        size: compact ? 8.2 : 9.0,
                        style: .engraved,
                        monochromeColor: city.isSelected ? p.goldBronzeShadow : p.secondaryInk
                    )
                }
                Text(resolveText(city.name))
                    .font(.system(size: compact ? 9.6 : 10.2, weight: city.isSelected ? .bold : .semibold, design: .rounded))
                    .foregroundStyle(city.isSelected ? p.goldBronzeShadow : p.secondaryInk)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.horizontal, compact ? 6.5 : 9)
            .frame(height: compact ? 20 : 22)
            .background {
                if city.isSelected {
                    shape
                        .fill(p.brushedGoldVertical)
                        .overlay(shape.strokeBorder(p.goldCream.opacity(0.85), lineWidth: 0.6))
                        .shadow(color: p.dropShadow.opacity(0.45), radius: 1.8, y: 0.9)
                } else {
                    JadeInstrumentRecessedWell(shape: shape, palette: p, overhangHeight: 2.4)
                }
            }
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .jadeCursor(.pointer)
    }

    private func observatoryToolStud(
        icon: JadeIconName,
        tooltip: String,
        selected: Bool = false,
        compact: Bool = false,
        palette p: JadeInstrumentPalette,
        action: @escaping () -> Void
    ) -> some View {
        let side: CGFloat = compact ? 19.5 : 22
        return Button {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            action()
        } label: {
            ZStack {
                if selected {
                    Circle()
                        .fill(p.brushedGoldVertical)
                        .overlay(Circle().strokeBorder(p.goldCream.opacity(0.85), lineWidth: 0.6))
                } else {
                    JadeInstrumentRecessedWell(shape: Circle(), palette: p, overhangHeight: 2.2)
                        .overlay(Circle().strokeBorder(p.goldMid.opacity(0.38), lineWidth: 0.65))
                }
                JadeIcon(
                    name: icon,
                    size: compact ? 9.0 : 10,
                    style: .engraved,
                    monochromeColor: selected ? p.goldBronzeShadow : (p.isCeladon && !p.isDark ? p.primaryInk : p.goldLight)
                )
            }
            .frame(width: side, height: side)
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .jadeCursor(.pointer)
        .jadeTooltip(tooltip)
        .accessibilityLabel(tooltip)
    }

    private func observatoryUnitStud(
        title: String,
        tooltip: String,
        compact: Bool = false,
        palette p: JadeInstrumentPalette,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            action()
        } label: {
            Text(title)
                .font(.system(size: compact ? 8.6 : 9.2, weight: .bold, design: .rounded))
                .foregroundStyle(p.isCeladon && !p.isDark ? p.primaryInk : p.goldCream)
                .frame(width: compact ? 22 : 24, height: compact ? 19.5 : 22)
                .background {
                    JadeInstrumentRecessedWell(shape: Capsule(style: .continuous), palette: p, overhangHeight: 2.2)
                        .overlay(Capsule(style: .continuous).strokeBorder(p.goldMid.opacity(0.42), lineWidth: 0.65))
                }
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .jadeCursor(.pointer)
        .jadeTooltip(tooltip)
        .accessibilityLabel(tooltip)
    }

    private var filteredCitySuggestions: [JadeWeatherCitySuggestion] {
        Self.matchingCitySuggestions(query: addCityQuery, from: model.citySuggestions, limit: 6)
    }

    private func inlineAddCityInputSlot(palette p: JadeInstrumentPalette) -> some View {
        let placeholder = resolveText(model.addCityPlaceholder ?? "plugin.weather.city.inputPlaceholder")
        let shape = Capsule(style: .continuous)
        return HStack(spacing: 4) {
            TextField(placeholder, text: $addCityQuery)
                .textFieldStyle(.plain)
                .font(.system(size: 10.6, weight: .medium))
                .foregroundStyle(p.isCeladon && !p.isDark ? p.primaryInk : p.goldCream)
                .onChange(of: addCityQuery) { _, _ in
                    highlightedSuggestionIndex = 0
                }
                .onSubmit {
                    submitAddCityFromKeyboard()
                }
                .onKeyPress(.escape) {
                    collapseAddCityInput()
                    return .handled
                }
                .onKeyPress(.downArrow) {
                    moveSuggestionHighlight(delta: 1)
                    return .handled
                }
                .onKeyPress(.upArrow) {
                    moveSuggestionHighlight(delta: -1)
                    return .handled
                }
                .onKeyPress(.tab) {
                    if let picked = currentHighlightedSuggestion {
                        addCityQuery = picked.name
                        return .handled
                    }
                    return .ignored
                }

            if !addCityQuery.isEmpty {
                Button {
                    addCityQuery = ""
                    highlightedSuggestionIndex = 0
                } label: {
                    JadeIcon(name: .xmark, size: 8.5, style: .engraved, monochromeColor: p.tertiaryInk)
                        .frame(width: 14, height: 14)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
            }
        }
        .padding(.horizontal, 9)
        .frame(width: 138, height: 22)
        .background {
            JadeInstrumentRecessedWell(shape: shape, palette: p, overhangHeight: 2.6)
                .overlay(shape.strokeBorder(p.goldLight.opacity(0.65), lineWidth: 0.78))
        }
    }

    @ViewBuilder
    private func cityAutocompleteDropdown(palette p: JadeInstrumentPalette, chroma c: WeatherConditionChroma) -> some View {
        let matches = filteredCitySuggestions
        let trimmed = addCityQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasExactMatch = matches.contains { item in
            let lower = trimmed.lowercased()
            return item.name.lowercased() == lower
                || item.id.lowercased() == lower
                || item.aliases.contains { $0.lowercased() == lower }
        }
        let showOnlineFallback = !trimmed.isEmpty && !hasExactMatch

        if !matches.isEmpty || showOnlineFallback {
            let panelShape = RoundedRectangle(cornerRadius: 12, style: .continuous)
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Array(matches.enumerated()), id: \.element.id) { idx, suggestion in
                    let isHighlighted = idx == highlightedSuggestionIndex
                    Button {
                        submitCityQuery(suggestion.query)
                    } label: {
                        HStack(spacing: 6) {
                            Text(suggestion.name)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(p.primaryInk)
                                .lineLimit(1)
                            if let subtitle = suggestion.subtitle, !subtitle.isEmpty {
                                Text(subtitle)
                                    .font(.system(size: 9.6, weight: .medium))
                                    .foregroundStyle(p.tertiaryInk)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                            }
                            Spacer(minLength: 4)
                            if suggestion.isAdded {
                                JadeIcon(name: .check, size: 9.5, style: .engraved, monochromeColor: p.emeraldMid)
                            }
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(isHighlighted ? p.goldMid.opacity(p.isDark ? 0.22 : 0.16) : p.goldMid.opacity(0.0))
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .focusEffectDisabled()
                    .onHover { hovering in
                        if hovering { highlightedSuggestionIndex = idx }
                    }
                }

                if showOnlineFallback {
                    if !matches.isEmpty {
                        Rectangle().fill(p.silkRule).frame(height: 0.6).padding(.horizontal, 6).padding(.vertical, 2)
                    }
                    Button {
                        submitCityQuery(trimmed)
                    } label: {
                        HStack(spacing: 6) {
                            JadeIcon(name: .search, size: 10, style: .engraved, monochromeColor: c.accent)
                            Text(trimmed)
                                .font(.system(size: 10.6, weight: .semibold))
                                .foregroundStyle(p.primaryInk)
                                .lineLimit(1)
                                .truncationMode(.tail)
                            Spacer(minLength: 4)
                            JadeIcon(name: .plus, size: 9.5, style: .engraved, monochromeColor: p.secondaryInk)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .focusEffectDisabled()
                }
            }
            .padding(5)
            .frame(width: 224, alignment: .leading)
            .background {
                if p.isCeladon {
                    JadeInstrumentCeladonShell(shape: panelShape, palette: p, brushedGoldOutline: true, rimThickness: 3.0)
                } else {
                    JadeInstrumentObsidianShell(palette: p, cornerRadius: 12, showsCornerScrews: false)
                }
            }
            .shadow(color: p.dropShadow.opacity(0.55), radius: 12, y: 6)
        }
    }

    private var currentHighlightedSuggestion: JadeWeatherCitySuggestion? {
        let matches = filteredCitySuggestions
        guard !matches.isEmpty else { return nil }
        let safeIdx = max(0, min(highlightedSuggestionIndex, matches.count - 1))
        return matches[safeIdx]
    }

    private func toggleAddCityInput() {
        let next = !isAddCityExpanded
        withAnimation(JadeMotion.resolve(JadeMotion.enter, reduceMotion: reduceMotion)) {
            isAddCityExpanded = next
        }
        addCityQuery = ""
        highlightedSuggestionIndex = 0
    }

    private func collapseAddCityInput() {
        withAnimation(JadeMotion.resolve(JadeMotion.enter, reduceMotion: reduceMotion)) {
            isAddCityExpanded = false
        }
        addCityQuery = ""
    }

    private func moveSuggestionHighlight(delta: Int) {
        let count = filteredCitySuggestions.count
        guard count > 0 else { return }
        highlightedSuggestionIndex = (highlightedSuggestionIndex + delta + count) % count
    }

    private func submitAddCityFromKeyboard() {
        let trimmed = addCityQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            collapseAddCityInput()
            return
        }
        if !Self.looksLikeCoordinateQuery(trimmed), let picked = currentHighlightedSuggestion {
            submitCityQuery(picked.query)
        } else {
            submitCityQuery(trimmed)
        }
    }

    private func submitCityQuery(_ query: String) {
        guard let actionID = model.addCityActionID else { return }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let fieldID = model.addCityFieldID ?? "cityQuery"
        collapseAddCityInput()
        onAction(
            JadeDeclarativeActionEvent(
                pluginID: pluginID,
                surfaceID: surfaceID,
                actionID: actionID,
                fieldValues: [fieldID: .string(trimmed)]
            )
        )
    }
}
