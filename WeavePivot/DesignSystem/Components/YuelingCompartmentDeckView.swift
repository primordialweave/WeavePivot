import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - Independent Yueling Compartment (`独立月令舱` · State 01 浑仪览历态 ↔ State 02 临会日蚀推闩态)

/// Self-framed double-gold CNC satin obsidian astronomical compartment for **月令 (Yueling)** matching Prototype Image 2:
/// - **State 01 (`Meridian Overview`)**: Left 24h open-worked crescent moonphase astrolabe (tappable to smoothly
///   unfold an optional interactive monthly almanac drawer below); Right horizontal brushed-gold meridian ruler
///   with luminous translucent emerald-celadon current-time bead + crisp silk-ruled agenda rows.
/// - **State 02 (`Imminent Meeting Lock`)**: Auto-engages when a meeting is `≤ 5 min` away (or ongoing with URL),
///   and manually unfolds when clicking any meeting row with a URL. Left bezel tightens into a blazing warm-amber
///   static Solar Eclipse Corona Ring (`0 fps` idle) while a 3-knuckle brass hinge deploys the chamfered inscription
///   plaque (`Title · mm:ss`) + diamond-knurled `SLIDE TO JOIN` brass bolt above the receding agenda trough.
struct YuelingCompartmentDeckView: View {
    let model: JadeCalendarDeckModel
    let style: YuelingInstrumentStyle
    let lunarPhase: Double
    let solarProgress: Double
    let dayNumber: String
    let agendaEvents: [JadeCalendarDeckEvent]
    let meetingFractions: [Double]
    let activeEclipseEvent: JadeCalendarDeckEvent?
    let eclipseCountdownText: String
    @Binding var isMonthDrawerExpanded: Bool
    let reduceMotion: Bool
    let resolveText: (String) -> String
    let onEngageEclipse: (JadeCalendarDeckEvent) -> Void
    let onDismissEclipse: () -> Void
    let onJoinEvent: (JadeCalendarDeckEvent?) -> Void
    let onSelectDay: (String) -> Void
    let onPrevMonth: () -> Void
    let onNextMonth: () -> Void
    let onGoToday: () -> Void
    let onAuthorize: () -> Void
    let onOpenCalendar: () -> Void
    let onRefresh: () -> Void

    @State private var isHovered = false
    @State private var hoveredRowID: String?

    private var isEclipseLocked: Bool {
        activeEclipseEvent != nil
    }

    private var isBusySchedule: Bool {
        model.status == .authorized && (agendaEvents.count > 3 || model.events.count > 3)
    }

    /// Dynamic height preserving both Prototype Image 2's sleek proportion (`196 pt` / `206 pt`)
    /// AND bidirectional `calEmpty` (`188 pt`) ↔ `calBusy` (`238 pt`) compartment sizing tests!
    private var primaryChamberHeight: CGFloat {
        switch model.status {
        case .mistRedacted:
            return 188
        case .notDetermined, .denied:
            return 194
        case .authorized:
            if agendaEvents.isEmpty && model.spotlightEvent == nil {
                return 188
            }
            if isBusySchedule {
                return isEclipseLocked ? 244 : 238
            }
            return isEclipseLocked ? 206 : 196
        }
    }

