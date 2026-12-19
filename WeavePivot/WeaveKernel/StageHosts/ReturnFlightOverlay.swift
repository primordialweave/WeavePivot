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

/// SIG-02 Return Flight & Five-Beat Nine-Toothed Rake transient click-through overlay window
/// (`WEAVE_ISLAND_SPEC §6.2 & §10.4.1`, `ADR-019`, `ADR-024`, `ADR-029`).
/// - In `.classic` mode: flies a thumbnail/jade plaque along `ReturnFlightSpec` (`<= 400 ms`).
/// - In `.wukong` / `.goldenZen` companion modes (`useWukongRake == true`): shoots Wukong's crimson-gold
///   Ruyi Staff out from the Island rim, sprouts Zhu Bajie's sculpted 3D **Nine-Toothed Rake (`九齿钉耙`)**,
///   clamps with a `70 ms` hit-stop & 9 golden sparks, plucks taut with bronze-rod harmonics, and hauls
///   the captured asset back into the volume-conserving Liquid Swallow (`1.15 s`).
/// Strictly ignores mouse events and never renders across displays or under Reduce Motion.
@MainActor
final class ReturnFlightController {
    private var liveWindows: [NSWindow] = []
    private var scheduledTasks: [ObjectIdentifier: [Task<Void, Never>]] = [:]
    private var globalInterruptMonitor: Any?
    private var localInterruptMonitor: Any?

    var activeWindowCount: Int { liveWindows.count }
    var activeScheduledTaskCount: Int { scheduledTasks.values.reduce(0) { $0 + $1.count } }

    isolated deinit {
        dismissAll()
    }

    func present(
        from sourcePoint: CGPoint,
        to targetPoint: CGPoint,
        screenFrame: CGRect,
        sourceScreenID: UInt32?,
        islandScreenID: UInt32?,
        reduceMotion: Bool,
        useWukongRake: Bool = false,
        useCaptureArrivalCurve: Bool = false,
        thumbnail: NSImage? = nil,
        aspectRatio: CGFloat? = nil,
        kind: AssetKind = .file,
        accentColor: Color = Color(red: 223.0 / 255.0, green: 184.0 / 255.0, blue: 108.0 / 255.0),
        accentHighlight: Color = Color(red: 246.0 / 255.0, green: 223.0 / 255.0, blue: 170.0 / 255.0),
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
        let resolvedPath = useCaptureArrivalCurve
            ? ReturnFlightSpec.captureArrival(start: start, end: end)
            : ReturnFlightSpec(start: start, end: end)
        let resolvedAspect: CGFloat? = aspectRatio ?? thumbnail.flatMap { img in
            img.size.height > 0.5 ? (img.size.width / img.size.height) : nil
        }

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

        let totalDuration = useWukongRake ? WukongRakeFlightSpec.duration : resolvedPath.flightDuration
        let leadSeconds = useWukongRake ? WukongRakeFlightSpec.receptiveLeadSeconds : 0.055
        let safetyDeadline = useWukongRake ? (WukongRakeFlightSpec.duration + 0.14) : (resolvedPath.flightDuration + 0.06)

        let host: NSHostingView<AnyView>
        if useWukongRake {
            let rakeSpec = WukongRakeFlightSpec(islandAnchor: end, assetOrigin: start)
            host = NSHostingView(
                rootView: AnyView(
                    WukongRakeFlightView(
                        spec: rakeSpec,
                        thumbnail: thumbnail,
                        kind: kind,
                        accentColor: accentColor,
                        accentHighlight: accentHighlight,
                        reduceMotion: reduceMotion,
                        onComplete: finish
                    ).ignoresSafeArea()
                )
            )
        } else {
            host = NSHostingView(
                rootView: AnyView(
                    ReturnFlightView(
                        path: resolvedPath,
                        thumbnail: thumbnail,
                        aspectRatio: useCaptureArrivalCurve ? resolvedAspect : nil,
                        kind: kind,
                        accentColor: accentColor,
                        accentHighlight: accentHighlight,
                        reduceMotion: reduceMotion,
                        onComplete: finish
                    ).ignoresSafeArea()
                )
            )
        }
        host.sizingOptions = []
        host.safeAreaRegions = []
        window.contentView = host
        window.setFrame(screenFrame, display: false)
        window.orderFrontRegardless()
        liveWindows.append(window)
        installInterruptMonitorsIfNeeded()

        let windowKey = ObjectIdentifier(window)
        var tasksForWindow: [Task<Void, Never>] = []

        if let onNearArrival {
            let leadDelayMs = max(60, Int((totalDuration - leadSeconds) * 1000))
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

        let deadlineTask = Task { @MainActor [weak self, weak window] in
            try? await Task.sleep(for: .seconds(safetyDeadline), tolerance: .milliseconds(6))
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
        removeInterruptMonitors()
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
        if liveWindows.isEmpty {
            removeInterruptMonitors()
        }
    }

    private func installInterruptMonitorsIfNeeded() {
        guard globalInterruptMonitor == nil, localInterruptMonitor == nil else { return }
        // Non-blocking mid-flight cancel (`MOTION_STANDARD §8.2`): pressing Escape or clicking
        // mid-flight cleanly dismisses any active transient flight overlay without swallowing the user's event.
        localInterruptMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .keyDown]) { [weak self] event in
            if event.type == .leftMouseDown || event.keyCode == 53 {
                MainActor.assumeIsolated {
                    self?.dismissAll()
                }
            }
            return event
        }
        globalInterruptMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown]) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.dismissAll()
            }
        }
    }

    private func removeInterruptMonitors() {
        if let localInterruptMonitor {
            NSEvent.removeMonitor(localInterruptMonitor)
            self.localInterruptMonitor = nil
        }
        if let globalInterruptMonitor {
            NSEvent.removeMonitor(globalInterruptMonitor)
            self.globalInterruptMonitor = nil
        }
    }
}

