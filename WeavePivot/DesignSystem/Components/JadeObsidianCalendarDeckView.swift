import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

/// Native Obsidian Gold (`鎏金墨玉`) × Liquid Celadon Jade calendar & almanac view for **月令** (`CalendarPlugin`).
/// Renders five purpose-built footprints (`1×1`, `2×1`, `1×2`, `2×2`, and `compartment`),
/// all hosted inside the unified `.jadeSurface(.inset)` Obsidian Gold surface,
/// with interactive month navigation, clickable day selection, calendar-colored accent rails, live meeting progress,
/// and full Reduce Motion / Reduce Transparency / Mist Shield support (`JUI-01..15`, `MOT-01..12`).
public struct JadeObsidianCalendarDeckView: View {
    public let pluginID: String
    public let surfaceID: String
    public let model: JadeCalendarDeckModel
    public let crownColor: Color
    public let resolveText: (String) -> String
    public let onAction: @MainActor (JadeDeclarativeActionEvent) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @State private var hoveredDayID: String?
    @State private var hoveredEventID: String?

    public init(
        pluginID: String,
        surfaceID: String,
        model: JadeCalendarDeckModel,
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
    private var amberGlow: Color { Color(red: 0.929, green: 0.725, blue: 0.369) }
    private var cinnabarSoft: Color { Color(red: 0.867, green: 0.486, blue: 0.439) }
    private var primaryInk: Color { Color(red: 0.968, green: 0.953, blue: 0.918) }
    private var secondaryInk: Color { Color(red: 0.720, green: 0.694, blue: 0.646) }
    private var tertiaryInk: Color { Color(red: 0.545, green: 0.518, blue: 0.470) }
    private var obsidianGlyph: Color { Color(red: 0.055, green: 0.051, blue: 0.047) }
    private var hairline: Color { champagne.opacity(0.15) }

    public var body: some View {
        Group {
            if model.layout == .compartment {
                compartmentContainer
            } else {
                bentoBody
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(resolveText(model.title))
    }

    // MARK: - Bento Dispatch

    @ViewBuilder
    private var bentoBody: some View {
        switch model.status {
        case .notDetermined, .denied, .mistRedacted:
            bentoSpecialStatusView
        case .authorized:
            switch model.layout {
            case .compact1x1:
                compact1x1View
            case .wide2x1:
                wide2x1View
            case .tall1x2:
                tall1x2View
            case .canvas2x2:
                canvas2x2View
            case .compartment:
                compartmentContainer
            }
        }
    }

    // MARK: - 1×1 Almanac Stamp + Up Next (`~124 × 80 pt`)

    private var compact1x1View: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(model.todayWeekday)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(champagne)
                    .lineLimit(1)
                Spacer(minLength: 2)
                if let badge = model.spotlightEvent?.countdownLabel {
                    countdownPill(
                        badge,
                        isOngoing: model.spotlightEvent?.isOngoing == true,
                        compact: true
                    )
                } else {
                    Text(model.todayMonthShort)
                        .font(.system(size: 9.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(tertiaryInk)
                        .lineLimit(1)
                }
            }

            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(model.todayDayNumber)
                    .font(.system(size: 25, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(primaryInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                if let lunar = model.todayLunarShort {
                    Text(lunar)
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(tertiaryInk)
                        .lineLimit(1)
                } else if model.spotlightEvent?.countdownLabel != nil {
                    Text(model.todayMonthShort)
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(tertiaryInk)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.top, 1)

            Spacer(minLength: 3)

            if let next = model.spotlightEvent ?? model.events.first {
                HStack(spacing: 5) {
                    RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                        .fill(accentColor(hex: next.accentHex))
                        .frame(width: 2.5, height: 14)
                    Text(next.title)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(primaryInk.opacity(0.92))
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    if !next.isAllDay {
                        Text(next.timeLabel)
                            .font(.system(size: 9.5, weight: .medium).monospacedDigit())
                            .foregroundStyle(secondaryInk)
                            .lineLimit(1)
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 3.5)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(accentColor(hex: next.accentHex).opacity(0.11))
                )
            } else {
                HStack(spacing: 5) {
                    Circle()
                        .fill(celadonGlow.opacity(0.75))
                        .frame(width: 5, height: 5)
                    Text(resolveText("calendar.empty.clearShort"))
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(secondaryInk)
                        .lineLimit(1)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: - 2×1 Date Stamp + Spotlight Meeting Card (`~282 × 80 pt`)

    private var wide2x1View: some View {
        let spotlight = model.spotlightEvent ?? model.events.first
        let secondEvent = model.events.first(where: { $0.id != spotlight?.id && !$0.isPast })

        return HStack(alignment: .center, spacing: 10) {
            // Left Almanac Date Stamp
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Text(model.todayWeekday)
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(champagne)
                    Text(model.todayMonthShort)
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(tertiaryInk)
                }
                .lineLimit(1)

                Text(model.todayDayNumber)
                    .font(.system(size: 28, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(primaryInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)

                Spacer(minLength: 2)

                HStack(spacing: 4) {
                    if let lunar = model.todayLunarShort {
                        Text(lunar)
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(tertiaryInk)
                            .lineLimit(1)
                    }
                    if !model.todayDotHexes.isEmpty {
                        HStack(spacing: 2.5) {
                            ForEach(Array(model.todayDotHexes.prefix(4).enumerated()), id: \.offset) { _, hex in
                                Circle()
                                    .fill(accentColor(hex: hex))
                                    .frame(width: 4, height: 4)
                            }
                        }
                    }
                }
            }
            .frame(width: 66, alignment: .leading)
            .frame(maxHeight: .infinity, alignment: .topLeading)

            Rectangle()
                .fill(hairline)
                .frame(width: 0.7)
                .padding(.vertical, 3)

            // Right Spotlight Agenda
            VStack(alignment: .leading, spacing: 5) {
                if let spotlight {
                    wideSpotlightCard(spotlight)
                    if let secondEvent {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(accentColor(hex: secondEvent.accentHex))
                                .frame(width: 4.5, height: 4.5)
                            Text(secondEvent.timeLabel)
                                .font(.system(size: 9.5, weight: .medium).monospacedDigit())
                                .foregroundStyle(tertiaryInk)
                                .lineLimit(1)
                            Text(secondEvent.title)
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(secondaryInk)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 2)
                    } else {
                        Spacer(minLength: 0)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            JadeIcon(name: .calendar, size: 13, style: .engraved, monochromeColor: celadonGlow.opacity(0.85))
                            Text(resolveText("calendar.empty.title"))
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(primaryInk.opacity(0.88))
                                .lineLimit(1)
                        }
                        Text(model.weekOfYearLabel)
                            .font(.system(size: 9.5, weight: .medium).monospacedDigit())
                            .foregroundStyle(tertiaryInk)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func wideSpotlightCard(_ event: JadeCalendarDeckEvent) -> some View {
        let accent = accentColor(hex: event.accentHex)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .center, spacing: 6) {
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(accent)
                    .frame(width: 2.5, height: 26)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(event.title)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(primaryInk)
                            .lineLimit(1)
                        Spacer(minLength: 2)
                        if let badge = event.countdownLabel {
                            countdownPill(badge, isOngoing: event.isOngoing, compact: true)
                        }
                    }

                    HStack(spacing: 5) {
                        Text(formattedTimeSpan(event))
                            .font(.system(size: 9.5, weight: .medium).monospacedDigit())
                            .foregroundStyle(secondaryInk)
                            .lineLimit(1)
                        if let location = event.location, !location.isEmpty, event.meetingURL == nil {
                            Text("· \(location)")
                                .font(.system(size: 9.5))
                                .foregroundStyle(tertiaryInk)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 2)
                        if event.meetingURL != nil {
                            HStack(spacing: 4) {
                                microActionPill(
                                    title: resolveText("calendar.action.joinShort"),
                                    icon: .video,
                                    prominent: true,
                                    actionID: "\(model.joinMeetingActionPrefix)\(event.id)"
                                )
                                microIconButton(
                                    icon: .copy,
                                    tooltipKey: "calendar.action.copyMeetingLink",
                                    actionID: "\(model.copyMeetingLinkPrefix)\(event.id)"
                                )
                            }
                        }
                    }
                }
            }

            if let progress = event.progress {
                meetingProgressTrack(progress: progress, accent: accent, height: 2.5)
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(accent.opacity(reduceTransparency ? 0.16 : 0.11))
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(accent.opacity(0.24), lineWidth: 0.65)
                )
        )
    }

    // MARK: - 1×2 Mini Month Calendar + Day Agenda (`~124 × 190 pt`)

    private var tall1x2View: some View {
        VStack(alignment: .leading, spacing: 5) {
            // Compact Month Header
            HStack(spacing: 4) {
                Text(model.monthTitle)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(champagneBright)
                    .lineLimit(1)
                if !model.isViewingToday {
                    todayDotButton
                }
                Spacer(minLength: 2)
                monthNavArrow(.arrowLeft, actionID: model.prevMonthActionID, tooltipKey: "calendar.action.prevMonth", size: 15)
                monthNavArrow(.arrowRight, actionID: model.nextMonthActionID, tooltipKey: "calendar.action.nextMonth", size: 15)
            }

            // Interactive Compact Month Matrix
            monthMatrixView(density: .compact)

            Rectangle()
                .fill(hairline)
                .frame(height: 0.65)

            // Selected Day Compact Agenda (up to 2 rows)
            VStack(alignment: .leading, spacing: 4) {
                if model.events.isEmpty {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(celadonGlow.opacity(0.70))
                            .frame(width: 4.5, height: 4.5)
                        Text(resolveText("calendar.empty.clearShort"))
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(secondaryInk)
                            .lineLimit(1)
                    }
                    .padding(.top, 2)
                } else {
                    ForEach(model.events.prefix(2)) { event in
                        HStack(spacing: 5) {
                            RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                                .fill(accentColor(hex: event.accentHex))
                                .frame(width: 2.5, height: 18)
                            VStack(alignment: .leading, spacing: 0.5) {
                                Text(event.title)
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(event.isPast ? secondaryInk.opacity(0.65) : primaryInk)
                                    .lineLimit(1)
                                Text(event.timeLabel)
                                    .font(.system(size: 8.5, weight: .medium).monospacedDigit())
                                    .foregroundStyle(tertiaryInk)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: - 2×2 Split Month Calendar + Agenda (`~282 × 190 pt`)

    private var canvas2x2View: some View {
        let allDayEvents = model.events.filter(\.isAllDay)
        let timedEvents = model.events.filter { !$0.isAllDay }

        return HStack(alignment: .top, spacing: 10) {
            // Left Interactive Month Grid
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 4) {
                    Text(model.monthTitle)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(champagneBright)
                        .lineLimit(1)
                    if !model.isViewingToday {
                        todayDotButton
                    }
                    Spacer(minLength: 2)
                    monthNavArrow(.arrowLeft, actionID: model.prevMonthActionID, tooltipKey: "calendar.action.prevMonth", size: 16)
                    monthNavArrow(.arrowRight, actionID: model.nextMonthActionID, tooltipKey: "calendar.action.nextMonth", size: 16)
                }

                monthMatrixView(density: .medium)

                Spacer(minLength: 0)

                HStack(spacing: 4) {
                    if let lunar = model.lunarSubtitle {
                        Text(lunar)
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(tertiaryInk)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 2)
                    Text(model.weekOfYearLabel)
                        .font(.system(size: 8.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(tertiaryInk.opacity(0.85))
                        .lineLimit(1)
                }
            }
            .frame(width: 136)
            .frame(maxHeight: .infinity, alignment: .topLeading)

            Rectangle()
                .fill(hairline)
                .frame(width: 0.7)
                .padding(.vertical, 2)

            // Right Selected Day Agenda
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(model.selectedDayTitle)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(primaryInk)
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    if !model.events.isEmpty {
                        Text("\(model.events.count)")
                            .font(.system(size: 9.5, weight: .semibold).monospacedDigit())
                            .foregroundStyle(champagne)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(champagne.opacity(0.14), in: Capsule())
                    }
                }

                if !allDayEvents.isEmpty {
                    allDayStrip(allDayEvents, maxVisible: 2)
                }

                if timedEvents.isEmpty && allDayEvents.isEmpty {
                    VStack(spacing: 5) {
                        JadeIcon(name: .calendar, size: 16, style: .engraved, monochromeColor: tertiaryInk.opacity(0.75))
                        Text(resolveText("calendar.empty.dayClear"))
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(secondaryInk)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                } else {
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(timedEvents.prefix(allDayEvents.isEmpty ? 4 : 3)) { event in
                            compactAgendaRow(event)
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func compactAgendaRow(_ event: JadeCalendarDeckEvent) -> some View {
        let accent = accentColor(hex: event.accentHex)
        return HStack(alignment: .center, spacing: 6) {
            RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                .fill(accent)
                .frame(width: 2.5, height: 26)

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Text(event.title)
                        .font(.system(size: 10.5, weight: event.isOngoing ? .semibold : .medium))
                        .foregroundStyle(event.isPast ? secondaryInk.opacity(0.60) : primaryInk)
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    if let badge = event.countdownLabel {
                        countdownPill(badge, isOngoing: event.isOngoing, compact: true)
                    }
                }

                HStack(spacing: 4) {
                    Text(formattedTimeSpan(event))
                        .font(.system(size: 9, weight: .medium).monospacedDigit())
                        .foregroundStyle(tertiaryInk)
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    if event.meetingURL != nil {
                        microIconButton(
                            icon: .video,
                            tooltipKey: "calendar.action.joinMeeting",
                            actionID: "\(model.joinMeetingActionPrefix)\(event.id)"
                        )
                    }
                }
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                .fill(event.isOngoing ? accent.opacity(0.13) : Color.white.opacity(0.035))
        )
        .opacity(event.isPast ? 0.62 : 1.0)
    }

    // MARK: - Dedicated Compartment (`独立舱室`, hosted in unified `.jadeSurface(.inset)`)

    private var compartmentContainer: some View {
        Group {
            switch model.status {
            case .authorized:
                compartmentAuthorizedBody
            case .notDetermined, .denied, .mistRedacted:
                compartmentSpecialStatusBody
            }
        }
        .padding(.horizontal, 2)
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private var compartmentAuthorizedBody: some View {
        let spotlight = model.isViewingToday ? model.spotlightEvent : nil
        let allDayEvents = model.events.filter(\.isAllDay)
        let timedEvents = model.events.filter { !$0.isAllDay }
        let timelineEvents: [JadeCalendarDeckEvent] = {
            guard let spotlight, timedEvents.count > 1 else {
                return spotlight != nil ? timedEvents.filter { $0.id != spotlight?.id } : timedEvents
            }
            return timedEvents.filter { $0.id != spotlight.id }
        }()

        return HStack(alignment: .top, spacing: 14) {
            // Left Almanac Column
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    JadeIcon(name: .calendar, size: 15, style: .duoJade, material: .obsidianGold)
                    Text(model.monthTitle)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(champagneBright)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if !model.isViewingToday {
                        Button {
                            dispatch(model.goTodayActionID)
                        } label: {
                            Text(resolveText("calendar.action.today"))
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(champagneBright)
                                .padding(.horizontal, 6.5)
                                .padding(.vertical, 2.5)
                                .background(
                                    Capsule()
                                        .fill(champagne.opacity(0.16))
                                        .overlay(Capsule().strokeBorder(champagne.opacity(0.32), lineWidth: 0.6))
                                )
                        }
                        .buttonStyle(.plain)
                        .jadeCursor(.pointer)
                    }
                    monthNavArrow(.arrowLeft, actionID: model.prevMonthActionID, tooltipKey: "calendar.action.prevMonth", size: 20)
                    monthNavArrow(.arrowRight, actionID: model.nextMonthActionID, tooltipKey: "calendar.action.nextMonth", size: 20)
                }

                monthMatrixView(density: .compartment)

                Spacer(minLength: 0)

                HStack(spacing: 6) {
                    if let lunar = model.lunarSubtitle {
                        Text(lunar)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(secondaryInk)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Text(model.weekOfYearLabel)
                        .font(.system(size: 9.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(tertiaryInk)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.white.opacity(0.05), in: Capsule())
                }
            }
            .frame(width: 226)
            .frame(maxHeight: .infinity, alignment: .topLeading)

            Rectangle()
                .fill(hairline)
                .frame(width: 0.75)
                .padding(.vertical, 2)

            // Right Agenda & Spotlight Column
            VStack(alignment: .leading, spacing: 8) {
                // Header
                HStack(spacing: 6) {
                    Text(model.selectedDayTitle)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(primaryInk)
                        .lineLimit(1)
                    if let dayLunar = model.selectedDayLunar {
                        Text(dayLunar)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(tertiaryInk)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    compartmentHeaderIconButton(
                        icon: .refresh,
                        tooltipKey: "calendar.action.refresh",
                        actionID: model.refreshActionID
                    )
                    compartmentHeaderIconButton(
                        icon: .openExternal,
                        tooltipKey: "calendar.action.openCalendar",
                        actionID: model.openCalendarAppActionID
                    )
                }

                if let spotlight {
                    compartmentSpotlightCard(spotlight)
                }

                if !allDayEvents.isEmpty {
                    allDayStrip(allDayEvents, maxVisible: 3)
                }

                if timelineEvents.isEmpty && spotlight == nil && allDayEvents.isEmpty {
                    VStack(spacing: 6) {
                        JadeIcon(name: .calendar, size: 20, style: .engraved, monochromeColor: champagne.opacity(0.45))
                        Text(resolveText("calendar.empty.dayClear"))
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(secondaryInk)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                } else if !timelineEvents.isEmpty {
                    JadeScrollViewport {
                        VStack(alignment: .leading, spacing: 5) {
                            ForEach(timelineEvents) { event in
                                compartmentTimelineRow(event)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                    .frame(maxHeight: spotlight == nil ? 176 : 112)
                } else {
                    Spacer(minLength: 0)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(height: 226, alignment: .topLeading)
    }

    private func compartmentSpotlightCard(_ event: JadeCalendarDeckEvent) -> some View {
        let accent = accentColor(hex: event.accentHex)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(accent)
                    .frame(width: 3, height: 34)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(event.title)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(primaryInk)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        if let badge = event.countdownLabel {
                            countdownPill(badge, isOngoing: event.isOngoing, compact: false)
                        }
                    }

                    HStack(spacing: 8) {
                        HStack(spacing: 3.5) {
                            JadeIcon(name: .clock, size: 10.5, style: .engraved, monochromeColor: secondaryInk)
                            Text(formattedTimeSpan(event))
                                .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                                .foregroundStyle(secondaryInk)
                        }
                        .lineLimit(1)

                        if let location = event.location, !location.isEmpty {
                            HStack(spacing: 3) {
                                JadeIcon(name: .locationPin, size: 10.5, style: .engraved, monochromeColor: tertiaryInk)
                                Text(location)
                                    .font(.system(size: 10, weight: .regular))
                                    .foregroundStyle(tertiaryInk)
                                    .lineLimit(1)
                            }
                        }

                        Spacer(minLength: 4)

                        if event.meetingURL != nil {
                            HStack(spacing: 5) {
                                microActionPill(
                                    title: resolveText("calendar.action.joinShort"),
                                    icon: .video,
                                    prominent: true,
                                    actionID: "\(model.joinMeetingActionPrefix)\(event.id)"
                                )
                                microIconButton(
                                    icon: .copy,
                                    tooltipKey: "calendar.action.copyMeetingLink",
                                    actionID: "\(model.copyMeetingLinkPrefix)\(event.id)"
                                )
                            }
                        }
                    }
                }
            }

            if let progress = event.progress {
                meetingProgressTrack(progress: progress, accent: accent, height: 3)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(accent.opacity(reduceTransparency ? 0.16 : 0.11))
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(accent.opacity(0.28), lineWidth: 0.75)
                )
        )
    }

    private func compartmentTimelineRow(_ event: JadeCalendarDeckEvent) -> some View {
        let accent = accentColor(hex: event.accentHex)
        let isHovered = hoveredEventID == event.id
        return HStack(alignment: .center, spacing: 8) {
            RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                .fill(accent)
                .frame(width: 2.5, height: 24)

            Text(event.timeLabel)
                .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                .foregroundStyle(event.isPast ? tertiaryInk : secondaryInk)
                .frame(width: 36, alignment: .leading)

            VStack(alignment: .leading, spacing: 1) {
                Text(event.title)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(event.isPast ? secondaryInk.opacity(0.65) : primaryInk)
                    .lineLimit(1)
                if let location = event.location, !location.isEmpty {
                    Text(location)
                        .font(.system(size: 9.5))
                        .foregroundStyle(tertiaryInk)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 4)

            if let badge = event.countdownLabel, !event.isPast {
                countdownPill(badge, isOngoing: event.isOngoing, compact: true)
            }

            if event.meetingURL != nil {
                HStack(spacing: 4) {
                    microIconButton(
                        icon: .video,
                        tooltipKey: "calendar.action.joinMeeting",
                        actionID: "\(model.joinMeetingActionPrefix)\(event.id)"
                    )
                    microIconButton(
                        icon: .copy,
                        tooltipKey: "calendar.action.copyMeetingLink",
                        actionID: "\(model.copyMeetingLinkPrefix)\(event.id)"
                    )
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5.5)
        .background(
            RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                .fill(isHovered ? Color.white.opacity(0.065) : Color.white.opacity(0.028))
        )
        .opacity(event.isPast ? 0.56 : 1.0)
        .onHover { hovering in
            if hovering {
                guard !JadeScrollActivity.shared.isScrolling else { return }
                hoveredEventID = event.id
            } else if hoveredEventID == event.id {
                hoveredEventID = nil
            }
        }
    }

    // MARK: - Special States (Not Determined / Denied / Mist Shield)

    private var bentoSpecialStatusView: some View {
        let isWide = (model.layout == .wide2x1 || model.layout == .canvas2x2)
        return Group {
            if isWide {
                HStack(alignment: .center, spacing: 10) {
                    compactDateBadge
                        .frame(width: 66, alignment: .leading)
                    Rectangle()
                        .fill(hairline)
                        .frame(width: 0.7)
                        .padding(.vertical, 4)
                    specialStatusActionColumn(compact: false)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(model.todayWeekday)
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(champagne)
                        Text(model.todayDayNumber)
                            .font(.system(size: 16, weight: .semibold, design: .rounded).monospacedDigit())
                            .foregroundStyle(primaryInk)
                        Spacer(minLength: 0)
                        if model.status == .mistRedacted {
                            JadeIcon(name: .mistVeil, size: 12, style: .duoJade, material: .obsidianGold)
                        }
                    }
                    Spacer(minLength: 0)
                    specialStatusActionColumn(compact: true)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var compartmentSpecialStatusBody: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    JadeIcon(name: .calendar, size: 15, style: .duoJade, material: .obsidianGold)
                    Text(model.monthTitle)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(champagneBright)
                }
                monthMatrixView(density: .compartment)
            }
            .frame(width: 226)

            Rectangle()
                .fill(hairline)
                .frame(width: 0.75)
                .padding(.vertical, 6)

            specialStatusActionColumn(compact: false)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        }
        .frame(height: 220, alignment: .center)
    }

    private var compactDateBadge: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(model.todayWeekday)
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(champagne)
            Text(model.todayDayNumber)
                .font(.system(size: 27, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(primaryInk)
            if let lunar = model.todayLunarShort {
                Text(lunar)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(tertiaryInk)
                    .lineLimit(1)
            } else {
                Text(model.todayMonthShort)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(tertiaryInk)
            }
        }
    }

    @ViewBuilder
    private func specialStatusActionColumn(compact: Bool) -> some View {
        switch model.status {
        case .notDetermined:
            VStack(alignment: .leading, spacing: compact ? 5 : 8) {
                if !compact {
                    Text(resolveText("calendar.status.needsAccess"))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(primaryInk)
                        .lineLimit(1)
                }
                champagneActionButton(
                    title: resolveText(compact ? "calendar.action.authorizeShort" : "calendar.permission.authorize"),
                    icon: .calendar,
                    compact: compact,
                    actionID: model.authorizeActionID
                )
            }

        case .denied:
            VStack(alignment: .leading, spacing: compact ? 5 : 8) {
                HStack(spacing: 5) {
                    JadeIcon(name: .warning, size: compact ? 11 : 13, style: .engraved, monochromeColor: amberGlow)
                    Text(resolveText("calendar.status.denied"))
                        .font(.system(size: compact ? 10 : 12, weight: .semibold))
                        .foregroundStyle(primaryInk)
                        .lineLimit(1)
                }
                champagneActionButton(
                    title: resolveText("calendar.action.openSettings"),
                    icon: .settings,
                    compact: compact,
                    actionID: model.openSettingsActionID
                )
            }

        case .mistRedacted:
            VStack(alignment: .leading, spacing: compact ? 4 : 6) {
                HStack(spacing: 5) {
                    JadeIcon(name: .mistVeil, size: compact ? 11 : 14, style: .duoJade, material: .obsidianGold)
                    Text(resolveText("calendar.mist.badge"))
                        .font(.system(size: compact ? 10 : 12, weight: .semibold))
                        .foregroundStyle(champagneBright)
                        .lineLimit(1)
                }
                if let eta = model.mistCountdownLabel {
                    countdownPill(eta, isOngoing: false, compact: compact)
                }
            }

        case .authorized:
            EmptyView()
        }
    }

    // MARK: - Interactive Month Calendar Matrix

    private enum MatrixDensity {
        case compact      // 1×2
        case medium       // 2×2
        case compartment  // dedicated chamber
    }

    private func monthMatrixView(density: MatrixDensity) -> some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: density == .compartment ? 2 : 1), count: 7)
        let rowCount = max(5, model.dayCells.count / 7)
        let cellHeight: CGFloat = switch density {
        case .compact: rowCount > 5 ? 13.5 : 15.5
        case .medium: rowCount > 5 ? 19.5 : 22.5
        case .compartment: rowCount > 5 ? 23.5 : 27.5
        }
        let headerFont: CGFloat = switch density {
        case .compact: 7.5
        case .medium: 8.5
        case .compartment: 9.5
        }

        return VStack(spacing: density == .compartment ? 3 : 2) {
            LazyVGrid(columns: columns, spacing: 0) {
                ForEach(Array(model.weekdaySymbols.enumerated()), id: \.offset) { idx, symbol in
                    Text(symbol)
                        .font(.system(size: headerFont, weight: .semibold))
                        .foregroundStyle((idx == 5 || idx == 6) ? champagne.opacity(0.62) : tertiaryInk)
                        .frame(maxWidth: .infinity)
                }
            }

            LazyVGrid(columns: columns, spacing: density == .compartment ? 2 : 1) {
                ForEach(model.dayCells) { cell in
                    dayCellButton(cell, density: density, height: cellHeight)
                }
            }
        }
    }

    private func dayCellButton(_ cell: JadeCalendarDeckDayCell, density: MatrixDensity, height: CGFloat) -> some View {
        let isHovered = hoveredDayID == cell.id
        let numberSize: CGFloat = switch density {
        case .compact: 8.5
        case .medium: 9.5
        case .compartment: 10.5
        }
        let maxDots: Int = switch density {
        case .compact: 1
        case .medium: 2
        case .compartment: 3
        }
        let dotSize: CGFloat = density == .compartment ? 3.2 : 2.5

        let textColor: Color = {
            if cell.isToday { return obsidianGlyph }
            if !cell.isCurrentMonth { return tertiaryInk.opacity(0.35) }
            if cell.isSelected { return champagneBright }
            if cell.isWeekend { return champagne.opacity(0.84) }
            return primaryInk.opacity(0.92)
        }()

        return Button {
            guard !model.isPreviewMode else { return }
            dispatch("\(model.selectDayActionPrefix)\(cell.id)")
        } label: {
            VStack(spacing: density == .compartment ? 1 : 0.5) {
                Text("\(cell.dayNumber)")
                    .font(.system(size: numberSize, weight: (cell.isToday || cell.isSelected) ? .bold : .medium).monospacedDigit())
                    .foregroundStyle(textColor)
                    .lineLimit(1)

                if !cell.dotHexes.isEmpty {
                    HStack(spacing: 1.5) {
                        ForEach(Array(cell.dotHexes.prefix(maxDots).enumerated()), id: \.offset) { _, hex in
                            Circle()
                                .fill(cell.isToday ? obsidianGlyph.opacity(0.75) : accentColor(hex: hex))
                                .frame(width: dotSize, height: dotSize)
                        }
                    }
                    .frame(height: density == .compartment ? 7 : 3.5)
                } else if density == .compartment, let lunar = cell.lunarShort, cell.isCurrentMonth {
                    Text(lunar)
                        .font(.system(size: 7, weight: .regular))
                        .foregroundStyle(cell.isToday ? obsidianGlyph.opacity(0.72) : tertiaryInk.opacity(0.78))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .frame(height: 7)
                } else {
                    Color.clear
                        .frame(height: density == .compartment ? 7 : 3.5)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .background(dayCellBackground(cell: cell, isHovered: isHovered, density: density))
        }
        .buttonStyle(.plain)
        .jadeCursor(.pointer)
        .onHover { hovering in
            if hovering {
                guard !JadeScrollActivity.shared.isScrolling else { return }
                hoveredDayID = cell.id
            } else if hoveredDayID == cell.id {
                hoveredDayID = nil
            }
        }
    }

    @ViewBuilder
    private func dayCellBackground(cell: JadeCalendarDeckDayCell, isHovered: Bool, density: MatrixDensity) -> some View {
        let radius: CGFloat = density == .compact ? 5 : 6.5
        if cell.isToday {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [champagneBright, champagne],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
        } else if cell.isSelected {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(champagne.opacity(0.18))
                .overlay(
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .strokeBorder(champagne.opacity(0.55), lineWidth: 0.85)
                )
        } else if isHovered {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(Color.white.opacity(0.08))
        } else {
            Color.clear
        }
    }

    // MARK: - Shared Controls & Micro Components

    private func allDayStrip(_ events: [JadeCalendarDeckEvent], maxVisible: Int) -> some View {
        HStack(spacing: 5) {
            ForEach(events.prefix(maxVisible)) { event in
                let accent = accentColor(hex: event.accentHex)
                HStack(spacing: 4) {
                    Circle()
                        .fill(accent)
                        .frame(width: 4.5, height: 4.5)
                    Text(event.title)
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(primaryInk.opacity(0.92))
                        .lineLimit(1)
                }
                .padding(.horizontal, 6.5)
                .padding(.vertical, 2.5)
                .background(
                    Capsule()
                        .fill(accent.opacity(0.15))
                        .overlay(Capsule().strokeBorder(accent.opacity(0.28), lineWidth: 0.6))
                )
            }
            if events.count > maxVisible {
                Text("+\(events.count - maxVisible)")
                    .font(.system(size: 9, weight: .semibold).monospacedDigit())
                    .foregroundStyle(tertiaryInk)
            }
            Spacer(minLength: 0)
        }
    }

    private func countdownPill(_ text: String, isOngoing: Bool, compact: Bool) -> some View {
        let tint = isOngoing ? celadonGlow : champagne
        return HStack(spacing: 3) {
            if isOngoing {
                Circle()
                    .fill(celadonGlow)
                    .frame(width: 4.5, height: 4.5)
            }
            Text(text)
                .font(.system(size: compact ? 8.5 : 9.5, weight: .semibold).monospacedDigit())
                .foregroundStyle(isOngoing ? celadonGlow : champagneBright)
                .lineLimit(1)
        }
        .padding(.horizontal, compact ? 5 : 6.5)
        .padding(.vertical, compact ? 1.5 : 2.5)
        .background(
            Capsule()
                .fill(tint.opacity(isOngoing ? 0.18 : 0.14))
                .overlay(Capsule().strokeBorder(tint.opacity(0.30), lineWidth: 0.6))
        )
    }

    private func meetingProgressTrack(progress: Double, accent: Color, height: CGFloat) -> some View {
        GeometryReader { proxy in
            let width = max(4, proxy.size.width * CGFloat(max(0.04, min(1.0, progress))))
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.white.opacity(0.10))
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [accent, champagneBright],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: width)
            }
        }
        .frame(height: height)
    }

    private var todayDotButton: some View {
        Button {
            dispatch(model.goTodayActionID)
        } label: {
            Circle()
                .fill(champagne)
                .frame(width: 5.5, height: 5.5)
                .padding(3)
        }
        .buttonStyle(.plain)
        .jadeCursor(.pointer)
        .jadeTooltip(resolveText("calendar.action.today"))
    }

    private func monthNavArrow(_ icon: JadeIconName, actionID: String, tooltipKey: String, size: CGFloat) -> some View {
        Button {
            dispatch(actionID)
        } label: {
            JadeIcon(name: icon, size: size * 0.56, style: .engraved, monochromeColor: secondaryInk)
                .frame(width: size, height: size)
                .background(Color.white.opacity(0.06), in: Circle())
        }
        .buttonStyle(.plain)
        .jadeCursor(.pointer)
        .jadeTooltip(resolveText(tooltipKey))
    }

    private func compartmentHeaderIconButton(icon: JadeIconName, tooltipKey: String, actionID: String) -> some View {
        Button {
            dispatch(actionID)
        } label: {
            JadeIcon(name: icon, size: 11.5, style: .engraved, monochromeColor: secondaryInk)
                .frame(width: 22, height: 22)
                .background(
                    Circle()
                        .fill(Color.white.opacity(0.06))
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.08), lineWidth: 0.6))
                )
        }
        .buttonStyle(.plain)
        .jadeCursor(.pointer)
        .jadeTooltip(resolveText(tooltipKey))
    }

    private func microActionPill(title: String, icon: JadeIconName, prominent: Bool, actionID: String) -> some View {
        Button {
            dispatch(actionID)
        } label: {
            HStack(spacing: 3.5) {
                JadeIcon(
                    name: icon,
                    size: 9.5,
                    style: .engraved,
                    monochromeColor: prominent ? obsidianGlyph : champagneBright
                )
                Text(title)
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(prominent ? obsidianGlyph : champagneBright)
                    .lineLimit(1)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(
                Capsule()
                    .fill(prominent ? champagne : champagne.opacity(0.15))
            )
        }
        .buttonStyle(.plain)
        .jadeCursor(.pointer)
    }

    private func microIconButton(icon: JadeIconName, tooltipKey: String, actionID: String) -> some View {
        Button {
            dispatch(actionID)
        } label: {
            JadeIcon(name: icon, size: 10, style: .engraved, monochromeColor: secondaryInk)
                .frame(width: 19, height: 19)
                .background(Color.white.opacity(0.08), in: Circle())
        }
        .buttonStyle(.plain)
        .jadeCursor(.pointer)
        .jadeTooltip(resolveText(tooltipKey))
    }

    private func champagneActionButton(title: String, icon: JadeIconName, compact: Bool, actionID: String) -> some View {
        Button {
            dispatch(actionID)
        } label: {
            HStack(spacing: 5) {
                JadeIcon(name: icon, size: compact ? 10.5 : 12, style: .engraved, monochromeColor: obsidianGlyph)
                Text(title)
                    .font(.system(size: compact ? 10 : 11, weight: .semibold))
                    .foregroundStyle(obsidianGlyph)
                    .lineLimit(1)
            }
            .padding(.horizontal, compact ? 9 : 12)
            .padding(.vertical, compact ? 4.5 : 6)
            .background(
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [champagneBright, champagne],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            )
        }
        .buttonStyle(.plain)
        .jadeCursor(.pointer)
    }

    // MARK: - Formatting & Color Helpers

    private func formattedTimeSpan(_ event: JadeCalendarDeckEvent) -> String {
        if event.isAllDay { return event.timeLabel }
        if let end = event.endTimeLabel, !end.isEmpty {
            return "\(event.timeLabel)–\(end)"
        }
        return event.timeLabel
    }

    private func accentColor(hex: String?) -> Color {
        guard let hex else { return celadonGlow }
        let cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "")
        guard cleaned.count == 6, let rgb = UInt64(cleaned, radix: 16) else {
            return celadonGlow
        }
        var r = Double((rgb >> 16) & 0xFF) / 255.0
        var g = Double((rgb >> 8) & 0xFF) / 255.0
        var b = Double(rgb & 0xFF) / 255.0
        // Lift very dark calendar colors slightly so accent rails stay legible on obsidian
        let luminance = 0.2126 * r + 0.7152 * g + 0.0722 * b
        if luminance < 0.28 {
            let boost = 0.28 - luminance
            r = min(1.0, r + boost)
            g = min(1.0, g + boost)
            b = min(1.0, b + boost)
        }
        return Color(red: r, green: g, blue: b)
    }

    private func dispatch(_ actionID: String) {
        guard !model.isPreviewMode else { return }
        onAction(
            JadeDeclarativeActionEvent(
                pluginID: pluginID,
                surfaceID: surfaceID,
                actionID: actionID
            )
        )
    }
}