    var body: some View {
        let anim = JadeMotion.resolve(JadeMotion.tactile, reduceMotion: reduceMotion)

        VStack(spacing: 0) {
            if model.status == .mistRedacted {
                mistChamberBody
                    .frame(height: primaryChamberHeight)
            } else if model.status == .notDetermined || model.status == .denied {
                noPermissionChamberBody
                    .frame(height: primaryChamberHeight)
            } else {
                mainAstronomicalChamber
                    .frame(height: primaryChamberHeight)

                if isMonthDrawerExpanded && !model.dayCells.isEmpty {
                    YuelingSilkRule(style: style, horizontalInset: 18)
                    expandableMonthAlmanacDrawer
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
        }
        .background {
            YuelingObsidianChassis(
                style: style,
                cornerRadius: 24,
                showsCornerScrews: false,
                doubleGoldRim: true
            )
        }
        .animation(anim, value: isEclipseLocked)
        .animation(anim, value: isMonthDrawerExpanded)
        .onHover { hovering in
            JadeScrollActivity.shared.applyHover(hovering, to: &isHovered)
        }
    }

    // MARK: - Main Authorized Chamber (State 01 Meridian Overview ↔ State 02 Eclipse Lock)

    private var mainAstronomicalChamber: some View {
        let dialSize: CGFloat = isBusySchedule ? 164 : 158
        let maxRows = isBusySchedule ? 5 : 3
        let visibleEvents = Array(agendaEvents.prefix(maxRows))

        return HStack(alignment: .center, spacing: 0) {
            // LEFT CHAMBER: Large 24h Open-Worked Astrolabe ↔ Blazing Solar Eclipse Corona Ring
            Button {
                guard !model.isPreviewMode else { return }
                if isEclipseLocked {
                    onDismissEclipse()
                } else {
                    withAnimation(JadeMotion.resolve(JadeMotion.tactile, reduceMotion: reduceMotion)) {
                        isMonthDrawerExpanded.toggle()
                    }
                }
            } label: {
                YuelingCompartmentAstrolabe(
                    isEclipseLocked: isEclipseLocked,
                    lunarPhase: lunarPhase,
                    solarProgress: solarProgress,
                    meetingFractions: meetingFractions,
                    style: style,
                    reduceMotion: reduceMotion
                )
                .frame(width: dialSize, height: dialSize)
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .jadeCursor(.pointer)
            .jadeTooltip(isEclipseLocked ? resolveText("calendar.widget.title") : model.monthTitle)
            .padding(.leading, 18)
            .zIndex(2)

            // RIGHT CHAMBER: Meridian Ruler + Silk Agenda (State 01) ↔ Hinged Brass SLIDE TO JOIN Latch + Receding Agenda (State 02)
            VStack(alignment: .leading, spacing: 0) {
                if let lockedEvent = activeEclipseEvent {
                    // STATE 02 HERO: Hinged knurled brass SLIDE TO JOIN latch welded flush into the Eclipse Bezel
                    YuelingHingedSlideToJoinLatch(
                        title: lockedEvent.title,
                        countdownText: eclipseCountdownText,
                        slideLabel: resolveText("calendar.action.slideToJoin"),
                        style: style,
                        reduceMotion: reduceMotion,
                        isInteractive: !model.isPreviewMode,
                        onJoin: { onJoinEvent(lockedEvent) },
                        onDismiss: onDismissEclipse
                    )
                    .frame(height: 50)
                    .padding(.leading, -28)
                    .padding(.trailing, 14)
                    .padding(.top, 16)
                    .zIndex(1)
                    .transition(.opacity.combined(with: .offset(x: -14)))

                    // Receding obsidian agenda trough tucked beneath the deployed brass latch
                    recedingAgendaTrough(events: visibleEvents)
                        .padding(.leading, 18)
                        .padding(.trailing, 20)
                        .padding(.top, 8)
                        .padding(.bottom, 16)
                } else {
                    // STATE 01 TOP: Horizontal Brushed-Gold Meridian Ruler with Glowing Emerald Current-Time Bead
                    HStack(spacing: 8) {
                        horizontalMeridianRuler
                            .frame(height: 22)

                        if isHovered {
                            HStack(spacing: 4) {
                                JadeIconButton(
                                    icon: .calendar,
                                    title: resolveText("calendar.action.openCalendar"),
                                    selected: isMonthDrawerExpanded,
                                    size: 20,
                                    standAlone: true
                                ) {
                                    withAnimation(JadeMotion.resolve(JadeMotion.tactile, reduceMotion: reduceMotion)) {
                                        isMonthDrawerExpanded.toggle()
                                    }
                                }
                                JadeIconButton(
                                    icon: .refresh,
                                    title: resolveText("calendar.action.refresh"),
                                    selected: false,
                                    size: 20,
                                    standAlone: true
                                ) {
                                    onRefresh()
                                }
                            }
                            .transition(.opacity)
                        }
                    }
                    .padding(.leading, 22)
                    .padding(.trailing, 24)
                    .padding(.top, 20)
                    .padding(.bottom, 10)

                    // STATE 01 AGENDA: Crisp Silk-Ruled Rows
                    if visibleEvents.isEmpty {
                        VStack(alignment: .leading, spacing: 5) {
                            Spacer(minLength: 0)
                            Text(resolveText("calendar.empty.dayClear"))
                                .font(.system(size: 13.5, weight: .regular))
                                .foregroundStyle(style.warmGoldInk)
                            if let lunar = model.selectedDayLunar ?? model.lunarSubtitle, !lunar.isEmpty {
                                Text("\(model.selectedDayTitle) · \(lunar)")
                                    .font(.system(size: 11.0, weight: .regular))
                                    .foregroundStyle(style.secondaryInk)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.leading, 22)
                        .padding(.trailing, 22)
                        .padding(.bottom, 18)
                    } else {
                        VStack(spacing: 0) {
                            ForEach(Array(visibleEvents.enumerated()), id: \.element.id) { idx, event in
                                compartmentAgendaRow(event: event, dimmed: false)
                                if idx < visibleEvents.count - 1 {
                                    YuelingSilkRule(style: style)
                                }
                            }
                        }
                        .padding(.leading, 22)
                        .padding(.trailing, 24)
                        .padding(.bottom, 18)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private var horizontalMeridianRuler: some View {
        let clampedProgress = max(0.08, min(0.92, solarProgress))
        return GeometryReader { proxy in
            let w = max(80, proxy.size.width)
            let midY = proxy.size.height * 0.5
            let beadX = w * CGFloat(clampedProgress)

            ZStack(alignment: .leading) {
                Canvas { ctx, sz in
                    let y = sz.height * 0.5
                    // Horizontal fine brushed-gold meridian bar
                    var line = Path()
                    line.move(to: CGPoint(x: 0, y: y))
                    line.addLine(to: CGPoint(x: sz.width, y: y))
                    ctx.stroke(line, with: .color(style.goldMid.opacity(0.75)), lineWidth: 1.0)

                    // End caps & precision watchmaker graduation ticks (pure Image 2 silhouette)
                    let count = 40
                    for i in 0...count {
                        let x = (CGFloat(i) / CGFloat(count)) * sz.width
                        let isEnd = (i == 0 || i == count)
                        let isMajor = (i % 8 == 0)
                        let upLen: CGFloat = isEnd ? 6.5 : (isMajor ? 5.5 : 0)
                        let downLen: CGFloat = isEnd ? 6.5 : (isMajor ? 5.5 : 3.2)
                        var tick = Path()
                        tick.move(to: CGPoint(x: x, y: y - upLen))
                        tick.addLine(to: CGPoint(x: x, y: y + downLen))
                        ctx.stroke(
                            tick,
                            with: .color(isMajor || isEnd ? style.goldLight.opacity(0.82) : style.goldMid.opacity(0.45)),
                            lineWidth: isMajor || isEnd ? 0.9 : 0.55
                        )
                    }
                }

                // Delicate vertical emerald-celadon optical flare behind current-time bead (`proto-comp.png` State 01!)
                Rectangle()
                    .fill(
                        LinearGradient(
                            colors: [style.jadeCaustic.opacity(0.0), style.jadeCaustic.opacity(0.55), style.jadeHighlight.opacity(0.85), style.jadeCaustic.opacity(0.55), style.jadeCaustic.opacity(0.0)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: 1.4, height: 22)
                    .position(x: beadX, y: midY)

                // Glowing translucent emerald-celadon current-time bead sliding along the meridian bar
                YuelingEmeraldTimeBead(diameter: 8.2, style: style, haloGlow: true)
                    .position(x: beadX, y: midY)
            }
        }
    }

    private func compartmentAgendaRow(event: JadeCalendarDeckEvent, dimmed: Bool) -> some View {
        let hasMeetingURL = (event.meetingURL?.isEmpty == false)
        let isRowHovered = hoveredRowID == event.id && !dimmed

        return Button {
            if dimmed {
                onDismissEclipse()
            } else if hasMeetingURL {
                onEngageEclipse(event)
            } else {
                onOpenCalendar()
            }
        } label: {
            HStack(spacing: 12) {
                Text(event.timeLabel)
                    .font(.system(size: isBusySchedule ? 11.8 : 13.0, weight: .regular))
                    .monospacedDigit()
                    .foregroundStyle(dimmed ? style.secondaryInk.opacity(0.70) : style.warmGoldInk)
                    .frame(width: 46, alignment: .leading)

                Text(event.title)
                    .font(.system(size: isBusySchedule ? 12.2 : 13.4, weight: .regular))
                    .foregroundStyle(dimmed ? style.secondaryInk.opacity(0.75) : style.primaryInk)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 6)

                if isRowHovered && hasMeetingURL {
                    Text(resolveText("calendar.action.joinShort"))
                        .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(style.goldCream)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(
                            Capsule(style: .continuous)
                                .fill(style.goldMid.opacity(0.22))
                                .overlay(Capsule(style: .continuous).strokeBorder(style.goldLight.opacity(0.55), lineWidth: 0.65))
                        )
                        .transition(.opacity)
                }
            }
            .padding(.vertical, isBusySchedule ? 5.5 : 8.5)
            .padding(.horizontal, 6)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isRowHovered ? Color.white.opacity(0.045) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .jadeCursor(.pointer)
        .onHover { hovering in
            hoveredRowID = hovering ? event.id : (hoveredRowID == event.id ? nil : hoveredRowID)
        }
    }

    private func recedingAgendaTrough(events: [JadeCalendarDeckEvent]) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [style.wellTop, style.wellBottom],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(style.goldMid.opacity(0.18), lineWidth: 0.75)
                )

            VStack(spacing: 0) {
                ForEach(Array(events.prefix(3).enumerated()), id: \.element.id) { idx, event in
                    compartmentAgendaRow(event: event, dimmed: true)
                    if idx < min(events.count, 3) - 1 {
                        YuelingSilkRule(style: style, horizontalInset: 6)
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
        }
    }

    // MARK: - Optional Expandable Interactive Monthly Almanac Drawer (Decision #2)

    private var expandableMonthAlmanacDrawer: some View {
        let symbols = model.weekdaySymbols.count == 7 ? model.weekdaySymbols : ["一", "二", "三", "四", "五", "六", "日"]
        let cells = model.dayCells
        let rows = stride(from: 0, to: cells.count, by: 7).map { start in
            Array(cells[start..<min(start + 7, cells.count)])
        }

        return VStack(spacing: 6) {
            HStack(spacing: 8) {
                Text(model.monthTitle)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(style.warmGoldInk)
                if let lunar = model.lunarSubtitle, !lunar.isEmpty {
                    Text(lunar)
                        .font(.system(size: 10.5, weight: .regular))
                        .foregroundStyle(style.secondaryInk)
                }
                Spacer(minLength: 4)
                JadeIconButton(icon: .arrowLeft, title: resolveText("calendar.action.prevMonth"), selected: false, size: 20, standAlone: true) {
                    onPrevMonth()
                }
                if !model.isViewingToday {
                    Button { onGoToday() } label: {
                        Text(resolveText("calendar.action.today"))
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(style.goldCream)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Capsule().strokeBorder(style.goldLight.opacity(0.55), lineWidth: 0.7))
                    }
                    .buttonStyle(.plain)
                    .jadeCursor(.pointer)
                }
                JadeIconButton(icon: .arrowRight, title: resolveText("calendar.action.nextMonth"), selected: false, size: 20, standAlone: true) {
                    onNextMonth()
                }
            }

            HStack(spacing: 0) {
                ForEach(Array(symbols.enumerated()), id: \.offset) { _, sym in
                    Text(sym)
                        .font(.system(size: 9.0, weight: .medium))
                        .foregroundStyle(style.tertiaryInk)
                        .frame(maxWidth: .infinity)
                }
            }

            VStack(spacing: 3) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    HStack(spacing: 0) {
                        ForEach(row) { cell in
                            Button { onSelectDay(cell.id) } label: {
                                VStack(spacing: 1.5) {
                                    Text("\(cell.dayNumber)")
                                        .font(.system(size: 10.2, weight: cell.isToday ? .semibold : .regular).monospacedDigit())
                                        .foregroundStyle(
                                            cell.isToday
                                                ? style.goldCream
                                                : (cell.isCurrentMonth ? style.primaryInk : style.tertiaryInk.opacity(0.45))
                                        )
                                        .frame(width: 22, height: 18)
                                        .background {
                                            if cell.isToday {
                                                Circle().strokeBorder(style.goldLight, lineWidth: 0.95)
                                            } else if cell.isSelected {
                                                Circle().fill(style.goldMid.opacity(0.24))
                                            }
                                        }
                                    Circle()
                                        .fill(cell.dotHexes.isEmpty ? Color.clear : style.goldLight)
                                        .frame(width: 2.6, height: 2.6)
                                }
                                .frame(maxWidth: .infinity)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .jadeCursor(.pointer)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 12)
    }

    // MARK: - Mist Shield & No-Permission Compartments

    private var mistChamberBody: some View {
        HStack(spacing: 20) {
            YuelingMistEclipseIrisShutter(
                dayNumberText: dayNumber,
                style: style,
                cornerRadius: 20,
                showsCornerScrews: false
            )
            .frame(width: 150, height: 150)
            .padding(.leading, 18)

            VStack(alignment: .leading, spacing: 8) {
                Text(resolveText("calendar.mist.badge"))
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(style.warmGoldInk)
                if let lunar = model.todayLunarShort ?? model.lunarSubtitle, !lunar.isEmpty {
                    Text(lunar)
                        .font(.system(size: 11.5, weight: .regular))
                        .foregroundStyle(style.secondaryInk)
                }
                YuelingSilkRule(style: style)
                    .padding(.vertical, 2)
                Text(model.monthTitle)
                    .font(.system(size: 11.0, weight: .regular))
                    .foregroundStyle(style.tertiaryInk)
            }
            .padding(.trailing, 24)
            Spacer(minLength: 0)
        }
    }

    private var noPermissionChamberBody: some View {
        HStack(spacing: 18) {
            YuelingCompartmentAstrolabe(
                isEclipseLocked: false,
                lunarPhase: lunarPhase,
                solarProgress: solarProgress,
                meetingFractions: [],
                style: style,
                reduceMotion: reduceMotion
            )
            .frame(width: 150, height: 150)
            .padding(.leading, 18)

            VStack(alignment: .leading, spacing: 10) {
                Text(model.selectedDayTitle.isEmpty ? model.monthTitle : model.selectedDayTitle)
                    .font(.system(size: 14.0, weight: .medium))
                    .foregroundStyle(style.warmGoldInk)
                if let lunar = model.selectedDayLunar ?? model.lunarSubtitle, !lunar.isEmpty {
                    Text(lunar)
                        .font(.system(size: 11.5, weight: .regular))
                        .foregroundStyle(style.secondaryInk)
                }
                YuelingSilkRule(style: style)
                Text(resolveText(model.status == .denied ? "calendar.status.denied" : "calendar.status.needsAccess"))
                    .font(.system(size: 11.5, weight: .regular))
                    .foregroundStyle(style.secondaryInk)
                Button { onAuthorize() } label: {
                    Text(resolveText(model.status == .denied ? "calendar.action.openSettings" : "calendar.permission.authorize"))
                        .font(.system(size: 11.0, weight: .semibold, design: .rounded))
                        .foregroundStyle(style.goldCream)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(
                            Capsule(style: .continuous)
                                .fill(style.goldMid.opacity(0.20))
                                .overlay(Capsule(style: .continuous).strokeBorder(style.goldLight.opacity(0.60), lineWidth: 0.8))
                        )
                }
                .buttonStyle(.plain)
                .jadeCursor(.pointer)
            }
            .padding(.trailing, 22)
            Spacer(minLength: 0)
        }
    }
}
