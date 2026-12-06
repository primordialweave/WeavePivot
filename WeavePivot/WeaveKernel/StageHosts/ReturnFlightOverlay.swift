import AppKit
import SwiftUI
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveDesignSystem
import WeaveMediaUI

@MainActor
private final class UnconstrainedOverlayWindow: NSWindow {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}

/// SIG-02 Return Flight transient click-through overlay window (`WEAVE_ISLAND_SPEC §6.2`, `ADR-019`, `ADR-024`).
/// Flies a real thumbnail / jade content plaque along an accelerating luminous silk trail into the notch,
/// signaling `onNearArrival` (~50 ms pre-impact) for notch receptive dip and `onArrived` for Liquid Swallow bounce.
/// Strictly ignores mouse events, never renders across displays or under Reduce Motion, and closes within 400 ms.
@MainActor
final class ReturnFlightController {
    private var liveWindows: [NSWindow] = []
    private var scheduledTasks: [ObjectIdentifier: [Task<Void, Never>]] = [:]

    var activeWindowCount: Int { liveWindows.count }
    var activeScheduledTaskCount: Int { scheduledTasks.values.reduce(0) { $0 + $1.count } }

    func present(
        from sourcePoint: CGPoint,
        to targetPoint: CGPoint,
        screenFrame: CGRect,
        sourceScreenID: UInt32?,
        islandScreenID: UInt32?,
        reduceMotion: Bool,
        thumbnail: NSImage? = nil,
        kind: AssetKind = .file,
        accentColor: Color = JadePalette.jade,
        accentHighlight: Color = JadePalette.highlight,
        onNearArrival: (@MainActor () -> Void)? = nil,
        onArrived: (@MainActor () -> Void)? = nil
    ) {
        guard ReturnFlightSpec.shouldAnimate(
            sourceScreenID: sourceScreenID,
            islandScreenID: islandScreenID,
            reduceMotion: reduceMotion
        ) else {
            onArrived?()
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

        var didSignalArrival = false
        let finish: @MainActor () -> Void = { [weak self, weak window] in
            guard let self, let window, self.liveWindows.contains(where: { $0 === window }) else { return }
            if !didSignalArrival {
                didSignalArrival = true
                onArrived?()
            }
            self.closeWindow(window)
        }

        let host = NSHostingView(
            rootView: ReturnFlightView(
                path: path,
                thumbnail: thumbnail,
                kind: kind,
                accentColor: accentColor,
                accentHighlight: accentHighlight,
                reduceMotion: reduceMotion,
                onComplete: finish
            ).ignoresSafeArea()
        )
        host.sizingOptions = []
        host.safeAreaRegions = []
        window.contentView = host
        window.setFrame(screenFrame, display: false)
        window.orderFrontRegardless()
        liveWindows.append(window)

        let windowKey = ObjectIdentifier(window)
        var tasksForWindow: [Task<Void, Never>] = []

        if let onNearArrival {
            let leadDelayMs = max(60, Int((ReturnFlightSpec.duration - 0.055) * 1000))
            let nearTask = Task { @MainActor [weak self, weak window] in
                try? await Task.sleep(for: .milliseconds(leadDelayMs), tolerance: .milliseconds(4))
                guard !Task.isCancelled,
                      let self,
                      let window,
                      self.liveWindows.contains(where: { $0 === window }) else { return }
                onNearArrival()
            }
            tasksForWindow.append(nearTask)
        }

        // Hard safety deadline below the 400 ms ADR-019 ceiling.
        let deadlineTask = Task { @MainActor [weak self, weak window] in
            try? await Task.sleep(for: .seconds(0.36), tolerance: .milliseconds(5))
            guard !Task.isCancelled,
                  let self,
                  let window,
                  self.liveWindows.contains(where: { $0 === window }) else { return }
            if !didSignalArrival {
                didSignalArrival = true
                onArrived?()
            }
            self.closeWindow(window)
        }
        tasksForWindow.append(deadlineTask)
        scheduledTasks[windowKey] = tasksForWindow
    }

    func dismissAll() {
        let tasks = scheduledTasks.values.flatMap { $0 }
        scheduledTasks.removeAll()
        for task in tasks {
            task.cancel()
        }
        let windows = liveWindows
        liveWindows.removeAll()
        for window in windows {
            window.orderOut(nil)
            window.contentView = nil
        }
    }

    private func closeWindow(_ window: NSWindow) {
        let key = ObjectIdentifier(window)
        if let tasks = scheduledTasks.removeValue(forKey: key) {
            for task in tasks {
                task.cancel()
            }
        }
        guard liveWindows.contains(where: { $0 === window }) else { return }
        window.orderOut(nil)
        window.contentView = nil
        liveWindows.removeAll { $0 === window }
    }
}

private struct ReturnFlightView: View {
    let path: ReturnFlightSpec
    let thumbnail: NSImage?
    let kind: AssetKind
    let accentColor: Color
    let accentHighlight: Color
    let reduceMotion: Bool
    let onComplete: @MainActor () -> Void
    @State private var progress: CGFloat = 0

