#if DEBUG
import AppKit
import CoreFoundation
import Darwin
import Foundation
import os
import QuartzCore
import SwiftUI
import WeavePluginKit
import WeaveKernelCore
import WeaveDesignSystem

@MainActor
private final class MainRunLoopTurnProbe: NSObject {
    private var entryObserver: CFRunLoopObserver?
    private var exitObserver: CFRunLoopObserver?
    private var displayLink: CADisplayLink?
    private var lastDisplayTimestamp: CFTimeInterval = 0
    private var displayTargetIntervalMs: Double = 1000.0 / 120.0
    private var turnStartUptime: TimeInterval = 0
    private var activeScenario: String?
    var currentPhase: String = ""
    private var samplesByScenario: [String: [Double]] = [:]
    private var displayIntervalsByScenario: [String: [Double]] = [:]
    private var spikesByScenario: [String: [[String: Any]]] = [:]
    private var windowBoundsByScenario: [String: (start: TimeInterval, end: TimeInterval)] = [:]

    override init() {
        super.init()
        let rl = CFRunLoopGetMain()
        let entry = CFRunLoopObserverCreateWithHandler(
            kCFAllocatorDefault,
            CFRunLoopActivity.afterWaiting.rawValue
                | CFRunLoopActivity.entry.rawValue
                | CFRunLoopActivity.beforeTimers.rawValue
                | CFRunLoopActivity.beforeSources.rawValue,
            true,
            Int.min
        ) { [weak self] _, _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.turnStartUptime == 0 {
                    self.turnStartUptime = ProcessInfo.processInfo.systemUptime
                }
            }
        }
        let exit = CFRunLoopObserverCreateWithHandler(
            kCFAllocatorDefault,
            CFRunLoopActivity.beforeWaiting.rawValue | CFRunLoopActivity.exit.rawValue,
            true,
            Int.max
        ) { [weak self] _, _ in
            MainActor.assumeIsolated {
                guard let self, self.turnStartUptime > 0 else { return }
                let now = ProcessInfo.processInfo.systemUptime
                let elapsedMs = (now - self.turnStartUptime) * 1000.0
                self.turnStartUptime = 0
                if let scenario = self.activeScenario {
                    self.samplesByScenario[scenario, default: []].append(elapsedMs)
                    if elapsedMs > (1000.0 / 120.0) {
                        let start = self.windowBoundsByScenario[scenario]?.start ?? now
                        self.spikesByScenario[scenario, default: []].append([
                            "phase": self.currentPhase,
                            "tMs": (now - start) * 1000.0,
                            "ms": elapsedMs,
                        ])
                    }
                }
            }
        }
        if let entry {
            CFRunLoopAddObserver(rl, entry, .commonModes)
            self.entryObserver = entry
        }
        if let exit {
            CFRunLoopAddObserver(rl, exit, .commonModes)
            self.exitObserver = exit
        }
    }

    isolated deinit {
        stop()
    }

    private func startDisplayLinkIfNeeded() {
        stopDisplayLink()
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        lastDisplayTimestamp = 0
        let link = screen.displayLink(target: self, selector: #selector(handleDisplayLinkTick(_:)))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    private func stopDisplayLink() {
        displayLink?.invalidate()
        displayLink = nil
        lastDisplayTimestamp = 0
    }

    @objc
    private func handleDisplayLinkTick(_ link: CADisplayLink) {
        if link.duration > 0 {
            displayTargetIntervalMs = link.duration * 1000.0
        }
        let ts = link.timestamp
        defer { lastDisplayTimestamp = ts }
        guard lastDisplayTimestamp > 0, let scenario = activeScenario else { return }
        let dtMs = (ts - lastDisplayTimestamp) * 1000.0
        guard dtMs > 0 && dtMs < 2000 else { return }
        displayIntervalsByScenario[scenario, default: []].append(dtMs)
    }

    func stop() {
        stopDisplayLink()
        let rl = CFRunLoopGetMain()
        if let entryObserver {
            CFRunLoopRemoveObserver(rl, entryObserver, .commonModes)
            self.entryObserver = nil
        }
        if let exitObserver {
            CFRunLoopRemoveObserver(rl, exitObserver, .commonModes)
            self.exitObserver = nil
        }
    }

    func beginScenario(_ name: String) {
        activeScenario = name
        currentPhase = "init"
        samplesByScenario[name] = []
        displayIntervalsByScenario[name] = []
        spikesByScenario[name] = []
        let now = ProcessInfo.processInfo.systemUptime
        windowBoundsByScenario[name] = (start: now, end: now)
        startDisplayLinkIfNeeded()
    }

    func spikes(for name: String) -> [[String: Any]] {
        spikesByScenario[name] ?? []
    }

    func endScenario(_ name: String) {
        let now = ProcessInfo.processInfo.systemUptime
        if let existing = windowBoundsByScenario[name] {
            windowBoundsByScenario[name] = (start: existing.start, end: now)
        }
        if activeScenario == name {
            activeScenario = nil
            stopDisplayLink()
        }
    }

    func summaryRecords() -> [[String: Any]] {
        let budget120Hz = 1000.0 / 120.0
        let budget60Hz = 1000.0 / 60.0
        return samplesByScenario.keys.sorted().map { name in
            let raw = samplesByScenario[name] ?? []
            let sorted = raw.sorted()
            func percentile(_ values: [Double], _ p: Double) -> Double {
                guard !values.isEmpty else { return 0 }
                let idx = min(values.count - 1, max(0, Int(Double(values.count - 1) * p)))
                return values[idx]
            }
            let over1 = raw.filter { $0 > budget120Hz }
            let over2 = raw.filter { $0 > budget60Hz }
            let overBudgetTotal = over1.reduce(0.0) { $0 + ($1 - budget120Hz) }
            let bounds = windowBoundsByScenario[name] ?? (0, 0)
            let displayRaw = displayIntervalsByScenario[name] ?? []
            let displaySorted = displayRaw.sorted()
            let targetMs = max(1000.0 / 120.0, displayTargetIntervalMs)
            let hitches1_5x = displayRaw.filter { $0 > targetMs * 1.5 }.count
            let hitches2x = displayRaw.filter { $0 > targetMs * 2.0 }.count
            return [
                "scenario": name,
                "durationSeconds": max(0, bounds.end - bounds.start),
                "startUptime": bounds.start,
                "endUptime": bounds.end,
                "turns": raw.count,
                "over1Frame120Hz": over1.count,
                "over2Frames120Hz": over2.count,
                "p50Ms": percentile(sorted, 0.50),
                "p95Ms": percentile(sorted, 0.95),
                "p99Ms": percentile(sorted, 0.99),
                "maxMs": sorted.last ?? 0,
                "overBudgetTotalMs": overBudgetTotal,
                "displayFrameCount": displayRaw.count,
                "displayTargetMs": targetMs,
                "displayFrameP95Ms": percentile(displaySorted, 0.95),
                "displayFrameMaxMs": displaySorted.last ?? 0,
                "displayHitchesOver1_5x": hitches1_5x,
                "displayHitchesOver2x": hitches2x,
            ]
        }
    }
}

@MainActor
enum MotionBenchmarkHarness {
    private static let signposter = OSSignposter(subsystem: "com.willxue.pw.weavepivot.motionbench", category: "MotionBench")

