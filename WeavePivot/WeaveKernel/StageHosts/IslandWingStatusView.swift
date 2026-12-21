import SwiftUI
import WeaveDesignSystem
import WeaveKernelCore
import WeavePluginKit

/// The collar reserves its leading wing for the companion. Status text, compact progress stacks,
/// and live music waveforms share the trailing wing without moving either the companion or the camera gap.
struct IslandWingStatusView: View {
    @Environment(\.accessibilityReduceMotion) private var envReduceMotion

    let host: IslandStageHost
    let optics: IslandAccentOptics
    var compact = false
    var availableWidth: CGFloat? = nil

    private var effectiveReduceMotion: Bool {
        host.reduceMotion || envReduceMotion
    }

    struct Indicator: Identifiable, Equatable {
        let id: String
        let icon: JadeIconName
        let title: String
        var detail: String?
        var value: String?
        var progress: Double? = nil
        var sparks = 0
        /// True when Wukong renders the matching feature expression on the left wing so the right wing
        /// omits the redundant `JadeIcon` and keeps dormant wings symmetrically compact (`ADR-034`).
        var usesWukongFeatureExpression = false
        /// True when active music playback renders the live animated Obsidian Gold waveform.
        var isMusicWaveform = false
        /// Semantic accent tone for progress fills and hardware status dots.
        var tone: JadeDeclarativeTone = .jade
    }

    @MainActor
    static func indicators(for host: IslandStageHost) -> [Indicator] {
        let wukongSymmetry = host.context.state == .dormant
        var result: [Indicator] = []
        if host.mistEnabled {
            result.append(Indicator(id: "mist", icon: .mistVeil, title: host.text("island.action.mist")))
        }
        let tasks = host.context.activeTasks
        if tasks > 0 {
            let usesClones = host.islandPreferences.companionMode.showsWukongCharacter && host.context.state != .dormant
            result.append(Indicator(id: "tasks", icon: .activityPulse, title: host.text("island.status.tasksRunning"),
                                    value: String(tasks), sparks: usesClones ? min(tasks, WukongStateProjector.maxVisibleHairClones) : 1))
        }
        if host.hasPendingPasteQueueItems {
            result.append(Indicator(id: "queue", icon: .queue, title: host.text("clipboard.queue.title"), value: String(host.pasteQueueCount)))
        }
        if host.context.state != .expanded,
           tasks == 0,
           let pulse = host.activeTransientPulse {
            // When a rich below-notch card (Headset or AI Agent) is open in `.dormant`, omit redundant
            // truncated collar text on the narrow top-right wing while Wukong's left-wing feature
            // expression stays active and the below-notch card presents full details & actions.
            if host.context.state == .dormant && (pulse.headsetCard != nil || pulse.agentCard != nil) {
                return result
            }
            let icon = JadeIconName.resolve(pulse.iconName, fallback: .zhiweiPulse)
            let isRedacted = host.mistEnabled && pulse.isSensitive
            let safeLabel = isRedacted ? MistShieldMask.fixedPlaceholder : pulse.label
            let safeValue = isRedacted ? nil : pulse.value
            let hasBannerActions = !pulse.actions.isEmpty && !isRedacted
            let usesWukongExpr = wukongSymmetry
                && !host.mistEnabled
                && !isRedacted
                && IslandStageHost.wukongLiveActivityHint(
                    iconName: pulse.iconName,
                    isDestructive: pulse.tone == .destructive,
                    isTransientPulse: true
                ) != nil
            let pulseIndicator = Indicator(
                id: "pulse.\(pulse.id)",
                icon: icon,
                title: safeLabel,
                detail: safeLabel,
                value: safeValue,
                progress: hasBannerActions ? nil : pulse.progress,
                usesWukongFeatureExpression: usesWukongExpr,
                tone: pulse.tone
            )
            if host.context.state == .dormant {
                // Prioritize the active transient pulse over passive Mist Shield in narrow dormant wings.
                result.removeAll { $0.id == "mist" }
                result.insert(pulseIndicator, at: 0)
            } else {
                result.append(pulseIndicator)
            }
            return result
        }
        // Widget labels and plugin claims may contain user content.
        guard !host.mistEnabled else { return result }
        // In `.expanded`, the user is already inside the Island and the right collar is reserved
        // for compartment tabs (including plugin compartments such as Qingyin) + utility buttons.
        if host.context.state != .expanded,
           tasks == 0,
           !host.hasPendingPasteQueueItems,
           let wing = host.activeWidgetLiveWing {
            let icon = JadeIconName.resolve(wing.iconName, fallback: .plugins)
            let detail = wing.leftLabel.flatMap { $0.isEmpty ? nil : $0 }
            let value = wing.rightLabel.flatMap { $0.isEmpty ? nil : $0 }
            let title = detail ?? host.text("island.compartment.activity")
            let isMediaWing = wing.widgetID.localizedCaseInsensitiveContains("media") || icon == .music
            let wukongHint = IslandStageHost.wukongLiveActivityHint(
                iconName: wing.iconName,
                isDestructive: false,
                isTransientPulse: false
            )
            let usesWukongExpr = wukongSymmetry && (isMediaWing || wukongHint != nil)
            let tone: JadeDeclarativeTone = switch wukongHint {
            case .lowBattery, .networkOffline: .destructive
            case .charging: .emerald
            case .downloadFlow, .headset, .network, .display, .inputSwitch, .externalDrive: .blue
            case .agentWorking, .agentAttention, .sunBright, .keyGlow: .amber
            case .acousticMuted: .destructive
            case .sentinel: icon == .cameraLens ? .emerald : .amber
            default: .amber
            }
            result.append(Indicator(
                id: "widget",
                icon: icon,
                title: title,
                detail: detail,
                value: value,
                progress: wing.progress,
                usesWukongFeatureExpression: usesWukongExpr,
                isMusicWaveform: wukongSymmetry && isMediaWing,
                tone: tone
            ))
        }
        if host.context.state == .awake && !host.context.isDragMagnetActive {
            for claim in [host.wingResult.activeRight, host.wingResult.activeLeft].compactMap({ $0 }) {
                result.append(Indicator(id: "claim.\(claim.id)", icon: JadeIconName.resolve(claim.symbolName, fallback: .plugins),
                                        title: claim.label, detail: claim.label))
            }
        }
        return result
    }

