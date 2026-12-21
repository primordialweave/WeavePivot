import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - Song Celadon Liquid Glass Control Center Deck (`2×2` · `4×2` · `迷雾日蚀光圈态`, ADR-039)

/// Translates **月令 (Yueling)** into thick-rimmed Song Dynasty Celadon Liquid Glass for the Menu Bar Control Center
/// with authentic Light (`宋瓷青玉`) and Dark (`玄墨青玉`) adaptation matching Prototype Image 1:
/// - **2×2 (`card2x2`)**: Thick-rimmed Song Celadon glass with delicate brushed-gold perimeter hairline, micro header
///   `YUELING`, centered concave celadon porcelain moonphase bowl with 3D brushed-gold crescent & sundial ticks,
///   bottom-left crisp date + next meeting, and bottom-right miniature recessed brass toggle latch.
/// - **4×2 (`wide4x2`)**: Left miniature celadon porcelain moonphase bowl; Right full-width brushed-gold meridian
///   wire studded with meeting gold pins + luminous emerald-celadon current-time bead above 2 crisp ink rows.
/// - **Mist Eclipse Shutter (`status == .mistRedacted`)**: Mechanical 9-blade Song Celadon iris shutter framed by a
///   brushed-gold corona ring displaying ONLY today's calendar day numeral (`20`).
struct YuelingControlCenterDeckView: View {
    let model: JadeCalendarDeckModel
    let tileSize: ControlCenterTileSize
    let style: YuelingInstrumentStyle
    let lunarPhase: Double
    let solarProgress: Double
    let dayNumber: String
    let monthShort: String
    let agendaEvents: [JadeCalendarDeckEvent]
    let meetingFractions: [Double]
    let reduceMotion: Bool
    let resolveText: (String) -> String
    let onJoinEvent: (JadeCalendarDeckEvent?) -> Void
    let onAuthorize: () -> Void
    let onOpenCalendar: () -> Void

    @State private var isMiniLatchHovered = false
    @State private var miniLatchDragX: CGFloat = 0