    static func run(_ controller: ApplicationController, outputPath: String?) async -> Bool {
        let probe = MainRunLoopTurnProbe()
        defer { probe.stop() }

        let startedWall = Date().timeIntervalSince1970
        let startedUptime = ProcessInfo.processInfo.systemUptime
        let pid = ProcessInfo.processInfo.processIdentifier

        // Let launch settle before benchmarking.
        try? await Task.sleep(for: .milliseconds(700))

        if CommandLine.arguments.contains("--motion-bench-scroll-only") {
            return await runScrollBench(controller, probe: probe, outputPath: outputPath)
        }
        if CommandLine.arguments.contains("--motion-bench-grid-list-only") {
            return await runGridListMorphBench(controller, probe: probe, outputPath: outputPath)
        }
        if CommandLine.arguments.contains("--motion-bench-island-only") {
            return await runIslandBench(controller, probe: probe, outputPath: outputPath)
        }
        if CommandLine.arguments.contains("--motion-bench-portal-only") {
            return await runPortalBench(controller, probe: probe, outputPath: outputPath)
        }
        if CommandLine.arguments.contains("--motion-bench-theme-only") {
            return await runThemeBench(controller, probe: probe, outputPath: outputPath)
        }
        if CommandLine.arguments.contains("--motion-bench-drag-only") {
            return await runDragLifecycleBench(controller, probe: probe, outputPath: outputPath)
        }
        if CommandLine.arguments.contains("--motion-bench-tabs-only") {
            return await runTabSwitchBench(controller, probe: probe, outputPath: outputPath)
        }

        // 0. Calibration Control: 3 x 60ms deliberate main-thread stalls.
        await measure(probe: probe, name: "00-calibration-60ms") {
            for _ in 0..<3 {
                controller.islandHost.debugDispatchForProof(.pointerEntered)
                usleep(60_000)
                try? await Task.sleep(for: .milliseconds(160))
                controller.islandHost.debugDispatchForProof(.pointerLeft)
                try? await Task.sleep(for: .milliseconds(160))
            }
        }

        // 1. Weave Island Lifecycle: dormant -> awake -> compact -> expanded -> dormant (6 cycles).
        await measure(probe: probe, name: "01-island-lifecycle") {
            let host = controller.islandHost
            for _ in 0..<6 {
                host.debugDispatchForProof(.pointerEntered)
                try? await Task.sleep(for: .milliseconds(180))
                host.debugDispatchForProof(.toggleInvoked)
                try? await Task.sleep(for: .milliseconds(260))
                host.debugDispatchForProof(.expandRequested)
                try? await Task.sleep(for: .milliseconds(320))
                host.debugDispatchForProof(.escapePressed)
                try? await Task.sleep(for: .milliseconds(240))
            }
        }

        // 2. Weave Island Compartment Switching: hub -> shelf -> activity -> hub (12 steps).
        await measure(probe: probe, name: "02-island-compartment-swipe") {
            let host = controller.islandHost
            host.debugDispatchForProof(.toggleInvoked)
            try? await Task.sleep(for: .milliseconds(240))
            host.debugDispatchForProof(.expandRequested)
            try? await Task.sleep(for: .milliseconds(260))
            let sequence: [IslandCompartment] = [.shelf, .activity, .hub]
            for _ in 0..<4 {
                for comp in sequence {
                    host.debugDispatchForProof(.compartmentSelected(comp))
                    try? await Task.sleep(for: .milliseconds(250))
                }
            }
            host.debugDispatchForProof(.escapePressed)
            try? await Task.sleep(for: .milliseconds(260))
        }

        // 3. Golden Weft Reveal + Horizontal Scroll + Hover + Interrupt Dismiss (4 cycles).
        await measure(probe: probe, name: "03-weft-reveal-scroll-dismiss") {
            let weft = controller.weftHost
            weft.install(liveMonitoring: true)
            let synthetic = makeSyntheticWeftAssets(count: 14)
            weft.updateAssets(synthetic)
            for cycle in 0..<4 {
                weft.reveal(ignoreFullScreenCheck: true)
                try? await Task.sleep(for: .milliseconds(320))
                let maxScroll = max(120, weft.maximumScrollOffset)
                for step in 0..<12 {
                    let t = CGFloat(step) / 11.0
                    weft.scrollOffset = maxScroll * t
                    if step < synthetic.count {
                        weft.hoveredAssetID = synthetic[step].id
                    }
                    try? await Task.sleep(for: .milliseconds(24))
                }
                weft.hoveredAssetID = nil
                weft.dismiss()
                if cycle == 2 {
                    // Mid-dismiss interruption after 90ms (while exit animation is in flight).
                    try? await Task.sleep(for: .milliseconds(90))
                    weft.reveal(ignoreFullScreenCheck: true)
                    try? await Task.sleep(for: .milliseconds(260))
                    weft.dismiss()
                }
                try? await Task.sleep(for: .milliseconds(300))
            }
            weft.shutDown()
        }

        // 4. Main Window ShellHubView Tab Switching (1 cold round + 2 warm rounds = 18 switches).
        var hubFirstOpenCallMs: Double = 0
        await measure(probe: probe, name: "04a-shell-tab-cold") {
            probe.currentPhase = "hub-first-open"
            let tFirstHub = ProcessInfo.processInfo.systemUptime
            controller.apply(.openHub)
            hubFirstOpenCallMs = (ProcessInfo.processInfo.systemUptime - tFirstHub) * 1000.0
            try? await Task.sleep(for: .milliseconds(350))
            let tabs: [ShellHubSidebarTab] = [.desk, .flow, .clipboard, .captures, .toolbox, .settings]
            for tab in tabs {
                probe.currentPhase = "tab-\(tab.rawValue)"
                controller.appearanceState.selectedDynamicPluginTabID = nil
                controller.appearanceState.selectedHubTab = tab
                try? await Task.sleep(for: .milliseconds(260))
            }
        }
        await measure(probe: probe, name: "04b-shell-tab-warm") {
            let tabs: [ShellHubSidebarTab] = [.desk, .flow, .clipboard, .captures, .toolbox, .settings]
            for _ in 0..<2 {
                for tab in tabs {
                    controller.appearanceState.selectedDynamicPluginTabID = nil
                    controller.appearanceState.selectedHubTab = tab
                    try? await Task.sleep(for: .milliseconds(260))
                }
            }
        }
        await measure(probe: probe, name: "04c-shell-tab-interrupt") {
            // Rapid A -> B -> C (50 ms cadence) + 30% (50 ms) & 60% (100 ms) A -> B -> A mid-flight reversals.
            let rapidSequence: [ShellHubSidebarTab] = [.desk, .flow, .clipboard, .captures, .toolbox]
            for tab in rapidSequence {
                probe.currentPhase = "rapid-\(tab.rawValue)"
                controller.appearanceState.selectedDynamicPluginTabID = nil
                controller.appearanceState.selectedHubTab = tab
                try? await Task.sleep(for: .milliseconds(50))
            }
            try? await Task.sleep(for: .milliseconds(220))
            for delayMs in [50, 100] {
                probe.currentPhase = "reverse-\(delayMs)ms-to-clipboard"
                controller.appearanceState.selectedHubTab = .clipboard
                try? await Task.sleep(for: .milliseconds(delayMs))
                probe.currentPhase = "reverse-\(delayMs)ms-back-desk"
                controller.appearanceState.selectedHubTab = .desk
                try? await Task.sleep(for: .milliseconds(220))
            }
        }

        // 5. Floating Overlays (Menu + Toast rapid open / replace / dismiss).
        await measure(probe: probe, name: "05-floating-overlays") {
            let hostWindow = controller.windows.hub
            let anchorPoint = hostWindow.map {
                CGPoint(x: $0.frame.midX, y: $0.frame.midY)
            } ?? CGPoint(x: 640, y: 420)
            let sampleEntries: [JadeMenuEntry] = [
                .item("Copy Item", icon: .copy) {},
                .item("Save to Desk", icon: .saveToDesk) {},
                .item("Quick Look", icon: .eye) {},
                .divider(),
                .item("Pin Item", icon: .pin) {},
                .item("Remove", icon: .trash, role: .destructive) {},
            ]
            for i in 0..<8 {
                JadeMenuPresenter.shared.presentContextMenu(
                    at: CGPoint(x: anchorPoint.x + CGFloat((i % 3) * 28), y: anchorPoint.y),
                    in: hostWindow,
                    entries: sampleEntries,
                    accentMaterial: controller.accentMaterial
                )
                try? await Task.sleep(for: .milliseconds(160))
                if i % 2 == 1 {
                    // Interrupt rapidly with another menu without waiting for settle.
                    JadeMenuPresenter.shared.presentContextMenu(
                        at: CGPoint(x: anchorPoint.x - 24, y: anchorPoint.y + 18),
                        in: hostWindow,
                        entries: sampleEntries,
                        accentMaterial: controller.accentMaterial
                    )
                    try? await Task.sleep(for: .milliseconds(140))
                }
                JadeMenuPresenter.shared.dismiss()
                JadeToastPresenter.shared.show(
                    "Saved Item #\(i + 1)",
                    detail: "Motion benchmark toast",
                    tone: .success,
                    icon: .check,
                    duration: 0.8,
                    in: hostWindow
                )
                try? await Task.sleep(for: .milliseconds(140))
                JadeToastPresenter.shared.dismiss()
                try? await Task.sleep(for: .milliseconds(90))
            }
        }

        // 6. Global Theme Switching (Light <-> Dark 6 switches on live Hub window).
        var themeSwitchCallMs: [Double] = []
        await measure(probe: probe, name: "06-theme-switch") {
            controller.apply(.openHub)
            try? await Task.sleep(for: .milliseconds(450))
            let originalMode = controller.currentUserSettings.appearance.themeMode
            let hubFrame = controller.windows.hub?.frame ?? CGRect(x: 200, y: 200, width: 1200, height: 800)
            let origin = CGPoint(x: hubFrame.maxX - 96, y: hubFrame.maxY - 36)
            for i in 0..<6 {
                let targetDark = (i % 2 == 0)
                let t0 = ProcessInfo.processInfo.systemUptime
                controller.updateAppearance(transitionOriginInScreen: origin) { appearance in
                    appearance.themeMode = targetDark ? .obsidianDark : .celadonLight
                }
                let elapsedMs = (ProcessInfo.processInfo.systemUptime - t0) * 1000.0
                themeSwitchCallMs.append(elapsedMs)
                try? await Task.sleep(for: .milliseconds(520))
            }
            controller.updateAppearance { appearance in
                appearance.themeMode = originalMode
            }
            try? await Task.sleep(for: .milliseconds(480))
        }

        // 7. Cross-Window Portal Open & Close (Hub + Settings 5 full open + real interceptClose cycles).
        var portalOpenCallMs: [Double] = []
        var portalCloseCallMs: [Double] = []
        await measure(probe: probe, name: "07-window-portal") {
            probe.currentPhase = "hub-already-open-noop"
            controller.apply(.openHub)
            try? await Task.sleep(for: .milliseconds(420))
            for idx in 0..<5 {
                probe.currentPhase = "settings-open-\(idx)"
                let tOpen = ProcessInfo.processInfo.systemUptime
                controller.apply(.openSettings)
                portalOpenCallMs.append((ProcessInfo.processInfo.systemUptime - tOpen) * 1000.0)
                try? await Task.sleep(for: .milliseconds(440))

                probe.currentPhase = "settings-close-\(idx)"
                let tClose = ProcessInfo.processInfo.systemUptime
                if let settingsWindow = controller.windows.settings {
                    settingsWindow.performClose(nil)
                } else {
                    controller.apply(.closeSettings)
                }
                portalCloseCallMs.append((ProcessInfo.processInfo.systemUptime - tClose) * 1000.0)
                try? await Task.sleep(for: .milliseconds(360))
            }
            for idx in 0..<4 {
                probe.currentPhase = "hub-close-\(idx)"
                let tCloseHub = ProcessInfo.processInfo.systemUptime
                if let hubWindow = controller.windows.hub {
                    hubWindow.performClose(nil)
                } else {
                    controller.apply(.closeHub)
                }
                portalCloseCallMs.append((ProcessInfo.processInfo.systemUptime - tCloseHub) * 1000.0)
                try? await Task.sleep(for: .milliseconds(360))

                probe.currentPhase = "hub-open-\(idx)"
                let tOpenHub = ProcessInfo.processInfo.systemUptime
                controller.apply(.openHub)
                portalOpenCallMs.append((ProcessInfo.processInfo.systemUptime - tOpenHub) * 1000.0)
                try? await Task.sleep(for: .milliseconds(440))
            }
        }

        // 8. Top-Bar Popovers & Mist Toggle (measured separately after Hub settles).
        controller.apply(.openHub)
        try? await Task.sleep(for: .milliseconds(450))
        var popoverPresentCallMs: [Double] = []
        var popoverBreakdowns: [[String: Double]] = []
        await measure(probe: probe, name: "08a-topbar-popovers") {
            if let hub = controller.windows.hub, let contentView = hub.contentView {
                let bounds = contentView.bounds
                let anchorA = NSView(frame: NSRect(x: bounds.maxX - 380, y: bounds.maxY - 48, width: 32, height: 32))
                let anchorB = NSView(frame: NSRect(x: bounds.maxX - 346, y: bounds.maxY - 48, width: 32, height: 32))
                contentView.addSubview(anchorA)
                contentView.addSubview(anchorB)
                defer {
                    JadePopoverPresenter.shared.dismiss(animated: false)
                    anchorA.removeFromSuperview()
                    anchorB.removeFromSuperview()
                }
                let tokenA = UUID()
                let tokenB = UUID()
                for i in 0..<8 {
                    let useA = (i % 2 == 0)
                    let t0 = ProcessInfo.processInfo.systemUptime
                    JadePopoverPresenter.shared.presentOrUpdate(
                        token: useA ? tokenA : tokenB,
                        from: useA ? anchorA : anchorB,
                        preferredEdge: .bottom,
                        accentMaterial: controller.accentMaterial,
                        content: VStack(alignment: .leading, spacing: 4) {
                            Text(useA ? "Workspace Profiles" : "Theme Mode")
                                .font(JadeTypography.captionMedium)
                                .foregroundStyle(JadePalette.muted)
                                .padding(.horizontal, 8)
                            ForEach(0..<3, id: \.self) { row in
                                JadeSelectableRow("Option \(row + 1)", selected: row == 0, height: 30, radius: 9) {
                                } leading: {
                                    JadeIcon(name: .check, size: 13, style: .engraved)
                                        .opacity(row == 0 ? 1 : 0)
                                        .frame(width: 15)
                                }
                            }
                        }
                        .padding(8)
                        .frame(minWidth: 184)
                    ) {}
                    popoverPresentCallMs.append((ProcessInfo.processInfo.systemUptime - t0) * 1000.0)
                    popoverBreakdowns.append(JadePopoverPresenter.shared.lastPresentTimingBreakdown)
                    try? await Task.sleep(for: .milliseconds(160))
                }
                JadePopoverPresenter.shared.dismiss()
                try? await Task.sleep(for: .milliseconds(200))
            }
        }

        var mistToggleCallMs: [Double] = []
        await measure(probe: probe, name: "08b-topbar-mist") {
            let initialMist = controller.clipboardStore.mistEnabled
            for i in 0..<6 {
                let target = (i % 2 == 0) ? !initialMist : initialMist
                let t0 = ProcessInfo.processInfo.systemUptime
                controller.setMistEnabled(target)
                mistToggleCallMs.append((ProcessInfo.processInfo.systemUptime - t0) * 1000.0)
                try? await Task.sleep(for: .milliseconds(140))
            }
            if controller.clipboardStore.mistEnabled != initialMist {
                controller.setMistEnabled(initialMist)
            }
            try? await Task.sleep(for: .milliseconds(160))
        }

        // 9. Settings Window Tab Switching (standalone Settings window: 1 cold round + 2 warm rounds = 21 switches).
        var settingsTabSwitchCallMs: [Double] = []
        let settingsDestinations: [SettingsDestination] = [
            .general, .appearance, .island, .plugins, .shortcuts, .privacy, .about
        ]
        controller.apply(.openSettings)
        try? await Task.sleep(for: .milliseconds(420))
        await measure(probe: probe, name: "09a-settings-tab-cold") {
            for destination in settingsDestinations {
                let t0 = ProcessInfo.processInfo.systemUptime
                controller.appearanceState.requestedSettingsDestination = destination
                settingsTabSwitchCallMs.append((ProcessInfo.processInfo.systemUptime - t0) * 1000.0)
                try? await Task.sleep(for: .milliseconds(260))
            }
        }
        await measure(probe: probe, name: "09b-settings-tab-warm") {
            for _ in 0..<2 {
                for destination in settingsDestinations {
                    let t0 = ProcessInfo.processInfo.systemUptime
                    controller.appearanceState.requestedSettingsDestination = destination
                    settingsTabSwitchCallMs.append((ProcessInfo.processInfo.systemUptime - t0) * 1000.0)
                    try? await Task.sleep(for: .milliseconds(260))
                }
            }
        }
        await measure(probe: probe, name: "09c-settings-tab-interrupt") {
            // Rapid A -> B -> C (50 ms cadence) + 30% (50 ms) & 60% (100 ms) A -> B -> A mid-flight reversals.
            let rapidDestinations: [SettingsDestination] = [.general, .appearance, .island, .plugins, .shortcuts]
            for destination in rapidDestinations {
                probe.currentPhase = "settings-rapid-\(destination.accessibilityID)"
                controller.appearanceState.requestedSettingsDestination = destination
                try? await Task.sleep(for: .milliseconds(50))
            }
            try? await Task.sleep(for: .milliseconds(220))
            for delayMs in [50, 100] {
                probe.currentPhase = "settings-reverse-\(delayMs)ms-to-appearance"
                controller.appearanceState.requestedSettingsDestination = .appearance
                try? await Task.sleep(for: .milliseconds(delayMs))
                probe.currentPhase = "settings-reverse-\(delayMs)ms-back-general"
                controller.appearanceState.requestedSettingsDestination = .general
                try? await Task.sleep(for: .milliseconds(220))
            }
        }

        // 13. Grid <-> List Arc Morph (Clipboard + Desk: full flights + mid-flight reversal interruption).
        let gridListMorphMetrics = await measureGridListMorphScenarios(controller, probe: probe)

        // 14. Dual-Mode Drag Lifecycle (Mode A plaque render + outbound shelf + Mode B Island magnet/drop).
        let dragPlaqueRenderCallMs = await measureDragLifecycleScenario(controller, probe: probe)

        // Clean up and sample post-animation idle CPU.
        JadePopoverPresenter.shared.dismiss(animated: false)
        JadeMenuPresenter.shared.dismiss()
        JadeToastPresenter.shared.dismiss()
        controller.weftHost.dismiss()
        controller.islandHost.collapseForExternalStage()
        controller.apply(.closeHub)
        controller.apply(.closeSettings)
        try? await Task.sleep(for: .seconds(1))

        var idleSamples: [[String: Any]] = []
        for idx in 1...2 {
            let start = ShellProcessMetrics.sample()
            let wall = ProcessInfo.processInfo.systemUptime
            try? await Task.sleep(for: .seconds(2))
            let finish = ShellProcessMetrics.sample()
            let elapsed = max(0.001, ProcessInfo.processInfo.systemUptime - wall)
            var rec: [String: Any] = [
                "sample": idx,
                "seconds": elapsed,
                "cpuPercent": 100.0 * (finish.cpu - start.cpu) / elapsed,
            ]
            if let resident = finish.residentBytes {
                rec["residentBytes"] = resident
            }
            idleSamples.append(rec)
        }

        let payload: [String: Any] = [
            "pid": pid,
            "startedWall": startedWall,
            "startedUptime": startedUptime,
            "finishedUptime": ProcessInfo.processInfo.systemUptime,
            "scenarios": probe.summaryRecords(),
            "hubFirstOpenCallMs": hubFirstOpenCallMs,
            "shellTabColdSpikes": probe.spikes(for: "04a-shell-tab-cold"),
            "themeSwitchCallMs": themeSwitchCallMs,
            "portalOpenCallMs": portalOpenCallMs,
            "portalCloseCallMs": portalCloseCallMs,
            "portalSpikes": probe.spikes(for: "07-window-portal"),
            "popoverPresentCallMs": popoverPresentCallMs,
            "popoverBreakdowns": popoverBreakdowns,
            "mistToggleCallMs": mistToggleCallMs,
            "settingsTabSwitchCallMs": settingsTabSwitchCallMs,
            "gridListMorphCallMs": gridListMorphMetrics,
            "dragPlaqueRenderCallMs": dragPlaqueRenderCallMs,
            "idleAfterBench": idleSamples,
        ]
        _ = writeReport(payload, to: outputPath)
        return true
    }

