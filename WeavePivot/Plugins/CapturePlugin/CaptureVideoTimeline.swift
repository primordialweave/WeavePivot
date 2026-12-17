import SwiftUI
import WeaveDesignSystem

/// A scrubber with independently keyboard- and pointer-adjustable trim boundaries.
struct CaptureVideoTimeline: View {
    private enum Control: Hashable {
        case start, playhead, end
    }

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.jadeAccentMaterial) private var accent
    @Namespace private var timelineSpace
    @FocusState private var focused: Control?

    let playback: CaptureVideoPlayback
    @Binding var range: CaptureRecordingTrimRange
    let localize: (String) -> String

    private let gutter: CGFloat = 11

    var body: some View {
        VStack(spacing: 2) {
            GeometryReader { geometry in
                let width = max(1, geometry.size.width - 2 * gutter)
                let start = gutter + range.startFraction * width
                let end = gutter + range.endFraction * width
                let playhead = gutter + fraction(for: .playhead) * width
                let centerY = geometry.size.height / 2
                let jade = accent.resolvedSpec(for: colorScheme)

                ZStack {
                    Capsule()
                        .fill(JadePalette.ink.opacity(0.14))
                        .frame(width: width, height: 8)
                        .position(x: gutter + width / 2, y: centerY)
                        .allowsHitTesting(false)

                    Capsule()
                        .fill(jade.body)
                        .frame(width: max(1, end - start), height: 8)
                        .position(x: (start + end) / 2, y: centerY)
                        .allowsHitTesting(false)

                    Rectangle()
                        .fill(.clear)
                        .contentShape(Rectangle())
                        .overlay(alignment: .leading) {
                            Capsule()
                                .fill(JadePalette.ink)
                                .frame(width: 2, height: 19)
                                .offset(x: playhead - 1)
                                .allowsHitTesting(false)
                        }
                        .jadeFocusRing(focused == .playhead, in: RoundedRectangle(cornerRadius: 5), outset: 1)
                        .modifier(timelineInput(for: .playhead, width: width))

                    handle(.start, at: start, height: centerY, width: width)
                    handle(.end, at: end, height: centerY, width: width)
                }
                .coordinateSpace(name: timelineSpace)
            }
            .frame(height: 27)

            HStack {
                Text(timeLabel(for: .start))
                Spacer(minLength: 2)
                Text(timeLabel(for: .playhead))
                    .foregroundStyle(JadePalette.ink)
                Spacer(minLength: 2)
                Text(timeLabel(for: .end))
            }
            .font(JadeTypography.micro.monospacedDigit())
            .foregroundStyle(JadePalette.secondaryInk)
            .accessibilityHidden(true)
        }
    }

    private func handle(_ control: Control, at x: CGFloat, height: CGFloat, width: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 4)
            .fill(JadePalette.ink)
            .frame(width: 7, height: 21)
            .frame(width: 20, height: 26)
            .contentShape(Rectangle())
            .jadeFocusRing(focused == control, in: RoundedRectangle(cornerRadius: 5), outset: 1)
            .pointerStyle(.columnResize)
            .modifier(timelineInput(for: control, width: width))
            .position(x: x, y: height)
    }

    private func timelineInput(for control: Control, width: CGFloat) -> TimelineInput {
        TimelineInput(
            focused: $focused,
            control: control,
            label: localize(labelKey(for: control)),
            value: timeLabel(for: control),
            onDrag: { x in set(control, to: (x - gutter) / width) },
            onStep: { steps in
                let frameStep = min(0.05, 0.1 / playback.duration)
                set(control, to: fraction(for: control) + steps * frameStep)
            },
            coordinateSpace: timelineSpace
        )
    }

    private func set(_ control: Control, to value: Double) {
        let fraction = min(1, max(0, value))
        switch control {
        case .start:
            let start = min(fraction, range.endFraction - CaptureRecordingTrimRange.minimumSpan)
            range = CaptureRecordingTrimRange(startFraction: start, endFraction: range.endFraction)
        case .end:
            let end = max(fraction, range.startFraction + CaptureRecordingTrimRange.minimumSpan)
            range = CaptureRecordingTrimRange(startFraction: range.startFraction, endFraction: end)
        case .playhead:
            playback.scrub(to: fraction * playback.duration)
            return
        }
        playback.scrub(to: self.fraction(for: control) * playback.duration)
    }

    private func fraction(for control: Control) -> Double {
        switch control {
        case .start: range.startFraction
        case .end: range.endFraction
        case .playhead: playback.position / playback.duration
        }
    }

    private func labelKey(for control: Control) -> String {
        switch control {
        case .start: "capture.record.trimStart"
        case .end: "capture.record.trimEnd"
        case .playhead: "capture.video.playhead"
        }
    }

    private func timeLabel(for control: Control) -> String {
        let ticks = Int((fraction(for: control) * playback.duration * 10).rounded())
        return String(format: "%d:%02d.%d", ticks / 600, (ticks / 10) % 60, ticks % 10)
    }

    private struct TimelineInput: ViewModifier {
        let focused: FocusState<Control?>.Binding
        let control: Control
        let label: String
        let value: String
        let onDrag: (CGFloat) -> Void
        let onStep: (Double) -> Void
        let coordinateSpace: Namespace.ID

        func body(content: Content) -> some View {
            content
                .focusable()
                .focused(focused, equals: control)
                .focusEffectDisabled()
                .gesture(
                    DragGesture(minimumDistance: 0, coordinateSpace: .named(coordinateSpace))
                        .onChanged { event in
                            focused.wrappedValue = control
                            onDrag(event.location.x)
                        }
                )
                .onKeyPress(.leftArrow) {
                    onStep(-1)
                    return .handled
                }
                .onKeyPress(.rightArrow) {
                    onStep(1)
                    return .handled
                }
                .accessibilityElement()
                .accessibilityLabel(label)
                .accessibilityValue(value)
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .decrement: onStep(-1)
                    case .increment: onStep(1)
                    @unknown default: break
                    }
                }
        }
    }
}
