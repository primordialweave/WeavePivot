import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - Island 4-Size Horological Bento Matrix (`1×1 · 2×1 · 1×2 · 2×2` · 玄曜黑金)

extension JadeObsidianCalendarDeckView {
    @ViewBuilder
    var bentoBody: some View {
        switch model.layout {
        case .compact1x1:
            compact1x1LunarSealCard
        case .wide2x1:
            wide2x1SundialMeridianCard
        case .tall1x2:
            tall1x2VerticalAlmanacCard
        case .canvas2x2:
            canvas2x2MasterAstrolabeCard
        case .compartment:
            EmptyView()
        }
    }

    // MARK: - 1×1 Lunar Astrolabe Seal (`单印浑天月相仪` · Tap to Flip 180°)

    private var compact1x1LunarSealCard: some View {
        let style = instrumentStyle
        let spotlight = model.status == .authorized ? (model.spotlightEvent ?? displayAgendaEvents.first) : nil

        return Color.clear
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            .overlay {
                CelestialFlipDeckContainer(
                    isFlipped: isCompactFlipped,
                    reduceMotion: reduceMotion
                ) {
                    compact1x1FrontFace(style: style)
                } back: {
                    compact1x1BackFace(spotlight: spotlight, style: style)
                }
                .contentShape(Rectangle())
                .jadeCursor(.pointer)
                .onTapGesture {
                    guard Self.compact1x1AllowsFlip(model: model) else { return }
                    withAnimation(JadeMotion.resolve(JadeMotion.spatial, reduceMotion: reduceMotion)) {
                        isCompactFlipped.toggle()
                    }
                }
            }
    }

    @ViewBuilder
    private func compact1x1FrontFace(style: YuelingInstrumentStyle) -> some View {
        if model.status == .mistRedacted {
            YuelingMistEclipseIrisShutter(
                dayNumberText: resolvedDayNumber,
                style: style,
                cornerRadius: 20,
                showsCornerScrews: true
            )
        } else {
            GeometryReader { proxy in
                let dialSide = max(62, min(proxy.size.width, proxy.size.height) * 0.80)
                ZStack {
                    YuelingObsidianChassis(style: style, cornerRadius: 20, showsCornerScrews: true)

                    YuelingAstrolabeSeal1x1(
                        dayNumber: resolvedDayNumber,
                        monthShort: resolvedMonthShort,
                        lunarPhase: activeLunarPhase,
                        meetingFractions: meetingDayFractions,
                        style: style
                    )
                    .frame(width: dialSide, height: dialSide)
                }
                .frame(width: proxy.size.width, height: proxy.size.height)
            }
        }
    }

