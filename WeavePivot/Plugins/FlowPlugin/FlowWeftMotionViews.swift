import SwiftUI
import WeaveDesignSystem
import WeavePluginKit

/// Pure weft connector progress & failure micro-shake physics for the Flow Studio pipeline (`MOTION_STANDARD §8.4`).
public enum FlowWeftMotion {
    public enum ConnectorStatus: Equatable, Sendable {
        case pending
        case running
        case succeeded
        case failed
        case skipped
    }

    /// Maps an optional step run record (and whether the step itself is enabled) into the connector's visual state.
    public static func connectorStatus(
        stepEnabled: Bool,
        stepRunState: TaskState?
    ) -> ConnectorStatus {
        guard stepEnabled else { return .skipped }
        guard let state = stepRunState else { return .pending }
        switch state {
        case .queued:
            return .pending
        case .running:
            return .running
        case .succeeded:
            return .succeeded
        case .failed:
            return .failed
        case .cancelled:
            return .skipped
        }
    }

    /// Target weft growth progress (`0.0` recessed track, `1.0` fully woven celadon filament).
    public static func targetFillProgress(for status: ConnectorStatus) -> CGFloat {
        switch status {
        case .succeeded:
            1.0
        case .running:
            0.38
        case .pending, .failed, .skipped:
            0.0
        }
    }

    /// Evaluates the damped 2-cycle horizontal failure shake displacement (`±2.5 pt` tapering to `0`)
    /// for a monotonic `shakeProgress` token where each failure increments the token by `1.0`.
    /// Returns `0` at integer boundaries (`0, 1, 2, ...`) and whenever `reduceMotion` is enabled.
    public static func failureShakeOffsetX(
        token: CGFloat,
        reduceMotion: Bool,
        amplitude: CGFloat = 2.5,
        cycles: CGFloat = 2.0
    ) -> CGFloat {
        guard !reduceMotion else { return 0 }
        let phase = token - floor(token)
        guard phase > 0.0001 && phase < 0.9999 else { return 0 }
        let damping = 1.0 - phase
        return sin(2.0 * .pi * cycles * phase) * damping * amplitude
    }
}

/// Nonisolated `GeometryEffect` (`SE-0470` compliant under Swift 6 `@MainActor` default isolation) that applies
/// a single-shot `180 ms` damped horizontal micro-shake (`2 cycles × ±2.5 pt`) on step failure without timers.
struct FlowStepFailureShakeEffect: GeometryEffect {
    var shakeToken: CGFloat
    var reduceMotion: Bool

    nonisolated var animatableData: CGFloat {
        get { shakeToken }
        set { shakeToken = newValue }
    }

    nonisolated func effectValue(size _: CGSize) -> ProjectionTransform {
        let dx = FlowWeftMotion.failureShakeOffsetX(token: shakeToken, reduceMotion: reduceMotion)
        return ProjectionTransform(CGAffineTransform(translationX: dx, y: 0))
    }
}

/// Nonisolated vertical weft line shape whose `trim(from: 0, to: fillProgress)` grows top-to-bottom along
/// the Flow step connector (`SE-0470` compliant).
struct FlowWeftVerticalFilament: Shape {
    nonisolated func path(in rect: CGRect) -> Path {
        var path = Path()
        let x = rect.midX
        path.move(to: CGPoint(x: x, y: rect.minY))
        path.addLine(to: CGPoint(x: x, y: rect.maxY))
        return path
    }
}

/// Animatable celadon weft connector uniting two Flow step cards with a recessed track, top-to-bottom growing
/// silk filament on `.succeeded`, dashed line on `.skipped`, center `+` insert medallion, and fading output readout.
struct FlowWeftConnectorView: View {
    let status: FlowWeftMotion.ConnectorStatus
    let outputSummary: String?
    let insertTooltip: String
    let reduceMotion: Bool
    let onInsert: () -> Void

    private var fillProgress: CGFloat {
        FlowWeftMotion.targetFillProgress(for: status)
    }

    private var isSucceeded: Bool {
        status == .succeeded
    }

    private var isSkipped: Bool {
        status == .skipped
    }

    private var isFailed: Bool {
        status == .failed
    }

    var body: some View {
        HStack(spacing: 8) {
            ZStack {
                if isSkipped {
                    FlowWeftVerticalFilament()
                        .stroke(
                            JadePalette.gemMid.opacity(0.42),
                            style: StrokeStyle(lineWidth: 1.8, lineCap: .round, dash: [3.2, 3.0])
                        )
                        .frame(width: 4, height: 38)
                } else {
                    // Recessed base track (0.28 opacity)
                    FlowWeftVerticalFilament()
                        .stroke(
                            (isFailed ? JadePalette.error : JadePalette.gemMid).opacity(isFailed ? 0.42 : 0.28),
                            style: StrokeStyle(lineWidth: 1.8, lineCap: .round)
                        )
                        .frame(width: 4, height: 38)

                    // Growing celadon weft filament (`trim` animates top -> bottom over 240 ms spatial spring)
                    FlowWeftVerticalFilament()
                        .trim(from: 0, to: fillProgress)
                        .stroke(
                            JadePalette.gemMid.opacity(isSucceeded ? 0.92 : 0.68),
                            style: StrokeStyle(lineWidth: 2.0, lineCap: .round)
                        )
                        .frame(width: 4, height: 38)
                        .animation(
                            JadeMotion.resolve(JadeMotion.spatial, reduceMotion: reduceMotion),
                            value: fillProgress
                        )
                }

                Button(action: onInsert) {
                    JadeIcon(
                        name: .plus,
                        size: 11,
                        style: .engraved,
                        monochromeColor: isSucceeded ? JadePalette.gemMid : JadePalette.deep
                    )
                    .frame(width: 18, height: 18)
                    .jadeSurface(.card, radius: 9)
                    .overlay {
                        Circle()
                            .strokeBorder(
                                isSucceeded
                                    ? JadePalette.gemMid.opacity(0.72)
                                    : (isFailed ? JadePalette.error.opacity(0.55) : Color.clear),
                                lineWidth: isSucceeded || isFailed ? 1.1 : 0
                            )
                    }
                    .animation(
                        JadeMotion.resolve(JadeMotion.micro, reduceMotion: reduceMotion),
                        value: status
                    )
                }
                .buttonStyle(JadePressableStyle(scale: 0.94))
                .jadeTooltip(insertTooltip)
            }
            .frame(width: 20, height: 38)

            if let outputSummary, !outputSummary.isEmpty {
                Text(outputSummary)
                    .font(JadeTypography.micro.monospacedDigit())
                    .foregroundStyle(isSucceeded ? JadePalette.ink.opacity(0.78) : JadePalette.muted)
                    .transition(.opacity)
                    .animation(
                        JadeMotion.resolve(JadeMotion.micro, reduceMotion: reduceMotion),
                        value: outputSummary
                    )
            }
        }
        .frame(height: 38)
    }
}