    private static func runIslandBench(
        _ controller: ApplicationController,
        probe: MainRunLoopTurnProbe,
        outputPath: String?
    ) async -> Bool {
        await measure(probe: probe, name: "00-calibration-60ms") {
            usleep(60_000)
            try? await Task.sleep(for: .milliseconds(50))
        }

        // 1. Weave Island Lifecycle: dormant -> awake -> compact -> expanded -> dormant (6 cycles,
        //    including one mid-flight interruption on cycle 3).
        var lifecycleCallMs: [Double] = []
        await measure(probe: probe, name: "01-island-lifecycle") {
            let host = controller.islandHost
            for cycle in 0..<6 {
                probe.currentPhase = "c\(cycle)-enter"
                let t0 = ProcessInfo.processInfo.systemUptime
                host.debugDispatchForProof(.pointerEntered)
                lifecycleCallMs.append((ProcessInfo.processInfo.systemUptime - t0) * 1000.0)
                try? await Task.sleep(for: .milliseconds(180))

                probe.currentPhase = "c\(cycle)-toggle"
                let t1 = ProcessInfo.processInfo.systemUptime
                host.debugDispatchForProof(.toggleInvoked)
                lifecycleCallMs.append((ProcessInfo.processInfo.systemUptime - t1) * 1000.0)
                try? await Task.sleep(for: .milliseconds(260))

                probe.currentPhase = "c\(cycle)-expand"
                let t2 = ProcessInfo.processInfo.systemUptime
                host.debugDispatchForProof(.expandRequested)
                lifecycleCallMs.append((ProcessInfo.processInfo.systemUptime - t2) * 1000.0)
                if cycle == 3 {
                    // Mid-expand reversal at ~110 ms while expand spring is still in flight.
                    try? await Task.sleep(for: .milliseconds(110))
                    probe.currentPhase = "c\(cycle)-escape-mid"
                    let t3 = ProcessInfo.processInfo.systemUptime
                    host.debugDispatchForProof(.escapePressed)
                    lifecycleCallMs.append((ProcessInfo.processInfo.systemUptime - t3) * 1000.0)
                    try? await Task.sleep(for: .milliseconds(240))
                } else {
                    try? await Task.sleep(for: .milliseconds(320))
                    probe.currentPhase = "c\(cycle)-escape"
                    let t3 = ProcessInfo.processInfo.systemUptime
                    host.debugDispatchForProof(.escapePressed)
                    lifecycleCallMs.append((ProcessInfo.processInfo.systemUptime - t3) * 1000.0)
                    try? await Task.sleep(for: .milliseconds(240))
                }
            }
        }

        // 2. Weave Island Compartment Switching: hub -> shelf -> activity -> hub (12 steps).
        var compartmentCallMs: [Double] = []
        await measure(probe: probe, name: "02-island-compartment-swipe") {
            let host = controller.islandHost
            probe.currentPhase = "open-expanded"
            host.debugDispatchForProof(.toggleInvoked)
            try? await Task.sleep(for: .milliseconds(240))
            host.debugDispatchForProof(.expandRequested)
            try? await Task.sleep(for: .milliseconds(260))
            let sequence: [IslandCompartment] = [.shelf, .activity, .hub]
            for round in 0..<4 {
                for comp in sequence {
                    probe.currentPhase = "r\(round)-\(comp.rawValue)"
                    let t0 = ProcessInfo.processInfo.systemUptime
                    host.debugDispatchForProof(.compartmentSelected(comp))
                    compartmentCallMs.append((ProcessInfo.processInfo.systemUptime - t0) * 1000.0)
                    try? await Task.sleep(for: .milliseconds(250))
                }
            }
            probe.currentPhase = "close"
            host.debugDispatchForProof(.escapePressed)
            try? await Task.sleep(for: .milliseconds(260))
        }

        let records = probe.summaryRecords()
        let calibration = records.first { $0["scenario"] as? String == "00-calibration-60ms" }
        let passed = (calibration?["maxMs"] as? Double ?? 0) >= 50
            && lifecycleCallMs.count >= 24
            && compartmentCallMs.count == 12
        return writeReport([
            "passed": passed,
            "reduceMotion": controller.islandHost.reduceMotion,
            "lifecycleCallMs": lifecycleCallMs,
            "compartmentCallMs": compartmentCallMs,
            "lifecycleSpikes": probe.spikes(for: "01-island-lifecycle"),
            "compartmentSpikes": probe.spikes(for: "02-island-compartment-swipe"),
            "scenarios": records,
        ], to: outputPath) && passed
    }