// MARK: - Five-Beat Nine-Toothed Rake Collect Animation (`ADR-029`, `WEAVE_ISLAND_SPEC §10.4.1`)

private struct WukongRakeFlightView: View {
    let spec: WukongRakeFlightSpec
    let thumbnail: NSImage?
    let kind: AssetKind
    let accentColor: Color
    let accentHighlight: Color
    let reduceMotion: Bool
    let onComplete: @MainActor () -> Void
    @State private var progress: CGFloat = 0

    var body: some View {
        WukongRakeFlightFrame(
            spec: spec,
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
                let linearTimeline = Animation.linear(duration: WukongRakeFlightSpec.duration)
                withAnimation(linearTimeline, completionCriteria: .logicallyComplete) {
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

private struct WukongRakeFlightFrame: View, Animatable {
    let spec: WukongRakeFlightSpec
    var progress: CGFloat
    let thumbnail: NSImage?
    let kind: AssetKind
    let accentColor: Color
    let accentHighlight: Color

    nonisolated var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    private static let shaftObsidian = Color(red: 19.0 / 255.0, green: 19.0 / 255.0, blue: 23.0 / 255.0)
    private static let imperialGold = Color(red: 223.0 / 255.0, green: 184.0 / 255.0, blue: 108.0 / 255.0)
    private static let brightGold = Color(red: 246.0 / 255.0, green: 223.0 / 255.0, blue: 170.0 / 255.0)
    private static let deepBronze = Color(red: 158.0 / 255.0, green: 123.0 / 255.0, blue: 59.0 / 255.0)
    private static let cinnabarSeal = Color(red: 224.0 / 255.0, green: 86.0 / 255.0, blue: 59.0 / 255.0)

    private var kindIcon: JadeIconName {
        switch kind {
        case .text: .text
        case .image: .image
        case .file: .document
        case .link: .link
        }
    }

    var body: some View {
        let sample = spec.sample(at: progress)
        let cardSide = max(14, 56 * sample.assetScale)
        let cardCorner = cardSide * 0.24

        ZStack(alignment: .topLeading) {
            // 1. Captured asset card seated behind the 9 golden tines so tines visibly hook over its surface
            Group {
                if let thumbnail {
                    Image(nsImage: thumbnail)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFill()
                } else {
                    ZStack {
                        LinearGradient(
                            colors: [Self.shaftObsidian, Color(red: 11.0 / 255.0, green: 11.0 / 255.0, blue: 14.0 / 255.0)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        JadeIcon(name: kindIcon, size: max(10, cardSide * 0.45), style: .engraved, monochromeColor: Self.brightGold)
                    }
                }
            }
            .frame(width: cardSide, height: cardSide)
            .clipShape(RoundedRectangle(cornerRadius: cardCorner, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cardCorner, style: .continuous)
                    .strokeBorder(Self.brightGold.opacity(0.84), lineWidth: 1.1)
            )
            .shadow(color: Color.black.opacity(0.45), radius: 10, y: 5)
            .rotationEffect(.radians(Double(sample.assetTiltRadians)))
            .opacity(sample.assetOpacity)
            .position(sample.assetPoint)

            // 2. Sculpted 3D Black-Gold Curved Whip-to-Nine-Toothed-Rake 2.0 + 9 Gold Clamp Sparks + Wind Streaks
            Canvas(rendersAsynchronously: false) { ctx, _ in
                drawWukongNineToothedRake(in: &ctx, sample: sample)
            }
        }
    }

    private func drawWukongNineToothedRake(in ctx: inout GraphicsContext, sample: WukongRakeFlightSpec.Sample) {
        let anchor = sample.anchorPoint
        let head = sample.rakeHeadPoint
        let dx = head.x - anchor.x
        let dy = head.y - anchor.y
        let span = hypot(dx, dy)
        guard span > 2 else { return }

        let dirX = dx / span
        let dirY = dy / span
        let normX = -dirY
        let normY = dirX
        // Curved Golden Whip flex during Beat 1-2 (`金鞭化耙 2.0`), snapping taut during Beat 4-5 haul
        let whipEnvelope: CGFloat = progress < 0.48
            ? sin((progress / 0.48) * .pi) * min(28.0, span * 0.11) * (dx >= 0 ? 1.0 : -1.0)
            : 0
        let totalBow = sample.shaftNormalBow + whipEnvelope
        let control = CGPoint(
            x: (anchor.x + head.x) * 0.5 + normX * totalBow,
            y: (anchor.y + head.y) * 0.5 + normY * totalBow
        )

        // A. 9 Champagne-Gold Wind Streaks during Beat 5 Heavy Haul
        if sample.windStreakIntensity > 0.02 {
            let intensity = Double(sample.windStreakIntensity)
            for idx in 0..<9 {
                let lateral = (CGFloat(idx) - 4.0) * 6.5
                let streakLen: CGFloat = 26 + CGFloat(idx % 3) * 14
                let p0 = CGPoint(
                    x: head.x + normX * lateral + dirX * 8,
                    y: head.y + normY * lateral + dirY * 8
                )
                let p1 = CGPoint(
                    x: p0.x + dirX * streakLen,
                    y: p0.y + dirY * streakLen
                )
                var streak = Path()
                streak.move(to: p0)
                streak.addLine(to: p1)
                let col = (idx % 2 == 0) ? Self.brightGold : Self.imperialGold
                ctx.stroke(
                    streak,
                    with: .linearGradient(
                        Gradient(colors: [col.opacity(0.64 * intensity), .clear]),
                        startPoint: p0,
                        endPoint: p1
                    ),
                    style: StrokeStyle(lineWidth: 1.35, lineCap: .round)
                )
            }
        }

        // B. 3D Tapered Obsidian-Gold Flexible Whip-to-Ruyi Shaft (`玄曜乌金软鞭棒身 + 香槟金脊高光`)
        var shaft = Path()
        shaft.move(to: anchor)
        shaft.addQuadCurve(to: head, control: control)

        ctx.stroke(
            shaft,
            with: .color(Color.black.opacity(0.42)),
            style: StrokeStyle(lineWidth: 7.8, lineCap: .round)
        )
        ctx.stroke(
            shaft,
            with: .linearGradient(
                Gradient(colors: [Self.brightGold, Self.shaftObsidian, Self.imperialGold, Self.shaftObsidian, Self.cinnabarSeal, Self.brightGold]),
                startPoint: anchor,
                endPoint: head
            ),
            style: StrokeStyle(lineWidth: 5.2, lineCap: .round)
        )
        ctx.stroke(
            shaft,
            with: .color(Self.brightGold.opacity(0.82)),
            style: StrokeStyle(lineWidth: 1.45, lineCap: .round)
        )

        // Tangent angle at the rake head end of the quadratic Bezier (`head - control`)
        let endTanX = head.x - control.x
        let endTanY = head.y - control.y
        let headAngle = hypot(endTanX, endTanY) > 0.5 ? atan2(endTanY, endTanX) : sample.shaftAngleRadians

        // C. Sculpted 3D Nine-Toothed Rake Head (`双层莲花箍 + 弓形龙脊横梁 + 双耳金环 + 九枚倒钩金齿`)
        ctx.drawLayer { layer in
            layer.translateBy(x: head.x, y: head.y)
            layer.rotate(by: .radians(Double(headAngle)))

            // 1. Double-lotus golden neck socket (`双层仰覆莲花箍`)
            for ringIdx in 0..<2 {
                let rx = -9.0 + CGFloat(ringIdx) * 4.2
                let collar = CGRect(x: rx, y: -5.2 - CGFloat(ringIdx) * 0.6, width: 3.6, height: 10.4 + CGFloat(ringIdx) * 1.2)
                layer.fill(
                    Path(roundedRect: collar, cornerRadius: 1.8),
                    with: .linearGradient(
                        Gradient(colors: [Self.brightGold, Self.imperialGold, Self.deepBronze]),
                        startPoint: CGPoint(x: collar.minX, y: collar.minY),
                        endPoint: CGPoint(x: collar.maxX, y: collar.maxY)
                    )
                )
            }

            // Sprout width factor for the dragon-spine crossbeam
            let centerSprout = sample.tineExtensions.count > 4 ? sample.tineExtensions[4] : 1.0
            let beamScale = min(1.06, max(0.18, centerSprout))
            let halfBeam: CGFloat = 29.0 * beamScale

            // 2. Bowed dragon-spine crossbeam (`弓形龙脊横梁`, perpendicular along local Y axis)
            var spine = Path()
            spine.move(to: CGPoint(x: -1.5, y: -halfBeam))
            spine.addQuadCurve(to: CGPoint(x: -1.5, y: halfBeam), control: CGPoint(x: 3.2, y: 0))
            layer.stroke(spine, with: .color(Self.deepBronze), style: StrokeStyle(lineWidth: 6.2, lineCap: .round))
            layer.stroke(spine, with: .color(Self.imperialGold), style: StrokeStyle(lineWidth: 4.2, lineCap: .round))
            layer.stroke(spine, with: .color(Self.brightGold.opacity(0.88)), style: StrokeStyle(lineWidth: 1.35, lineCap: .round))

            // 3. Twin swinging golden ear-rings (`双耳金环`) at upper/lower crossbeam finials
            if beamScale > 0.45 {
                for side in [-1.0 as CGFloat, 1.0 as CGFloat] {
                    layer.drawLayer { ringLayer in
                        ringLayer.translateBy(x: -1.5, y: side * (halfBeam + 2.2))
                        ringLayer.rotate(by: .radians(Double(sample.earRingSwingRadians * side)))
                        let hoop = CGRect(x: -3.4, y: side > 0 ? 0 : -6.8, width: 6.8, height: 6.8)
                        ringLayer.stroke(
                            Path(ellipseIn: hoop),
                            with: .color(Self.brightGold),
                            style: StrokeStyle(lineWidth: 1.35)
                        )
                    }
                }
            }

            // 4. Nine center-out tapered barbed golden tines (`九枚倒钩金齿`, hooking backward `-X` toward Island)
            for idx in 0..<sample.tineExtensions.count {
                let ext = sample.tineExtensions[idx]
                guard ext > 0.04 else { continue }
                let normalizedSlot = (CGFloat(idx) - 4.0) / 4.0
                let yPos = normalizedSlot * (halfBeam - 2.4)
                let bowX = 1.6 * (1.0 - normalizedSlot * normalizedSlot)
                let tineLength: CGFloat = (16.5 - abs(normalizedSlot) * 2.2) * ext

                // Forward spear tip + inward hooked barb (`前锋微探 + 内弯倒钩敛物`)
                var tine = Path()
                tine.move(to: CGPoint(x: bowX, y: yPos))
                tine.addQuadCurve(
                    to: CGPoint(x: bowX + tineLength, y: yPos - normalizedSlot * 1.8),
                    control: CGPoint(x: bowX + tineLength * 0.62, y: yPos)
                )
                // Inward barb curling back toward the shaft so the card feels physically hooked
                let tipX = bowX + tineLength
                let tipY = yPos - normalizedSlot * 1.8
                tine.addLine(to: CGPoint(x: tipX - 3.4 * min(1.0, ext), y: tipY + (normalizedSlot >= 0 ? -2.2 : 2.2) * min(1.0, ext)))

                layer.stroke(
                    tine,
                    with: .color(Self.deepBronze.opacity(0.85)),
                    style: StrokeStyle(lineWidth: 2.8, lineCap: .round, lineJoin: .round)
                )
                layer.stroke(
                    tine,
                    with: .linearGradient(
                        Gradient(colors: [Self.imperialGold, Self.brightGold]),
                        startPoint: CGPoint(x: bowX, y: yPos),
                        endPoint: CGPoint(x: tipX, y: tipY)
                    ),
                    style: StrokeStyle(lineWidth: 1.7, lineCap: .round, lineJoin: .round)
                )
            }
        }

        // D. Beat 3 Nine-Star Golden Clamp Sparks (`九星金玉火花`)
        if let sparkP = sample.sparkProgress {
            let fade = Double(1.0 - sparkP)
            let radius = 14.0 + 26.0 * sparkP
            for idx in 0..<9 {
                let theta = sample.shaftAngleRadians + (.pi * 2.0 * CGFloat(idx) / 9.0)
                let center = CGPoint(
                    x: head.x + cos(theta) * radius,
                    y: head.y + sin(theta) * radius
                )
                let arm: CGFloat = max(1.2, 4.2 * (1.0 - sparkP * 0.65))
                var star = Path()
                star.move(to: CGPoint(x: center.x - arm, y: center.y))
                star.addLine(to: CGPoint(x: center.x + arm, y: center.y))
                star.move(to: CGPoint(x: center.x, y: center.y - arm))
                star.addLine(to: CGPoint(x: center.x, y: center.y + arm))
                let col = (idx % 3 == 0) ? accentHighlight : Self.brightGold
                ctx.stroke(star, with: .color(col.opacity(0.92 * fade)), style: StrokeStyle(lineWidth: 1.35, lineCap: .round))
            }
        }
    }
}

// MARK: - Classic Weave Island 2.0 Return Flight (`<= 400 ms` ADR-019 Mode)

private struct ReturnFlightView: View {
    let path: ReturnFlightSpec
    let thumbnail: NSImage?
    let aspectRatio: CGFloat?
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
            aspectRatio: aspectRatio,
            kind: kind,
            accentColor: accentColor,
            accentHighlight: accentHighlight
        )
        .onAppear {
            if reduceMotion {
                progress = 1
                onComplete()
            } else {
                let curve = Animation.timingCurve(0.28, 0.0, 0.14, 1.0, duration: path.flightDuration)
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
    let aspectRatio: CGFloat?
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
        let plaqueSize: CGSize = if let aspectRatio {
            path.capturePlaqueSize(aspectRatio: aspectRatio, at: progress)
        } else {
            CGSize(
                width: ReturnFlightSpec.maxThumbnailSide * path.thumbnailScale(at: progress),
                height: ReturnFlightSpec.maxThumbnailSide * path.thumbnailScale(at: progress)
            )
        }
        let minDim = min(plaqueSize.width, plaqueSize.height)
        let corner = max(3.5, minDim * 0.24)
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
                        JadeIcon(name: kindIcon, size: max(9, minDim * 0.46), style: .engraved, monochromeColor: .white)
                    }
                }
            }
            .frame(width: max(8, plaqueSize.width), height: max(8, plaqueSize.height))
            .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.42), lineWidth: 0.85)
            )
            .shadow(color: accentColor.opacity(0.45), radius: 7, y: 2)
            .opacity(plaqueOpacity)
            .position(center)
        }
    }
}
