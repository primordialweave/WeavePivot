import SwiftUI
import WeaveDesignSystem
import WeavePluginKit

/// Obsidian Gold AirPods / Beats / Bluetooth headset live card rendered below the notch (`ADR-036`).
/// Layout matches native Apple pairing cards (centered model title, close button, sculpted earbuds + charging case,
/// per-component battery pill with charging bolt ⚡, and automatic L/R split when bud charges diverge).
struct IslandHeadsetPulseCardView: View {
    let host: IslandStageHost
    let pulse: IslandTransientPulse
    let card: IslandTransientPulseHeadsetCard
    let optics: IslandAccentOptics
    let reduceMotion: Bool

    private static let ivoryBright = Color(red: 0.96, green: 0.97, blue: 0.98)
    private static let ivoryMid = Color(red: 0.84, green: 0.86, blue: 0.89)
    private static let ivoryShade = Color(red: 0.62, green: 0.65, blue: 0.70)
    private static let goldTrim = Color(red: 0.91, green: 0.79, blue: 0.54)
    private static let emeraldCharge = Color(red: 0.25, green: 0.85, blue: 0.45)
    private static let amberMid = Color(red: 0.96, green: 0.77, blue: 0.24)
    private static let cinnabarLow = Color(red: 0.94, green: 0.36, blue: 0.32)