    private func compact1x1BackFace(
        spotlight: JadeCalendarDeckEvent?,
        style: YuelingInstrumentStyle
    ) -> some View {
        GeometryReader { proxy in
            ZStack {
                YuelingObsidianChassis(style: style, cornerRadius: 20, showsCornerScrews: true)

                VStack(alignment: .leading, spacing: 5) {
                    if model.status == .mistRedacted {
                        Spacer(minLength: 0)
                        Text(resolveText("calendar.mist.badge"))
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(style.warmGoldInk)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity)
                        Spacer(minLength: 0)
                    } else if isNoPermissionState {
                        Spacer(minLength: 0)
                        VStack(spacing: 6) {
                            Text(resolveText(model.status == .denied ? "calendar.status.denied" : "calendar.status.needsAccess"))
                                .font(.system(size: 9.5, weight: .regular))
                                .foregroundStyle(style.secondaryInk)
                                .multilineTextAlignment(.center)
                                .lineLimit(2)

                            brassActionCapsule(
                                title: resolveText(model.status == .denied ? "calendar.action.openSettings" : "calendar.action.authorizeShort"),
                                style: style,
                                compact: true
                            ) {
                                triggerPermissionAction()
                            }
                        }
                        .frame(maxWidth: .infinity)
                        Spacer(minLength: 0)
                    } else if let event = spotlight {
                        HStack(spacing: 4) {
                            YuelingEmeraldTimeBead(diameter: 5.5, style: style, haloGlow: false)
                            Text(event.timeLabel)
                                .font(.system(size: 9.8, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(style.warmGoldInk)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        Text(event.title)
                            .font(.system(size: 10.6, weight: .medium))
                            .foregroundStyle(style.primaryInk)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)

                        Spacer(minLength: 0)

                        if let url = event.meetingURL, !url.isEmpty {
                            brassActionCapsule(
                                title: resolveText("calendar.action.joinShort"),
                                style: style,
                                compact: true
                            ) {
                                joinOrOpen(event)
                            }
                        } else if let lunar = model.todayLunarShort, !lunar.isEmpty {
                            Text(lunar)
                                .font(.system(size: 8.8, weight: .regular))
                                .foregroundStyle(style.tertiaryInk)
                                .lineLimit(1)
                        }
                    } else {
                        Spacer(minLength: 0)
                        VStack(spacing: 3) {
                            Text(resolveText("calendar.empty.clearShort"))
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(style.warmGoldInk)
                                .lineLimit(1)
                            if let lunar = model.todayLunarShort, !lunar.isEmpty {
                                Text(lunar)
                                    .font(.system(size: 9.0, weight: .regular))
                                    .foregroundStyle(style.tertiaryInk)
                                    .lineLimit(1)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        Spacer(minLength: 0)
                    }
                }
                .padding(11)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
    }

    // MARK: - 2×1 Sundial Arc & Meridian Spotlight (`日晷弧轨 + 子午聚焦`)

    private var wide2x1SundialMeridianCard: some View {
        let style = instrumentStyle

        return Color.clear
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            .overlay {
                if model.status == .mistRedacted {
                    YuelingMistEclipseIrisShutter(
                        dayNumberText: resolvedDayNumber,
                        style: style,
                        cornerRadius: 20,
                        showsCornerScrews: false
                    )
                } else {
                    GeometryReader { proxy in
                        let w = max(140, proxy.size.width)
                        let h = max(84, proxy.size.height)
                        let dialW = min(64, max(46, w * 0.23))
                        let spotlight = model.spotlightEvent ?? displayAgendaEvents.first

                        ZStack {
                            YuelingObsidianChassis(style: style, cornerRadius: 20, showsCornerScrews: false)

                            HStack(spacing: 0) {
                                // Left half-cropped brass sundial & moonphase arc flush against the left inner rim
                                YuelingHalfCroppedMoonDial(
                                    lunarPhase: activeLunarPhase,
                                    solarProgress: activeSolarProgress,
                                    style: style
                                )
                                .frame(width: dialW, height: h - 6)
                                .clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
                                .padding(.leading, 3)

                                if isNoPermissionState {
                                    wide2x1OfflineWeekStrip(style: style)
                                        .padding(.leading, 8)
                                        .padding(.trailing, 12)
                                } else {
                                    wide2x1MeridianSpotlightRail(spotlight: spotlight, style: style)
                                        .padding(.leading, -5)
                                        .padding(.trailing, -3)

                                    // Right vertical machined brushed-brass sliding join latch
                                    YuelingCompactBrassLatch(
                                        orientation: .vertical,
                                        style: style,
                                        tooltip: resolveText(
                                            (spotlight?.meetingURL?.isEmpty == false)
                                                ? "calendar.action.joinMeeting"
                                                : "calendar.action.openCalendar"
                                        ),
                                        reduceMotion: reduceMotion
                                    ) {
                                        joinOrOpen(spotlight)
                                    }
                                    .padding(.trailing, 7)
                                }
                            }
                            .frame(width: w, height: h)
                        }
                    }
                }
            }
    }

    private func wide2x1MeridianSpotlightRail(
        spotlight: JadeCalendarDeckEvent?,
        style: YuelingInstrumentStyle
    ) -> some View {
        let pinFractions: [Double] = {
            if !meetingDayFractions.isEmpty {
                return meetingDayFractions.map { max(0.08, min(0.92, ($0 - 0.30) / 0.50)) }
            }
            return [0.14, 0.28, 0.42, 0.56, 0.72, 0.86]
        }()
        let activeFraction: Double = {
            if let s = spotlight, let f = s.dayFraction ?? Self.parseDayFraction(from: s.timeLabel) {
                return max(0.12, min(0.88, (f - 0.30) / 0.50))
            }
            return 0.52
        }()

        return VStack(spacing: 4) {
            // Top micro time indicator aligned cleanly over the spotlight triangle pointer
            GeometryReader { topProxy in
                let tw = max(60, topProxy.size.width)
                let labelX = min(tw - 22, max(22, tw * CGFloat(activeFraction)))
                Text(spotlight?.timeLabel ?? resolvedMonthShort)
                    .font(.system(size: 8.8, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(style.warmGoldInk.opacity(0.86))
                    .lineLimit(1)
                    .position(x: labelX, y: topProxy.size.height * 0.5)
            }
            .frame(height: 12)

            // Brushed-gold horizontal meridian wire + fine graduation ticks + riveted gold meeting pins + spotlight cursor
            GeometryReader { railProxy in
                let rw = max(60, railProxy.size.width)
                let midY = railProxy.size.height * 0.5
                let cursorX = rw * CGFloat(activeFraction)

                ZStack(alignment: .leading) {
                    Canvas { ctx, sz in
                        let y = sz.height * 0.5
                        // Fine graduated vertical sundial notches above & below meridian wire
                        let tickCount = 24
                        for i in 0...tickCount {
                            let x = (CGFloat(i) / CGFloat(tickCount)) * sz.width
                            let isMajor = i % 4 == 0
                            let halfLen: CGFloat = isMajor ? 5.5 : 3.0
                            var tick = Path()
                            tick.move(to: CGPoint(x: x, y: y - halfLen))
                            tick.addLine(to: CGPoint(x: x, y: y + halfLen))
                            ctx.stroke(tick, with: .color(style.goldMid.opacity(isMajor ? 0.55 : 0.28)), lineWidth: isMajor ? 0.8 : 0.5)
                        }

                        // Chamfered metallic gold meridian wire
                        let wireRect = CGRect(x: 0, y: y - 1.1, width: sz.width, height: 2.2)
                        ctx.fill(
                            Path(wireRect),
                            with: .linearGradient(
                                Gradient(colors: [style.goldDeep, style.goldCream, style.goldMid, style.goldDeep]),
                                startPoint: CGPoint(x: 0, y: wireRect.minY),
                                endPoint: CGPoint(x: 0, y: wireRect.maxY)
                            )
                        )

                        // Sculpted gold downward spotlight triangle pointer over active pin
                        let tx = sz.width * CGFloat(activeFraction)
                        var tri = Path()
                        tri.move(to: CGPoint(x: tx - 4.0, y: y - 8.5))
                        tri.addLine(to: CGPoint(x: tx + 4.0, y: y - 8.5))
                        tri.addLine(to: CGPoint(x: tx, y: y - 3.2))
                        tri.closeSubpath()
                        ctx.fill(tri, with: .color(style.goldCream))
                    }

                    // Riveted 3D gold meeting pins along the meridian wire
                    ForEach(Array(pinFractions.prefix(8).enumerated()), id: \.offset) { idx, frac in
                        let isHot = abs(frac - activeFraction) < 0.08
                        YuelingGoldMeetingPin(diameter: isHot ? 6.4 : 4.6, style: style, highlighted: isHot)
                            .position(x: rw * CGFloat(frac), y: midY)
                            .id("pin-\(idx)")
                    }

                    // Subtle 3D beveled gold collar ring framing the focused spotlight pin (`proto-bento.png` 2×1)
                    if spotlight != nil {
                        Circle()
                            .strokeBorder(
                                LinearGradient(
                                    colors: [style.goldCream, style.goldDeep],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 1.0
                            )
                            .frame(width: 11.2, height: 11.2)
                            .position(x: cursorX, y: midY)
                    }
                }
            }
            .frame(height: 20)

            // Focused meeting time + title beneath the meridian wire
            VStack(spacing: 1.5) {
                if let event = spotlight {
                    Text(event.timeLabel)
                        .font(.system(size: 9.4, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(style.warmGoldInk)
                        .lineLimit(1)
                    Text(event.title)
                        .font(.system(size: 10.6, weight: .regular))
                        .foregroundStyle(style.primaryInk)
                        .lineLimit(1)
                        .truncationMode(.tail)
                } else {
                    Text(resolveText("calendar.empty.clearShort"))
                        .font(.system(size: 10.2, weight: .regular))
                        .foregroundStyle(style.secondaryInk)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .padding(.vertical, 8)
    }

    private func wide2x1OfflineWeekStrip(style: YuelingInstrumentStyle) -> some View {
        let week = Self.currentWeekStrip(
            for: Date(timeIntervalSince1970: model.snapshotEpoch ?? Date().timeIntervalSince1970),
            weekdaySymbols: model.weekdaySymbols
        )
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(model.monthTitle.isEmpty ? resolvedMonthShort : model.monthTitle)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(style.warmGoldInk)
                    .lineLimit(1)
                Spacer(minLength: 4)
                brassActionCapsule(
                    title: resolveText(model.status == .denied ? "calendar.action.openSettings" : "calendar.action.authorizeShort"),
                    style: style,
                    compact: true
                ) {
                    triggerPermissionAction()
                }
            }

            HStack(spacing: 0) {
                ForEach(week) { day in
                    VStack(spacing: 3) {
                        Text(day.weekdayShort)
                            .font(.system(size: 8.0, weight: .medium))
                            .foregroundStyle(day.isWeekend ? style.tertiaryInk : style.secondaryInk)
                        Text("\(day.dayNumber)")
                            .font(.system(size: 10.0, weight: day.isToday ? .semibold : .regular).monospacedDigit())
                            .foregroundStyle(day.isToday ? style.goldCream : style.primaryInk)
                            .frame(width: 20, height: 20)
                            .background {
                                if day.isToday {
                                    Circle().strokeBorder(style.goldLight, lineWidth: 0.9)
                                }
                            }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .padding(.vertical, 8)
    }

    // MARK: - 1×2 Vertical Almanac Meridian (`竖式钦天历柱` · `136 × 284 pt`)

    private var tall1x2VerticalAlmanacCard: some View {
        let style = instrumentStyle

        return Color.clear
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            .overlay {
                if model.status == .mistRedacted {
                    YuelingMistEclipseIrisShutter(
                        dayNumberText: resolvedDayNumber,
                        style: style,
                        cornerRadius: 20,
                        showsCornerScrews: false
                    )
                } else {
                    GeometryReader { proxy in
                        let w = max(116, proxy.size.width)
                        let h = max(210, proxy.size.height)
                        let sealD: CGFloat = min(46, max(36, w * 0.30))
                        let rodX: CGFloat = max(36, w * 0.31)
                        let topSealCenterY: CGFloat = 14 + sealD * 0.5
                        let railTopY: CGFloat = topSealCenterY + sealD * 0.5 - 2
                        let railBottomY: CGFloat = h - 3
                        let railH = max(80, railBottomY - railTopY)
                        let visibleEvents = Array(displayAgendaEvents.prefix(4))
                        let activeIndex = visibleEvents.firstIndex(where: { $0.isOngoing || $0.id == model.spotlightEvent?.id })
                            ?? min(visibleEvents.count - 1, 2)

                        ZStack(alignment: .topLeading) {
                            YuelingObsidianChassis(style: style, cornerRadius: 20, showsCornerScrews: false)

                            // Full-height top-to-bottom plumb brushed-gold meridian rod + graduated horological scale
                            Canvas { ctx, sz in
                                // Top suspension stem connecting card top gold rim straight into the Moon Seal (`proto-bento.png` 1×2!)
                                let stemRect = CGRect(x: rodX - 1.05, y: 2.5, width: 2.1, height: topSealCenterY - sealD * 0.5 - 1.0)
                                ctx.fill(
                                    Path(stemRect),
                                    with: .linearGradient(
                                        Gradient(colors: [style.goldDeep, style.goldCream, style.goldMid]),
                                        startPoint: CGPoint(x: stemRect.minX, y: 0),
                                        endPoint: CGPoint(x: stemRect.maxX, y: 0)
                                    )
                                )

                                // Main vertical brushed-gold meridian rod running from Moon Seal into bottom gold rim
                                let rodRect = CGRect(x: rodX - 1.05, y: railTopY, width: 2.1, height: railH)
                                ctx.fill(
                                    Path(rodRect),
                                    with: .linearGradient(
                                        Gradient(colors: [style.goldDeep, style.goldCream, style.goldMid]),
                                        startPoint: CGPoint(x: rodRect.minX, y: railTopY),
                                        endPoint: CGPoint(x: rodRect.maxX, y: railTopY)
                                    )
                                )

                                // Left fine horizontal watchmaker hour graduation marks
                                let tickCount = 26
                                for i in 0...tickCount {
                                    let ty = railTopY + 12 + (CGFloat(i) / CGFloat(tickCount)) * (railH - 24)
                                    let isMajor = i % 3 == 0
                                    let tickW: CGFloat = isMajor ? 8.0 : 4.0
                                    var t = Path()
                                    t.move(to: CGPoint(x: rodX - 3 - tickW, y: ty))
                                    t.addLine(to: CGPoint(x: rodX - 3, y: ty))
                                    ctx.stroke(t, with: .color(style.goldMid.opacity(isMajor ? 0.38 : 0.18)), lineWidth: 0.55)
                                }

                                // Whisper-subtle horizontal guide hairlines to each meeting pin + gleaming datum line at active emerald bead
                                for idx in 0..<visibleEvents.count {
                                    let py = slotY(index: idx, total: visibleEvents.count, railTop: railTopY, railHeight: railH)
                                    let isAct = idx == activeIndex
                                    var guide = Path()
                                    guide.move(to: CGPoint(x: rodX - 12, y: py))
                                    guide.addLine(to: CGPoint(x: rodX, y: py))
                                    ctx.stroke(
                                        guide,
                                        with: .color(isAct ? style.goldCream.opacity(0.85) : style.goldMid.opacity(0.24)),
                                        lineWidth: isAct ? 0.95 : 0.55
                                    )
                                }
                            }
                            .allowsHitTesting(false)

                            // Top miniature brass moonphase seal seated cleanly atop the vertical meridian rod (pure Image 3 silhouette)
                            YuelingVerticalMoonSeal(lunarPhase: activeLunarPhase, style: style)
                                .frame(width: sealD, height: sealD)
                                .position(x: rodX, y: topSealCenterY)

                            if isNoPermissionState {
                                // Current solar emerald bead + centered authorize capsule
                                let beadY = railTopY + railH * CGFloat(activeSolarProgress)
                                YuelingEmeraldTimeBead(diameter: 8.5, style: style, haloGlow: true)
                                    .position(x: rodX, y: beadY)

                                VStack(alignment: .leading, spacing: 6) {
                                    Text(resolveText(model.status == .denied ? "calendar.status.denied" : "calendar.status.needsAccess"))
                                        .font(.system(size: 9.5, weight: .regular))
                                        .foregroundStyle(style.secondaryInk)
                                        .lineLimit(2)
                                    brassActionCapsule(
                                        title: resolveText(model.status == .denied ? "calendar.action.openSettings" : "calendar.action.authorizeShort"),
                                        style: style,
                                        compact: true
                                    ) {
                                        triggerPermissionAction()
                                    }
                                }
                                .frame(width: max(60, w - rodX - 18), alignment: .leading)
                                .position(x: rodX + 10 + (w - rodX - 18) * 0.5, y: railTopY + railH * 0.45)
                            } else if visibleEvents.isEmpty {
                                let beadY = railTopY + railH * CGFloat(activeSolarProgress)
                                YuelingEmeraldTimeBead(diameter: 8.5, style: style, haloGlow: true)
                                    .position(x: rodX, y: beadY)
                                Text(resolveText("calendar.empty.clearShort"))
                                    .font(.system(size: 10.2, weight: .regular))
                                    .foregroundStyle(style.secondaryInk)
                                    .position(x: rodX + 10 + (w - rodX - 18) * 0.5, y: beadY)
                            } else {
                                // Agenda pins & translucent emerald current-time bead riveted along the vertical meridian rod
                                ForEach(Array(visibleEvents.enumerated()), id: \.element.id) { idx, event in
                                    let y = slotY(index: idx, total: visibleEvents.count, railTop: railTopY, railHeight: railH)
                                    let isActive = idx == activeIndex

                                    // Left compact time mark (clean tabular numerals, zero overlap with horizontal sighting hairline)
                                    Text(event.timeLabel)
                                        .font(.system(size: 7.4, weight: isActive ? .semibold : .regular))
                                        .monospacedDigit()
                                        .foregroundStyle(isActive ? style.warmGoldInk : style.tertiaryInk)
                                        .lineLimit(1)
                                        .frame(width: max(22, rodX - 15), alignment: .trailing)
                                        .position(x: (rodX - 15) * 0.5 + 2, y: y)

                                    // Emerald jade time bead on current/active meeting, brass pin on others
                                    if isActive {
                                        YuelingEmeraldTimeBead(diameter: 8.8, style: style, haloGlow: true)
                                            .position(x: rodX, y: y)
                                    } else {
                                        YuelingGoldMeetingPin(diameter: 5.2, style: style, highlighted: hoveredEventID == event.id)
                                            .position(x: rodX, y: y)
                                    }

                                    // Right meeting title & time block (clickable to join/open)
                                    Button {
                                        joinOrOpen(event)
                                    } label: {
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(event.timeLabel)
                                                .font(.system(size: 8.4, weight: .medium))
                                                .monospacedDigit()
                                                .foregroundStyle(isActive ? style.warmGoldInk : style.secondaryInk)
                                                .lineLimit(1)
                                            Text(event.title)
                                                .font(.system(size: 9.6, weight: isActive ? .medium : .regular))
                                                .foregroundStyle(isActive ? style.primaryInk : style.primaryInk.opacity(0.84))
                                                .lineLimit(2)
                                                .truncationMode(.tail)
                                        }
                                        .frame(width: max(58, w - rodX - 18), alignment: .leading)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .jadeCursor(.pointer)
                                    .onHover { hovering in
                                        hoveredEventID = hovering ? event.id : (hoveredEventID == event.id ? nil : hoveredEventID)
                                    }
                                    .position(x: rodX + 9 + (w - rodX - 18) * 0.5, y: y + 4)
                                }
                            }
                        }
                        .frame(width: w, height: h)
                    }
                }
            }
    }

    private func slotY(index: Int, total: Int, railTop: CGFloat, railHeight: CGFloat) -> CGFloat {
        let usableTop = railTop + 20
        let usableBottom = railTop + railHeight - 24
        if total <= 1 {
            return (usableTop + usableBottom) * 0.44
        }
        let step = (usableBottom - usableTop) / CGFloat(total - 1)
        return usableTop + CGFloat(index) * step
    }

    // MARK: - 2×2 Master Astrolabe & Meridian Agenda (`浑天月相总仪 + 乌丝议程台`)

    private var canvas2x2MasterAstrolabeCard: some View {
        let style = instrumentStyle

        return Color.clear
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            .overlay {
                if model.status == .mistRedacted {
                    YuelingMistEclipseIrisShutter(
                        dayNumberText: resolvedDayNumber,
                        style: style,
                        cornerRadius: 20,
                        showsCornerScrews: false
                    )
                } else {
                    GeometryReader { proxy in
                        let w = max(210, proxy.size.width)
                        let h = max(210, proxy.size.height)
                        let dialSide = min(104, max(80, min(w * 0.39, h * 0.40)))
                        let visibleEvents = Array(displayAgendaEvents.prefix(3))
                        let focusID = model.spotlightEvent?.id ?? visibleEvents.first?.id

                        ZStack {
                            YuelingObsidianChassis(style: style, cornerRadius: 20, showsCornerScrews: false)

                            VStack(spacing: 0) {
                                // UPPER HALF: Left Zodiac Master Astrolabe + Right Frameless Micro-Etched Monthly Almanac
                                HStack(alignment: .center, spacing: 8) {
                                    YuelingMasterZodiacAstrolabe(
                                        lunarPhase: activeLunarPhase,
                                        solarProgress: activeSolarProgress,
                                        meetingFractions: meetingDayFractions,
                                        style: style
                                    )
                                    .frame(width: dialSide, height: dialSide)

                                    miniEtchedMonthAlmanac(style: style)
                                        .frame(maxWidth: .infinity)
                                }
                                .padding(.horizontal, 11)
                                .padding(.top, 10)
                                .padding(.bottom, 7)

                                YuelingSilkRule(style: style, horizontalInset: 10)

                                // LOWER HALF: Silk-Ruled Meridian Agenda with Deployed Horizontal Brass Join Latch
                                if isNoPermissionState {
                                    VStack(spacing: 6) {
                                        Spacer(minLength: 0)
                                        Text(resolveText(model.status == .denied ? "calendar.status.denied" : "calendar.status.needsAccess"))
                                            .font(.system(size: 10.2, weight: .regular))
                                            .foregroundStyle(style.secondaryInk)
                                            .lineLimit(1)
                                        brassActionCapsule(
                                            title: resolveText(model.status == .denied ? "calendar.action.openSettings" : "calendar.permission.authorize"),
                                            style: style,
                                            compact: true
                                        ) {
                                            triggerPermissionAction()
                                        }
                                        Spacer(minLength: 0)
                                    }
                                    .padding(.horizontal, 12)
                                } else if visibleEvents.isEmpty {
                                    VStack(spacing: 3) {
                                        Spacer(minLength: 0)
                                        Text(resolveText("calendar.empty.dayClear"))
                                            .font(.system(size: 10.8, weight: .regular))
                                            .foregroundStyle(style.secondaryInk)
                                            .lineLimit(1)
                                        Spacer(minLength: 0)
                                    }
                                } else {
                                    canvas2x2MeridianAgendaRows(
                                        events: visibleEvents,
                                        focusID: focusID,
                                        style: style
                                    )
                                    .padding(.leading, 10)
                                    .padding(.trailing, 3)
                                    .padding(.vertical, 6)
                                }
                            }
                            .frame(width: w, height: h)
                        }
                    }
                }
            }
    }

    private func miniEtchedMonthAlmanac(style: YuelingInstrumentStyle) -> some View {
        let symbols = model.weekdaySymbols.count == 7
            ? model.weekdaySymbols
            : ["S", "M", "T", "W", "T", "F", "S"]
        let cells = Array(model.dayCells.prefix(35))
        let rows = stride(from: 0, to: cells.count, by: 7).map { start in
            Array(cells[start..<min(start + 7, cells.count)])
        }

        return VStack(spacing: 3) {
            // Header: `DEC / 12月` + hover-only micro prev/next month controls
            HStack(spacing: 3) {
                if isDeckHovered {
                    Button { dispatch(model.prevMonthActionID) } label: {
                        JadeIcon(name: .arrowLeft, size: 8.5, style: .engraved, monochromeColor: style.warmGoldInk)
                            .padding(2)
                    }
                    .buttonStyle(.plain)
                    .jadeCursor(.pointer)
                }
                Spacer(minLength: 0)
                Text(model.monthTitle.isEmpty ? resolvedMonthShort : model.monthTitle)
                    .font(.system(size: 9.2, weight: .medium, design: .rounded))
                    .tracking(0.35)
                    .foregroundStyle(style.warmGoldInk)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if isDeckHovered {
                    Button { dispatch(model.nextMonthActionID) } label: {
                        JadeIcon(name: .arrowRight, size: 8.5, style: .engraved, monochromeColor: style.warmGoldInk)
                            .padding(2)
                    }
                    .buttonStyle(.plain)
                    .jadeCursor(.pointer)
                }
            }

            // Micro etched weekday initials
            HStack(spacing: 0) {
                ForEach(Array(symbols.enumerated()), id: \.offset) { _, sym in
                    Text(sym)
                        .font(.system(size: 6.8, weight: .medium))
                        .foregroundStyle(style.tertiaryInk)
                        .frame(maxWidth: .infinity)
                }
            }

            // 5-row frameless interactive date grid (thin gold circle on today, gold micro-dot on meeting days)
            VStack(spacing: 1.5) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    HStack(spacing: 0) {
                        ForEach(row) { cell in
                            if cell.isCurrentMonth {
                                Button {
                                    dispatch("\(model.selectDayActionPrefix)\(cell.id)")
                                } label: {
                                    VStack(spacing: 0.5) {
                                        Text("\(cell.dayNumber)")
                                            .font(.system(size: 7.8, weight: cell.isToday ? .semibold : .regular))
                                            .monospacedDigit()
                                            .foregroundStyle(cell.isToday ? style.goldCream : style.primaryInk.opacity(0.86))
                                            .frame(width: 14, height: 13)
                                            .background {
                                                if cell.isToday {
                                                    Circle().strokeBorder(style.goldLight, lineWidth: 0.85)
                                                } else if cell.isSelected {
                                                    Circle().fill(style.goldMid.opacity(0.24))
                                                }
                                            }

                                        Circle()
                                            .fill(cell.dotHexes.isEmpty ? Color.clear : style.goldLight)
                                            .frame(width: 2.2, height: 2.2)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .jadeCursor(.pointer)
                            } else {
                                Color.clear
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 15.5)
                            }
                        }
                    }
                }
            }
        }
    }

    private func canvas2x2MeridianAgendaRows(
        events: [JadeCalendarDeckEvent],
        focusID: String?,
        style: YuelingInstrumentStyle
    ) -> some View {
        let rodX: CGFloat = 42

        return ZStack(alignment: .leading) {
            // Continuous vertical brushed-gold meridian rod linking all 3 agenda rows
            Canvas { ctx, sz in
                let topY: CGFloat = 5
                let botY: CGFloat = max(topY + 10, sz.height - 5)
                let rod = CGRect(x: rodX - 0.9, y: topY, width: 1.8, height: botY - topY)
                ctx.fill(
                    Path(rod),
                    with: .linearGradient(
                        Gradient(colors: [style.goldDeep, style.goldCream, style.goldMid]),
                        startPoint: CGPoint(x: rod.minX, y: topY),
                        endPoint: CGPoint(x: rod.maxX, y: topY)
                    )
                )
                // Top & bottom miniature brass finials
                for fy in [topY, botY] {
                    ctx.fill(Path(ellipseIn: CGRect(x: rodX - 2.0, y: fy - 2.0, width: 4.0, height: 4.0)), with: .color(style.goldLight))
                }
            }
            .allowsHitTesting(false)

            VStack(spacing: 0) {
                ForEach(Array(events.enumerated()), id: \.element.id) { idx, event in
                    let isFocused = event.id == focusID
                    let canJoin = (event.meetingURL?.isEmpty == false) || isFocused

                    HStack(spacing: 0) {
                        Text(event.timeLabel)
                            .font(.system(size: 9.8, weight: isFocused ? .medium : .regular))
                            .monospacedDigit()
                            .foregroundStyle(isFocused ? style.warmGoldInk : style.secondaryInk)
                            .frame(width: rodX - 8, alignment: .trailing)

                        ZStack {
                            YuelingGoldMeetingPin(
                                diameter: isFocused ? 6.0 : 4.8,
                                style: style,
                                highlighted: isFocused
                            )
                        }
                        .frame(width: 16)

                        Button {
                            joinOrOpen(event)
                        } label: {
                            Text(event.title)
                                .font(.system(size: 10.6, weight: isFocused ? .medium : .regular))
                                .foregroundStyle(isFocused ? style.primaryInk : style.primaryInk.opacity(0.84))
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .jadeCursor(.pointer)

                        if isFocused && canJoin {
                            YuelingCompactBrassLatch(
                                orientation: .horizontal,
                                style: style,
                                tooltip: resolveText(
                                    (event.meetingURL?.isEmpty == false)
                                        ? "calendar.action.joinMeeting"
                                        : "calendar.action.openCalendar"
                                ),
                                reduceMotion: reduceMotion
                            ) {
                                joinOrOpen(event)
                            }
                            .padding(.leading, 4)
                        }
                    }
                    .frame(maxHeight: .infinity)
                    .padding(.vertical, 3)
                    .padding(.leading, 3)
                    .padding(.trailing, isFocused ? 0 : 8)
                    .background {
                        if isFocused {
                            Rectangle()
                                .fill(
                                    LinearGradient(
                                        stops: [
                                            .init(color: Color(red: 0.20, green: 0.175, blue: 0.130).opacity(0.82), location: 0.00),
                                            .init(color: Color(red: 0.12, green: 0.105, blue: 0.085).opacity(0.88), location: 0.55),
                                            .init(color: Color(red: 0.08, green: 0.075, blue: 0.068).opacity(0.92), location: 1.00)
                                        ],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                                .overlay(alignment: .top) {
                                    Rectangle()
                                        .fill(
                                            LinearGradient(
                                                colors: [style.goldMid.opacity(0.30), style.goldCream.opacity(0.68), style.goldMid.opacity(0.42)],
                                                startPoint: .leading,
                                                endPoint: .trailing
                                            )
                                        )
                                        .frame(height: 0.85)
                                }
                                .overlay(alignment: .bottom) {
                                    Rectangle()
                                        .fill(
                                            LinearGradient(
                                                colors: [style.goldMid.opacity(0.35), style.goldLight.opacity(0.60), style.goldMid.opacity(0.45)],
                                                startPoint: .leading,
                                                endPoint: .trailing
                                            )
                                        )
                                        .frame(height: 0.85)
                                }
                                .overlay(alignment: .leading) {
                                    Rectangle().fill(style.goldMid.opacity(0.32)).frame(width: 0.75)
                                }
                        }
                    }

                    if idx < events.count - 1 {
                        YuelingSilkRule(style: style, horizontalInset: rodX + 6)
                    }
                }
            }
        }
    }

    // MARK: - Shared Subtle Brushed-Brass Action Pill (Permission / Back-Face Join)

    func brassActionCapsule(
        title: String,
        style: YuelingInstrumentStyle,
        compact: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: compact ? 9.2 : 10.0, weight: .semibold, design: .rounded))
                .foregroundStyle(style.goldCream)
                .lineLimit(1)
                .padding(.horizontal, compact ? 9 : 11)
                .padding(.vertical, compact ? 3.5 : 4.5)
                .background(
                    Capsule(style: .continuous)
                        .fill(style.goldMid.opacity(0.18))
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(style.goldLight.opacity(0.55), lineWidth: 0.75)
                        )
                )
        }
        .buttonStyle(.plain)
        .jadeCursor(.pointer)
    }
}
