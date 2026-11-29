#if DEBUG
import AppKit
import Foundation

@MainActor
enum ShellSmokeHarness {
    static func emit(_ record: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: record, options: [.sortedKeys]),
              let line = String(data: data, encoding: .utf8) else { return }
        print(line); fflush(stdout)
    }

    /// What the SwiftUI content of `window` draws right now, as raw bitmap bytes. The view draws
    /// itself into a bitmap in this process: not a screen capture, no permission involved.
    static func rendering(of window: NSWindow?) -> [UInt8]? {
        guard let view = window?.contentView, let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        guard let bytes = bitmap.bitmapData else { return nil }
        return Array(UnsafeBufferPointer(start: bytes, count: bitmap.bytesPerRow * bitmap.pixelsHigh))
    }

    /// Bytes that differ by more than rendering noise; nil when the two cannot be compared.
    static func difference(_ first: [UInt8]?, _ second: [UInt8]?) -> Int? {
        guard let first, let second, first.count == second.count else { return nil }
        let byteCount = first.count
        guard byteCount > 0 else { return 0 }
        return first.withUnsafeBytes { lhsRaw in
            second.withUnsafeBytes { rhsRaw in
                guard let lp = lhsRaw.baseAddress, let rp = rhsRaw.baseAddress else { return 0 }
                if memcmp(lp, rp, byteCount) == 0 { return 0 }
                var count = 0
                let wordCount = byteCount / 8
                let lw = lp.assumingMemoryBound(to: UInt64.self)
                let rw = rp.assumingMemoryBound(to: UInt64.self)
                let lb = lp.assumingMemoryBound(to: UInt8.self)
                let rb = rp.assumingMemoryBound(to: UInt8.self)
                var w = 0
                while w < wordCount {
                    if lw[w] != rw[w] {
                        let base = w &* 8
                        var j = 0
                        while j < 8 {
                            let a = lb[base &+ j]
                            let b = rb[base &+ j]
                            if (a >= b ? a &- b : b &- a) > 24 { count &+= 1 }
                            j &+= 1
                        }
                    }
                    w &+= 1
                }
                var tail = wordCount &* 8
                while tail < byteCount {
                    let a = lb[tail]
                    let b = rb[tail]
                    if (a >= b ? a &- b : b &- a) > 24 { count &+= 1 }
                    tail &+= 1
                }
                return count
            }
        }
    }
    static func run(_ controller: ApplicationController) async -> Bool {
        var passed = 0; var failed = 0
        func check(_ id: String, _ value: @autoclosure () -> Bool) {
            let ok = value(); ok ? (passed += 1) : (failed += 1)
            emit(["check": id, "status": ok ? "pass" : "fail"])
        }
        // SwiftUI redraws after the state change that caused it, so both helpers poll for up to 2 s.
        func settled(_ window: NSWindow?) async -> [UInt8]? {
            let start = ProcessInfo.processInfo.systemUptime
            var last = rendering(of: window)
            while ProcessInfo.processInfo.systemUptime - start < 2 {
                try? await Task.sleep(nanoseconds: 50_000_000)
                let next = rendering(of: window)
                if difference(last, next) == 0 { return next }
                last = next
            }
            return nil
        }
        func redraws(_ id: String, _ window: NSWindow?, from before: [UInt8]?) async {
            let start = ProcessInfo.processInfo.systemUptime
            var changed = 0
            while ProcessInfo.processInfo.systemUptime - start < 2 {
                changed = difference(before, rendering(of: window)) ?? 0
                if changed >= 200 { break }
                try? await Task.sleep(nanoseconds: 20_000_000)
            }
            emit(["rendering": id, "changedBytes": changed, "milliseconds": 1000 * (ProcessInfo.processInfo.systemUptime - start)])
            check(id, changed >= 200)
        }
        emit(["scope": "native M0 shell + injected target/actions; no feature/PoC/data services",
              "os": ProcessInfo.processInfo.operatingSystemVersionString,
              "bundleIdentifier": Bundle.main.bundleIdentifier ?? ""])
        check("status-entry-created", controller.menus.statusItem != nil)
        check("status-symbol-exists", controller.menus.statusItem?.button?.image != nil)
        check(
            "status-brand-template-metrics",
            controller.menus.statusItem?.button?.image?.isTemplate == true
                && controller.menus.statusItem?.button?.image?.size == NSSize(width: 20, height: 18)
        )
        check(
            "v01-feature-icons-bundled",
            ["wp-icon-island-hub", "wp-icon-weave-desk", "wp-icon-quick-collect", "wp-icon-capture-to-desk"].allSatisfy { assetName in
                guard let image = Bundle.main.image(forResource: NSImage.Name(assetName)) else { return false }
                image.isTemplate = true
                return image.isTemplate
            }
        )
        check("menu-toggle-island-item", controller.menus.item(.toggleIsland) != nil)
        check(
            "island-dormant-installed",
            controller.islandHost.isInstalled
                && controller.islandHost.context.state == .dormant
                && controller.islandHost.panelIgnoresMouseEvents
                && !controller.islandHost.panelIsKey
        )
        check(
            "island-toggle-compact",
            controller.menus.perform(.toggleIsland)
                && controller.islandHost.context.state == .compact
                && !controller.islandHost.panelIgnoresMouseEvents
        )
        check(
            "island-escape-dormant",
            controller.islandHost.handleEscape()
                && controller.islandHost.context.state == .dormant
                && controller.islandHost.panelIgnoresMouseEvents
                && !controller.islandHost.panelIsKey
        )
        await controller.activateCorePlugins()
        let deskSnapshot = await controller.pluginRegistry.snapshot(id: DeskPlugin.pluginID)
        let flowSnapshot = await controller.pluginRegistry.snapshot(id: FlowPlugin.pluginID)
        let clipboardSnapshot = await controller.pluginRegistry.snapshot(id: ClipboardPlugin.pluginID)
        let captureSnapshot = await controller.pluginRegistry.snapshot(id: CapturePlugin.pluginID)
        let toolboxSnapshot = await controller.pluginRegistry.snapshot(id: ArchiveConvertPlugin.pluginID)
        check(
            "clipboard-plugin-registered",
            clipboardSnapshot?.state == .active && controller.clipboardStore.isMemoryOnly && !controller.clipboardStore.broker.isRunning
        )
        check(
            "v02-core-plugins-active",
            deskSnapshot?.state == .active
                && flowSnapshot?.state == .active
                && clipboardSnapshot?.state == .active
                && captureSnapshot?.state == .active
                && toolboxSnapshot?.state == .active
                && !controller.captureCoordinator.hasActiveOverlays
        )
        check(
            "v02-feature-icons-bundled",
            WeaveFeatureIcon.allCases.allSatisfy { icon in
                Bundle.main.image(forResource: NSImage.Name(icon.assetName)) != nil
            }
        )
        await controller.applyWorkspaceProfile(.focusPresentation)
        let focusFlowSnapshot = await controller.pluginRegistry.snapshot(id: FlowPlugin.pluginID)
        await controller.applyWorkspaceProfile(.allRound)
        let restoredFlowSnapshot = await controller.pluginRegistry.snapshot(id: FlowPlugin.pluginID)
        check(
            "workspace-profile-focus-and-restore",
            focusFlowSnapshot?.state == .disabled
                && restoredFlowSnapshot?.state == .active
                && !controller.clipboardStore.mistEnabled
        )
        check(
            "menu-capture-region-item",
            controller.menus.item(.captureRegion)?.keyEquivalent == "6"
                && controller.menus.item(.captureRegion)?.keyEquivalentModifierMask.contains([.shift, .command]) == true
        )
        await controller.setPluginEnabled(false, pluginID: ClipboardPlugin.pluginID)
        let disabledSnapshot = await controller.pluginRegistry.snapshot(id: ClipboardPlugin.pluginID)
        await controller.setPluginEnabled(true, pluginID: ClipboardPlugin.pluginID)
        let reenabledSnapshot = await controller.pluginRegistry.snapshot(id: ClipboardPlugin.pluginID)
        check(
            "plugin-disable-stops-clipboard-broker-and-reenables",
            disabledSnapshot?.state == .disabled
                && !controller.clipboardStore.broker.isRunning
                && reenabledSnapshot?.state == .active
                && controller.isPluginEnabled(ClipboardPlugin.pluginID)
        )
        check(
            "brand-about-assets-bundled",
            NSImage(named: NSImage.Name("brand-weavepivot-mark-primary")) != nil
                && NSImage(named: NSImage.Name("brand-weavepivot-seal-vermilion")) != nil
                && NSImage(named: NSImage.Name("brand-weavepivot-wordmark-zh")) != nil
                && NSImage(named: NSImage.Name("brand-weavepivot-wordmark-en")) != nil
        )
        check(
            "ui-polish-eastern-assets-bundled",
            ["bg-bamboo-empty", "bg-celadon-empty", "bg-ink-wash-empty", "pattern-ruyi-cloud", "pattern-thread-divider"].allSatisfy {
                NSImage(named: NSImage.Name($0)) != nil
            }
        )
        let smokeShelfItem = IslandShelfItem(id: "smoke-shelf-1", kind: .text, title: "Smoke", subtitle: "5 B")
        controller.islandHost.updateShelf(items: [smokeShelfItem], thumbnails: [:], clipboardCount: 1, deskCount: 1)
        check(
            "ui-polish-island-shelf-sync",
            controller.islandHost.recentShelfItems == [smokeShelfItem]
                && controller.islandHost.clipboardTotalCount == 1
                && controller.islandHost.deskTotalCount == 1
        )
        // Verify Island refactor compartments, accent material sync, and mutual exclusion with Golden Weft.
        controller.islandHost.toggleFromUserAction()
        controller.islandHost.selectCompartment(.shelf)
        let shelfSelected = controller.islandHost.context.activeCompartment == .shelf
        controller.islandHost.selectCompartment(.activity)
        let activitySelected = controller.islandHost.context.activeCompartment == .activity
        controller.islandHost.selectCompartment(.hub)
        let hubSelected = controller.islandHost.context.activeCompartment == .hub
        check(
            "island-refactor-compartments",
            shelfSelected && activitySelected && hubSelected
                && controller.islandHost.accentMaterial == controller.accentMaterial
        )
        controller.weftHost.reveal(on: NSScreen.main, openSearch: false, ignoreFullScreenCheck: true)
        let islandCollapsedForWeft = controller.islandHost.context.state == .dormant
        controller.weftHost.dismiss()
        check("island-weft-mutual-exclusion", islandCollapsedForWeft)
        if let proofDir = ProcessInfo.processInfo.environment["WEAVE_ISLAND_PROOF_DIR"], !proofDir.isEmpty {
            await captureIslandVisualProofs(controller: controller, outputDir: proofDir)
        }
        controller.syncIslandShelf()
        check("settings-store-ephemeral-in-smoke", controller.settingsStore.mode == .ephemeral)
        check(
            "v03-workflow-store-ephemeral-and-seeded",
            controller.workflowStore.mode == .ephemeral && controller.workflowOrchestrator.workflows.count >= 3
        )
        let firstWorkflow = controller.workflowOrchestrator.workflows.first
        controller.islandHost.queryText = firstWorkflow?.name ?? ""
        let matchedWorkflowCommand = firstWorkflow.map { wf in
            controller.islandHost.searchHits.contains { $0.id == "flow.workflow.\(wf.id.uuidString)" }
        } ?? false
        controller.islandHost.queryText = ""
        check("v03-island-workflow-commands-registered", matchedWorkflowCommand)
        do {
            var executed: [IslandSearchHit] = []
            let host = IslandStageHost(
                localize: { $0 }, onOpenHub: {}, onOpenSettings: {},
                onSearchHitExecuted: { executed.append($0) }
            )
            defer { host.shutDown() }
            let id = UUID().uuidString
            host.registerSearchItems([
                IslandSearchItem(id: id, group: .clipboard, title: "Synthetic query", kindLabel: "text")
            ])
            host.toggleFromUserAction()
            host.queryText = "synthetic"
            let foundWhileExpanded = host.context.state == .expanded && host.searchHits.first?.id == id
            host.submitCurrentSearchSelection()
            check(
                "island-search-dispatches-without-claiming-collection",
                foundWhileExpanded && executed.map(\.id) == [id]
                    && host.context.state == .dormant && !host.context.holdsKey
                    && host.latestResultPreview == nil && host.context.resultSummary == nil
            )
        }
        let shortVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
        check("v10-bundle-short-version", shortVersion == "1.0.0")
        check(
            "v10-plugins-unified-version",
            controller.deskPlugin.manifest.version == "1.0.0"
                && controller.flowPlugin.manifest.version == "1.0.0"
                && controller.clipboardPlugin.manifest.version == "1.0.0"
                && controller.capturePlugin.manifest.version == "1.0.0"
                && controller.archiveConvertPlugin.manifest.version == "1.0.0"
        )
        let diagnosticJSON = await controller.buildDiagnosticJSON()
        let rawHomePrefix = "/" + "Users" + "/"
        check(
            "v10-redacted-diagnostics-clean",
            diagnosticJSON.contains("\"appVersion\" : \"1.0.0\"") && !diagnosticJSON.contains(rawHomePrefix)
        )
        check("thumbnail-service-memory-only-in-smoke", controller.thumbnailService.mode == .memoryOnly)
        let reservedScreenshotAttempt = controller.rebindShortcut(
            KeyCombination(keyCode: KeyCode.ansi4, modifiers: [.shift, .command]),
            for: .captureRegion
        )
        let shortcutRejectedSystemConflict: Bool
        if case .conflicted(_, .knownSystemReserved(.macOSScreenshotSelection)) = reservedScreenshotAttempt {
            shortcutRejectedSystemConflict = true
        } else {
            shortcutRejectedSystemConflict = false
        }
        check("shortcut-conflict-protection-active", shortcutRejectedSystemConflict)
        check("launch-has-no-shell-window", NSApp.windows.filter { $0 is ShellWindow && $0.isVisible }.isEmpty)
        check("native-open-action", controller.menus.perform(.openHub))
        let firstHub = controller.windows.hub
        check("hub-visible", firstHub?.isVisible == true)
        check("repeat-open-action", controller.menus.perform(.openHub))
        check("hub-window-reused", controller.windows.hub === firstHub)
        check("single-hub-window", NSApp.windows.filter { ($0 as? ShellWindow)?.kind == .hub && $0.isVisible }.count == 1)
        check("native-settings-action", controller.menus.perform(.settings))
        let firstSettings = controller.windows.settings
        check("settings-visible", firstSettings?.isVisible == true)
        check("repeat-settings-action", controller.menus.perform(.settings))
        check("settings-window-reused", controller.windows.settings === firstSettings)
        check("settings-key-equivalent", controller.menus.item(.settings)?.keyEquivalent == ",")
        check("quit-key-equivalent", controller.menus.item(.quit)?.keyEquivalent == "q")
        controller.apply(.chooseLanguage(.en))
        check("english-native-menu", controller.menus.item(.settings)?.title == "Settings…")
        check("english-settings-title", controller.windows.settings?.title == "Settings…")
        let englishHub = await settled(controller.windows.hub)
        let englishSettings = await settled(controller.windows.settings)
        controller.apply(.chooseLanguage(.zhHans))
        check("chinese-native-menu", controller.menus.item(.settings)?.title == "设置…")
        check("chinese-window-title", controller.windows.hub?.title == "织枢")
        await redraws("hub-view-follows-language", controller.windows.hub, from: englishHub)
        await redraws("settings-view-follows-language", controller.windows.settings, from: englishSettings)
        controller.apply(.closeHub)
        check("hub-close-keeps-app-running", controller.state.isRunning && controller.windows.hub?.isVisible == false)
        controller.apply(.openHub)
        check("reopen-reuses-hub", controller.windows.hub === firstHub && firstHub?.isVisible == true)
        controller.apply(.closeHub); controller.apply(.closeSettings)
        check("last-window-close-keeps-menu", controller.menus.statusItem != nil && controller.state.isRunning)
        for run in 1...3 {
            let start = ShellProcessMetrics.sample(); let wall = ProcessInfo.processInfo.systemUptime
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            let finish = ShellProcessMetrics.sample(); let elapsed = ProcessInfo.processInfo.systemUptime - wall
            var record: [String: Any] = ["idleSample": run, "seconds": elapsed, "processCPUPercent": 100 * (finish.cpu - start.cpu) / elapsed]
            if let resident = finish.residentBytes { record["residentBytes"] = resident }
            emit(record)
        }
        // Actual native Quit target/action before checking closed resources.
        check("native-quit-action", controller.menus.perform(.quit))
        check("quit-state-stopped", !controller.state.isRunning)
        check("quit-removed-status", controller.menus.statusItem == nil)
        check("quit-no-visible-shell-window", NSApp.windows.filter { $0 is ShellWindow && $0.isVisible }.isEmpty)
        check(
            "quit-torn-down-island",
            !controller.islandHost.isInstalled && !NSApp.windows.contains { $0 is IslandPanel && $0.isVisible }
        )
        await controller.deactivatePluginsForTeardown()
        let remainingActive = await controller.pluginRegistry.snapshots().filter(\.state.isActive)
        check(
            "quit-deactivated-plugins",
            remainingActive.isEmpty
                && !controller.clipboardStore.broker.isRunning
                && controller.captureCoordinator.activePinnedWindowCount == 0
        )
        check("capture-pin-zero-at-teardown", controller.captureCoordinator.activePinnedWindowCount == 0)
        emit(["total": passed + failed, "passed": passed, "failed": failed, "skipped": 0])
        return failed == 0
    }

    /// Captures offscreen PNG snapshots of every refactored Weave Island state/compartment when
    /// `WEAVE_ISLAND_PROOF_DIR` is set during Debug `--smoke` visual verification.
    private static func captureIslandVisualProofs(controller: ApplicationController, outputDir: String) async {
        let dirURL = URL(fileURLWithPath: outputDir, isDirectory: true)
        try? FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)

        guard let islandWindow = NSApp.windows.first(where: { $0 is IslandPanel }) else { return }

        let sampleThumb: NSImage = {
            let img = NSImage(size: NSSize(width: 120, height: 80))
            img.lockFocus()
            NSGradient(starting: NSColor(calibratedRed: 0.08, green: 0.34, blue: 0.28, alpha: 1),
                       ending: NSColor(calibratedRed: 0.25, green: 0.68, blue: 0.54, alpha: 1))?
                .draw(in: NSRect(x: 0, y: 0, width: 120, height: 80), angle: 35)
            NSColor.white.withAlphaComponent(0.9).setFill()
            NSBezierPath(roundedRect: NSRect(x: 16, y: 24, width: 88, height: 32), xRadius: 8, yRadius: 8).fill()
            img.unlockFocus()
            return img
        }()

        let sampleItems: [IslandShelfItem] = [
            IslandShelfItem(
                id: "proof-img",
                kind: .image,
                title: "LiquidGlass-Spec.png",
                subtitle: "248 KB",
                assetUUID: UUID(),
                previewText: nil,
                filePath: nil,
                isPinned: true,
                sourceBundleID: "com.apple.Preview",
                sourceAppName: "Preview"
            ),
            IslandShelfItem(
                id: "proof-text",
                kind: .text,
                title: "WeavePivot 架构备忘",
                subtitle: "1.2 KB",
                assetUUID: UUID(),
                previewText: "三舱结构：枢台 · 货架 · 动态；顶部刘海纯光学黑领口。",
                filePath: nil,
                isPinned: false,
                sourceBundleID: "com.apple.Notes",
                sourceAppName: "Notes"
            ),
            IslandShelfItem(
                id: "proof-link",
                kind: .link,
                title: "developer.apple.com/design",
                subtitle: "28 B",
                assetUUID: UUID(),
                previewText: "https://developer.apple.com/design/human-interface-guidelines",
                filePath: nil,
                isPinned: false,
                sourceBundleID: "com.apple.Safari",
                sourceAppName: "Safari"
            ),
            IslandShelfItem(
                id: "proof-file",
                kind: .file,
                title: "Release-Checklist.pdf",
                subtitle: "3.1 MB",
                assetUUID: UUID(),
                previewText: nil,
                filePath: "/Users/example/Documents/Release-Checklist.pdf",
                isPinned: false,
                sourceBundleID: "com.apple.finder",
                sourceAppName: "Finder"
            ),
        ]

        let host = controller.islandHost
        host.updateShelf(
            items: sampleItems,
            thumbnails: ["proof-img": sampleThumb],
            sourceIcons: [:],
            clipboardCount: 28,
            deskCount: 9
        )
        host.updatePasteQueue(active: true, count: 3, mode: .fifo)
        let runningRecord = TaskRecord(
            id: UUID(),
            kind: "archive.convertImages",
            state: .running,
            progress: 0.64,
            isCancellable: true
        )
        host.updateTasks([TaskProgressDisplayModel(record: runningRecord, title: "格式转换")])

        func dump(_ name: String) async {
            try? await Task.sleep(nanoseconds: 280_000_000)
            islandWindow.contentView?.layoutSubtreeIfNeeded()
            islandWindow.displayIfNeeded()
            guard let view = islandWindow.contentView,
                  let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
            view.cacheDisplay(in: view.bounds, to: rep)
            if let png = rep.representation(using: .png, properties: [:]) {
                try? png.write(to: dirURL.appendingPathComponent("\(name).png"))
            }
        }

        // 1. Compact state (persistent search bar + quick action icons)
        host.collapseForExternalStage()
        host.toggleFromUserAction()
        await dump("island-01-compact")

        // 2. Expanded: Hub compartment
        host.selectCompartment(.hub)
        await dump("island-02-expanded-hub")

        // 3. Expanded: Shelf compartment (rich cards + outbound drag badges)
        host.selectCompartment(.shelf)
        await dump("island-03-expanded-shelf")

        // 4. Expanded: Activity compartment (paste queue + active task row)
        host.selectCompartment(.activity)
        await dump("island-04-expanded-activity")

        // 5. Dual-Zone Drop Dock (SIG-05)
        host.collapseForExternalStage()
        host.debugDispatchForProof(.dragApproached)
        host.debugDispatchForProof(.dropZoneChanged(.weft))
        await dump("island-05-drop-dock")
        host.debugDispatchForProof(.dragRetreated)

        // 6. Result state with thumbnail + Copy/Pin/Open strip
        host.triggerDeliberateCollect(
            summary: "LiquidGlass-Spec.png",
            sourcePoint: nil,
            sourceScreenID: nil,
            assetUUID: UUID(),
            kind: .image,
            thumbnail: sampleThumb,
            isPinned: false
        )
        await dump("island-06-result")

        // Restore clean dormant state before idle CPU sampling.
        host.updatePasteQueue(active: false, count: 0, mode: .fifo)
        host.updateTasks([])
        host.collapseForExternalStage()
        try? await Task.sleep(nanoseconds: 200_000_000)
    }
}
#endif