    var body: some View {
        let isRedacted = host.mistEnabled && pulse.isSensitive
        let titleText = isRedacted ? MistShieldMask.fixedPlaceholder : card.modelName

        VStack(spacing: 6) {
            headerBar(titleText: titleText)

            if !isRedacted {
                headsetColumns
            } else {
                redactedPlaceholder
            }

            if !isRedacted && card.supportsANC && !pulse.actions.isEmpty {
                ancModeRow
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 4)
        .padding(.bottom, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .contentShape(Rectangle())
        .onTapGesture {}
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("island.transientPulse.headsetCard")
    }

    @ViewBuilder
    private func headerBar(titleText: String) -> some View {
        ZStack {
            Text(titleText)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.95))
                .lineLimit(1)
                .truncationMode(.tail)
                .padding(.horizontal, 28)

            HStack {
                Spacer(minLength: 0)
                Button {
                    host.dismissTransientPulse()
                } label: {
                    ZStack {
                        Circle()
                            .fill(Color.white.opacity(0.12))
                            .frame(width: 22, height: 22)
                        JadeGlyph(.xmark, size: 10)
                            .foregroundStyle(Color.white.opacity(0.84))
                    }
                    .frame(width: 26, height: 26)
                    .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .jadeCursor(.pointer)
                .accessibilityLabel(host.text("zhiwei.headset.close"))
                .accessibilityIdentifier("island.transientPulse.headsetCard.close")
            }
        }
        .frame(height: 24)
    }

    private var redactedPlaceholder: some View {
        HStack(spacing: 10) {
            JadeIcon(name: .headphones, size: 22, style: .duoJade, material: .obsidianGold, active: true)
            Text(MistShieldMask.fixedPlaceholder)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.62))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var ancModeRow: some View {
        HStack(spacing: 6) {
            ForEach(pulse.actions) { action in
                ancModePill(action: action)
            }
        }
        .padding(.top, 1)
    }

    private func ancModePill(action: IslandTransientPulseAction) -> some View {
        let isSelected = isListeningModeActionSelected(action.actionID)
        let inkColor: Color = isSelected ? Color.black.opacity(0.92) : Color.white.opacity(0.82)
        let fillColor: Color = isSelected ? Self.goldTrim : Color.white.opacity(0.10)
        let borderColor: Color = isSelected ? Self.goldTrim : Color.white.opacity(0.14)
        return Button {
            host.triggerTransientPulseAction(action)
        } label: {
            Text(action.title)
                .font(.system(size: 10.5, weight: isSelected ? .semibold : .medium))
                .foregroundStyle(inkColor)
                .lineLimit(1)
                .padding(.horizontal, 9)
                .frame(height: 22)
                .background(Capsule().fill(fillColor))
                .overlay(Capsule().strokeBorder(borderColor, lineWidth: 0.65))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .jadeCursor(.pointer)
        .accessibilityIdentifier("island.transientPulse.headsetCard.action.\(action.id)")
    }

    @ViewBuilder
    private var headsetColumns: some View {
        let hasCase = card.casePercent != nil
        if card.shouldSplitEarbuds {
            HStack(spacing: 0) {
                if let left = card.leftPercent {
                    componentColumn(
                        kind: .leftBud(card.silhouette),
                        badge: "L",
                        percent: left,
                        isCharging: card.isLeftCharging
                    )
                }
                if let right = card.rightPercent {
                    componentColumn(
                        kind: .rightBud(card.silhouette),
                        badge: "R",
                        percent: right,
                        isCharging: card.isRightCharging
                    )
                }
                if let box = card.casePercent {
                    componentColumn(
                        kind: .chargingCase(card.silhouette),
                        badge: nil,
                        percent: box,
                        isCharging: card.isCaseCharging
                    )
                }
            }
            .frame(maxWidth: .infinity)
        } else if hasCase, let budsPct = card.combinedBudsPercent, let boxPct = card.casePercent {
            HStack(spacing: 0) {
                componentColumn(
                    kind: .pairedBuds(card.silhouette),
                    badge: nil,
                    percent: budsPct,
                    isCharging: card.combinedBudsCharging
                )
                componentColumn(
                    kind: .chargingCase(card.silhouette),
                    badge: nil,
                    percent: boxPct,
                    isCharging: card.isCaseCharging
                )
            }
            .frame(maxWidth: .infinity)
        } else if let budsPct = card.combinedBudsPercent {
            componentColumn(
                kind: card.silhouette == .airPodsMax || card.silhouette == .genericOverEar
                    ? .overEar(card.silhouette)
                    : .pairedBuds(card.silhouette),
                badge: nil,
                percent: budsPct,
                isCharging: card.combinedBudsCharging
            )
            .frame(maxWidth: .infinity)
        } else if let boxPct = card.casePercent {
            componentColumn(
                kind: .chargingCase(card.silhouette),
                badge: nil,
                percent: boxPct,
                isCharging: card.isCaseCharging
            )
            .frame(maxWidth: .infinity)
        } else {
            componentColumn(
                kind: card.silhouette == .airPodsMax || card.silhouette == .genericOverEar
                    ? .overEar(card.silhouette)
                    : .pairedBuds(card.silhouette),
                badge: nil,
                percent: nil,
                isCharging: false
            )
            .frame(maxWidth: .infinity)
        }
    }

    private enum VisualPart {
        case pairedBuds(JadeHeadsetSilhouetteKind)
        case leftBud(JadeHeadsetSilhouetteKind)
        case rightBud(JadeHeadsetSilhouetteKind)
        case chargingCase(JadeHeadsetSilhouetteKind)
        case overEar(JadeHeadsetSilhouetteKind)
    }

    private func componentColumn(
        kind: VisualPart,
        badge: String?,
        percent: Int?,
        isCharging: Bool
    ) -> some View {
        VStack(spacing: 5) {
            ZStack(alignment: .topLeading) {
                HeadsetSilhouetteCanvas(part: kind, isCharging: isCharging)
                    .frame(width: 66, height: 52)
                if let badge {
                    Text(badge)
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(Self.goldTrim)
                        .padding(.horizontal, 4.5)
                        .padding(.vertical, 1)
                        .background(Color.white.opacity(0.11), in: Capsule())
                        .offset(x: 2, y: 1)
                }
            }

            if let percent {
                VStack(spacing: 2.5) {
                    HeadsetBatteryPillCanvas(percent: percent, isCharging: isCharging)
                        .frame(width: 34, height: 13)
                    Text("\(percent)%")
                        .font(.system(size: 11.5, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(Color.white.opacity(0.76))
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func isListeningModeActionSelected(_ actionID: String) -> Bool {
        guard let active = card.listeningMode else { return false }
        return actionID.hasSuffix("|\(active.rawValue)")
    }

    // MARK: - Sculpted Canvas Hardware Silhouettes (100% Native, Zero Private Assets, rendersAsynchronously: false)

    private struct HeadsetSilhouetteCanvas: View {
        let part: VisualPart
        let isCharging: Bool

        var body: some View {
            Canvas(rendersAsynchronously: false) { ctx, size in
                let w = size.width
                let h = size.height
                let cx = w * 0.5
                let cy = h * 0.5

                switch part {
                case .pairedBuds(let kind):
                    drawSingleBud(in: &ctx, center: CGPoint(x: cx - 10, y: cy + 1), scale: 0.92, mirrored: false, isPro: kind == .airPodsPro, isBeats: kind == .beatsBuds)
                    drawSingleBud(in: &ctx, center: CGPoint(x: cx + 10, y: cy + 1), scale: 0.92, mirrored: true, isPro: kind == .airPodsPro, isBeats: kind == .beatsBuds)
                case .leftBud(let kind):
                    drawSingleBud(in: &ctx, center: CGPoint(x: cx, y: cy + 1), scale: 1.0, mirrored: false, isPro: kind == .airPodsPro, isBeats: kind == .beatsBuds)
                case .rightBud(let kind):
                    drawSingleBud(in: &ctx, center: CGPoint(x: cx, y: cy + 1), scale: 1.0, mirrored: true, isPro: kind == .airPodsPro, isBeats: kind == .beatsBuds)
                case .chargingCase(let kind):
                    drawChargingCase(in: &ctx, center: CGPoint(x: cx, y: cy + 1), isWidePro: kind == .airPodsPro || kind == .beatsBuds, isCharging: isCharging)
                case .overEar(let kind):
                    drawOverEar(in: &ctx, center: CGPoint(x: cx, y: cy + 1), isMax: kind == .airPodsMax)
                }
            }
        }

        private func drawSingleBud(
            in ctx: inout GraphicsContext,
            center: CGPoint,
            scale s: CGFloat,
            mirrored: Bool,
            isPro: Bool,
            isBeats: Bool
        ) {
            ctx.drawLayer { layer in
                layer.translateBy(x: center.x, y: center.y)
                layer.scaleBy(x: mirrored ? -s : s, y: s)

                let bodyGrad = GraphicsContext.Shading.linearGradient(
                    Gradient(colors: [
                        isBeats ? Color(red: 0.30, green: 0.32, blue: 0.36) : IslandHeadsetPulseCardView.ivoryBright,
                        isBeats ? Color(red: 0.16, green: 0.17, blue: 0.20) : IslandHeadsetPulseCardView.ivoryMid,
                        isBeats ? Color(red: 0.10, green: 0.11, blue: 0.13) : IslandHeadsetPulseCardView.ivoryShade,
                    ]),
                    startPoint: CGPoint(x: -10, y: -18),
                    endPoint: CGPoint(x: 10, y: 20)
                )

                if isBeats {
                    // Compact in-ear Beats pod
                    let pod = Path(roundedRect: CGRect(x: -8.5, y: -10, width: 17, height: 18), cornerRadius: 8)
                    layer.fill(pod, with: bodyGrad)
                    layer.stroke(pod, with: .color(IslandHeadsetPulseCardView.goldTrim.opacity(0.45)), lineWidth: 0.8)
                    let tip = Path(ellipseIn: CGRect(x: 4.5, y: -5.5, width: 6.5, height: 9))
                    layer.fill(tip, with: .color(Color.white.opacity(0.32)))
                    return
                }

                // Stem (shorter angled stem on AirPods Pro, sleeker longer stem on classic AirPods)
                let stemW: CGFloat = isPro ? 4.8 : 4.2
                let stemH: CGFloat = isPro ? 19.5 : 23.0
                let stemX: CGFloat = -2.2
                let stemY: CGFloat = -3.0
                let stem = Path(roundedRect: CGRect(x: stemX, y: stemY, width: stemW, height: stemH), cornerRadius: stemW * 0.5)
                layer.fill(stem, with: bodyGrad)

                // Metallic bottom cap glint
                let cap = Path(roundedRect: CGRect(x: stemX + 0.3, y: stemY + stemH - 2.6, width: stemW - 0.6, height: 2.3), cornerRadius: 1.1)
                layer.fill(cap, with: .color(Color.white.opacity(0.55)))

                // Acoustic head housing
                let headRect = CGRect(x: -6.8, y: -16.5, width: isPro ? 14.2 : 12.6, height: isPro ? 14.5 : 13.5)
                let head = Path(roundedRect: headRect, cornerRadius: 7.0)
                layer.fill(head, with: bodyGrad)
                layer.stroke(head, with: .color(Color.white.opacity(0.35)), lineWidth: 0.6)

                // Silicone ear tip on AirPods Pro
                if isPro {
                    let tipRect = CGRect(x: 4.5, y: -13.5, width: 6.8, height: 9.2)
                    let tip = Path(ellipseIn: tipRect)
                    layer.fill(tip, with: .color(Color.white.opacity(0.92)))
                    layer.stroke(tip, with: .color(Color.black.opacity(0.18)), lineWidth: 0.5)
                }

                // Black acoustic vent accent
                let vent = Path(roundedRect: CGRect(x: -3.2, y: -11.5, width: 3.4, height: 5.2), cornerRadius: 1.7)
                layer.fill(vent, with: .color(Color.black.opacity(0.68)))
            }
        }

        private func drawChargingCase(in ctx: inout GraphicsContext, center: CGPoint, isWidePro: Bool, isCharging: Bool) {
            let cw: CGFloat = isWidePro ? 44 : 34
            let ch: CGFloat = isWidePro ? 35 : 40
            let rect = CGRect(x: center.x - cw * 0.5, y: center.y - ch * 0.5, width: cw, height: ch)
            let shell = Path(roundedRect: rect, cornerRadius: isWidePro ? 11.5 : 10.0)
            ctx.fill(
                shell,
                with: .linearGradient(
                    Gradient(colors: [
                        IslandHeadsetPulseCardView.ivoryBright,
                        IslandHeadsetPulseCardView.ivoryMid,
                        IslandHeadsetPulseCardView.ivoryShade,
                    ]),
                    startPoint: CGPoint(x: rect.minX, y: rect.minY),
                    endPoint: CGPoint(x: rect.maxX, y: rect.maxY)
                )
            )
            ctx.stroke(shell, with: .color(Color.white.opacity(0.42)), lineWidth: 0.75)

            // Lid seam line
            let seamY = rect.minY + ch * 0.34
            var seam = Path()
            seam.move(to: CGPoint(x: rect.minX + 1.5, y: seamY))
            seam.addLine(to: CGPoint(x: rect.maxX - 1.5, y: seamY))
            ctx.stroke(seam, with: .color(Color.black.opacity(0.22)), lineWidth: 0.9)

            // Subtle thumb indent notch
            let indent = Path(roundedRect: CGRect(x: center.x - 5.5, y: seamY - 1.3, width: 11, height: 2.6), cornerRadius: 1.3)
            ctx.fill(indent, with: .color(Color.black.opacity(0.14)))

            // Front status LED dot (emerald when charging, soft amber otherwise)
            let ledColor = isCharging ? IslandHeadsetPulseCardView.emeraldCharge : IslandHeadsetPulseCardView.amberMid
            let ledRect = CGRect(x: center.x - 1.8, y: seamY + ch * 0.22, width: 3.6, height: 3.6)
            ctx.fill(Path(ellipseIn: ledRect), with: .color(ledColor))
        }

        private func drawOverEar(in ctx: inout GraphicsContext, center: CGPoint, isMax: Bool) {
            let cx = center.x
            let cy = center.y
            // Sculpted headband arch
            var arch = Path()
            arch.addArc(center: CGPoint(x: cx, y: cy + 2), radius: 17.5, startAngle: .degrees(195), endAngle: .degrees(345), clockwise: false)
            ctx.stroke(
                arch,
                with: .linearGradient(
                    Gradient(colors: [IslandHeadsetPulseCardView.ivoryMid, IslandHeadsetPulseCardView.ivoryBright, IslandHeadsetPulseCardView.ivoryMid]),
                    startPoint: CGPoint(x: cx - 18, y: cy - 16),
                    endPoint: CGPoint(x: cx + 18, y: cy - 16)
                ),
                style: StrokeStyle(lineWidth: isMax ? 3.8 : 4.4, lineCap: .round)
            )
            // Twin anodized aluminum / obsidian earcups
            let cupGrad = GraphicsContext.Shading.linearGradient(
                Gradient(colors: [
                    IslandHeadsetPulseCardView.ivoryBright,
                    IslandHeadsetPulseCardView.ivoryMid,
                    IslandHeadsetPulseCardView.ivoryShade,
                ]),
                startPoint: CGPoint(x: cx - 22, y: cy - 4),
                endPoint: CGPoint(x: cx + 22, y: cy + 20)
            )
            for side in [-1.0 as CGFloat, 1.0 as CGFloat] {
                let cup = Path(roundedRect: CGRect(x: cx + side * 14.5 - 5.8, y: cy - 3.5, width: 11.6, height: 21.5), cornerRadius: 5.6)
                ctx.fill(cup, with: cupGrad)
                ctx.stroke(cup, with: .color(Color.white.opacity(0.35)), lineWidth: 0.65)
            }
        }
    }

    // MARK: - Native-Grade Battery Capsule + Charging Lightning Bolt ⚡

    private struct HeadsetBatteryPillCanvas: View {
        let percent: Int
        let isCharging: Bool

        var body: some View {
            Canvas(rendersAsynchronously: false) { ctx, size in
                let clamped = min(100, max(0, percent))
                let bodyW = size.width - 4.0
                let bodyH = size.height - 2.0
                let bodyRect = CGRect(x: 1.0, y: 1.0, width: bodyW, height: bodyH)
                let bodyPath = Path(roundedRect: bodyRect, cornerRadius: 3.2)

                // Outer metallic rim + dark inner trough
                ctx.fill(bodyPath, with: .color(Color.white.opacity(0.08)))
                ctx.stroke(bodyPath, with: .color(Color.white.opacity(0.42)), lineWidth: 1.0)

                // Positive battery terminal nub on right
                let nubRect = CGRect(x: bodyRect.maxX + 1.0, y: bodyRect.midY - 2.2, width: 2.0, height: 4.4)
                ctx.fill(Path(roundedRect: nubRect, cornerRadius: 1.0), with: .color(Color.white.opacity(0.42)))

                // Fill bar colored by battery level / charging
                let fillColor: Color = if isCharging || clamped > 20 {
                    IslandHeadsetPulseCardView.emeraldCharge
                } else if clamped > 10 {
                    IslandHeadsetPulseCardView.amberMid
                } else {
                    IslandHeadsetPulseCardView.cinnabarLow
                }
                let insetRect = bodyRect.insetBy(dx: 1.8, dy: 1.8)
                let fillW = max(clamped > 0 ? 2.0 : 0, insetRect.width * CGFloat(clamped) / 100.0)
                if fillW > 0 {
                    let fillRect = CGRect(x: insetRect.minX, y: insetRect.minY, width: fillW, height: insetRect.height)
                    ctx.fill(Path(roundedRect: fillRect, cornerRadius: 1.6), with: .color(fillColor))
                }

                // Crisp lightning bolt ⚡ overlay when charging (mirrors Apple AirPods card)
                if isCharging {
                    let mx = bodyRect.midX
                    let my = bodyRect.midY
                    var bolt = Path()
                    bolt.move(to: CGPoint(x: mx + 1.1, y: my - 5.4))
                    bolt.addLine(to: CGPoint(x: mx - 3.0, y: my + 0.5))
                    bolt.addLine(to: CGPoint(x: mx - 0.1, y: my + 0.5))
                    bolt.addLine(to: CGPoint(x: mx - 1.2, y: my + 5.4))
                    bolt.addLine(to: CGPoint(x: mx + 3.1, y: my - 0.6))
                    bolt.addLine(to: CGPoint(x: mx + 0.2, y: my - 0.6))
                    bolt.closeSubpath()
                    ctx.stroke(bolt, with: .color(Color.black.opacity(0.85)), style: StrokeStyle(lineWidth: 2.1, lineJoin: .round))
                    ctx.fill(bolt, with: .color(Color.white))
                }
            }
        }
    }
}