    private static func runPortalBench(
        _ controller: ApplicationController,
        probe: MainRunLoopTurnProbe,
        outputPath: String?
    ) async -> Bool {
        await measure(probe: probe, name: "00-calibration-60ms") {
            usleep(60_000)
            try? await Task.sleep(for: .milliseconds(50))
        }

        // Pre-open Hub outside `07-window-portal` timer? NO — keep exact parity with line 328 of full `run()`
        // where `controller.apply(.openHub)` runs at the start of `07-window-portal`!
        // Note: in full `run()`, Hub was ALREADY open from `04a/05/06` before `07-window-portal`!
        // So we open Hub and let it settle for 450 ms first (matching state entering `07-window-portal` in `run()`).
        controller.apply(.openHub)
        try? await Task.sleep(for: .milliseconds(450))

        var portalOpenCallMs: [Double] = []
        var portalCloseCallMs: [Double] = []
        await measure(probe: probe, name: "07-window-portal") {
            probe.currentPhase = "hub-already-open-noop"
            controller.apply(.openHub)
            try? await Task.sleep(for: .milliseconds(420))
            for idx in 0..<5 {
                probe.currentPhase = "settings-open-\(idx)"
                let tOpen = ProcessInfo.processInfo.systemUptime
                controller.apply(.openSettings)
                portalOpenCallMs.append((ProcessInfo.processInfo.systemUptime - tOpen) * 1000.0)
                try? await Task.sleep(for: .milliseconds(440))

                probe.currentPhase = "settings-close-\(idx)"
                let tClose = ProcessInfo.processInfo.systemUptime
                if let settingsWindow = controller.windows.settings {
                    settingsWindow.performClose(nil)
                } else {
                    controller.apply(.closeSettings)
                }
                portalCloseCallMs.append((ProcessInfo.processInfo.systemUptime - tClose) * 1000.0)
                try? await Task.sleep(for: .milliseconds(360))
            }
            for idx in 0..<4 {
                probe.currentPhase = "hub-close-\(idx)"
                let tCloseHub = ProcessInfo.processInfo.systemUptime
                if let hubWindow = controller.windows.hub {
                    hubWindow.performClose(nil)
                } else {
                    controller.apply(.closeHub)
                }
                portalCloseCallMs.append((ProcessInfo.processInfo.systemUptime - tCloseHub) * 1000.0)
                try? await Task.sleep(for: .milliseconds(360))

                probe.currentPhase = "hub-open-\(idx)"
                let tOpenHub = ProcessInfo.processInfo.systemUptime
                controller.apply(.openHub)
                portalOpenCallMs.append((ProcessInfo.processInfo.systemUptime - tOpenHub) * 1000.0)
                try? await Task.sleep(for: .milliseconds(440))
            }
        }

        // Mid-flight Spring Retargeting scenario (`MOTION_STANDARD §9.5` 30% / 60% reversal):
        await measure(probe: probe, name: "07b-window-portal-retarget") {
            probe.currentPhase = "retarget-settings-open"
            controller.apply(.openSettings)
            try? await Task.sleep(for: .milliseconds(120))
            probe.currentPhase = "retarget-settings-mid-open-close"
            controller.windows.settings?.performClose(nil)
            try? await Task.sleep(for: .milliseconds(90))
            probe.currentPhase = "retarget-settings-mid-close-reopen"
            controller.apply(.openSettings)
            try? await Task.sleep(for: .milliseconds(440))
            probe.currentPhase = "retarget-settings-final-close"
            controller.windows.settings?.performClose(nil)
            try? await Task.sleep(for: .milliseconds(360))
        }

        controller.apply(.closeHub)
        try? await Task.sleep(for: .milliseconds(200))

        let records = probe.summaryRecords()
        let calibration = records.first { $0["scenario"] as? String == "00-calibration-60ms" }
        let passed = (calibration?["maxMs"] as? Double ?? 0) >= 50
            && portalOpenCallMs.count == 9
            && portalCloseCallMs.count == 9
        return writeReport([
            "passed": passed,
            "reduceMotion": controller.islandHost.reduceMotion,
            "portalOpenCallMs": portalOpenCallMs,
            "portalCloseCallMs": portalCloseCallMs,
            "portalSpikes": probe.spikes(for: "07-window-portal"),
            "retargetSpikes": probe.spikes(for: "07b-window-portal-retarget"),
            "scenarios": records,
        ], to: outputPath) && passed
    }

