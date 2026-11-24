import AppKit
import FusionDomain
import SwiftUI

/// SIG-02. A short-lived, click-through window that draws one flight and goes away.
@MainActor
enum FlightOverlay {
    private(set) static var live: [OverlayWindow] = []
    /// Milliseconds each closed overlay stayed on screen. Read by the automated checks.
    private(set) static var lifetimes: [Double] = []

    /// `start` and `end` are AppKit screen points on the display with `screenFrame`.
    static func present(start: CGPoint, end: CGPoint, screenFrame: CGRect, below level: NSWindow.Level) {
        func local(_ point: CGPoint) -> CGPoint {
            CGPoint(x: point.x - screenFrame.minX, y: screenFrame.maxY - point.y)
        }
        let path = FlightPath(start: local(start), end: local(end))
        let window = OverlayWindow(contentRect: screenFrame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.level = NSWindow.Level(rawValue: level.rawValue - 1)
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        let born = uptime()
        let close: @MainActor () -> Void = { [weak window] in
            guard let window, live.contains(where: { $0 === window }) else { return }
            window.orderOut(nil)
            window.contentView = nil
            live.removeAll { $0 === window }
            lifetimes.append((uptime() - born) * 1000)
        }
        let host = NSHostingView(rootView: FlightView(path: path, finished: close).ignoresSafeArea())
        host.sizingOptions = []
        host.safeAreaRegions = []
        window.contentView = host
        window.setFrame(screenFrame, display: false)
        window.orderFrontRegardless()
        live.append(window)
        // The animation normally closes the window. This is the deadline if it never reports back.
        Task {
            try? await Task.sleep(for: .seconds(FlightPath.overlayLifetime), tolerance: .milliseconds(5))
            close()
        }
    }
}

struct FlightView: View {
    let path: FlightPath
    let finished: @MainActor () -> Void
    @State private var progress: CGFloat = 0

    var body: some View {
        FlightFrame(path: path, progress: progress)
            .onAppear {
                withAnimation(.easeInOut(duration: FlightPath.duration), completionCriteria: .logicallyComplete) {
                    progress = 1
                } completion: {
                    finished()
                }
            }
            .accessibilityHidden(true)
            .allowsHitTesting(false)
    }
}

struct FlightFrame: View, Animatable {
    let path: FlightPath
    var progress: CGFloat

    nonisolated var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        Canvas { context, _ in
            let tailStart = max(0, progress - 0.45)
            var tail = Path()
            tail.move(to: path.point(at: tailStart))
            for step in 1...18 {
                tail.addLine(to: path.point(at: tailStart + (progress - tailStart) * CGFloat(step) / 18))
            }
            context.stroke(tail, with: .color(Palette.jade.opacity(0.9 - 0.4 * progress)),
                           style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            let center = path.point(at: progress)
            let side = FlightPath.thumbnailSide * path.thumbnailScale(at: progress)
            let rect = CGRect(x: center.x - side / 2, y: center.y - side / 2, width: side, height: side)
            let tile = Path(roundedRect: rect, cornerRadius: side * 0.22)
            context.fill(tile, with: .linearGradient(
                Gradient(colors: [Palette.jade, Color(red: 0.18, green: 0.49, blue: 0.42)]),
                startPoint: rect.origin, endPoint: CGPoint(x: rect.maxX, y: rect.maxY)))
            context.stroke(tile, with: .color(.white.opacity(0.55)), lineWidth: 0.75)
        }
    }
}
