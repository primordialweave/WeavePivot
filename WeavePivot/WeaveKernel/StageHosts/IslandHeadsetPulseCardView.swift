import SwiftUI
import WeaveDesignSystem
import WeavePluginKit

/// Studio-grade Obsidian Gold AirPods / Beats / Bluetooth headset live card rendered below the notch (`ADR-036`).
/// Features sculpted 3D-shaded hardware silhouettes, subtle studio backdrop glow, macOS-style battery capsules
/// with charging bolts ⚡, smart L/R pair vs split layout, and a unified obsidian-gold ANC segmented pill track.
struct IslandHeadsetPulseCardView: View {
    let host: IslandStageHost
    let pulse: IslandTransientPulse
    let card: IslandTransientPulseHeadsetCard
    let optics: IslandAccentOptics
    let reduceMotion: Bool

    private static let porcelainLight = Color(red: 0.985, green: 0.988, blue: 0.995)
    private static let porcelainMid = Color(red: 0.87, green: 0.885, blue: 0.91)
    private static let porcelainShade = Color(red: 0.64, green: 0.665, blue: 0.715)
    private static let porcelainDeep = Color(red: 0.48, green: 0.505, blue: 0.555)
    private static let champagneGold = Color(red: 0.96, green: 0.87, blue: 0.66)
    private static let burnishedGold = Color(red: 0.86, green: 0.72, blue: 0.44)
    private static let emeraldCharge = Color(red: 0.24, green: 0.86, blue: 0.46)
    private static let amberMid = Color(red: 0.97, green: 0.78, blue: 0.25)
    private static let cinnabarLow = Color(red: 0.94, green: 0.36, blue: 0.32)

