#if DEBUG
import AppKit
import CoreFoundation
import Darwin
import Foundation
import os
import SwiftUI
import WeavePluginKit
import WeaveKernelCore
import WeaveDesignSystem

@MainActor
private final class MainRunLoopTurnProbe {
    private var entryObserver: CFRunLoopObserver?
    private var exitObserver: CFRunLoopObserver?
    private var turnStartUptime: TimeInterval = 0
    private var activeScenario: String?
    private var samplesByScenario: [String: [Double]] = [:]
    private var windowBoundsByScenario: [String: (start: TimeInterval, end: TimeInterval)] = [:]

    init() {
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

    func stop() {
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
        samplesByScenario[name] = []
        let now = ProcessInfo.processInfo.systemUptime
        windowBoundsByScenario[name] = (start: now, end: now)
    }

    func endScenario(_ name: String) {
        let now = ProcessInfo.processInfo.systemUptime
        if let existing = windowBoundsByScenario[name] {
            windowBoundsByScenario[name] = (start: existing.start, end: now)
        }
        if activeScenario == name {
            activeScenario = nil
        }
    }

    func summaryRecords() -> [[String: Any]] {
        let budget120Hz = 1000.0 / 120.0
        let budget60Hz = 1000.0 / 60.0
        return samplesByScenario.keys.sorted().map { name in
            let raw = samplesByScenario[name] ?? []
            let sorted = raw.sorted()
            func percentile(_ p: Double) -> Double {
                guard !sorted.isEmpty else { return 0 }
                let idx = min(sorted.count - 1, max(0, Int(Double(sorted.count - 1) * p)))
                return sorted[idx]
            }
            let over1 = raw.filter { $0 > budget120Hz }
            let over2 = raw.filter { $0 > budget60Hz }
            let overBudgetTotal = over1.reduce(0.0) { $0 + ($1 - budget120Hz) }
            let bounds = windowBoundsByScenario[name] ?? (0, 0)
            return [
                "scenario": name,
                "durationSeconds": max(0, bounds.end - bounds.start),
                "startUptime": bounds.start,
                "endUptime": bounds.end,
                "turns": raw.count,
                "over1Frame120Hz": over1.count,
                "over2Frames120Hz": over2.count,
                "p50Ms": percentile(0.50),
                "p95Ms": percentile(0.95),
                "p99Ms": percentile(0.99),
                "maxMs": sorted.last ?? 0,
                "overBudgetTotalMs": overBudgetTotal,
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
        await measure(probe: probe, name: "04a-shell-tab-cold") {
            controller.apply(.openHub)
            try? await Task.sleep(for: .milliseconds(350))
            let tabs: [ShellHubSidebarTab] = [.desk, .flow, .clipboard, .captures, .toolbox, .settings]
            for tab in tabs {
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
            controller.apply(.openHub)
            try? await Task.sleep(for: .milliseconds(420))
            for _ in 0..<5 {
                let tOpen = ProcessInfo.processInfo.systemUptime
                controller.apply(.openSettings)
                portalOpenCallMs.append((ProcessInfo.processInfo.systemUptime - tOpen) * 1000.0)
                try? await Task.sleep(for: .milliseconds(440))

                let tClose = ProcessInfo.processInfo.systemUptime
                if let settingsWindow = controller.windows.settings {
                    settingsWindow.performClose(nil)
                } else {
                    controller.apply(.closeSettings)
                }
                portalCloseCallMs.append((ProcessInfo.processInfo.systemUptime - tClose) * 1000.0)
                try? await Task.sleep(for: .milliseconds(360))
            }
            for _ in 0..<4 {
                let tCloseHub = ProcessInfo.processInfo.systemUptime
                if let hubWindow = controller.windows.hub {
                    hubWindow.performClose(nil)
                } else {
                    controller.apply(.closeHub)
                }
                portalCloseCallMs.append((ProcessInfo.processInfo.systemUptime - tCloseHub) * 1000.0)
                try? await Task.sleep(for: .milliseconds(360))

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
            "themeSwitchCallMs": themeSwitchCallMs,
            "portalOpenCallMs": portalOpenCallMs,
            "portalCloseCallMs": portalCloseCallMs,
            "popoverPresentCallMs": popoverPresentCallMs,
            "popoverBreakdowns": popoverBreakdowns,
            "mistToggleCallMs": mistToggleCallMs,
            "settingsTabSwitchCallMs": settingsTabSwitchCallMs,
            "idleAfterBench": idleSamples,
        ]
        if let outputPath,
           let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: URL(fileURLWithPath: outputPath), options: .atomic)
        }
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