    @MainActor
    static func belowNotchProgressIndicator(for host: IslandStageHost) -> Indicator? {
        guard host.context.state == .dormant,
              !host.isWeftVisible,
              host.activeDormantTransientPulseMode == .wingHUD else {
            return nil
        }
        return indicators(for: host).first { $0.usesWukongFeatureExpression && $0.progress != nil }
    }

    var body: some View {
        let items = Self.indicators(for: host)
        let avail = availableWidth ?? 120
        if let first = items.first, avail >= 18 {
            let primary = items.first(where: { $0.id != "mist" }) ?? first
            let showDetail = !compact && avail >= 150
            let valueMinWidth: CGFloat = primary.usesWukongFeatureExpression ? 28 : 32
            let showValues = avail >= valueMinWidth
            let visibleItems = avail >= 72 ? items : [primary]
            row(visibleItems, detail: showDetail, values: showValues, availableWidth: avail)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(items.map { [$0.title, $0.value].compactMap { $0 }.joined(separator: " ") }.joined(separator: ", "))
                .accessibilityIdentifier("island.collar.status")
        }
    }

    static func accentColor(for tone: JadeDeclarativeTone, optics: IslandAccentOptics) -> Color {
        switch tone {
        case .emerald: JadeObsidianPalette.emeraldGlow
        case .destructive: JadeObsidianPalette.cinnabar
        case .blue: JadeObsidianPalette.blueWater
        case .muted: Color.white.opacity(0.42)
        case .amber, .jade: optics.crown
        }
    }