    var body: some View {
        let isRedacted = host.mistEnabled && pulse.isSensitive
        let titleText = isRedacted ? MistShieldMask.fixedPlaceholder : card.modelName

        VStack(spacing: 8) {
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
        .padding(.horizontal, 16)
        .padding(.top, 2)
        // Clear generous space above the bottom Ruyi Jingu Bang gold rim so pills never collide.
        .padding(.bottom, 20)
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
                .font(.system(size: 14.5, weight: .semibold))
                .tracking(-0.2)
                .foregroundStyle(Color.white.opacity(0.96))
                .lineLimit(1)
                .truncationMode(.tail)
                .padding(.horizontal, 32)

            HStack {
                Spacer(minLength: 0)
                Button {
                    host.dismissTransientPulse()
                } label: {
                    ZStack {
                        Circle()
                            .fill(Color.white.opacity(0.10))
                            .frame(width: 22, height: 22)
                        Circle()
                            .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.6)
                            .frame(width: 22, height: 22)
                        DismissCrossCanvas()
                            .frame(width: 8.5, height: 8.5)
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
        HStack(spacing: 3) {
            ForEach(pulse.actions) { action in
                ancModePill(action: action)
            }
        }
        .padding(3)
        .background(
            Capsule()
                .fill(Color.white.opacity(0.065))
        )
        .overlay(
            Capsule()
                .strokeBorder(Color.white.opacity(0.11), lineWidth: 0.6)
        )
    }

    private func ancModePill(action: IslandTransientPulseAction) -> some View {
        let isSelected = isListeningModeActionSelected(action.actionID)
        let inkColor: Color = isSelected ? Color.black.opacity(0.92) : Color.white.opacity(0.76)
        return Button {
            host.triggerTransientPulseAction(action)
        } label: {
            Text(action.title)
                .font(.system(size: 10.5, weight: isSelected ? .semibold : .medium))
                .foregroundStyle(inkColor)
                .lineLimit(1)
                .padding(.horizontal, 12)
                .frame(height: 22)
                .background {
                    if isSelected {
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [Self.champagneGold, Self.burnishedGold],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .overlay(
                                Capsule()
                                    .strokeBorder(Color.white.opacity(0.32), lineWidth: 0.5)
                            )
                    } else {
                        Capsule().fill(Color.clear)
                    }
                }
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
            HStack(spacing: 4) {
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
            HStack(spacing: 8) {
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
            .padding(.horizontal, 14)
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
        VStack(spacing: 6) {
            HeadsetSilhouetteCanvas(part: kind, isCharging: isCharging)
                .frame(width: 74, height: 56)

            if let percent {
                VStack(spacing: 3.5) {
                    HeadsetBatteryPillCanvas(percent: percent, isCharging: isCharging)
                        .frame(width: 36, height: 14)

                    HStack(spacing: 4) {
                        if let badge {
                            Text(badge)
                                .font(.system(size: 8.5, weight: .bold))
                                .foregroundStyle(Self.champagneGold)
                                .frame(width: 14, height: 14)
                                .background(
                                    Circle()
                                        .fill(Self.burnishedGold.opacity(0.18))
                                )
                                .overlay(
                                    Circle()
                                        .strokeBorder(Self.champagneGold.opacity(0.32), lineWidth: 0.5)
                                )
                        }
                        Text("\(percent)%")
                            .font(.system(size: 12, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(Color.white.opacity(0.84))
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func isListeningModeActionSelected(_ actionID: String) -> Bool {
        guard let active = card.listeningMode else { return false }
        return actionID.hasSuffix("|\(active.rawValue)")
    }

    // MARK: - Ultra-Crisp Obsidian Close Cross

    private struct DismissCrossCanvas: View {
        var body: some View {
            Canvas(rendersAsynchronously: false) { ctx, size in
                let pad: CGFloat = 1.0
                var path = Path()
                path.move(to: CGPoint(x: pad, y: pad))
                path.addLine(to: CGPoint(x: size.width - pad, y: size.height - pad))
                path.move(to: CGPoint(x: size.width - pad, y: pad))
                path.addLine(to: CGPoint(x: pad, y: size.height - pad))
                ctx.stroke(
                    path,
                    with: .color(Color.white.opacity(0.82)),
                    style: StrokeStyle(lineWidth: 1.45, lineCap: .round)
                )
            }
        }
    }

    // MARK: - Studio-Shaded 3D Vector Hardware Silhouettes (`rendersAsynchronously: false`)

    private struct HeadsetSilhouetteCanvas: View {
        let part: VisualPart
        let isCharging: Bool

        var body: some View {
            Canvas(rendersAsynchronously: false) { ctx, size in
                let cx = size.width * 0.5
                let cy = size.height * 0.5

                // Subtle warm-ivory studio spotlight glow behind hardware
                let glowRect = CGRect(x: cx - 30, y: cy - 24, width: 60, height: 48)
                ctx.fill(
                    Path(ellipseIn: glowRect),
                    with: .radialGradient(
                        Gradient(colors: [
                            IslandHeadsetPulseCardView.champagneGold.opacity(0.10),
                            Color.white.opacity(0.03),
                            .clear,
                        ]),
                        center: CGPoint(x: cx, y: cy - 2),
                        startRadius: 2,
                        endRadius: 30
                    )
                )

                // Soft studio contact floor shadow
                let shadowW: CGFloat = switch part {
                case .chargingCase: 38
                case .overEar: 44
                case .pairedBuds: 34
                case .leftBud, .rightBud: 18
                }
                let shadowRect = CGRect(x: cx - shadowW * 0.5, y: size.height - 5.5, width: shadowW, height: 4.0)
                ctx.fill(
                    Path(ellipseIn: shadowRect),
                    with: .radialGradient(
                        Gradient(colors: [Color.black.opacity(0.65), .clear]),
                        center: CGPoint(x: cx, y: shadowRect.midY),
                        startRadius: 1,
                        endRadius: shadowW * 0.55
                    )
                )

                switch part {
                case .pairedBuds(let kind):
                    // Staggered 3/4 stereo pair matching Apple's iconic AirPods Pro presentation
                    drawSculptedBud(in: &ctx, center: CGPoint(x: cx + 7.5, y: cy - 2.0), scale: 0.90, mirrored: true, tiltDegrees: 5, isPro: kind == .airPodsPro, isBeats: kind == .beatsBuds)
                    drawSculptedBud(in: &ctx, center: CGPoint(x: cx - 8.5, y: cy + 0.5), scale: 0.98, mirrored: false, tiltDegrees: -6, isPro: kind == .airPodsPro, isBeats: kind == .beatsBuds)
                case .leftBud(let kind):
                    drawSculptedBud(in: &ctx, center: CGPoint(x: cx - 1, y: cy), scale: 1.04, mirrored: false, tiltDegrees: -4, isPro: kind == .airPodsPro, isBeats: kind == .beatsBuds)
                case .rightBud(let kind):
                    drawSculptedBud(in: &ctx, center: CGPoint(x: cx + 1, y: cy), scale: 1.04, mirrored: true, tiltDegrees: 4, isPro: kind == .airPodsPro, isBeats: kind == .beatsBuds)
                case .chargingCase(let kind):
                    drawSculptedChargingCase(in: &ctx, center: CGPoint(x: cx, y: cy - 1), isWidePro: kind == .airPodsPro || kind == .beatsBuds, isCharging: isCharging)
                case .overEar(let kind):
                    drawSculptedOverEar(in: &ctx, center: CGPoint(x: cx, y: cy - 1), isMax: kind == .airPodsMax)
                }
            }
        }

        private func drawSculptedBud(
            in ctx: inout GraphicsContext,
            center: CGPoint,
            scale s: CGFloat,
            mirrored: Bool,
            tiltDegrees: Double,
            isPro: Bool,
            isBeats: Bool
        ) {
            ctx.drawLayer { layer in
                layer.translateBy(x: center.x, y: center.y)
                layer.rotate(by: .degrees(tiltDegrees))
                layer.scaleBy(x: mirrored ? -s : s, y: s)

                if isBeats {
                    let podRect = CGRect(x: -9.0, y: -11.0, width: 18.0, height: 19.5)
                    let pod = Path(roundedRect: podRect, cornerRadius: 8.8)
                    layer.fill(
                        pod,
                        with: .radialGradient(
                            Gradient(colors: [
                                Color(red: 0.36, green: 0.38, blue: 0.43),
                                Color(red: 0.18, green: 0.19, blue: 0.22),
                                Color(red: 0.09, green: 0.10, blue: 0.12),
                            ]),
                            center: CGPoint(x: -3, y: -5),
                            startRadius: 1,
                            endRadius: 15
                        )
                    )
                    layer.stroke(pod, with: .color(IslandHeadsetPulseCardView.champagneGold.opacity(0.45)), lineWidth: 0.8)
                    let tip = Path(ellipseIn: CGRect(x: 5.5, y: -6.5, width: 7.2, height: 10.2))
                    layer.fill(tip, with: .color(Color.white.opacity(0.36)))
                    return
                }

                // 1. Angled cylindrical stem with 3D cylindrical specular shading
                let stemW: CGFloat = isPro ? 4.6 : 4.1
                let stemH: CGFloat = isPro ? 17.5 : 22.0
                let stemAngle: Double = isPro ? -10 : -4
                layer.drawLayer { stemLayer in
                    stemLayer.translateBy(x: -2.0, y: -1.5)
                    stemLayer.rotate(by: .degrees(stemAngle))
                    let stemRect = CGRect(x: -stemW * 0.5, y: 0, width: stemW, height: stemH)
                    let stemPath = Path(roundedRect: stemRect, cornerRadius: stemW * 0.5)
                    stemLayer.fill(
                        stemPath,
                        with: .linearGradient(
                            Gradient(colors: [
                                IslandHeadsetPulseCardView.porcelainMid,
                                IslandHeadsetPulseCardView.porcelainLight,
                                IslandHeadsetPulseCardView.porcelainMid,
                                IslandHeadsetPulseCardView.porcelainShade,
                            ]),
                            startPoint: CGPoint(x: stemRect.minX, y: 0),
                            endPoint: CGPoint(x: stemRect.maxX, y: 0)
                        )
                    )
                    // Subtle force-sensor indent groove on AirPods Pro stem
                    if isPro {
                        let sensor = Path(roundedRect: CGRect(x: -0.6, y: 5.5, width: 1.2, height: 5.4), cornerRadius: 0.6)
                        stemLayer.fill(sensor, with: .color(Color.black.opacity(0.16)))
                    }
                    // Brushed silver charging-contact ferrule at bottom of stem
                    let capRect = CGRect(x: -stemW * 0.45, y: stemH - 2.6, width: stemW * 0.90, height: 2.3)
                    stemLayer.fill(
                        Path(roundedRect: capRect, cornerRadius: 1.1),
                        with: .linearGradient(
                            Gradient(colors: [Color(red: 0.72, green: 0.75, blue: 0.80), Color.white.opacity(0.92), Color(red: 0.55, green: 0.58, blue: 0.64)]),
                            startPoint: CGPoint(x: capRect.minX, y: capRect.midY),
                            endPoint: CGPoint(x: capRect.maxX, y: capRect.midY)
                        )
                    )
                }

                // 2. Sculpted acoustic head chamber with spherical 3D shading
                let headRect = CGRect(x: -7.5, y: -16.8, width: isPro ? 14.8 : 13.0, height: isPro ? 14.2 : 13.8)
                let headPath = Path(roundedRect: headRect, cornerRadius: 7.2)
                layer.fill(
                    headPath,
                    with: .radialGradient(
                        Gradient(colors: [
                            IslandHeadsetPulseCardView.porcelainLight,
                            IslandHeadsetPulseCardView.porcelainMid,
                            IslandHeadsetPulseCardView.porcelainShade,
                        ]),
                        center: CGPoint(x: headRect.minX + 4.8, y: headRect.minY + 4.2),
                        startRadius: 1.0,
                        endRadius: 13.5
                    )
                )
                layer.stroke(headPath, with: .color(Color.white.opacity(0.38)), lineWidth: 0.55)

                // 3. Contoured translucent silicone ear tip on AirPods Pro
                if isPro {
                    let nozzle = Path(roundedRect: CGRect(x: 4.5, y: -12.6, width: 3.6, height: 6.4), cornerRadius: 1.8)
                    layer.fill(nozzle, with: .color(IslandHeadsetPulseCardView.porcelainDeep.opacity(0.75)))

                    let tipRect = CGRect(x: 5.8, y: -14.6, width: 6.6, height: 10.6)
                    let tipPath = Path(ellipseIn: tipRect)
                    layer.fill(
                        tipPath,
                        with: .radialGradient(
                            Gradient(colors: [
                                Color.white.opacity(0.98),
                                IslandHeadsetPulseCardView.porcelainMid.opacity(0.94),
                                IslandHeadsetPulseCardView.porcelainShade.opacity(0.88),
                            ]),
                            center: CGPoint(x: tipRect.midX - 1.2, y: tipRect.minY + 3.2),
                            startRadius: 0.5,
                            endRadius: 7.2
                        )
                    )
                    layer.stroke(tipPath, with: .color(Color.black.opacity(0.16)), lineWidth: 0.55)

                    // Subtle dark inner acoustic mesh recess inside ear tip
                    let innerMesh = Path(ellipseIn: CGRect(x: 9.2, y: -11.4, width: 2.3, height: 4.4))
                    layer.fill(innerMesh, with: .color(Color.black.opacity(0.42)))
                }

                // 4. Signature obsidian acoustic vent & proximity sensor accents
                let vent = Path(roundedRect: CGRect(x: -4.2, y: -12.0, width: 2.9, height: 5.0), cornerRadius: 1.45)
                layer.fill(vent, with: .color(Color.black.opacity(0.74)))
                let topVent = Path(roundedRect: CGRect(x: -0.8, y: -15.4, width: 3.4, height: 1.5), cornerRadius: 0.75)
                layer.fill(topVent, with: .color(Color.black.opacity(0.55)))
            }
        }

        private func drawSculptedChargingCase(in ctx: inout GraphicsContext, center: CGPoint, isWidePro: Bool, isCharging: Bool) {
            let cw: CGFloat = isWidePro ? 48 : 37
            let ch: CGFloat = isWidePro ? 37 : 42
            let rect = CGRect(x: center.x - cw * 0.5, y: center.y - ch * 0.5, width: cw, height: ch)
            let shell = Path(roundedRect: rect, cornerRadius: isWidePro ? 12.5 : 10.5)

            // 3D pearlescent ceramic shell
            ctx.fill(
                shell,
                with: .radialGradient(
                    Gradient(colors: [
                        IslandHeadsetPulseCardView.porcelainLight,
                        IslandHeadsetPulseCardView.porcelainMid,
                        IslandHeadsetPulseCardView.porcelainShade,
                    ]),
                    center: CGPoint(x: rect.minX + cw * 0.32, y: rect.minY + ch * 0.24),
                    startRadius: 2,
                    endRadius: max(cw, ch) * 0.92
                )
            )
            // Soft bottom bounce reflection + crisp top edge specular rim
            ctx.stroke(
                shell,
                with: .linearGradient(
                    Gradient(colors: [Color.white.opacity(0.65), Color.white.opacity(0.18), Color.black.opacity(0.24)]),
                    startPoint: CGPoint(x: rect.midX, y: rect.minY),
                    endPoint: CGPoint(x: rect.midX, y: rect.maxY)
                ),
                lineWidth: 0.9
            )

            // Curved lid seam with micro specular highlight below seam
            let seamY = rect.minY + ch * 0.34
            var seam = Path()
            seam.move(to: CGPoint(x: rect.minX + 1.2, y: seamY))
            seam.addLine(to: CGPoint(x: rect.maxX - 1.2, y: seamY))
            ctx.stroke(seam, with: .color(Color.black.opacity(0.22)), lineWidth: 0.9)

            var seamHighlight = Path()
            seamHighlight.move(to: CGPoint(x: rect.minX + 2.0, y: seamY + 0.9))
            seamHighlight.addLine(to: CGPoint(x: rect.maxX - 2.0, y: seamY + 0.9))
            ctx.stroke(seamHighlight, with: .color(Color.white.opacity(0.45)), lineWidth: 0.6)

            // Recessed polished-silver thumb lip notch
            let indent = Path(roundedRect: CGRect(x: center.x - 6.5, y: seamY - 1.35, width: 13.0, height: 2.7), cornerRadius: 1.35)
            ctx.fill(
                indent,
                with: .linearGradient(
                    Gradient(colors: [Color.black.opacity(0.24), Color.white.opacity(0.32)]),
                    startPoint: CGPoint(x: center.x, y: seamY - 1.35),
                    endPoint: CGPoint(x: center.x, y: seamY + 1.35)
                )
            )

            // Glowing front status LED with soft bloom halo
            let ledCenter = CGPoint(x: center.x, y: seamY + ch * 0.24)
            let ledColor = isCharging ? IslandHeadsetPulseCardView.emeraldCharge : IslandHeadsetPulseCardView.amberMid
            ctx.fill(
                Path(ellipseIn: CGRect(x: ledCenter.x - 4.8, y: ledCenter.y - 4.8, width: 9.6, height: 9.6)),
                with: .radialGradient(
                    Gradient(colors: [ledColor.opacity(0.45), .clear]),
                    center: ledCenter,
                    startRadius: 0.8,
                    endRadius: 4.8
                )
            )
            ctx.fill(
                Path(ellipseIn: CGRect(x: ledCenter.x - 1.7, y: ledCenter.y - 1.7, width: 3.4, height: 3.4)),
                with: .color(ledColor)
            )
        }

        private func drawSculptedOverEar(in ctx: inout GraphicsContext, center: CGPoint, isMax: Bool) {
            let cx = center.x
            let cy = center.y
            // Headband canopy arch
            var arch = Path()
            arch.addArc(center: CGPoint(x: cx, y: cy + 3), radius: 18.5, startAngle: .degrees(196), endAngle: .degrees(344), clockwise: false)
            ctx.stroke(
                arch,
                with: .linearGradient(
                    Gradient(colors: [
                        IslandHeadsetPulseCardView.porcelainShade,
                        IslandHeadsetPulseCardView.porcelainLight,
                        IslandHeadsetPulseCardView.porcelainShade,
                    ]),
                    startPoint: CGPoint(x: cx - 19, y: cy - 16),
                    endPoint: CGPoint(x: cx + 19, y: cy - 16)
                ),
                style: StrokeStyle(lineWidth: isMax ? 4.0 : 4.6, lineCap: .round)
            )
            // Twin anodized aluminum earcups with soft dark acoustic cushion trim
            for side in [-1.0 as CGFloat, 1.0 as CGFloat] {
                let cupRect = CGRect(x: cx + side * 15.0 - 6.0, y: cy - 4.0, width: 12.0, height: 22.5)
                let cushionRect = cupRect.offsetBy(dx: -side * 1.8, dy: 1.0).insetBy(dx: 1.0, dy: 1.6)
                ctx.fill(Path(roundedRect: cushionRect, cornerRadius: 5.0), with: .color(Color(red: 0.22, green: 0.24, blue: 0.28)))

                let cup = Path(roundedRect: cupRect, cornerRadius: 5.8)
                ctx.fill(
                    cup,
                    with: .radialGradient(
                        Gradient(colors: [
                            IslandHeadsetPulseCardView.porcelainLight,
                            IslandHeadsetPulseCardView.porcelainMid,
                            IslandHeadsetPulseCardView.porcelainShade,
                        ]),
                        center: CGPoint(x: cupRect.midX - 2.0, y: cupRect.minY + 5.0),
                        startRadius: 1,
                        endRadius: 18
                    )
                )
                ctx.stroke(cup, with: .color(Color.white.opacity(0.42)), lineWidth: 0.65)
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
                let bodyW = size.width - 4.2
                let bodyH = size.height - 2.0
                let bodyRect = CGRect(x: 1.0, y: 1.0, width: bodyW, height: bodyH)
                let bodyPath = Path(roundedRect: bodyRect, cornerRadius: 3.6)

                ctx.fill(bodyPath, with: .color(Color.white.opacity(0.08)))
                ctx.stroke(bodyPath, with: .color(Color.white.opacity(0.46)), lineWidth: 1.05)

                // Positive battery terminal nub
                let nubRect = CGRect(x: bodyRect.maxX + 1.1, y: bodyRect.midY - 2.3, width: 2.0, height: 4.6)
                ctx.fill(Path(roundedRect: nubRect, cornerRadius: 1.0), with: .color(Color.white.opacity(0.46)))

                let fillColor: Color = if isCharging || clamped > 20 {
                    IslandHeadsetPulseCardView.emeraldCharge
                } else if clamped > 10 {
                    IslandHeadsetPulseCardView.amberMid
                } else {
                    IslandHeadsetPulseCardView.cinnabarLow
                }
                let insetRect = bodyRect.insetBy(dx: 1.9, dy: 1.9)
                let fillW = max(clamped > 0 ? 2.2 : 0, insetRect.width * CGFloat(clamped) / 100.0)
                if fillW > 0 {
                    let fillRect = CGRect(x: insetRect.minX, y: insetRect.minY, width: fillW, height: insetRect.height)
                    ctx.fill(
                        Path(roundedRect: fillRect, cornerRadius: 1.8),
                        with: .linearGradient(
                            Gradient(colors: [fillColor.opacity(1.0), fillColor.opacity(0.84)]),
                            startPoint: CGPoint(x: fillRect.midX, y: fillRect.minY),
                            endPoint: CGPoint(x: fillRect.midX, y: fillRect.maxY)
                        )
                    )
                }

                // Crisp white lightning bolt ⚡ with obsidian outline when charging
                if isCharging {
                    let mx = bodyRect.midX
                    let my = bodyRect.midY
                    var bolt = Path()
                    bolt.move(to: CGPoint(x: mx + 1.2, y: my - 5.8))
                    bolt.addLine(to: CGPoint(x: mx - 3.2, y: my + 0.5))
                    bolt.addLine(to: CGPoint(x: mx - 0.1, y: my + 0.5))
                    bolt.addLine(to: CGPoint(x: mx - 1.3, y: my + 5.8))
                    bolt.addLine(to: CGPoint(x: mx + 3.3, y: my - 0.6))
                    bolt.addLine(to: CGPoint(x: mx + 0.2, y: my - 0.6))
                    bolt.closeSubpath()
                    ctx.stroke(bolt, with: .color(Color.black.opacity(0.88)), style: StrokeStyle(lineWidth: 2.2, lineJoin: .round))
                    ctx.fill(bolt, with: .color(Color.white))
                }
            }
        }
    }
}
