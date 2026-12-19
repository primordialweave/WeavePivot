#if DEBUG
import AppKit
import Foundation
import os
import SwiftUI
import WeavePluginKit
import WeaveKernelCore
import WeaveDesignSystem

extension MotionBenchmarkHarness {
    static func runTabSwitchBench(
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

    static func measure(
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

    static func makeSyntheticWeftAssets(count: Int) -> [WeaveAsset] {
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
