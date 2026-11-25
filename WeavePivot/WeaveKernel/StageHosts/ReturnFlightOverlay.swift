import AppKit
import SwiftUI

@MainActor
private final class UnconstrainedOverlayWindow: NSWindow {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}

/// SIG-02 Return Flight transient click-through overlay window (WEAVE_ISLAND_SPEC section 6.2, ADR-019).
/// Auto-closes within 400 ms (`ReturnFlightSpec.maxAllowedDuration`), strictly ignores mouse events,
/// and never renders across distinct displays or when Reduce Motion is enabled.
@MainActor
final class ReturnFlightController {
    private var liveWindows: [NSWindow] = []

    func present(
        from sourcePoint: CGPoint,
        to targetPoint: CGPoint,
        screenFrame: CGRect,
        sourceScreenID: UInt32?,
        islandScreenID: UInt32?,
        reduceMotion: Bool
    ) {
        guard ReturnFlightSpec.shouldAnimate(
            sourceScreenID: sourceScreenID,
            islandScreenID: islandScreenID,
            reduceMotion: reduceMotion
        ) else {
            return
        }

        let start = CGPoint(x: sourcePoint.x - screenFrame.minX, y: screenFrame.maxY - sourcePoint.y)
        let end = CGPoint(x: targetPoint.x - screenFrame.minX, y: screenFrame.maxY - targetPoint.y)
        let path = ReturnFlightSpec(start: start, end: end)

        let window = UnconstrainedOverlayWindow(
            contentRect: screenFrame,
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 2)
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]

        let close: @MainActor () -> Void = { [weak self, weak window] in
            guard let self, let window else { return }
            self.closeWindow(window)
        }

        let host = NSHostingView(rootView: ReturnFlightView(path: path, onComplete: close).ignoresSafeArea())
        host.sizingOptions = []
        host.safeAreaRegions = []
        window.contentView = host
        window.setFrame(screenFrame, display: false)
        window.orderFrontRegardless()
        liveWindows.append(window)

        // Hard safety deadline below the 400 ms ADR-019 ceiling.
        Task { @MainActor [weak self, weak window] in
            try? await Task.sleep(for: .seconds(0.36), tolerance: .milliseconds(5))
            guard let self, let window else { return }
            self.closeWindow(window)
        }
    }

    func dismissAll() {
        let windows = liveWindows
        liveWindows.removeAll()
        for window in windows {
            window.orderOut(nil)
            window.contentView = nil
        }
    }

    private func closeWindow(_ window: NSWindow) {
        guard liveWindows.contains(where: { $0 === window }) else { return }
        window.orderOut(nil)
        window.contentView = nil
        liveWindows.removeAll { $0 === window }
    }
}

private struct ReturnFlightView: View {
    let path: ReturnFlightSpec
    let onComplete: @MainActor () -> Void
    @State private var progress: CGFloat = 0

    var body: some View {
        ReturnFlightFrame(path: path, progress: progress)
            .onAppear {
                withAnimation(.easeInOut(duration: ReturnFlightSpec.duration), completionCriteria: .logicallyComplete) {
                    progress = 1
                } completion: {
                    onComplete()
                }
            }
            .accessibilityHidden(true)
            .allowsHitTesting(false)
    }
}

private struct ReturnFlightFrame: View, Animatable {
    let path: ReturnFlightSpec
    var progress: CGFloat

    nonisolated var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        Canvas { context, _ in
            let tailStart = max(0, progress - 0.45)
            var trail = Path()
            trail.move(to: path.point(at: tailStart))
            for step in 1...18 {
                let sampleT = tailStart + (progress - tailStart) * CGFloat(step) / 18
                trail.addLine(to: path.point(at: sampleT))
            }
            context.stroke(
                trail,
                with: .color(WeaveColorToken.jadePrimary.color.opacity(Double(0.92 - 0.42 * progress))),
                style: StrokeStyle(lineWidth: ReturnFlightSpec.strokeWidth, lineCap: .round, lineJoin: .round)
            )

            let center = path.point(at: progress)
            let side = ReturnFlightSpec.maxThumbnailSide * path.thumbnailScale(at: progress)
            let tileRect = CGRect(x: center.x - side / 2, y: center.y - side / 2, width: side, height: side)
            let tilePath = Path(roundedRect: tileRect, cornerRadius: side * 0.24)
            context.fill(
                tilePath,
                with: .linearGradient(
                    Gradient(colors: [WeaveColorToken.jadePrimary.color, WeaveColorToken.jadeDeep.color]),
                    startPoint: tileRect.origin,
                    endPoint: CGPoint(x: tileRect.maxX, y: tileRect.maxY)
                )
            )
            context.stroke(tilePath, with: .color(.white.opacity(0.6)), lineWidth: 0.75)
        }
    }
}