    private static func runThemeBench(
        _ controller: ApplicationController,
        probe: MainRunLoopTurnProbe,
        outputPath: String?
    ) async -> Bool {
        await measure(probe: probe, name: "00-calibration-60ms") {
            usleep(60_000)
            try? await Task.sleep(for: .milliseconds(50))
        }

        _ = await seedMorphAssets(controller)
        controller.apply(.openHub)
        try? await Task.sleep(for: .milliseconds(450))
        // Warm realistic Hub tabs (matching full benchmark state entering `06-theme-switch`, plus populated Clipboard/Desk).
        for tab in [ShellHubSidebarTab.desk, .clipboard, .captures, .settings, .clipboard] {
            controller.appearanceState.selectedDynamicPluginTabID = nil
            controller.appearanceState.selectedHubTab = tab
            try? await Task.sleep(for: .milliseconds(180))
        }
        // Let post-tab-switch idle prewarming (including the 1.4 s quiet twin prewarm) finish before measuring.
        try? await Task.sleep(for: .milliseconds(2800))

        var themeSwitchCallMs: [Double] = []
        await measure(probe: probe, name: "06-theme-switch") {
            let originalMode = controller.currentUserSettings.appearance.themeMode
            let hubFrame = controller.windows.hub?.frame ?? CGRect(x: 200, y: 200, width: 1200, height: 800)
            let origin = CGPoint(x: hubFrame.maxX - 96, y: hubFrame.maxY - 36)
            for idx in 0..<6 {
                let targetDark = (idx % 2 == 0)
                probe.currentPhase = "flip-\(idx)-\(targetDark ? "dark" : "light")"
                let t0 = ProcessInfo.processInfo.systemUptime
                controller.updateAppearance(transitionOriginInScreen: origin) { appearance in
                    appearance.themeMode = targetDark ? .obsidianDark : .celadonLight
                }
                themeSwitchCallMs.append((ProcessInfo.processInfo.systemUptime - t0) * 1000.0)
                try? await Task.sleep(for: .milliseconds(520))
            }
            probe.currentPhase = "restore-mode"
            controller.updateAppearance { appearance in
                appearance.themeMode = originalMode
            }
            try? await Task.sleep(for: .milliseconds(480))
        }

        // Mid-sweep interruption (~140 ms into eclipse wavefront -> immediate reverse click).
        await measure(probe: probe, name: "06b-theme-switch-interrupt") {
            let originalMode = controller.currentUserSettings.appearance.themeMode
            let hubFrame = controller.windows.hub?.frame ?? CGRect(x: 200, y: 200, width: 1200, height: 800)
            let origin = CGPoint(x: hubFrame.maxX - 96, y: hubFrame.maxY - 36)
            probe.currentPhase = "interrupt-to-dark"
            controller.updateAppearance(transitionOriginInScreen: origin) { $0.themeMode = .obsidianDark }
            try? await Task.sleep(for: .milliseconds(140))
            probe.currentPhase = "interrupt-reverse-light"
            controller.updateAppearance(transitionOriginInScreen: origin) { $0.themeMode = .celadonLight }
            try? await Task.sleep(for: .milliseconds(520))
            probe.currentPhase = "interrupt-restore"
            controller.updateAppearance { $0.themeMode = originalMode }
            try? await Task.sleep(for: .milliseconds(300))
        }

        controller.apply(.closeHub)
        try? await Task.sleep(for: .milliseconds(200))

        let records = probe.summaryRecords()
        let calibration = records.first { $0["scenario"] as? String == "00-calibration-60ms" }
        let passed = (calibration?["maxMs"] as? Double ?? 0) >= 50 && themeSwitchCallMs.count == 6
        return writeReport([
            "passed": passed,
            "reduceMotion": controller.islandHost.reduceMotion,
            "themeSwitchCallMs": themeSwitchCallMs,
            "themeSpikes": probe.spikes(for: "06-theme-switch"),
            "interruptSpikes": probe.spikes(for: "06b-theme-switch-interrupt"),
            "scenarios": records,
        ], to: outputPath) && passed
    }

    private static func runGridListMorphBench(
        _ controller: ApplicationController,
        probe: MainRunLoopTurnProbe,
        outputPath: String?
    ) async -> Bool {
        await measure(probe: probe, name: "00-calibration-60ms") {
            usleep(60_000)
            try? await Task.sleep(for: .milliseconds(50))
        }
        let callMetrics = await measureGridListMorphScenarios(controller, probe: probe)
        controller.apply(.closeHub)
        try? await Task.sleep(for: .milliseconds(250))

        let records = probe.summaryRecords()
        let calibration = records.first { $0["scenario"] as? String == "00-calibration-60ms" }
        let passed = (calibration?["maxMs"] as? Double ?? 0) >= 50
            && (callMetrics["clipboard"]?.count ?? 0) >= 4
            && (callMetrics["desk"]?.count ?? 0) >= 4
        return writeReport([
            "passed": passed,
            "reduceMotion": controller.islandHost.reduceMotion,
            "gridListMorphCallMs": callMetrics,
            "clipboardSpikes": probe.spikes(for: "13a-grid-list-morph-clipboard"),
            "deskSpikes": probe.spikes(for: "13b-grid-list-morph-desk"),
            "scenarios": records,
        ], to: outputPath) && passed
    }