    private func accentColor(for tone: JadeDeclarativeTone) -> Color {
        Self.accentColor(for: tone, optics: optics)
    }

    private func row(_ items: [Indicator], detail: Bool, values: Bool, availableWidth avail: CGFloat) -> some View {
        let barWidth: CGFloat = avail >= 94 ? 40 : (avail >= 74 ? 30 : 20)
        return HStack(spacing: 5) {
            ForEach(items) { item in
                if item.isMusicWaveform {
                    IslandObsidianMusicWaveformView(
                        motion: host.motion,
                        crownColor: optics.crown,
                        bodyColor: optics.body,
                        reduceMotion: effectiveReduceMotion
                    )
                    .frame(width: min(36, max(24, avail - 2)), height: 18)
                    .frame(width: min(40, max(24, avail)), alignment: .center)
                } else if item.usesWukongFeatureExpression {
                    wukongSymmetricReadout(for: item, availableWidth: avail)
                } else {
                    let ultraCompactWing = avail <= 44
                    HStack(spacing: ultraCompactWing ? 2.5 : 4) {
                        if item.sparks > 0 {
                            HStack(spacing: 2) {
                                ForEach(0..<item.sparks, id: \.self) { _ in
                                    JadeBead(color: optics.crown, size: 4, elevation: 0.5)
                                }
                            }
                        } else {
                            let iconDim: CGFloat = (ultraCompactWing && item.value != nil) ? 14 : (compact ? 16.5 : 18)
                            let boxDim: CGFloat = (ultraCompactWing && item.value != nil) ? 15 : (compact ? 19 : 22)
                            JadeIcon(name: item.icon, size: iconDim, style: .duoJade, material: .obsidianGold)
                                .frame(width: boxDim, height: boxDim)
                        }
                        if detail, let text = item.detail { Text(text) }
                        if values, !ultraCompactWing, let progress = item.progress {
                            let clamped = min(1, max(0, progress))
                            ZStack(alignment: .leading) {
                                Capsule(style: .continuous)
                                    .fill(Color.white.opacity(0.20))
                                Capsule(style: .continuous)
                                    .fill(clamped <= 0.001 ? Color.white.opacity(0.32) : accentColor(for: item.tone))
                                    .frame(width: clamped <= 0.001 ? 0 : max(4, barWidth * CGFloat(clamped)))
                            }
                            .frame(width: barWidth, height: 4.5)
                        }
                        if values, let value = item.value {
                            Text(value)
                                .monospacedDigit()
                                .contentTransition(effectiveReduceMotion ? .identity : .numericText())
                                .minimumScaleFactor(0.76)
                        }
                    }
                }
            }
        }
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(optics.crown)
        .lineLimit(1)
        .fixedSize(horizontal: true, vertical: false)
    }