    var body: some View {
        ReturnFlightFrame(
            path: path,
            progress: progress,
            thumbnail: thumbnail,
            kind: kind,
            accentColor: accentColor,
            accentHighlight: accentHighlight
        )
        .onAppear {
            if reduceMotion {
                progress = 1
                onComplete()
            } else {
                let curve = Animation.timingCurve(0.32, 0.0, 0.16, 1.0, duration: ReturnFlightSpec.duration)
                withAnimation(curve, completionCriteria: .logicallyComplete) {
                    progress = 1
                } completion: {
                    onComplete()
                }
            }
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

private struct ReturnFlightFrame: View, Animatable {
    let path: ReturnFlightSpec
    var progress: CGFloat
    let thumbnail: NSImage?
    let kind: AssetKind
    let accentColor: Color
    let accentHighlight: Color

    nonisolated var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    private var kindIcon: JadeIconName {
        switch kind {
        case .text: .text
        case .image: .image
        case .file: .document
        case .link: .link
        }
    }

    var body: some View {
        let center = path.point(at: progress)
        let side = ReturnFlightSpec.maxThumbnailSide * path.thumbnailScale(at: progress)
        let corner = side * 0.26
        // Slight speed-aligned fade in final 12% so the plaque dissolves seamlessly inside the notch mouth.
        let plaqueOpacity = progress > 0.88 ? Double((1.0 - progress) / 0.12) : 1.0

        ZStack(alignment: .topLeading) {
            Canvas(rendersAsynchronously: false) { context, _ in
                let tailStart = max(0, progress - 0.42)
                let segments = 16
                for step in 0..<segments {
                    let t0 = tailStart + (progress - tailStart) * CGFloat(step) / CGFloat(segments)
                    let t1 = tailStart + (progress - tailStart) * CGFloat(step + 1) / CGFloat(segments)
                    let fraction = Double(step + 1) / Double(segments)
                    var seg = Path()
                    seg.move(to: path.point(at: t0))
                    seg.addLine(to: path.point(at: t1))
                    let alpha = fraction * fraction * Double(1.0 - 0.35 * progress) * 0.92
                    let lineWidth = max(0.6, ReturnFlightSpec.strokeWidth * CGFloat(0.45 + 0.95 * fraction))
                    context.stroke(
                        seg,
                        with: .color(accentHighlight.opacity(alpha)),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round)
                    )
                }
            }

            Group {
                if let thumbnail {
                    Image(nsImage: thumbnail)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFill()
                } else {
                    ZStack {
                        LinearGradient(
                            colors: [accentHighlight.opacity(0.95), accentColor],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        JadeIcon(name: kindIcon, size: max(9, side * 0.46), style: .engraved, monochromeColor: .white)
                    }
                }
            }
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .strokeBorder(accentHighlight.opacity(0.85), lineWidth: 1.0)
            )
            .shadow(color: accentColor.opacity(0.45), radius: 6, y: 2)
            .opacity(plaqueOpacity)
            .position(center)
        }
    }
}