    private static func measureGridListMorphScenarios(
        _ controller: ApplicationController,
        probe: MainRunLoopTurnProbe
    ) async -> [String: [Double]] {
        let seeded = await seedMorphAssets(controller)
        guard seeded else { return [:] }

        controller.apply(.openHub)
        try? await Task.sleep(for: .milliseconds(450))

        var clipboardCallMs: [Double] = []
        let originalClipboardMode = controller.clipboardStore.viewMode
        controller.appearanceState.selectedDynamicPluginTabID = nil
        controller.appearanceState.selectedHubTab = .clipboard
        controller.clipboardStore.viewMode = .list
        try? await Task.sleep(for: .milliseconds(450))

        await measure(probe: probe, name: "13a-grid-list-morph-clipboard") {
            let sequence: [(CollectionViewMode, Int)] = [
                (.grid, 560),
                (.list, 560),
                (.grid, 560),
                (.list, 140), // Mid-flight reversal at ~35%
                (.grid, 560),
                (.list, 560),
            ]
            for (targetMode, settleMs) in sequence {
                let t0 = ProcessInfo.processInfo.systemUptime
                controller.clipboardStore.viewMode = targetMode
                clipboardCallMs.append((ProcessInfo.processInfo.systemUptime - t0) * 1000.0)
                try? await Task.sleep(for: .milliseconds(settleMs))
            }
        }
        controller.clipboardStore.viewMode = originalClipboardMode

        var deskCallMs: [Double] = []
        let originalDeskMode = controller.deskStore.viewMode
        controller.appearanceState.selectedDynamicPluginTabID = nil
        controller.appearanceState.selectedHubTab = .desk
        controller.deskStore.viewMode = .list
        try? await Task.sleep(for: .milliseconds(450))

        await measure(probe: probe, name: "13b-grid-list-morph-desk") {
            let sequence: [(CollectionViewMode, Int)] = [
                (.grid, 560),
                (.list, 560),
                (.grid, 560),
                (.list, 140), // Mid-flight reversal at ~35%
                (.grid, 560),
                (.list, 560),
            ]
            for (targetMode, settleMs) in sequence {
                let t0 = ProcessInfo.processInfo.systemUptime
                controller.deskStore.viewMode = targetMode
                deskCallMs.append((ProcessInfo.processInfo.systemUptime - t0) * 1000.0)
                try? await Task.sleep(for: .milliseconds(settleMs))
            }
        }
        controller.deskStore.viewMode = originalDeskMode

        return [
            "clipboard": clipboardCallMs,
            "desk": deskCallMs,
        ]
    }

    private static func runDragLifecycleBench(
        _ controller: ApplicationController,
        probe: MainRunLoopTurnProbe,
        outputPath: String?
    ) async -> Bool {
        await measure(probe: probe, name: "00-calibration-60ms") {
            usleep(60_000)
            try? await Task.sleep(for: .milliseconds(50))
        }

        let plaqueCallMs = await measureDragLifecycleScenario(controller, probe: probe)

        controller.islandHost.collapseForExternalStage()
        controller.apply(.closeHub)
        try? await Task.sleep(for: .milliseconds(250))

        let records = probe.summaryRecords()
        let calibration = records.first { $0["scenario"] as? String == "00-calibration-60ms" }
        let dragScenario = records.first { $0["scenario"] as? String == "14-drag-lifecycle" }
        let dragP99 = dragScenario?["p99Ms"] as? Double ?? 999
        let dragMax = dragScenario?["maxMs"] as? Double ?? 999
        let passed = (calibration?["maxMs"] as? Double ?? 0) >= 50
            && plaqueCallMs.count == 24
            && dragP99 <= 16.0
            && dragMax <= 30.0
        return writeReport([
            "passed": passed,
            "reduceMotion": controller.islandHost.reduceMotion,
            "dragPlaqueRenderCallMs": plaqueCallMs,
            "spikes": probe.spikes(for: "14-drag-lifecycle"),
            "scenarios": records,
        ], to: outputPath) && passed
    }

    private static func measureDragLifecycleScenario(
        _ controller: ApplicationController,
        probe: MainRunLoopTurnProbe
    ) async -> [Double] {
        // Pre-warm Hub, Island Shelf compartment, and IconServices UTType icons once before timing
        // so `14-drag-lifecycle` isolates warm drag-interaction cost (matching `04b` / `07` / `13`).
        controller.apply(.openHub)
        controller.appearanceState.selectedDynamicPluginTabID = nil
        controller.appearanceState.selectedHubTab = .desk
        let host = controller.islandHost
        host.debugDispatchForProof(.toggleInvoked)
        try? await Task.sleep(for: .milliseconds(220))
        host.debugDispatchForProof(.expandRequested)
        try? await Task.sleep(for: .milliseconds(240))
        host.debugDispatchForProof(.compartmentSelected(.shelf))
        try? await Task.sleep(for: .milliseconds(180))
        _ = JadeFileIconCache.icon(for: .image)
        _ = JadeFileIconCache.icon(for: .plainText)
        _ = JadeFileIconCache.icon(for: .item)
        host.debugDispatchForProof(.escapePressed)
        try? await Task.sleep(for: .milliseconds(260))

        let sampleThumb: NSImage = {
            let size = NSSize(width: 160, height: 100)
            let image = NSImage(size: size)
            image.lockFocus()
            NSColor(srgbRed: 0.14, green: 0.56, blue: 0.42, alpha: 1.0).setFill()
            NSBezierPath(roundedRect: NSRect(origin: .zero, size: size), xRadius: 10, yRadius: 10).fill()
            image.unlockFocus()
            return image
        }()

        var plaqueCallMs: [Double] = []
        await measure(probe: probe, name: "14-drag-lifecycle") {
            // Phase 1: Mode A offscreen plaque renderer stress (24 mixed celadon / obsidian / stack plaques).
            probe.currentPhase = "plaque-render"
            let palettes: [(JadeSurfacePalette, Bool)] = [
                (.celadon, false),
                (.celadon, true),
                (.obsidianGold, true),
            ]
            let counts = [1, 3, 12]
            for idx in 0..<24 {
                let (palette, isDark) = palettes[idx % palettes.count]
                let itemCount = counts[idx % counts.count]
                let t0 = ProcessInfo.processInfo.systemUptime
                _ = JadeDragPlaqueRenderer.render(
                    JadeDragPlaqueSpec(
                        title: "WeavePivot Drag Sample #\(idx).png",
                        thumbnail: idx.isMultiple(of: 2) ? sampleThumb : nil,
                        icon: nil,
                        itemCount: itemCount,
                        palette: palette,
                        isDark: isDark
                    ),
                    scale: 2.0
                )
                plaqueCallMs.append((ProcessInfo.processInfo.systemUptime - t0) * 1000.0)
                try? await Task.sleep(for: .milliseconds(16))
            }

            // Phase 2: Mode A Island Shelf outbound lift -> settle (4 cycles).
            probe.currentPhase = "island-shelf-outbound"
            let syntheticShelfItem = IslandShelfItem(
                id: "bench-shelf-0",
                kind: .image,
                title: "Celadon Bench Capture.png",
                subtitle: "240 KB",
                assetUUID: UUID(),
                assetScope: .deskResident,
                previewText: nil,
                filePath: nil,
                isPinned: false,
                sourceBundleID: nil,
                sourceAppName: "WeavePivot"
            )
            let sourceView = NSView(frame: NSRect(x: 0, y: 0, width: 126, height: 136))
            host.debugDispatchForProof(.toggleInvoked)
            try? await Task.sleep(for: .milliseconds(200))
            host.debugDispatchForProof(.expandRequested)
            try? await Task.sleep(for: .milliseconds(220))
            host.debugDispatchForProof(.compartmentSelected(.shelf))
            try? await Task.sleep(for: .milliseconds(160))
            for _ in 0..<4 {
                _ = host.makeDraggingItem(for: syntheticShelfItem, in: sourceView)
                host.beginOutboundShelfDrag()
                try? await Task.sleep(for: .milliseconds(120))
                host.endOutboundShelfDrag()
                try? await Task.sleep(for: .milliseconds(120))
            }
            host.debugDispatchForProof(.escapePressed)
            try? await Task.sleep(for: .milliseconds(220))

            // Phase 3: Mode B Island inbound drag magnet -> zone switch -> liquid swallow drop (4 cycles).
            probe.currentPhase = "island-drag-in-drop"
            for cycle in 0..<4 {
                host.debugDispatchForProof(.dragApproached)
                try? await Task.sleep(for: .milliseconds(160))
                host.debugDispatchForProof(.dragHoverChanged(true))
                host.debugDispatchForProof(.dropZoneChanged(.desk))
                try? await Task.sleep(for: .milliseconds(100))
                host.debugDispatchForProof(.dropZoneChanged(.weft))
                try? await Task.sleep(for: .milliseconds(100))
                host.debugDispatchForProof(.dragDropped(fileCount: 2, summary: "Bench Drop #\(cycle)"))
                try? await Task.sleep(for: .milliseconds(220))
                host.debugDispatchForProof(.dragRetreated)
                try? await Task.sleep(for: .milliseconds(180))
            }
        }
        return plaqueCallMs
    }