    var body: some View {
        ZStack {
            if model.status == .mistRedacted {
                YuelingMistEclipseIrisShutter(
                    dayNumberText: dayNumber,
                    style: style,
                    cornerRadius: 20,
                    showsCornerScrews: false
                )
                .transition(.opacity)
            } else {
                switch tileSize {
                case .wide4x2:
                    celadonMeridianBar4x2
                default:
                    celadonMoonphaseCard2x2
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(JadeMotion.resolve(JadeMotion.tactile, reduceMotion: reduceMotion), value: model.status)
    }

    // MARK: - 2×2 Song Celadon Moonphase Main Card (`青玉月相主卡`)

    private var celadonMoonphaseCard2x2: some View {
        let spotlight = model.status == .authorized ? (model.spotlightEvent ?? agendaEvents.first) : nil
        let isUnauth = model.status == .notDetermined || model.status == .denied

        return Color.clear
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            .overlay {
                GeometryReader { proxy in
                    let w = max(110, proxy.size.width)
                    let h = max(110, proxy.size.height)
                    let bowlD = max(56, min(88, min(w, h) * 0.50))

                    ZStack {
                        YuelingCeladonGlassSurface(style: style, cornerRadius: 20, brushedGoldOutline: true)

                        VStack(spacing: 0) {
                            // Top micro engraved title (`YUELING` / `月令`)
                            Text(resolveText(model.title).uppercased())
                                .font(.system(size: 8.8, weight: .medium, design: .rounded))
                                .tracking(1.3)
                                .foregroundStyle(style.secondaryInk.opacity(0.85))
                                .lineLimit(1)
                                .padding(.top, 9)

                            Spacer(minLength: 2)

                            // Center concave Song celadon porcelain moonphase bowl with 3D gold crescent & sundial ticks
                            Button {
                                if isUnauth { onAuthorize() } else { onOpenCalendar() }
                            } label: {
                                YuelingCeladonMoonBowl(
                                    lunarPhase: lunarPhase,
                                    diameter: bowlD,
                                    showsSundialTicks: true,
                                    style: style
                                )
                            }
                            .buttonStyle(.plain)
                            .jadeCursor(.pointer)

                            Spacer(minLength: 2)

                            // Bottom date & next meeting + right miniature recessed brushed-gold toggle latch
                            HStack(alignment: .bottom, spacing: 6) {
                                VStack(alignment: .leading, spacing: 1.5) {
                                    Text(formattedShortDate)
                                        .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                                        .monospacedDigit()
                                        .foregroundStyle(style.primaryInk)
                                        .lineLimit(1)

                                    if isUnauth {
                                        Text(resolveText(model.status == .denied ? "calendar.action.openSettings" : "calendar.action.authorizeShort"))
                                            .font(.system(size: 9.8, weight: .medium))
                                            .foregroundStyle(style.warmGoldInk)
                                            .lineLimit(1)
                                    } else if let event = spotlight {
                                        Text("\(event.timeLabel) · \(event.title)")
                                            .font(.system(size: 9.8, weight: .regular))
                                            .foregroundStyle(style.secondaryInk)
                                            .lineLimit(1)
                                            .truncationMode(.tail)
                                    } else {
                                        Text(resolveText("calendar.empty.clearShort"))
                                            .font(.system(size: 9.8, weight: .regular))
                                            .foregroundStyle(style.secondaryInk)
                                            .lineLimit(1)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)

                                celadonMiniatureGoldLatch(
                                    tooltip: resolveText(
                                        isUnauth
                                            ? (model.status == .denied ? "calendar.action.openSettings" : "calendar.permission.authorize")
                                            : ((spotlight?.meetingURL?.isEmpty == false) ? "calendar.action.joinMeeting" : "calendar.action.openCalendar")
                                    )
                                ) {
                                    if isUnauth {
                                        onAuthorize()
                                    } else {
                                        onJoinEvent(spotlight)
                                    }
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.bottom, 10)
                        }
                    }
                    .frame(width: w, height: h)
                }
            }
    }

    // MARK: - 4×2 Wide Song Celadon Meridian Bar (`宽幅青玉子午历条`)

    private var celadonMeridianBar4x2: some View {
        let isUnauth = model.status == .notDetermined || model.status == .denied
        let visibleEvents = Array(agendaEvents.prefix(2))
        let baseStations: [Double] = [0.06, 0.19, 0.32, 0.62, 0.74, 0.85, 0.96]
        let meetingPins: [Double] = meetingFractions.map { max(0.06, min(0.96, ($0 - 0.30) / 0.50)) }
        let beadFraction = max(0.14, min(0.86, solarProgress))

        return Color.clear
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            .overlay {
                GeometryReader { proxy in
                    let w = max(220, proxy.size.width)
                    let h = max(84, proxy.size.height)
                    let bowlD = max(50, min(64, h * 0.54))

                    ZStack {
                        YuelingCeladonGlassSurface(style: style, cornerRadius: 20, brushedGoldOutline: false)

                        HStack(spacing: 14) {
                            // Left miniature Song celadon porcelain moonphase bowl
                            Button {
                                if isUnauth { onAuthorize() } else { onOpenCalendar() }
                            } label: {
                                YuelingCeladonMoonBowl(
                                    lunarPhase: lunarPhase,
                                    diameter: bowlD,
                                    showsSundialTicks: false,
                                    style: style
                                )
                            }
                            .buttonStyle(.plain)
                            .jadeCursor(.pointer)

                            // Right horizontal brushed-gold meridian timeline + 2 crisp agenda lines
                            VStack(alignment: .leading, spacing: 8) {
                                // Brushed-gold horizontal meridian wire studded with gold pins & translucent emerald time bead
                                GeometryReader { barProxy in
                                    let bw = max(90, barProxy.size.width)
                                    let midY = barProxy.size.height * 0.5

                                    ZStack(alignment: .leading) {
                                        // Chamfered brushed-gold meridian wire floating cleanly above the celadon glass
                                        Capsule(style: .continuous)
                                            .fill(
                                                LinearGradient(
                                                    stops: [
                                                        .init(color: style.goldDeep, location: 0.00),
                                                        .init(color: style.goldCream, location: 0.34),
                                                        .init(color: style.goldMid, location: 0.72),
                                                        .init(color: style.goldDeep, location: 1.00)
                                                    ],
                                                    startPoint: .top,
                                                    endPoint: .bottom
                                                )
                                            )
                                            .frame(width: bw, height: 2.3)
                                            .shadow(color: style.dropShadow.opacity(0.52), radius: 2.0, x: 0, y: 1.8)

                                        // Subtle brass meridian hour-station studs giving watchmaker rhythm (Image 1 signature!)
                                        ForEach(Array(baseStations.enumerated()), id: \.offset) { idx, frac in
                                            if abs(frac - beadFraction) > 0.07 {
                                                let hasMeetingNear = meetingPins.contains(where: { abs($0 - frac) < 0.08 })
                                                YuelingGoldMeetingPin(
                                                    diameter: hasMeetingNear ? 7.0 : 5.6,
                                                    style: style,
                                                    highlighted: hasMeetingNear
                                                )
                                                .position(x: bw * CGFloat(frac), y: midY)
                                                .id("cc-pin-\(idx)")
                                            }
                                        }

                                        YuelingEmeraldTimeBead(diameter: 11.4, style: style, haloGlow: true)
                                            .position(x: bw * CGFloat(beadFraction), y: midY)
                                    }
                                }
                                .frame(height: 16)

                                // Crisp ink-on-celadon agenda rows
                                if isUnauth {
                                    HStack(spacing: 8) {
                                        Text(resolveText(model.status == .denied ? "calendar.status.denied" : "calendar.status.needsAccess"))
                                            .font(.system(size: 10.8, weight: .regular))
                                            .foregroundStyle(style.secondaryInk)
                                            .lineLimit(1)
                                        Spacer(minLength: 4)
                                        Button { onAuthorize() } label: {
                                            Text(resolveText(model.status == .denied ? "calendar.action.openSettings" : "calendar.action.authorizeShort"))
                                                .font(.system(size: 10.0, weight: .semibold, design: .rounded))
                                                .foregroundStyle(style.warmGoldInk)
                                                .padding(.horizontal, 9)
                                                .padding(.vertical, 3)
                                                .background(
                                                    Capsule(style: .continuous)
                                                        .fill(style.goldMid.opacity(0.16))
                                                        .overlay(Capsule(style: .continuous).strokeBorder(style.goldMid.opacity(0.55), lineWidth: 0.7))
                                                )
                                        }
                                        .buttonStyle(.plain)
                                        .jadeCursor(.pointer)
                                    }
                                } else if visibleEvents.isEmpty {
                                    Text(resolveText("calendar.empty.dayClear"))
                                        .font(.system(size: 11.2, weight: .regular))
                                        .foregroundStyle(style.secondaryInk)
                                        .lineLimit(1)
                                } else {
                                    VStack(alignment: .leading, spacing: 3) {
                                        ForEach(Array(visibleEvents.enumerated()), id: \.element.id) { idx, event in
                                            Button {
                                                onJoinEvent(event)
                                            } label: {
                                                HStack(spacing: 5) {
                                                    Text(event.timeLabel)
                                                        .font(.system(size: 11.2, weight: .medium))
                                                        .monospacedDigit()
                                                        .foregroundStyle(style.primaryInk)
                                                    Text("·")
                                                        .font(.system(size: 11.2, weight: .semibold))
                                                        .foregroundStyle(style.secondaryInk)
                                                    Text(event.title)
                                                        .font(.system(size: 11.2, weight: .regular))
                                                        .foregroundStyle(style.primaryInk)
                                                        .lineLimit(1)
                                                        .truncationMode(.tail)
                                                    Spacer(minLength: 0)
                                                }
                                                .padding(.vertical, 1.5)
                                                .contentShape(Rectangle())
                                            }
                                            .buttonStyle(.plain)
                                            .jadeCursor(.pointer)

                                            if idx < visibleEvents.count - 1 {
                                                YuelingSilkRule(style: style)
                                            }
                                        }
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                    }
                    .frame(width: w, height: h)
                }
            }
    }

    // MARK: - Miniature Recessed Brushed-Gold Toggle Latch (Bottom-Right of 2×2 Celadon Card)

    private func celadonMiniatureGoldLatch(
        tooltip: String,
        action: @escaping () -> Void
    ) -> some View {
        let trackW: CGFloat = 26
        let trackH: CGFloat = 13.5
        let knobD: CGFloat = 10.0

        return ZStack(alignment: .trailing) {
            // Carved concave warm-gold recessed channel (deep upper bronze trough -> bright lower cream lip)
            Capsule(style: .continuous)
                .fill(
                    LinearGradient(
                        stops: [
                            .init(color: style.goldDeep.opacity(0.68), location: 0.00),
                            .init(color: style.goldMid.opacity(0.62), location: 0.45),
                            .init(color: style.goldCream.opacity(0.92), location: 1.00)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: trackW, height: trackH)
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [style.goldBronzeShadow.opacity(isMiniLatchHovered ? 0.85 : 0.65), Color.white.opacity(style.isDark ? 0.25 : 0.85)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 0.8
                        )
                )

            Circle()
                .fill(
                    RadialGradient(
                        stops: [
                            .init(color: style.goldCream, location: 0.00),
                            .init(color: style.goldLight, location: 0.34),
                            .init(color: style.goldMid, location: 0.70),
                            .init(color: style.goldDeep, location: 1.00)
                        ],
                        center: UnitPoint(x: 0.30, y: 0.26),
                        startRadius: 0.2,
                        endRadius: knobD * 0.66
                    )
                )
                .frame(width: knobD, height: knobD)
                .overlay(Circle().strokeBorder(style.goldCream.opacity(0.70), lineWidth: 0.5))
                .shadow(color: style.dropShadow.opacity(0.70), radius: 1.8, x: 0, y: 1.1)
                .padding(.trailing, 1.8)
                .offset(x: miniLatchDragX)
        }
        .contentShape(Rectangle().inset(by: -5))
        .jadeCursor(.pointer)
        .jadeTooltip(tooltip)
        .onHover { hovering in
            JadeScrollActivity.shared.applyHover(hovering, to: &isMiniLatchHovered)
        }
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    miniLatchDragX = max(-9, min(2, value.translation.width))
                }
                .onEnded { value in
                    let moved = abs(value.translation.width)
                    withAnimation(JadeMotion.resolve(JadeMotion.tactile, reduceMotion: reduceMotion)) {
                        miniLatchDragX = 0
                    }
                    if moved < 5 || value.translation.width <= -4 {
                        action()
                    }
                }
        )
    }

    private var formattedShortDate: String {
        if monthShort.contains("月") {
            return "\(monthShort)\(dayNumber)日"
        }
        return "\(monthShort.uppercased()) \(dayNumber)"
    }
}

// MARK: - Thick-Rimmed Refractive Song Celadon Liquid Glass Surface (`宋瓷青玉玻璃`)

private struct YuelingCeladonGlassSurface: View {
    let style: YuelingInstrumentStyle
    let cornerRadius: CGFloat
    let brushedGoldOutline: Bool

    var body: some View {
        JadeInstrumentCeladonShell(
            shape: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous),
            palette: style.palette,
            brushedGoldOutline: brushedGoldOutline
        )
    }
}