    @ViewBuilder
    private func wukongSymmetricReadout(for item: Indicator, availableWidth avail: CGFloat) -> some View {
        let tint = accentColor(for: item.tone)
        let wingTargetW = min(40, max(28, avail))
        let usesBelowNotchBar = host.context.state == .dormant
            && !host.isWeftVisible
            && host.activeDormantTransientPulseMode == .wingHUD
        if let progress = item.progress, !(usesBelowNotchBar || avail <= 44) {
            let clamped = min(1, max(0, progress))
            let trackW = min(42, max(28, avail - 4))
            VStack(alignment: .trailing, spacing: 2.5) {
                if let label = item.value ?? item.detail {
                    Text(label)
                        .font(.system(size: 9.5, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(item.tone == .muted ? Color.white.opacity(0.56) : tint)
                        .contentTransition(effectiveReduceMotion ? .identity : .numericText())
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                }
                ZStack(alignment: .leading) {
                    Capsule(style: .continuous)
                        .fill(Color.white.opacity(0.18))
                    Capsule(style: .continuous)
                        .fill(clamped <= 0.001 ? Color.white.opacity(0.28) : tint)
                        .frame(width: clamped <= 0.001 ? 0 : max(4, trackW * CGFloat(clamped)))
                }
                .frame(width: trackW, height: 3.5)
            }
            .frame(maxWidth: max(30, avail), alignment: .trailing)
        } else if item.icon == .cameraLens || item.icon == .microphone || item.icon == .microphoneMuted {
            let tag = item.value ?? item.detail ?? ""
            HStack(spacing: 3.5) {
                JadeBead(
                    color: tint,
                    size: 5,
                    motion: item.icon == .microphoneMuted ? .static : .breathing
                )
                if !tag.isEmpty {
                    Text(tag)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(tint)
                        .lineLimit(1)
                        .minimumScaleFactor(0.76)
                }
            }
            .frame(width: wingTargetW, alignment: .center)
        } else if let text = item.value ?? item.detail {
            let foreground = (item.progress != nil && item.tone == .muted) ? Color.white.opacity(0.56) : tint
            Text(text)
                .font(.system(size: 11, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(foreground)
                .contentTransition(effectiveReduceMotion ? .identity : .numericText())
                .lineLimit(1)
                .minimumScaleFactor(0.76)
                .frame(width: wingTargetW, alignment: .center)
        }
    }
}

/// Below-notch horizontal progress capsule rendered in `.dormant` `.wingHUD` mode when Wukong symmetry
/// keeps left and right collar wings ultra-narrow (`ADR-034`, `MOT-01..04` compliant).
struct IslandBelowNotchProgressStripView: View {
    let progress: Double
    let tone: JadeDeclarativeTone
    let optics: IslandAccentOptics
    let reduceMotion: Bool

    var body: some View {
        let clamped = min(1, max(0, progress))
        let tint = IslandWingStatusView.accentColor(for: tone, optics: optics)
        GeometryReader { geo in
            let trackWidth = max(1, geo.size.width)
            let fillWidth = clamped <= 0.001 ? 0 : max(5.0, trackWidth * CGFloat(clamped))
            ZStack(alignment: .leading) {
                Capsule(style: .continuous)
                    .fill(Color.white.opacity(0.20))
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.5)
                    )
                Capsule(style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [tint.opacity(0.86), tint],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: fillWidth)
            }
            .frame(height: 5.0)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: clamped)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 3)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .accessibilityIdentifier("island.dormant.belowNotchProgress")
    }
}

/// Phase-locked Obsidian Gold animated jumping music waveform rendered in the right dormant wing
/// to mirror Wukong's `.groove` headphones on the left wing (`ADR-034`, `MOT-01..04` compliant).
/// Driven strictly by `motion.wukongAudioPhase` (0% idle CPU when paused/occluded/asleep; static chord under Reduce Motion).
private struct IslandObsidianMusicWaveformView: View {
    @Bindable var motion: IslandMotionTransientState
    let crownColor: Color
    let bodyColor: Color
    let reduceMotion: Bool

    private static let staticLevels: [CGFloat] = [0.42, 0.80, 1.0, 0.68, 0.38]
    private static let freqMultipliers: [CGFloat] = [1.15, 1.65, 1.35, 1.85, 1.25]
    private static let phaseOffsets: [CGFloat] = [0.2, 1.4, 2.7, 0.9, 3.6]