    private static func seedMorphAssets(_ controller: ApplicationController) async -> Bool {
        let clipRepo = controller.clipboardStore.repository
        let deskRepo = controller.deskStore.repository
        guard let context = CGContext(
            data: nil, width: 800, height: 600, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return false }
        context.setFillColor(red: 0.16, green: 0.56, blue: 0.44, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 800, height: 600))
        guard let image = context.makeImage(),
              let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
            return false
        }
        let now = Date()
        do {
            for index in 0..<24 {
                let id = UUID()
                let timestamp = now.addingTimeInterval(-Double(index * 5))
                let text = "Jade Grid-List Morph sample #\(index): verifying 120Hz arc flight, stagger pacing, and mid-flight reversal."
                let isImage = index.isMultiple(of: 3)
                let location: PayloadStorageLocation
                if isImage {
                    _ = try await clipRepo.storeManagedBlob(id: id, data: png, fileExtension: "png")
                    location = .managedBlob(blobID: id, fileExtension: "png")
                } else {
                    location = .inlineText(text)
                }
                let asset = WeaveAsset(
                    id: id,
                    kind: isImage ? .image : .text,
                    scopes: [.clipboardHistory, .deskResident],
                    payloadLocation: location,
                    plainText: isImage ? nil : text,
                    contentFingerprint: "motion-morph-\(index)",
                    byteCount: Int64(isImage ? png.count : text.utf8.count),
                    createdAt: timestamp,
                    updatedAt: timestamp
                )
                _ = try await clipRepo.upsert(asset)
                if deskRepo !== clipRepo {
                    _ = try await deskRepo.upsert(asset)
                }
            }
        } catch {
            return false
        }
        await controller.clipboardStore.reload()
        await controller.deskStore.reload()
        return controller.clipboardStore.items.count >= 12 && controller.deskStore.items.count >= 12
    }

    /// Runs in visible AppKit windows with the automated controller's named pasteboard and memory stores.
    /// Values from the run-loop probe measure CPU-side stalls, independently of display presentation.
    private static func runScrollBench(
        _ controller: ApplicationController,
        probe: MainRunLoopTurnProbe,
        outputPath: String?
    ) async -> Bool {
        await measure(probe: probe, name: "00-calibration-60ms") {
            usleep(60_000)
            try? await Task.sleep(for: .milliseconds(50))
        }

        var travelByScenario: [String: Double] = [:]
        let weft = controller.weftHost
        weft.install(liveMonitoring: true)
        weft.updateAssets(makeSyntheticWeftAssets(count: 26))
        weft.reveal(ignoreFullScreenCheck: true)
        try? await Task.sleep(for: .milliseconds(650))
        if let panel = weft.panel, panel.isVisible, weft.maximumScrollOffset > 100 {
            let start = weft.scrollOffset
            let sign: Int32 = start < weft.maximumScrollOffset / 2 ? 1 : -1
            var scrolled = start
            await measure(probe: probe, name: "10-weft-wheel") {
                await driveScroll { _ in
                    guard let event = CGEvent(
                        scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2,
                        wheel1: 0, wheel2: sign * 8, wheel3: 0
                    ).flatMap(NSEvent.init(cgEvent:)) else { return }
                    panel.sendEvent(event)
                }
                try? await Task.sleep(for: .milliseconds(35))
                scrolled = weft.scrollOffset
            }
            travelByScenario["10-weft-wheel"] = Double(abs(scrolled - start))
        }
        weft.shutDown()

        let galleryIcons = CommandLine.arguments.contains("--motion-bench-gallery-icons")
        if !galleryIcons, await seedScrollHistory(controller) {
            controller.appearanceState.selectedHubTab = .clipboard
            controller.apply(.openHub)
            if let window = controller.windows.hub {
                let travel = await measureVerticalScroll(
                    in: window, named: "11-clipboard-mixed", distance: 1_750, probe: probe
                )
                travelByScenario.merge(travel, uniquingKeysWith: max)
            }
            controller.apply(.closeHub)
        }

        controller.apply(.openSettings)
        controller.appearanceState.requestedSettingsDestination = .designSystem
        if let window = controller.windows.settings {
            let scenario = galleryIcons ? "13-design-system-icons" : "12-design-system-components"
            let travel = await measureVerticalScroll(
                in: window, named: scenario, distance: galleryIcons ? 1_550 : 560, probe: probe
            )
            travelByScenario.merge(travel, uniquingKeysWith: max)
        }
        controller.apply(.closeSettings)

        let expected = galleryIcons
            ? ["10-weft-wheel", "13-design-system-icons-cold", "13-design-system-icons-return"]
            : ["10-weft-wheel", "11-clipboard-mixed-cold", "11-clipboard-mixed-return",
               "12-design-system-components-cold", "12-design-system-components-return"]
        let records = probe.summaryRecords()
        let calibration = records.first { $0["scenario"] as? String == "00-calibration-60ms" }
        let passed = expected.allSatisfy { travelByScenario[$0, default: 0] >= 100 }
            && (calibration?["maxMs"] as? Double ?? 0) >= 50
        return writeReport([
            "passed": passed,
            "expected": expected,
            "reduceMotion": weft.reduceMotion,
            "travelPoints": travelByScenario,
            "scenarios": records,
        ], to: outputPath) && passed
    }

    private static func driveScroll(update: (CGFloat) -> Void) async {
        let steps = 100
        let clock = ContinuousClock()
        let interval = Duration.microseconds(8_333)
        var next = clock.now
        for step in 1...steps {
            guard !Task.isCancelled else { return }
            update(CGFloat(step) / CGFloat(steps))
            next = max(next.advanced(by: interval), clock.now.advanced(by: .milliseconds(1)))
            try? await clock.sleep(until: next, tolerance: .zero)
        }
    }

    private static func measureVerticalScroll(
        in window: NSWindow, named name: String, distance: CGFloat, probe: MainRunLoopTurnProbe
    ) async -> [String: Double] {
        try? await Task.sleep(for: .milliseconds(750))
        guard window.isVisible, let root = window.contentView,
              let scroll = scrollViews(in: root).max(by: {
                  $0.bounds.width * $0.bounds.height < $1.bounds.width * $1.bounds.height
              }) else { return [:] }
        let clip = scroll.contentView
        let start = clip.bounds.origin
        let distance = min(distance, clip.documentRect.height - clip.bounds.height)
        guard distance >= 120 else { return [:] }
        let end = start.y + (clip.isFlipped ? distance : -distance)
        var travels: [String: Double] = [:]
        for (suffix, target) in [("cold", end), ("return", start.y)] {
            let from = clip.bounds.minY
            let scenario = "\(name)-\(suffix)"
            await measure(probe: probe, name: scenario) {
                await driveScroll { progress in
                    let origin = CGPoint(x: start.x, y: from + (target - from) * progress)
                    // Move the scrolling surface in-process. This exercises native clipping, lazy mounts
                    // and rendering without posting synthetic pointer events to the desktop.
                    clip.scroll(to: origin)
                    scroll.reflectScrolledClipView(clip)
                }
            }
            travels[scenario] = Double(abs(clip.bounds.minY - from))
        }
        return travels
    }

    private static func scrollViews(in view: NSView) -> [NSScrollView] {
        if view.isHidden || (view.layer?.opacity ?? 1) < 0.01 { return [] }
        if let scroll = view as? NSScrollView { return [scroll] }
        return view.subviews.flatMap { scrollViews(in: $0) }
    }

    private static func seedScrollHistory(_ controller: ApplicationController) async -> Bool {
        let store = controller.clipboardStore
        let repository = store.repository
        guard let context = CGContext(
            data: nil, width: 1_200, height: 900, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return false }
        context.setFillColor(red: 0.2, green: 0.5, blue: 0.4, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 1_200, height: 900))
        guard let image = context.makeImage(),
              let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
            return false
        }
        let now = Date()
        do {
            for index in 0..<95 {
                let id = UUID()
                let timestamp = now.addingTimeInterval(-Double(index))
                let text = "{\"fixture\":\"Clipboard scroll sample\",\"index\":\(index),\"values\":[0,1,2,3]}"
                let isImage = index.isMultiple(of: 3)
                let location: PayloadStorageLocation
                if isImage {
                    _ = try await repository.storeManagedBlob(id: id, data: png, fileExtension: "png")
                    location = .managedBlob(blobID: id, fileExtension: "png")
                } else {
                    location = .inlineText(text)
                }
                _ = try await repository.upsert(WeaveAsset(
                    id: id, kind: isImage ? .image : .text,
                    scopes: [.clipboardHistory], payloadLocation: location, plainText: isImage ? nil : text,
                    contentFingerprint: "motion-scroll-\(index)", byteCount: Int64(isImage ? png.count : text.utf8.count),
                    createdAt: timestamp, updatedAt: timestamp
                ))
            }
        } catch {
            return false
        }
        await store.reload()
        return store.items.count >= 30
    }

    private static func writeReport(_ payload: [String: Any], to path: String?) -> Bool {
        guard let path else { return true }
        do {
            let data = try JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys])
            try data.write(to: URL(fileURLWithPath: path), options: .atomic)
            return true
        } catch {
            return false
        }
    }

    private static func runTabSwitchBench(
        _ controller: ApplicationController,
        probe: MainRunLoopTurnProbe,
        outputPath: String?
    ) async -> Bool {
        let tabs: [ShellHubSidebarTab] = [.desk, .flow, .clipboard, .captures, .toolbox, .settings]
        await measure(probe: probe, name: "04a-shell-tab-cold") {
            controller.apply(.openHub)
            try? await Task.sleep(for: .milliseconds(350))
            for tab in tabs {
                probe.currentPhase = "tab-\(tab.rawValue)"
                controller.appearanceState.selectedDynamicPluginTabID = nil
                controller.appearanceState.selectedHubTab = tab
                try? await Task.sleep(for: .milliseconds(260))
            }
        }
        await measure(probe: probe, name: "04b-shell-tab-warm") {
            for _ in 0..<2 {
                for tab in tabs {
                    controller.appearanceState.selectedDynamicPluginTabID = nil
                    controller.appearanceState.selectedHubTab = tab
                    try? await Task.sleep(for: .milliseconds(260))
                }
            }
        }
        await measure(probe: probe, name: "04c-shell-tab-interrupt") {
            let rapidSequence: [ShellHubSidebarTab] = [.desk, .flow, .clipboard, .captures, .toolbox]
            for tab in rapidSequence {
                probe.currentPhase = "rapid-\(tab.rawValue)"
                controller.appearanceState.selectedDynamicPluginTabID = nil
                controller.appearanceState.selectedHubTab = tab
                try? await Task.sleep(for: .milliseconds(50))
            }
            try? await Task.sleep(for: .milliseconds(220))
            for delayMs in [50, 100] {
                controller.appearanceState.selectedHubTab = .clipboard
                try? await Task.sleep(for: .milliseconds(delayMs))
                controller.appearanceState.selectedHubTab = .desk
                try? await Task.sleep(for: .milliseconds(220))
            }
        }

        let settingsDestinations: [SettingsDestination] = [
            .general, .appearance, .island, .plugins, .shortcuts, .privacy, .about
        ]
        controller.apply(.openSettings)
        try? await Task.sleep(for: .milliseconds(420))
        await measure(probe: probe, name: "09a-settings-tab-cold") {
            for destination in settingsDestinations {
                probe.currentPhase = "cold-\(destination.accessibilityID)"
                controller.appearanceState.requestedSettingsDestination = destination
                try? await Task.sleep(for: .milliseconds(260))
            }
        }
        await measure(probe: probe, name: "09b-settings-tab-warm") {
            for round in 0..<2 {
                for destination in settingsDestinations {
                    probe.currentPhase = "warm-r\(round)-\(destination.accessibilityID)"
                    controller.appearanceState.requestedSettingsDestination = destination
                    try? await Task.sleep(for: .milliseconds(260))
                }
            }
        }
        await measure(probe: probe, name: "09c-settings-tab-interrupt") {
            let rapidDestinations: [SettingsDestination] = [.general, .appearance, .island, .plugins, .shortcuts]
            for destination in rapidDestinations {
                probe.currentPhase = "rapid-\(destination.accessibilityID)"
                controller.appearanceState.requestedSettingsDestination = destination
                try? await Task.sleep(for: .milliseconds(50))
            }
            try? await Task.sleep(for: .milliseconds(220))
            for delayMs in [50, 100] {
                probe.currentPhase = "reverse-\(delayMs)ms-to-appearance"
                controller.appearanceState.requestedSettingsDestination = .appearance
                try? await Task.sleep(for: .milliseconds(delayMs))
                probe.currentPhase = "reverse-\(delayMs)ms-back-general"
                controller.appearanceState.requestedSettingsDestination = .general
                try? await Task.sleep(for: .milliseconds(220))
            }
        }
        controller.apply(.closeHub)
        controller.apply(.closeSettings)
        try? await Task.sleep(for: .milliseconds(250))

        let payload: [String: Any] = [
            "mode": "tabs-only",
            "scenarios": probe.summaryRecords(),
            "shellTabWarmSpikes": probe.spikes(for: "04b-shell-tab-warm"),
            "shellTabInterruptSpikes": probe.spikes(for: "04c-shell-tab-interrupt"),
            "settingsTabColdSpikes": probe.spikes(for: "09a-settings-tab-cold"),
            "settingsTabWarmSpikes": probe.spikes(for: "09b-settings-tab-warm"),
            "settingsTabInterruptSpikes": probe.spikes(for: "09c-settings-tab-interrupt"),
        ]
        _ = writeReport(payload, to: outputPath)
        return true
    }

    private static func measure(
        probe: MainRunLoopTurnProbe,
        name: String,
        body: () async -> Void
    ) async {
        let id = signposter.makeSignpostID()
        let state = signposter.beginInterval("Scenario", id: id, "\(name, privacy: .public)")
        probe.beginScenario(name)
        await body()
        probe.endScenario(name)
        signposter.endInterval("Scenario", state)
        try? await Task.sleep(for: .milliseconds(180))
    }

    private static func makeSyntheticWeftAssets(count: Int) -> [WeaveAsset] {
        let now = Date()
        return (0..<count).map { i in
            let kind: AssetKind = switch i % 4 {
            case 0: .text
            case 1: .link
            case 2: .text
            default: .file
            }
            let text: String = switch i % 4 {
            case 0: "Celadon jade fluid motion note #\(i): verifying 120Hz frame pacing and hover shadow cost."
            case 1: "https://example.com/weavepivot/motion-bench/\(i)"
            case 2: "func springStep(x: Double, v: Double, dt: Double) -> (Double, Double) { return (x + v * dt, v * 0.92) }"
            default: "report-\(i).pdf"
            }
            return WeaveAsset(
                kind: kind,
                scopes: [.clipboardHistory],
                payloadLocation: kind == .file
                    ? .externalReference(bookmarkData: Data(), lastKnownPath: "/tmp/synthetic-bench-\(i).pdf")
                    : .inlineText(text),
                plainText: text,
                contentFingerprint: "bench-fp-\(i)",
                isPinned: i < 2,
                byteCount: Int64(text.utf8.count),
                createdAt: now.addingTimeInterval(Double(-i * 30)),
                updatedAt: now.addingTimeInterval(Double(-i * 30))
            )
        }
    }
}
#endif