    var body: some View {
        let phase: CGFloat = reduceMotion ? 0 : motion.wukongAudioPhase
        Canvas(rendersAsynchronously: false) { ctx, size in
            let count = Self.staticLevels.count
            let barW: CGFloat = 3.0
            let gap: CGFloat = max(2.2, min(3.6, (size.width - CGFloat(count) * barW) / CGFloat(max(1, count - 1))))
            let totalW = CGFloat(count) * barW + CGFloat(count - 1) * gap
            let startX = max(0, (size.width - totalW) * 0.5)
            let maxBarH = max(6, size.height - 2)
            let midY = size.height * 0.5

            for i in 0..<count {
                let level: CGFloat
                if reduceMotion {
                    level = Self.staticLevels[i]
                } else {
                    let s1 = sin(phase * Self.freqMultipliers[i] + Self.phaseOffsets[i])
                    let s2 = 0.42 * sin(phase * (Self.freqMultipliers[i] * 1.72) - Self.phaseOffsets[i] * 0.8)
                    let normalized = 0.5 + 0.36 * s1 + 0.14 * s2
                    level = min(1.0, max(0.24, normalized))
                }
                let h = max(barW, maxBarH * level)
                let rect = CGRect(
                    x: startX + CGFloat(i) * (barW + gap),
                    y: midY - h * 0.5,
                    width: barW,
                    height: h
                )
                let barPath = Path(roundedRect: rect, cornerRadius: barW * 0.5)
                ctx.fill(
                    barPath,
                    with: .linearGradient(
                        Gradient(colors: [crownColor, bodyColor.opacity(0.88)]),
                        startPoint: CGPoint(x: rect.midX, y: rect.minY),
                        endPoint: CGPoint(x: rect.midX, y: rect.maxY)
                    )
                )
            }
        }
        .accessibilityHidden(true)
    }
}

/// Below-collar clickable Obsidian Gold banner for actionable transient Live Activity pulses (e.g. completed downloads).
struct IslandTransientPulseActionStripView: View {
    let host: IslandStageHost
    let pulse: IslandTransientPulse
    let optics: IslandAccentOptics
    let reduceMotion: Bool

    var body: some View {
        let isRedacted = host.mistEnabled && pulse.isSensitive
        let icon = JadeIconName.resolve(pulse.iconName, fallback: .download)
        let title = isRedacted ? MistShieldMask.fixedPlaceholder : pulse.label

        HStack(spacing: 8) {
            HStack(spacing: 6) {
                JadeIcon(name: icon, size: 15, style: .duoJade, material: .imperialEmerald, active: true)
                    .frame(width: 18, height: 18)
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(ObsidianGoldPalette.champagne)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(minWidth: 0, alignment: .leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if !isRedacted {
                HStack(spacing: 5) {
                    ForEach(Array(pulse.actions.prefix(3).enumerated()), id: \.element.id) { index, action in
                        let actionIcon = JadeIconName.resolve(action.iconName, fallback: .openExternal)
                        let isPrimary = index == 0
                        Button {
                            host.triggerTransientPulseAction(action)
                        } label: {
                            HStack(spacing: 3.5) {
                                JadeIcon(
                                    name: actionIcon,
                                    size: 12,
                                    style: .duoJade,
                                    material: .obsidianGold,
                                    active: isPrimary
                                )
                                Text(action.title)
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(isPrimary ? ObsidianGoldPalette.champagne : Color.white.opacity(0.88))
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 8.5)
                            .frame(minHeight: 26)
                            .background(
                                isPrimary
                                    ? ObsidianGoldPalette.champagne.opacity(0.18)
                                    : Color.white.opacity(0.08),
                                in: Capsule(style: .continuous)
                            )
                            .overlay(
                                Capsule(style: .continuous)
                                    .strokeBorder(
                                        isPrimary
                                            ? ObsidianGoldPalette.champagne.opacity(0.45)
                                            : Color.white.opacity(0.12),
                                        lineWidth: 0.75
                                    )
                            )
                            .contentShape(Capsule(style: .continuous))
                        }
                        .buttonStyle(JadePressableStyle(scale: 0.94))
                        .focusEffectDisabled()
                    }
                }
                .fixedSize(horizontal: true, vertical: false)
                .layoutPriority(1)
            }
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        .contentShape(Rectangle())
        .onTapGesture {}
        .accessibilityIdentifier("island.transientPulse.actionBanner")
    }
}
