#if DEBUG
import AppKit
import CryptoKit
import Foundation
import SwiftUI
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveFlowEngine
import WeaveDesignSystem
import WeaveMediaUI
import WeaveArchiveConvertPlugin
import WeaveCalendarPlugin
import WeaveCapturePlugin
import WeaveClipboardPlugin
import WeaveDeskPlugin
import WeaveFlowPlugin
import WeaveMediaControlPlugin
import WeaveQuickNotePlugin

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
        func waitUntil(timeoutSeconds: TimeInterval = 2.0, _ predicate: () -> Bool) async -> Bool {
            if predicate() { return true }
            let start = ProcessInfo.processInfo.systemUptime
            while ProcessInfo.processInfo.systemUptime - start < timeoutSeconds {
                try? await Task.sleep(nanoseconds: 20_000_000)
                if predicate() { return true }
            }
            return predicate()
        }
        emit(["scope": "native M0 shell + injected target/actions; no feature/PoC/data services",
              "os": ProcessInfo.processInfo.operatingSystemVersionString,
              "bundleIdentifier": Bundle.main.bundleIdentifier ?? ""])
        check("status-entry-created",
              controller.menus.statusItem != nil && controller.menus.statusItem?.menu == nil
                  && !controller.menus.jadeStatusEntries().isEmpty
                  && controller.menus.controlCenterRightClickEntries().count >= 5)
        // Wait briefly for WindowServer to position the NSStatusBarWindow onto a live screen before programmatic click.
        _ = await waitUntil(timeoutSeconds: 3.0) { controller.menus.statusItemButtonScreenRect() != nil }
        controller.menus.statusItem?.button?.performClick(nil)
        check("status-entry-click-presents-jade-menu",
              controller.menus.isControlCenterPopoverVisible && JadePopoverPresenter.shared.isVisible)
        JadePopoverPresenter.shared.dismiss()
        check("status-symbol-exists", controller.menus.statusItem?.button?.image != nil)
        check(
            "status-brand-template-metrics",
            controller.menus.statusItem?.button?.image?.isTemplate == true
                && controller.menus.statusItem?.button?.image?.size == NSSize(width: 20, height: 18)
        )
        check(
            "v01-jade-module-icons-ready",
            [JadeIconName.weaveIsland, .desk, .saveToDesk, .capture].allSatisfy { icon in
                JadeIconScene.forIcon(icon, progress: 0.0).hasGeometry
                    && JadeIconScene.forIcon(icon, progress: 1.0).hasGeometry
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
        await controller.waitUntilStorageReady()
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
        // Exercise the compiled catalogs and ShellL10n table routing, including titles supplied by descriptors.
        let plugins = await controller.pluginRegistry.snapshots()
        let widgets = await controller.pluginRegistry.activeIslandWidgetDescriptors()
        let commands = await controller.pluginRegistry.activeQuickCommands()
        var nameKeys = Set(plugins.map(\.manifest.displayNameKey))
        nameKeys.formUnion((IslandSystemWidgetID.allDescriptors + widgets).map(\.displayNameKey))
        nameKeys.formUnion(commands.map(\.titleKey))
        for language in [ShellLanguage.zhHans, .en] {
            let missing = nameKeys.filter { key in
                let name = ShellL10n.text(key, language: language)
                return name == key || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
            if !missing.isEmpty {
                emit(["language": language.rawValue, "missingNameKeys": missing.sorted()])
            }
            check("plugin-widget-command-names-\(language.rawValue)", missing.isEmpty)
        }
        let flowID = FlowPlugin.pluginID
        check("plugin-menu-bar-pin-default-off",
              controller.canPinPluginToMenuBar(flowID) && !controller.isPluginPinnedToMenuBar(flowID)
                  && controller.menus.pinnedStatusItem(for: flowID) == nil)
        let smokeWorkflow = controller.workflowOrchestrator.createNewWorkflow(name: "Smoke menu workflow")
        await controller.flowPlugin.refreshMenuBarSnapshot()
        let didPinFlow = await controller.setPluginPinnedToMenuBar(true, pluginID: flowID)
        let pinnedItem = controller.menus.pinnedStatusItem(for: flowID)
        let didRepeatPin = await controller.setPluginPinnedToMenuBar(true, pluginID: flowID)
        let didRejectUnsupported = await controller.setPluginPinnedToMenuBar(true, pluginID: CapturePlugin.pluginID) == false
        check("plugin-menu-bar-pin-creates-one-template",
              didPinFlow && didRepeatPin && didRejectUnsupported && pinnedItem != nil
                  && controller.menus.pinnedStatusItem(for: flowID) === pinnedItem
                  && pinnedItem?.button?.image?.isTemplate == true && pinnedItem?.menu == nil)
        let command = controller.menus.pinnedMenuSelection(for: flowID, itemID: "flow.run.\(smokeWorkflow.id.uuidString)")
        controller.workflowOrchestrator.stageInlineText("  Smoke menu workflow input  ")
        if let command {
            await controller.executePinnedPluginMenuBarItem(command)
        }
        let workflowRan = controller.workflowOrchestrator.runHistory.contains {
            $0.workflowID == smokeWorkflow.id && $0.state == .succeeded
        }
        check("plugin-menu-bar-runs-seeded-flow-command", workflowRan)
        controller.setMistEnabled(true)
        let hiddenInMist = controller.menus.pinnedStatusItem(for: flowID) == nil
            && command?.access.isValid == false && controller.isPluginPinnedToMenuBar(flowID)
        controller.setMistEnabled(false)
        await controller.refreshPinnedPluginMenus()
        let restoredAfterMist = controller.menus.pinnedStatusItem(for: flowID) != nil
        await controller.setPluginEnabled(false, pluginID: flowID)
        let hiddenWhileDisabled = controller.menus.pinnedStatusItem(for: flowID) == nil
            && controller.isPluginPinnedToMenuBar(flowID)
        await controller.setPluginEnabled(true, pluginID: flowID)
        let restoredAfterEnable = controller.menus.pinnedStatusItem(for: flowID) != nil
        let didUnpin = await controller.setPluginPinnedToMenuBar(false, pluginID: flowID)
        check("plugin-menu-bar-temporary-hide-and-unpin",
              hiddenInMist && restoredAfterMist && hiddenWhileDisabled && restoredAfterEnable && didUnpin
                  && controller.menus.pinnedStatusItem(for: flowID) == nil)
        controller.workflowOrchestrator.clearStagedInputs()
        controller.workflowOrchestrator.deleteWorkflow(id: smokeWorkflow.id)
        check(
            "v02-jade-module-icons-ready",
            [JadeIconName.weaveIsland, .desk, .flow, .saveToDesk, .capture, .clipboard, .presets, .checkCircle].allSatisfy { icon in
                JadeIconScene.forIcon(icon, progress: 0.0).hasGeometry
                    && JadeIconScene.forIcon(icon, progress: 1.0).hasGeometry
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
        await controller.setPluginEnabled(false, pluginID: CapturePlugin.pluginID)
        let captureDisabledShortcut = controller.islandHost.shortcutStatuses[.captureRegion]
        let captureSettingsHidden = !controller.activePluginSettingsDescriptors.contains { $0.pluginID == CapturePlugin.pluginID }
        let capturePermissionCleared = !controller.permissionAuditEntries.contains { $0.permission == .screenRecording }
        await controller.setPluginEnabled(true, pluginID: CapturePlugin.pluginID)
        let captureRestoredSettings = controller.activePluginSettingsDescriptors.contains { $0.pluginID == CapturePlugin.pluginID }
        let captureRestoredPermission = controller.permissionAuditEntries.contains { $0.permission == .screenRecording }
        check(
            "plugin-disable-releases-shortcuts-and-updates-settings",
            captureDisabledShortcut == .unassigned
                && captureSettingsHidden
                && capturePermissionCleared
                && captureRestoredSettings
                && captureRestoredPermission
        )
        let smokeSecretEphemeral = controller.pluginSecretStore.mode == .ephemeral
        let smokeNetAuthEmptyBefore = controller.authorizedNetworkPluginSnapshots().isEmpty
        controller.updatePluginNetworkAuthorization(
            PluginNetworkAuthorization(isEnabled: true, approvedDomains: ["api.open-meteo.com"]),
            for: "smoke.adr026.probe"
        )
        let smokeNetAuthPersisted = controller.pluginNetworkAuthorization(for: "smoke.adr026.probe").isEnabled
        controller.revokeAllPluginNetworkAuthorizations()
        let smokeNetAuthRevoked = !controller.pluginNetworkAuthorization(for: "smoke.adr026.probe").isEnabled
        check(
            "adr026-network-opt-in-privacy-center-and-ephemeral-secrets",
            smokeSecretEphemeral && smokeNetAuthEmptyBefore && smokeNetAuthPersisted && smokeNetAuthRevoked
        )
        let smokeCatalogEphemeral = controller.pluginCatalogStore.mode == .ephemeral
        let smokeSigningKey = Curve25519.Signing.PrivateKey()
        let smokeTrustedKey = PluginCatalogTrustedKey(
            id: "smoke.ed25519",
            label: "Smoke Key",
            publicKeyBase64: smokeSigningKey.publicKey.rawRepresentation.base64EncodedString()
        )
        let smokeCatalogPayload = PluginCatalogPayload(
            catalogID: "smoke.catalog",
            title: "Smoke Signed Catalog",
            entries: []
        )
        var smokeCatalogVerified = false
        if let signed = try? PluginCatalogVerifier.sign(
            payload: smokeCatalogPayload,
            signingKeyID: smokeTrustedKey.id,
            privateKey: smokeSigningKey
        ),
           let data = try? JSONEncoder().encode(signed) {
            try? await controller.addTrustedCatalogKey(smokeTrustedKey)
            if let verified = try? await controller.pluginCatalogStore.importSignedCatalog(data: data) {
                smokeCatalogVerified = verified.id == "smoke.catalog"
            }
            try? await controller.removeVerifiedPluginCatalog(id: "smoke.catalog")
            try? await controller.removeTrustedCatalogKey(id: smokeTrustedKey.id)
        }
        check(
            "adr026-phase3-catalog-store-ephemeral-and-ed25519-verify",
            smokeCatalogEphemeral && smokeCatalogVerified
                && controller.verifiedPluginCatalogs.isEmpty
                && controller.trustedCatalogKeys.isEmpty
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
            let topPinned = await captureIslandVisualProofs(controller: controller, outputDir: proofDir)
            check("island-compartment-rendered-top-edge", topPinned)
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

            // Verify Mist Shield clears pre-existing Island search query (`MT-21`)
            // and open Golden Weft is not dismissed by Island's drag magnet (`MT-18`).
            host.toggleFromUserAction()
            host.queryText = "synthetic"
            host.setMistEnabled(true)
            let mistClearedIslandQuery = host.mistEnabled && host.queryText.isEmpty && host.searchHits.isEmpty
            host.setMistEnabled(false)
            host.collapseForExternalStage()
            check("island-mist-clears-preexisting-query", mistClearedIslandQuery)

            // Verify Island retained search keeps synchronous catalog hits during the 150ms debounce (no command-only flash).
            let previousRetainedSearch = host.onSearchRetainedAssets
            let instantClipID = UUID().uuidString
            let archivedClipID = UUID().uuidString
            host.registerSearchItems([
                IslandSearchItem(id: instantClipID, group: .clipboard, title: "Alpha Instant", body: "alpha-smoke", kindLabel: "text")
            ])
            host.onSearchRetainedAssets = { _, masked in
                [
                    IslandSearchHit(id: instantClipID, group: .clipboard, displayTitle: "Alpha Instant", detailLabel: "text", isRedacted: masked),
                    IslandSearchHit(id: archivedClipID, group: .clipboard, displayTitle: "Alpha Archived", detailLabel: "text", isRedacted: masked)
                ]
            }
            host.toggleFromUserAction()
            host.queryText = "alpha-smoke"
            let immediateHitPreserved = host.searchHits.map(\.id) == [instantClipID]
            // The retained search task owns the debounce and publishes its results before it completes.
            await host.retainedSearchTask?.value
            let retainedHitsMerged = host.searchHits.prefix(2).map(\.id) == [instantClipID, archivedClipID]
            host.queryText = ""
            host.onSearchRetainedAssets = previousRetainedSearch
            host.collapseForExternalStage()
            if !immediateHitPreserved || !retainedHitsMerged {
                emit([
                    "diagnostic": "island-search-keeps-instant-hits-during-debounce",
                    "immediateHitPreserved": immediateHitPreserved,
                    "retainedHitsMerged": retainedHitsMerged
                ])
            }
            check("island-search-keeps-instant-hits-during-debounce", immediateHitPreserved && retainedHitsMerged)

            let previousWeftDismiss = host.onWeftDismissRequested
            var weftDismissRequests = 0
            host.onWeftDismissRequested = { [weak host] in
                weftDismissRequests += 1
                host?.setWeftVisible(false)
            }
            host.setWeftVisible(true)
            host.handleDragSignal(.approached, now: 10.0)
            let yieldedToOpenWeft = weftDismissRequests == 0 && !host.context.isDragMagnetActive
            host.setWeftVisible(false)
            host.handleDragSignal(.approached, now: 11.0)
            let activatedWhenWeftClosed = host.context.isDragMagnetActive
            host.handleDragSignal(.retreated, now: 12.0)
            check("island-yields-external-drag-to-open-weft", yieldedToOpenWeft && activatedWhenWeftClosed)

            // Verify two-finger downward pull from dormant works directly while Golden Weft is open (no prior click).
            weftDismissRequests = 0
            host.setWeftVisible(true)
            let upwardIgnored = !host.handleVerticalScrollSample(.init(isBeganOrMayBegin: true, deltaY: -12))
                && !host.handleVerticalScrollSample(.init(isEndedOrCancelled: true))
                && weftDismissRequests == 0
                && host.isWeftVisible
            let beganPull = host.handleVerticalScrollSample(.init(isBeganOrMayBegin: true, deltaY: 14))
            let pullMatchesMotionPreference = if host.reduceMotion {
                host.motion.pullDeltaY == 0 && host.motion.pullWidthDelta == 0
            } else {
                host.motion.pullDeltaY > 0 && host.motion.pullWidthDelta >= 0
            }
            let weftDismissedOnStretch = beganPull
                && weftDismissRequests == 1
                && !host.isWeftVisible
                && host.isVerticalGestureActive
            _ = host.handleVerticalScrollSample(.init(deltaY: 28))
            _ = host.handleVerticalScrollSample(.init(isEndedOrCancelled: true))
            let openedCompact = host.context.state == .compact
                && host.context.holdsKey
                && !host.isVerticalGestureActive
                && host.motion.pullDeltaY == 0
            _ = host.handleVerticalScrollSample(.init(isBeganOrMayBegin: true, deltaY: -18))
            _ = host.handleVerticalScrollSample(.init(deltaY: -24))
            _ = host.handleVerticalScrollSample(.init(isEndedOrCancelled: true))
            let pushedClosed = host.context.state == .dormant

            host.setWeftVisible(true)
            _ = host.handleVerticalScrollSample(.init(isBeganOrMayBegin: true, deltaY: 48))
            _ = host.handleVerticalScrollSample(.init(deltaY: 46))
            _ = host.handleVerticalScrollSample(.init(isEndedOrCancelled: true))
            let deepPulledExpanded = host.context.state == .expanded && !host.isWeftVisible && weftDismissRequests == 2
            _ = host.handleEscape()

            _ = host.handleVerticalScrollSample(.init(isBeganOrMayBegin: true, deltaY: 14))
            _ = host.handleVerticalScrollSample(.init(isEndedOrCancelled: true))
            let partialCancelled = host.context.state == .dormant
                && !host.isVerticalGestureActive
                && host.motion.pullDeltaY == 0

            host.onWeftDismissRequested = previousWeftDismiss
            let verticalPullPassed = upwardIgnored && weftDismissedOnStretch && pullMatchesMotionPreference
                && openedCompact && pushedClosed && deepPulledExpanded && partialCancelled
            if !verticalPullPassed {
                emit([
                    "diagnostic": "island-vertical-pull-dismisses-open-weft-and-opens",
                    "reduceMotion": host.reduceMotion,
                    "upwardIgnored": upwardIgnored,
                    "weftDismissedOnStretch": weftDismissedOnStretch,
                    "pullMatchesMotionPreference": pullMatchesMotionPreference,
                    "openedCompact": openedCompact,
                    "pushedClosed": pushedClosed,
                    "deepPulledExpanded": deepPulledExpanded,
                    "partialCancelled": partialCancelled
                ])
            }
            check("island-vertical-pull-dismisses-open-weft-and-opens", verticalPullPassed)
        }
        do {
            // Verify Phase 2 IslandPreferences, unique quick-action icons, resolved titles, capture stealth sharingType, and live preview lock on the live controller.islandHost.
            let liveHost = controller.islandHost
            let quickIcons = IslandQuickActionID.allCases.map(\.jadeIcon)
            let uniqueQuickIcons = Set(quickIcons).count == IslandQuickActionID.allCases.count
            let quickTitlesResolved = IslandQuickActionID.allCases.allSatisfy { action in
                let resolved = controller.text(action.titleKey)
                return !resolved.isEmpty && resolved != action.titleKey
            }
            controller.applyIslandScenarioPreset(.powerCollector)
            let powerApplied = liveHost.islandPreferences.sizePreset == .spacious
                && liveHost.islandPreferences.clickAction == .openExpanded
                && liveHost.islandPreferences.quickActionIDs.count == 5
            controller.updateIslandPreferences { $0.hideInScreenCaptureAndSharing = true }
            let captureHidden = liveHost.panelSharingType == .none
            controller.updateIslandPreferences { $0.hideInScreenCaptureAndSharing = false }
            let captureRestored = liveHost.panelSharingType == .readOnly

            liveHost.setLivePreviewMode(.expanded)
            let previewLockedExpanded = liveHost.livePreviewMode == .expanded
                && liveHost.context.state == .expanded
                && !liveHost.panelIsKey
            liveHost.setLivePreviewMode(.dropDock)
            let previewDropDock = liveHost.context.state == .awake && liveHost.context.isDragMagnetActive
            liveHost.setLivePreviewMode(.sneakPeek)
            let previewSneakPeek = liveHost.context.state == .result
            liveHost.setLivePreviewMode(.off)
            let previewCleanExit = liveHost.livePreviewMode == .off && liveHost.context.state == .dormant

            controller.resetIslandPreferencesToDefaults()
            let resetClean = liveHost.islandPreferences == .defaults && liveHost.surfaceStyle == .obsidianGlass
            let phase2Passed = uniqueQuickIcons && quickTitlesResolved && powerApplied
                && captureHidden && captureRestored && previewLockedExpanded
                && previewDropDock && previewSneakPeek && previewCleanExit && resetClean
            if !phase2Passed {
                emit([
                    "islandPhase2Diagnostics": [
                        "uniqueQuickIcons": uniqueQuickIcons,
                        "quickTitlesResolved": quickTitlesResolved,
                        "powerApplied": powerApplied,
                        "captureHidden": captureHidden,
                        "captureRestored": captureRestored,
                        "previewLockedExpanded": previewLockedExpanded,
                        "previewDropDock": previewDropDock,
                        "previewSneakPeek": previewSneakPeek,
                        "previewCleanExit": previewCleanExit,
                        "resetClean": resetClean
                    ]
                ])
            }
            check("island-phase2-preferences-preview-and-capture-stealth", phase2Passed)

            // Verify Phase 3 GPU JadeBorderBeam activation, GlassEffectContainer satellite orb morph & tap,
            // and WorkspaceProfile / CustomWorkspaceProfile <-> Weave Island lossless linkage + restore.
            controller.updateIslandPreferences {
                $0.surfaceStyle = .celadonLustre
                $0.rimPalette = .followAccent
            }
            let preProfileIsland = liveHost.islandPreferences
            await controller.applyWorkspaceProfile(.focusPresentation)
            let focusLinked = liveHost.surfaceStyle == .pureObsidian
                && liveHost.islandPreferences.hoverAction == .rimShimmerOnly
                && liveHost.islandPreferences.hideInScreenCaptureAndSharing
                && liveHost.panelSharingType == .none
            await controller.applyWorkspaceProfile(.allRound)
            let allRoundRestored = liveHost.islandPreferences == preProfileIsland
                && liveHost.surfaceStyle == .celadonLustre
                && liveHost.panelSharingType == .readOnly

            let customProfile = controller.saveCurrentAsCustomWorkspaceProfile(
                name: "Smoke Keynote",
                islandScenario: .powerCollector,
                hidesIslandInScreenCapture: true
            )
            var customLinked = false
            if let customProfile {
                await controller.applyCustomWorkspaceProfile(customProfile)
                customLinked = liveHost.islandPreferences.sizePreset == .spacious
                    && liveHost.islandPreferences.quickActionIDs.count == 5
                    && liveHost.panelSharingType == .none
                controller.deleteCustomWorkspaceProfile(id: customProfile.id)
            }
            await controller.applyWorkspaceProfile(.allRound)
            controller.resetIslandPreferencesToDefaults()

            liveHost.setActiveTaskCount(2)
            let beamAndSatelliteActive = liveHost.showsJadeBorderBeam
                && liveHost.activeSatelliteBadge == .activeTask(count: 2)
                && (liveHost.activeSatelliteCanvasRect?.maxX ?? .greatestFiniteMagnitude) <= liveHost.layout.panelFrame.width - 4
            liveHost.handleSatelliteTap()
            let satelliteExpandedToActivity = liveHost.context.state == .expanded
                && liveHost.context.activeCompartment == .activity
                && liveHost.activeSatelliteCanvasRect == nil
            _ = liveHost.handleEscape()
            liveHost.setActiveTaskCount(0)
            let beamClearedOnIdle = !liveHost.showsJadeBorderBeam && liveHost.activeSatelliteBadge == nil

            let phase3Passed = focusLinked && allRoundRestored && customLinked
                && beamAndSatelliteActive && satelliteExpandedToActivity && beamClearedOnIdle
            if !phase3Passed {
                emit([
                    "islandPhase3Diagnostics": [
                        "focusLinked": focusLinked,
                        "allRoundRestored": allRoundRestored,
                        "customLinked": customLinked,
                        "beamAndSatelliteActive": beamAndSatelliteActive,
                        "satelliteExpandedToActivity": satelliteExpandedToActivity,
                        "beamClearedOnIdle": beamClearedOnIdle
                    ]
                ])
            }
            check("island-phase3-beam-satellite-and-profile-linkage", phase3Passed)

            // Verify Island V4.2 + V3 Step 1: out-of-the-box 4×2 Black-Gold Bento & Smart Stack deck,
            // compact empty deck collapse, elastic Hub Bento expansion, dedicated top-wing plugin compartment,
            // and pure Weave Desk Shelf separation + filtering.
            let flowWidgetRegistered = liveHost.registeredIslandWidgets.contains { $0.id == "builtin.flow.quickRuns" }
            liveHost.selectCompartment(.hub)
            let deck = liveHost.bentoDeckSolution
            let defaultBlackGoldDeckReady = deck.occupiedCells == 8 && deck.overflowSlotIDs.isEmpty
                && deck.placedSlots.count == 4
                && Set(deck.placedSlots.map(\.id)) == ["slot.media", "slot.calendar", "slot.wukong", "slot.focus"]
                && deck.placedSlots.allSatisfy { placed in
                    IslandBentoSlotConfig.defaultBlackGoldLayout.contains(placed.slot)
                }
            controller.updateIslandPreferences { prefs in
                prefs.bentoSlots = []
                prefs.widgetPlacements = []
            }
            let maxEmptyHubBodyHeight: CGFloat = liveHost.layout.mode == .notchFused ? 162 : 188
            let emptyHubCollapsed = await waitUntil {
                !JadeTransitionActivity.shared.isTransitioning
                    && liveHost.context.state == .expanded
                    && liveHost.bentoDeckSolution.isEmpty
                    && liveHost.layout.bodyRect.height > 80
                    && liveHost.layout.bodyRect.height <= maxEmptyHubBodyHeight
            }
            let defaultHubCompact = defaultBlackGoldDeckReady && emptyHubCollapsed
                && liveHost.context.state == .expanded
                && liveHost.bentoDeckSolution.isEmpty
                && liveHost.layout.bodyRect.height <= maxEmptyHubBodyHeight
            let compactHubHeight = liveHost.layout.islandRect.height

            controller.updateIslandPreferences { prefs in
                prefs.bentoSlots = IslandBentoSlotConfig.defaultBlackGoldLayout
                prefs.widgetPlacements = [
                    IslandWidgetPlacementConfig(
                        widgetID: "builtin.flow.quickRuns",
                        pluginID: FlowPlugin.pluginID,
                        enabled: true,
                        size: .wide2x1,
                        showInHub: true,
                        showAsCompartment: true
                    )
                ]
            }
            liveHost.refreshActiveIslandWidgetSnapshots()
            let hubBentoExpanded = await waitUntil {
                liveHost.activeHubWidgets.count == 1
                    && liveHost.layout.islandRect.height > compactHubHeight + 20
                    && liveHost.widgetSnapshot(widgetID: "builtin.flow.quickRuns", isCompartment: false) != nil
            }

            let pluginTabRegistered = liveHost.activePluginCompartmentDescriptors.contains { $0.id == "builtin.flow.quickRuns" }
            liveHost.selectPluginCompartment("builtin.flow.quickRuns")
            let pluginTabActive = await waitUntil {
                liveHost.context.activePluginCompartmentID == "builtin.flow.quickRuns"
                    && liveHost.widgetSnapshot(widgetID: "builtin.flow.quickRuns", isCompartment: true) != nil
            }

            // Verify Desk-only Shelf filtering (only `.deskResident` assets appear; kind filters narrow cleanly).
            liveHost.selectCompartment(.shelf)
            let clipOnly = WeaveAsset(
                kind: .text,
                scopes: [.clipboardHistory],
                payloadLocation: .inlineText("clipboard-only-not-on-desk-shelf"),
                contentFingerprint: "smoke-clip-only"
            )
            let deskDoc = WeaveAsset(
                kind: .file,
                scopes: [.deskResident],
                payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/tmp/SmokeSpec.pdf"),
                contentFingerprint: "smoke-desk-doc"
            )
            let deskLink = WeaveAsset(
                kind: .link,
                scopes: [.deskResident],
                payloadLocation: .inlineText("https://example.com/weavepivot"),
                contentFingerprint: "smoke-desk-link"
            )
            _ = try? await controller.clipboardStore.repository.upsert(clipOnly)
            _ = try? await controller.deskStore.repository.upsert(deskDoc)
            _ = try? await controller.deskStore.repository.upsert(deskLink)
            await controller.clipboardStore.reload()
            await controller.deskStore.reload()
            controller.syncIslandShelf()
            let deskOnlyNoClipboard = liveHost.recentShelfItems.allSatisfy { $0.assetScope == .deskResident }
                && !liveHost.recentShelfItems.contains { $0.assetUUID == clipOnly.id }
                && liveHost.recentShelfItems.contains { $0.assetUUID == deskDoc.id }
                && liveHost.recentShelfItems.contains { $0.assetUUID == deskLink.id }
            liveHost.setShelfKindFilter(.link)
            let filterWorks = liveHost.filteredDeskShelfItems.count == 1
                && liveHost.filteredDeskShelfItems.first?.assetUUID == deskLink.id
            liveHost.setShelfKindFilter(.all)
            await controller.deskStore.removeAssets(ids: [deskDoc.id, deskLink.id])
            await controller.clipboardStore.clearClipboardHistory()
            controller.syncIslandShelf()
            _ = liveHost.handleEscape()
            controller.resetIslandPreferencesToDefaults()

            let v3Step1Passed = flowWidgetRegistered && defaultHubCompact && hubBentoExpanded
                && pluginTabRegistered && pluginTabActive && deskOnlyNoClipboard && filterWorks
            if !v3Step1Passed {
                emit([
                    "islandV3Step1Diagnostics": [
                        "flowWidgetRegistered": flowWidgetRegistered,
                        "defaultHubCompact": defaultHubCompact,
                        "hubBentoExpanded": hubBentoExpanded,
                        "hubBodyHeight": liveHost.layout.bodyRect.height,
                        "hubIslandHeight": liveHost.layout.islandRect.height,
                        "activeHubWidgetCount": liveHost.activeHubWidgets.count,
                        "bentoOccupiedCells": liveHost.bentoDeckSolution.occupiedCells,
                        "pluginTabRegistered": pluginTabRegistered,
                        "pluginTabActive": pluginTabActive,
                        "activePluginCompartmentID": liveHost.context.activePluginCompartmentID as Any,
                        "deskOnlyNoClipboard": deskOnlyNoClipboard,
                        "filterWorks": filterWorks
                    ]
                ])
            }
            check("island-v3-step1-elastic-bento-desk-shelf-and-plugin-compartment", v3Step1Passed)
        }
        // Verify Island 3.0 Step 2: QuickNotePlugin (offline local scratchpad) & CalendarPlugin (zero-TCC mock EventKit).
        do {
            let liveHost = controller.islandHost
            let noteRegistered = liveHost.registeredIslandWidgets.contains(where: { $0.id == QuickNotePlugin.widgetID })
            let calendarRegistered = liveHost.registeredIslandWidgets.contains(where: { $0.id == CalendarPlugin.widgetID })
            let noteAddedSnap = await controller.pluginRegistry.handleIslandWidgetAction(
                JadeDeclarativeActionEvent(
                    pluginID: QuickNotePlugin.pluginID,
                    surfaceID: QuickNotePlugin.widgetID,
                    actionID: "quicknote.add",
                    fieldValues: ["draft": .string("Smoke Quick Note Item")]
                ),
                widgetID: QuickNotePlugin.widgetID,
                size: .wide2x1,
                isCompartment: false
            )
            let noteItems = await controller.quickNotePlugin.currentItems()
            let noteAddWorks = noteAddedSnap != nil && noteItems.count == 1 && noteItems[0].text == "Smoke Quick Note Item"

            let unauthCalSnap = await controller.pluginRegistry.renderIslandWidget(
                pluginID: CalendarPlugin.pluginID,
                widgetID: CalendarPlugin.widgetID,
                size: .wide2x1,
                isCompartment: false
            )
            let unauthHasAuthorize = (try? String(data: JSONEncoder().encode(unauthCalSnap), encoding: .utf8))?.contains("calendar.authorize") == true

            let now = Date()
            if let mockCal = controller.smokeMockCalendarProvider {
                await mockCal.setState(
                    .notDetermined,
                    events: [
                        CalendarAgendaItem(
                            id: "smoke-ev-1",
                            title: "Design Review",
                            startDate: now.addingTimeInterval(18 * 60),
                            endDate: now.addingTimeInterval(48 * 60),
                            calendarTitle: "Studio",
                            meetingURLString: "https://meet.example.com/smoke"
                        )
                    ]
                )
            }
            let authCalSnap = await controller.pluginRegistry.handleIslandWidgetAction(
                JadeDeclarativeActionEvent(
                    pluginID: CalendarPlugin.pluginID,
                    surfaceID: CalendarPlugin.widgetID,
                    actionID: "calendar.authorize"
                ),
                widgetID: CalendarPlugin.widgetID,
                size: .wide2x1,
                isCompartment: false
            )
            let authCalShowsEvent = (try? String(data: JSONEncoder().encode(authCalSnap), encoding: .utf8))?.contains("Design Review") == true

            // Regression verify: changing widget size while collapsed invalidates stale Hub cache & compartment toggle updates live switcher.
            controller.updateIslandPreferences { prefs in
                prefs.widgetPlacements = [
                    IslandWidgetPlacementConfig(
                        widgetID: QuickNotePlugin.widgetID,
                        pluginID: QuickNotePlugin.pluginID,
                        enabled: true,
                        size: .wide2x1,
                        showInHub: true,
                        showAsCompartment: false
                    )
                ]
            }
            liveHost.selectCompartment(.hub)
            await liveHost.refreshActiveIslandWidgetSnapshotsNow()
            let wideBefore = liveHost.widgetSnapshot(widgetID: QuickNotePlugin.widgetID, isCompartment: false)
            _ = liveHost.handleEscape()
            controller.updateIslandPreferences { prefs in
                prefs.widgetPlacements[0].size = .small1x1
                prefs.widgetPlacements[0].showAsCompartment = true
            }
            let invalidatedOnResize = liveHost.widgetSnapshot(widgetID: QuickNotePlugin.widgetID, isCompartment: false) == nil
            let compartmentAddedLive = liveHost.activePluginCompartmentDescriptors.contains(where: { $0.id == QuickNotePlugin.widgetID })
            liveHost.selectCompartment(.hub)
            await liveHost.refreshActiveIslandWidgetSnapshotsNow()
            let smallAfter = liveHost.widgetSnapshot(widgetID: QuickNotePlugin.widgetID, isCompartment: false)
            let smallChangedLayout = wideBefore != nil && smallAfter != nil
                && (try? String(data: JSONEncoder().encode(smallAfter), encoding: .utf8))?.contains("quicknote.composer") == false
            _ = liveHost.handleEscape()
            controller.resetIslandPreferencesToDefaults()

            await controller.quickNotePlugin.seedItemsForTesting([])
            if let mockCal = controller.smokeMockCalendarProvider {
                await mockCal.setState(.notDetermined, events: [])
            }

            check(
                "island-v3-step2-quicknote-and-calendar-widgets",
                noteRegistered && calendarRegistered && noteAddWorks && unauthHasAuthorize && authCalShowsEvent
                    && invalidatedOnResize && compartmentAddedLive && smallChangedLayout
            )

            // Verify Island 3.0 Step 3: MediaControlPlugin (public Apple Events mock), dormant live-wing arbitration (Calendar 25 > Music 18), and Mist redaction.
            let mediaRegistered = liveHost.registeredIslandWidgets.contains(where: { $0.id == MediaControlPlugin.widgetID })
            if let mockMedia = controller.smokeMockMediaProvider {
                await mockMedia.configure(
                    tracks: [
                        MediaPlaybackSnapshot(
                            player: .appleMusic,
                            state: .playing,
                            trackTitle: "Celadon Rain",
                            artist: "Studio Jade",
                            album: "Primordial",
                            automationState: .authorized
                        ),
                        MediaPlaybackSnapshot(
                            player: .appleMusic,
                            state: .playing,
                            trackTitle: "Jade Horizon",
                            artist: "Studio Jade",
                            album: "Primordial",
                            automationState: .authorized
                        )
                    ],
                    automationState: .authorized
                )
            }
            if let mockCal = controller.smokeMockCalendarProvider {
                await mockCal.setState(
                    .authorized,
                    events: [
                        CalendarAgendaItem(
                            id: "smoke-step3-ev",
                            title: "Sync",
                            startDate: Date().addingTimeInterval(15 * 60),
                            endDate: Date().addingTimeInterval(45 * 60),
                            calendarTitle: "Work"
                        )
                    ]
                )
            }
            let mediaSnap = await controller.pluginRegistry.renderIslandWidget(
                pluginID: MediaControlPlugin.pluginID,
                widgetID: MediaControlPlugin.widgetID,
                size: .wide2x1,
                isCompartment: false
            )
            let mediaRendered = (try? String(data: JSONEncoder().encode(mediaSnap), encoding: .utf8))?.contains("Celadon Rain") == true
            let skippedSnap = await controller.pluginRegistry.handleIslandWidgetAction(
                JadeDeclarativeActionEvent(pluginID: MediaControlPlugin.pluginID, surfaceID: MediaControlPlugin.widgetID, actionID: "media.next"),
                widgetID: MediaControlPlugin.widgetID,
                size: .wide2x1,
                isCompartment: false
            )
            let mediaSkipped = (try? String(data: JSONEncoder().encode(skippedSnap), encoding: .utf8))?.contains("Jade Horizon") == true

            controller.updateIslandPreferences { prefs in
                prefs.showsDormantLiveWings = true
                prefs.widgetPlacements = [
                    IslandWidgetPlacementConfig(widgetID: MediaControlPlugin.widgetID, pluginID: MediaControlPlugin.pluginID, enabled: true, size: .wide2x1, showInHub: true, showAsCompartment: true),
                    IslandWidgetPlacementConfig(widgetID: CalendarPlugin.widgetID, pluginID: CalendarPlugin.pluginID, enabled: true, size: .wide2x1, showInHub: true, showAsCompartment: true)
                ]
            }
            await liveHost.refreshIslandLiveWingsNow()
            let calWonLiveWing = liveHost.activeWidgetLiveWing?.widgetID == CalendarPlugin.widgetID
            let minDormantLiveWingWidth: CGFloat = liveHost.layout.mode == .notchFused ? 260 : 132
            let liveWingExpandedDormant = liveHost.hasLiveDormantWings
                && liveHost.layout.islandRect.width >= minDormantLiveWingWidth
            liveHost.handleSatelliteTap()
            let satelliteOpenedCal = liveHost.context.state == .expanded
                && liveHost.context.activePluginCompartmentID == CalendarPlugin.widgetID
            _ = liveHost.handleEscape()
            let stayedWideAfterCollapse = liveHost.hasLiveDormantWings
                && liveHost.layout.islandRect.width >= minDormantLiveWingWidth
            if let mockCal = controller.smokeMockCalendarProvider {
                await mockCal.setState(.authorized, events: [])
            }
            await liveHost.refreshIslandLiveWingsNow()
            let musicWonLiveWing = liveHost.activeWidgetLiveWing?.widgetID == MediaControlPlugin.widgetID
            if let mockMedia = controller.smokeMockMediaProvider {
                await mockMedia.configure(tracks: [], automationState: .notDetermined)
            }
            if let mockCal = controller.smokeMockCalendarProvider {
                await mockCal.setState(.notDetermined, events: [])
            }
            controller.resetIslandPreferencesToDefaults()
            await liveHost.refreshIslandLiveWingsNow()

            check(
                "island-v3-step3-media-and-live-wing-arbitration",
                mediaRegistered && mediaRendered && mediaSkipped && calWonLiveWing
                    && liveWingExpandedDormant && satelliteOpenedCal && stayedWideAfterCollapse && musicWonLiveWing
            )
        }
        let shortVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
        let isValidSemVer = shortVersion?.range(of: #"^\d+\.\d+\.\d+(-[0-9A-Za-z.-]+)?$"#, options: .regularExpression) != nil
        check("v10-bundle-short-version", isValidSemVer && shortVersion == controller.appBuildInfo.version)
        check(
            "v10-plugins-unified-version",
            controller.deskPlugin.manifest.version == "1.0.0"
                && controller.flowPlugin.manifest.version == "1.0.0"
                && controller.clipboardPlugin.manifest.version == "1.0.0"
                && controller.capturePlugin.manifest.version == "1.0.0"
                && controller.archiveConvertPlugin.manifest.version == "1.0.0"
                && controller.quickNotePlugin.manifest.version == "2.0.0"
                && controller.calendarPlugin.manifest.version == "1.1.0"
                && controller.mediaControlPlugin.manifest.version == "1.0.0"
                && controller.menuBarPlugin.manifest.version == "1.0.0"
                && controller.zhiweiPlugin.manifest.version == "1.0.0"
        )
        let diagnosticJSON = await controller.buildDiagnosticJSON()
        let rawHomePrefix = "/" + "Users" + "/"
        let expectedVersion = shortVersion ?? ""
        check(
            "v10-redacted-diagnostics-clean",
            !expectedVersion.isEmpty
                && diagnosticJSON.contains("\"appVersion\" : \"\(expectedVersion)\"")
                && !diagnosticJSON.contains(rawHomePrefix)
        )
        // Verify Appearance dark-mode, bundled backdrops, app icons, menu bar icon styles & reset round-trip inside full bundle.
        do {
            let backdropsReady = WindowBackdropStyle.allCases.allSatisfy { style in
                [false, true].allSatisfy { isDark in
                    guard let name = style.assetName(isDark: isDark) else { return true }
                    return JadeWallpaper.cachedBackdropImage(named: name) != nil
                }
            }
            let iconsReady = AppIconStyle.allCases.allSatisfy { style in
                JadeAppIconRenderer.image(for: style, isDark: false) != nil
                    && JadeAppIconRenderer.image(for: style, isDark: true) != nil
            }
            let monoMenu = ShellMenuController.menuBarIconImage(style: .monochromeTemplate, statusDotColor: nil, accessibilityDescription: "WeavePivot")
            let celadonMenu = ShellMenuController.menuBarIconImage(style: .celadonTinted, statusDotColor: nil, accessibilityDescription: "WeavePivot")
            let dottedMenu = ShellMenuController.menuBarIconImage(
                style: .monochromeTemplate,
                statusDotColor: ShellMenuController.statusDotColor(showsDot: true, mistEnabled: true, clipboardPaused: false),
                accessibilityDescription: "WeavePivot"
            )
            let menuBarIconsValid = monoMenu?.isTemplate == true
                && celadonMenu?.isTemplate == false
                && dottedMenu?.isTemplate == false
            controller.updateAppearance { prefs in
                prefs.themeMode = .obsidianDark
                prefs.backdropStyle = .silkVeil
                prefs.sidebarStyle = .compactIcons
                prefs.weftLayoutStyle = .flat
                prefs.detachedCapsulePosition = .trailing
                prefs.fontScale = .large
            }
            let darkApplied = controller.resolvedColorScheme == .dark
                && controller.weftHost.layoutStyle == .flat
                && controller.islandHost.detachedCapsulePosition == .trailing
            controller.resetAppearanceToDefaults()
            await controller.waitUntilStorageReady()
            let appearanceResetPreservesIsland = controller.resolvedColorScheme == .light
                && controller.appearancePreferences.themeMode == .celadonLight
                && controller.appearancePreferences.backdropStyle == .landscape
                && controller.appearancePreferences.sidebarStyle == .expanded
                && controller.appearancePreferences.fontScale == .standard
                && controller.weftHost.layoutStyle == .flat
                && controller.islandHost.detachedCapsulePosition == .trailing
            controller.resetIslandPreferencesToDefaults()
            await controller.waitUntilStorageReady()
            let resetClean = appearanceResetPreservesIsland
                && controller.appearancePreferences == .defaults
                && controller.weftHost.layoutStyle == .catenary
                && controller.islandHost.detachedCapsulePosition == .center
            check(
                "appearance-assets-icons-menubar-and-dark-sync",
                backdropsReady && iconsReady && menuBarIconsValid && darkApplied && resetClean && controller.clipboardStore.isMemoryOnly
            )
        }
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
        check("launch-has-no-shell-window", (NSApp?.windows ?? []).filter { $0 is ShellWindow && $0.isVisible }.isEmpty)
        check("native-open-action", controller.menus.perform(.openHub))
        check(
            "native-menu-opens-clipboard-history",
            controller.menus.perform(.openClipboard)
                && controller.selectedHubTab == .clipboard
                && controller.windows.hub?.isVisible == true
        )
        let firstHub = controller.windows.hub
        check("hub-visible", firstHub?.isVisible == true)
        check("repeat-open-action", controller.menus.perform(.openHub))
        check("hub-window-reused", controller.windows.hub === firstHub)
        check("single-hub-window", (NSApp?.windows ?? []).filter { ($0 as? ShellWindow)?.kind == .hub && $0.isVisible }.count == 1)
        check("native-settings-action", controller.menus.perform(.settings))
        let firstSettings = controller.windows.settings
        check("settings-visible", firstSettings?.isVisible == true)
        check("repeat-settings-action", controller.menus.perform(.settings))
        check("settings-window-reused", controller.windows.settings === firstSettings)
        check("settings-key-equivalent", controller.menus.item(.settings)?.keyEquivalent == ",")
        check("quit-key-equivalent", controller.menus.item(.quit)?.keyEquivalent == "q")
        controller.apply(.chooseLanguage(.en))
        check("english-native-menu", controller.menus.item(.settings)?.title == "Settings…")
        check("english-settings-title", controller.windows.settings?.title == "Settings")
        let englishHub = await settled(controller.windows.hub)
        let englishSettings = await settled(controller.windows.settings)
        controller.apply(.chooseLanguage(.zhHans))
        check("chinese-native-menu", controller.menus.item(.settings)?.title == "设置…")
        check("chinese-window-title", controller.windows.hub?.title == "织枢" && controller.windows.settings?.title == "设置")
        await redraws("hub-view-follows-language", controller.windows.hub, from: englishHub)
        await redraws("settings-view-follows-language", controller.windows.settings, from: englishSettings)
        if let outputPath = ProcessInfo.processInfo.environment["WEAVE_CLIPBOARD_SETTINGS_PROOF_DIR"] {
            let captured = await captureClipboardSettings(controller, at: outputPath)
            check("clipboard-settings-renders-both-languages-and-opaque-mode", captured)
        }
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
        check("quit-no-visible-shell-window", (NSApp?.windows ?? []).filter { $0 is ShellWindow && $0.isVisible }.isEmpty)
        check(
            "quit-torn-down-island",
            !controller.islandHost.isInstalled && !(NSApp?.windows ?? []).contains { $0 is IslandPanel && $0.isVisible }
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

    private static func captureClipboardSettings(_ controller: ApplicationController, at path: String) async -> Bool {
        let folder = URL(fileURLWithPath: path, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let originalLanguage = controller.state.language
            let originalAppearance = controller.appearancePreferences
            let originalTab = controller.selectedHubTab
            defer {
                controller.apply(.chooseLanguage(originalLanguage))
                controller.updateAppearance { $0 = originalAppearance }
                controller.selectedHubTab = originalTab
            }
            let cases: [(ShellLanguage, Bool, SettingsDestination, AppearanceThemeMode, CGSize, String)] = [
                (.zhHans, false, .general, .celadonLight, CGSize(width: 1120, height: 820), "settings-general-zh.png"),
                (.zhHans, false, .appearance, .celadonLight, CGSize(width: 1180, height: 1920), "settings-appearance-zh.png"),
                (.zhHans, false, .appearance, .obsidianDark, CGSize(width: 1180, height: 1920), "settings-appearance-dark-zh.png"),
                (.en, false, .appearance, .obsidianDark, CGSize(width: 1180, height: 1920), "settings-appearance-dark-en.png"),
                (.zhHans, false, .island, .celadonLight, CGSize(width: 1120, height: 1840), "settings-island-light-zh.png"),
                (.zhHans, false, .island, .obsidianDark, CGSize(width: 1120, height: 1840), "settings-island-dark-zh.png"),
                (.zhHans, true, .island, .obsidianDark, CGSize(width: 1120, height: 1840), "settings-island-dark-opaque-zh.png"),
                (.en, false, .island, .obsidianDark, CGSize(width: 1120, height: 1840), "settings-island-dark-en.png"),
                (.zhHans, false, .plugins, .celadonLight, CGSize(width: 1120, height: 860), "settings-plugins-zh.png"),
                (.zhHans, false, .shortcuts, .celadonLight, CGSize(width: 1120, height: 860), "settings-shortcuts-zh.png"),
                (.zhHans, false, .privacy, .celadonLight, CGSize(width: 1120, height: 920), "settings-privacy-zh.png"),
                (.zhHans, false, .plugin(id: ClipboardPlugin.pluginID), .celadonLight, CGSize(width: 1120, height: 1520), "clipboard-settings-zh.png"),
                (.zhHans, false, .plugin(id: ClipboardPlugin.pluginID), .obsidianDark, CGSize(width: 1120, height: 1520), "clipboard-settings-dark-zh.png"),
                (.zhHans, false, .plugin(id: CapturePlugin.pluginID), .celadonLight, CGSize(width: 1120, height: 1800), "settings-capture-zh.png"),
                (.zhHans, false, .plugin(id: DeskPlugin.pluginID), .celadonLight, CGSize(width: 1120, height: 820), "settings-desk-zh.png"),
                (.zhHans, false, .plugin(id: FlowPlugin.pluginID), .celadonLight, CGSize(width: 1120, height: 1000), "settings-flow-zh.png"),
                (.zhHans, false, .plugin(id: ArchiveConvertPlugin.pluginID), .celadonLight, CGSize(width: 1120, height: 1500), "settings-toolbox-zh.png"),
                (.zhHans, false, .plugin(id: QuickNotePlugin.pluginID), .celadonLight, CGSize(width: 1120, height: 820), "settings-quicknote-zh.png"),
                (.zhHans, false, .plugin(id: CalendarPlugin.pluginID), .celadonLight, CGSize(width: 1120, height: 820), "settings-calendar-zh.png"),
                (.en, true, .plugin(id: MediaControlPlugin.pluginID), .obsidianDark, CGSize(width: 1120, height: 820), "settings-media-en-opaque.png"),
                (.zhHans, false, .about, .celadonLight, CGSize(width: 1120, height: 700), "settings-about-light-zh.png"),
                (.zhHans, false, .about, .obsidianDark, CGSize(width: 1120, height: 760), "settings-about-dark-zh.png"),
                (.en, true, .about, .celadonLight, CGSize(width: 820, height: 540), "settings-about-light-opaque-en.png"),
                (.en, true, .privacy, .celadonLight, CGSize(width: 1120, height: 920), "settings-privacy-en-opaque.png"),
                (.en, true, .plugin(id: ClipboardPlugin.pluginID), .celadonLight, CGSize(width: 1120, height: 1520), "clipboard-settings-en-opaque.png")
            ]
            for (language, reduceTransparency, destination, themeMode, frameSize, filename) in cases {
                controller.apply(.chooseLanguage(language))
                controller.updateAppearance { $0.themeMode = themeMode }
                let view = NSHostingView(rootView:
                    ShellSettingsView(
                        controller: controller,
                        standaloneWindow: true,
                        initialDestination: destination
                    )
                    .environment(\.jadeForceOpaqueFallback, reduceTransparency)
                )
                view.appearance = themeMode.nsAppearance
                view.frame = CGRect(origin: .zero, size: frameSize)
                view.layoutSubtreeIfNeeded()
                guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return false }
                view.cacheDisplay(in: view.bounds, to: bitmap)
                guard let png = bitmap.representation(using: .png, properties: [:]) else { return false }
                try png.write(to: folder.appendingPathComponent(filename), options: .atomic)
            }

            // Capture Obsidian Dark full ShellHub views (Clipboard, Desk, Flow, Toolbox)
            // in isolated memory-only mode to verify top-right Theme Switcher and dark surfaces.
            controller.apply(.chooseLanguage(.zhHans))
            controller.updateAppearance { $0.themeMode = .obsidianDark }
            let hubCases: [(ShellHubSidebarTab, String)] = [
                (.clipboard, "hub-clipboard-dark-zh.png"),
                (.desk, "hub-desk-dark-zh.png"),
                (.flow, "hub-flow-dark-zh.png"),
                (.toolbox, "hub-toolbox-dark-zh.png")
            ]
            for (tab, filename) in hubCases {
                controller.selectedHubTab = tab
                let hubView = NSHostingView(rootView: ShellHubView(controller: controller))
                hubView.appearance = AppearanceThemeMode.obsidianDark.nsAppearance
                hubView.frame = CGRect(origin: .zero, size: CGSize(width: 1280, height: 820))
                hubView.layoutSubtreeIfNeeded()
                guard let bitmap = hubView.bitmapImageRepForCachingDisplay(in: hubView.bounds) else { return false }
                hubView.cacheDisplay(in: hubView.bounds, to: bitmap)
                guard let png = bitmap.representation(using: .png, properties: [:]) else { return false }
                try png.write(to: folder.appendingPathComponent(filename), options: .atomic)
            }

            // Capture Golden Weft Eight-Artifact visual QA sheets in both Celadon Light & Obsidian Dark
            // (Row 1: all 7 sculpted traditional forms + screenshot vermilion seal; Row 2: Mist Shield cloud-silk veil).
            let qaTempFolder = FileManager.default.temporaryDirectory
                .appendingPathComponent("WeavePivot-Design-Folder", isDirectory: true)
            try? FileManager.default.createDirectory(at: qaTempFolder, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: qaTempFolder) }

            let sampleLandscapeThumb: NSImage = {
                let img = NSImage(size: NSSize(width: 220, height: 140))
                img.lockFocus()
                NSGradient(
                    starting: NSColor(calibratedRed: 0.84, green: 0.94, blue: 0.90, alpha: 1),
                    ending: NSColor(calibratedRed: 0.45, green: 0.74, blue: 0.65, alpha: 1)
                )?.draw(in: NSRect(x: 0, y: 0, width: 220, height: 140), angle: -90)
                let hill1 = NSBezierPath()
                hill1.move(to: NSPoint(x: 0, y: 0))
                hill1.line(to: NSPoint(x: 0, y: 58))
                hill1.curve(to: NSPoint(x: 135, y: 46), controlPoint1: NSPoint(x: 42, y: 92), controlPoint2: NSPoint(x: 92, y: 78))
                hill1.curve(to: NSPoint(x: 220, y: 68), controlPoint1: NSPoint(x: 168, y: 26), controlPoint2: NSPoint(x: 194, y: 84))
                hill1.line(to: NSPoint(x: 220, y: 0))
                hill1.close()
                NSColor(calibratedRed: 0.16, green: 0.44, blue: 0.36, alpha: 0.82).setFill()
                hill1.fill()
                let hill2 = NSBezierPath()
                hill2.move(to: NSPoint(x: 0, y: 0))
                hill2.line(to: NSPoint(x: 0, y: 34))
                hill2.curve(to: NSPoint(x: 220, y: 28), controlPoint1: NSPoint(x: 80, y: 56), controlPoint2: NSPoint(x: 150, y: 12))
                hill2.line(to: NSPoint(x: 220, y: 0))
                hill2.close()
                NSColor(calibratedRed: 0.09, green: 0.28, blue: 0.23, alpha: 0.92).setFill()
                hill2.fill()
                img.unlockFocus()
                return img
            }()

            let sampleCaptureThumb: NSImage = {
                let img = NSImage(size: NSSize(width: 220, height: 140))
                img.lockFocus()
                NSColor(calibratedRed: 0.08, green: 0.14, blue: 0.13, alpha: 1).setFill()
                NSRect(x: 0, y: 0, width: 220, height: 140).fill()
                NSColor(calibratedRed: 0.16, green: 0.30, blue: 0.26, alpha: 1).setFill()
                NSBezierPath(roundedRect: NSRect(x: 14, y: 18, width: 192, height: 104), xRadius: 10, yRadius: 10).fill()
                NSColor(calibratedRed: 0.28, green: 0.78, blue: 0.60, alpha: 0.92).setFill()
                NSBezierPath(roundedRect: NSRect(x: 28, y: 82, width: 76, height: 22), xRadius: 6, yRadius: 6).fill()
                NSColor.white.withAlphaComponent(0.75).setFill()
                NSBezierPath(roundedRect: NSRect(x: 28, y: 52, width: 144, height: 12), xRadius: 4, yRadius: 4).fill()
                NSBezierPath(roundedRect: NSRect(x: 28, y: 32, width: 108, height: 10), xRadius: 4, yRadius: 4).fill()
                img.unlockFocus()
                return img
            }()

            let now = Date()
            let qaPhoto = WeaveAsset(
                kind: .image,
                scopes: [.clipboardHistory],
                payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "png"),
                contentFingerprint: "qa-scroll-photo",
                sourceBundleID: "com.apple.Preview",
                isPinned: true,
                createdAt: now.addingTimeInterval(-800),
                updatedAt: now.addingTimeInterval(-800)
            )
            let qaCapture = WeaveAsset(
                kind: .image,
                scopes: [.clipboardHistory],
                payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "png"),
                contentFingerprint: "capture-png:qa-demo",
                sourceBundleID: "com.willxue.pw.weavepivot",
                createdAt: now.addingTimeInterval(-700),
                updatedAt: now.addingTimeInterval(-700)
            )
            let qaRichXuan = WeaveAsset(
                kind: .text,
                scopes: [.clipboardHistory],
                payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "rtf"),
                plainText: "青玉流光·设计摘录\n温润青玉与液态玻璃相融，动效可打断，零静默后台。",
                contentFingerprint: "qa-xuan-rich",
                createdAt: now.addingTimeInterval(-600),
                updatedAt: now.addingTimeInterval(-600)
            )
            let qaBambooCode = WeaveAsset(
                kind: .text,
                scopes: [.clipboardHistory],
                payloadLocation: .inlineText("func classify(_ asset: WeaveAsset) -> WeftArtifactForm {\n    return .bambooCodeSlip(languageTag: \"SWIFT\")\n}"),
                contentFingerprint: "qa-bamboo-swift",
                createdAt: now.addingTimeInterval(-500),
                updatedAt: now.addingTimeInterval(-500)
            )
            let qaPigment = WeaveAsset(
                kind: .text,
                scopes: [.clipboardHistory],
                payloadLocation: .inlineText("#2D9E75"),
                contentFingerprint: "qa-pigment-hex",
                createdAt: now.addingTimeInterval(-400),
                updatedAt: now.addingTimeInterval(-400)
            )
            let qaLink = WeaveAsset(
                kind: .link,
                scopes: [.clipboardHistory],
                payloadLocation: .inlineText("https://developer.apple.com/design/human-interface-guidelines"),
                contentFingerprint: "qa-jade-link",
                createdAt: now.addingTimeInterval(-300),
                updatedAt: now.addingTimeInterval(-300)
            )
            let qaFolder = WeaveAsset(
                kind: .file,
                scopes: [.deskResident],
                payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: qaTempFolder.path),
                contentFingerprint: "qa-folder-folio",
                createdAt: now.addingTimeInterval(-200),
                updatedAt: now.addingTimeInterval(-200)
            )
            let qaMultiFileSlipcase = WeaveAsset(
                kind: .file,
                scopes: [.clipboardHistory],
                payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/tmp/WeavePivot-Design.pdf"),
                contentFingerprint: "qa-bundle-slipcase",
                createdAt: now.addingTimeInterval(-150),
                updatedAt: now.addingTimeInterval(-150),
                bundledFilePaths: [
                    "/tmp/WeavePivot-Design.pdf",
                    "/tmp/WeavePivot-Preview.png",
                    "/tmp/WeavePivot-v0.2.zip"
                ]
            )
            let qaArchive = WeaveAsset(
                kind: .file,
                scopes: [.deskResident],
                payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/tmp/WeavePivot-v0.2.zip"),
                contentFingerprint: "qa-archive-casket",
                createdAt: now.addingTimeInterval(-100),
                updatedAt: now.addingTimeInterval(-100)
            )
            let qaAssets = [qaPhoto, qaCapture, qaRichXuan, qaBambooCode, qaPigment, qaLink, qaFolder, qaMultiFileSlipcase, qaArchive]
            let qaThumbs: [UUID: NSImage] = [
                qaPhoto.id: sampleLandscapeThumb,
                qaCapture.id: sampleCaptureThumb
            ]

            for (mode, filename) in [
                (AppearanceThemeMode.celadonLight, "weft-artifacts-light-zh.png"),
                (AppearanceThemeMode.obsidianDark, "weft-artifacts-dark-zh.png")
            ] {
                let scheme: ColorScheme = mode == .obsidianDark ? .dark : .light
                var prefs = AppearancePreferences.defaults
                prefs.themeMode = mode
                prefs.weftCardStyle = .artifact
                prefs.weftLayoutStyle = .catenary
                prefs.motionRhythm = .reduced

                let revealedHost = WeaveWeftHost(localize: { controller.text($0) })
                revealedHost.thumbnailProvider = { qaThumbs[$0] }
                revealedHost.setAppearance(prefs, colorScheme: scheme)
                revealedHost.setMistEnabled(false)
                revealedHost.updateAssets(qaAssets)
                revealedHost.reveal(openSearch: false, ignoreFullScreenCheck: true)

                let mistHost = WeaveWeftHost(localize: { controller.text($0) })
                mistHost.thumbnailProvider = { qaThumbs[$0] }
                mistHost.setAppearance(prefs, colorScheme: scheme)
                mistHost.setMistEnabled(true)
                mistHost.updateAssets(qaAssets)
                mistHost.reveal(openSearch: false, ignoreFullScreenCheck: true)

                let sheet = VStack(spacing: 0) {
                    ZStack(alignment: .top) {
                        JadeWallpaper(backdropOverride: .landscape)
                        WeaveWeftView(host: revealedHost)
                    }
                    .frame(width: 1680, height: 240)
                    .clipped()

                    ZStack(alignment: .top) {
                        JadeWallpaper(backdropOverride: .landscape)
                        WeaveWeftView(host: mistHost)
                    }
                    .frame(width: 1680, height: 240)
                    .clipped()
                }
                .environment(\.colorScheme, scheme)
                .environment(\.jadeAppearance, prefs)

                let weftHosting = NSHostingView(rootView: sheet)
                weftHosting.appearance = mode.nsAppearance
                weftHosting.frame = CGRect(origin: .zero, size: CGSize(width: 1680, height: 480))
                weftHosting.layoutSubtreeIfNeeded()
                guard let bitmap = weftHosting.bitmapImageRepForCachingDisplay(in: weftHosting.bounds) else { return false }
                weftHosting.cacheDisplay(in: weftHosting.bounds, to: bitmap)
                guard let png = bitmap.representation(using: .png, properties: [:]) else { return false }
                try png.write(to: folder.appendingPathComponent(filename), options: .atomic)
            }

            // Capture Phase 3 GPU JadeBorderBeam + macOS 26 GlassEffectContainer Satellite Pearl proof sheet
            // alongside the Plugins & Profiles linkage settings view.
            do {
                let beamShape = NotchIslandShape(
                    midX: 300,
                    width: 400,
                    height: 82,
                    earRadius: 12,
                    bottomRadius: 20,
                    isNotchFused: true
                )
                let beamIslandRect = CGRect(x: 100, y: 0, width: 400, height: 82)
                let beamSatRect = CGRect(x: 510, y: 42, width: 28, height: 28)
                let optics = IslandAccentOptics.resolve(for: .imperialEmerald)
                let phase3Sheet = VStack(spacing: 24) {
                    ForEach([IslandSurfaceStyle.obsidianGlass, IslandSurfaceStyle.celadonLustre]) { style in
                        ZStack(alignment: .topLeading) {
                            JadeWallpaper(backdropOverride: .landscape)
                            Rectangle()
                                .fill(Color.black.opacity(0.24))
                                .frame(height: 32)
                            IslandObsidianSurface(
                                shape: beamShape,
                                bloomAmount: 0,
                                safeAreaTop: 32,
                                canvasHeight: 118,
                                showSheen: true,
                                surfaceStyle: style,
                                translucency: .warm,
                                showsFiligree: true,
                                cursorSpecularX: 0.62,
                                showDormantGoldRim: false,
                                rimPalette: .followAccent,
                                reduceMotion: true,
                                reduceTransparency: false,
                                accentColor: optics.body,
                                accentHighlightColor: optics.crown
                            )
                            IslandJadeBorderBeamLayerView(
                                shape: beamShape,
                                isActive: true,
                                reduceMotion: true,
                                flat: false,
                                accentColor: optics.body,
                                accentHighlightColor: optics.crown
                            )
                            .frame(width: 600, height: 118)
                            IslandLiquidSatelliteOverlay(
                                islandRect: beamIslandRect,
                                satelliteRect: beamSatRect,
                                badge: .activeTask(count: 2),
                                surfaceStyle: style,
                                accentColor: optics.body,
                                accentHighlightColor: optics.crown,
                                reduceMotion: true,
                                reduceTransparency: false,
                                onTap: {}
                            )
                            .frame(width: 600, height: 118, alignment: .topLeading)
                        }
                        .frame(width: 600, height: 118)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                }
                .padding(20)
                .background(Color(red: 0.04, green: 0.07, blue: 0.06))
                .environment(\.colorScheme, .dark)

                let beamHosting = NSHostingView(rootView: phase3Sheet)
                beamHosting.appearance = AppearanceThemeMode.obsidianDark.nsAppearance
                beamHosting.frame = CGRect(origin: .zero, size: CGSize(width: 640, height: 300))
                beamHosting.layoutSubtreeIfNeeded()
                guard let bitmap = beamHosting.bitmapImageRepForCachingDisplay(in: beamHosting.bounds) else { return false }
                beamHosting.cacheDisplay(in: beamHosting.bounds, to: bitmap)
                guard let png = bitmap.representation(using: .png, properties: [:]) else { return false }
                try png.write(to: folder.appendingPathComponent("island-phase3-beam-satellite-dark.png"), options: .atomic)

                var darkPrefs = controller.appearancePreferences
                darkPrefs.themeMode = .obsidianDark
                controller.apply(.chooseLanguage(.zhHans))
                let pluginsView = NSHostingView(
                    rootView: ShellSettingsView(controller: controller, initialDestination: .plugins)
                        .environment(\.colorScheme, .dark)
                        .environment(\.jadeAppearance, darkPrefs)
                        .environment(\.jadeAccentMaterial, controller.accentMaterial)
                )
                pluginsView.appearance = AppearanceThemeMode.obsidianDark.nsAppearance
                pluginsView.frame = CGRect(origin: .zero, size: CGSize(width: 1080, height: 780))
                pluginsView.layoutSubtreeIfNeeded()
                guard let pluginsBitmap = pluginsView.bitmapImageRepForCachingDisplay(in: pluginsView.bounds) else { return false }
                pluginsView.cacheDisplay(in: pluginsView.bounds, to: pluginsBitmap)
                guard let pluginsPng = pluginsBitmap.representation(using: .png, properties: [:]) else { return false }
                try pluginsPng.write(to: folder.appendingPathComponent("settings-plugins-phase3-dark-zh.png"), options: .atomic)

                // Capture Island 3.0 Step 1 live proof sheet:
                // (1) Sleek default compact Hub (0 widgets), (2) Elastic Hub Bento with FlowPlugin widget, (3) Pure Desk Shelf with filter pills.
                let proofHost = IslandStageHost(localize: { controller.text($0) }, onOpenHub: {}, onOpenSettings: {})
                defer { proofHost.shutDown() }
                proofHost.updateRegisteredIslandWidgets(controller.islandHost.registeredIslandWidgets)
                proofHost.onRenderIslandWidget = { pluginID, widgetID, size, mode, isComp in
                    await controller.pluginRegistry.renderIslandWidget(
                        pluginID: pluginID,
                        widgetID: widgetID,
                        size: size,
                        mode: mode,
                        isCompartment: isComp
                    )
                }
                proofHost.onFetchIslandLiveWingSnapshots = {
                    let entries = await controller.pluginRegistry.activeIslandLiveWingSnapshots()
                    return entries.map(\.snapshot)
                }
                proofHost.localizeForPlugin = { key, pluginID in
                    controller.localizedPluginText(key, pluginID: pluginID)
                }
                proofHost.updateShelf(
                    items: [
                        IslandShelfItem(id: "desk-1", kind: .image, title: "UI_Spec.png", subtitle: "248 KB", assetScope: .deskResident, isPinned: true),
                        IslandShelfItem(id: "desk-2", kind: .file, title: "Q4_Plan.pdf", subtitle: "1.4 MB", assetScope: .deskResident),
                        IslandShelfItem(id: "desk-3", kind: .link, title: "developer.apple.com", subtitle: "URL", assetScope: .deskResident, previewText: "https://developer.apple.com")
                    ],
                    thumbnails: ["desk-1": sampleCaptureThumb],
                    clipboardCount: 12,
                    deskCount: 3
                )

                func renderIslandSnapshot(filename: String) throws {
                    let hostView = NSHostingView(rootView: IslandStageView(host: proofHost))
                    hostView.appearance = AppearanceThemeMode.obsidianDark.nsAppearance
                    let size = proofHost.layout.panelFrame.size
                    hostView.frame = CGRect(origin: .zero, size: size)
                    hostView.layoutSubtreeIfNeeded()
                    guard let bmp = hostView.bitmapImageRepForCachingDisplay(in: hostView.bounds),
                          let data = bmp.representation(using: .png, properties: [:]) else { return }
                    hostView.cacheDisplay(in: hostView.bounds, to: bmp)
                    if let rendered = bmp.representation(using: .png, properties: [:]) {
                        try rendered.write(to: folder.appendingPathComponent(filename), options: .atomic)
                    } else {
                        try data.write(to: folder.appendingPathComponent(filename), options: .atomic)
                    }
                }

                proofHost.selectCompartment(.hub)
                try renderIslandSnapshot(filename: "island-v3-hub-compact-dark.png")

                var bentoPrefs = IslandPreferences.defaults
                bentoPrefs.widgetPlacements = [
                    IslandWidgetPlacementConfig(
                        widgetID: "builtin.flow.quickRuns",
                        pluginID: FlowPlugin.pluginID,
                        enabled: true,
                        size: .wide2x1,
                        showInHub: true,
                        showAsCompartment: true
                    )
                ]
                proofHost.applyIslandPreferences(bentoPrefs)
                await proofHost.refreshActiveIslandWidgetSnapshotsNow()
                try renderIslandSnapshot(filename: "island-v3-hub-bento-dark.png")

                proofHost.selectCompartment(.shelf)
                try renderIslandSnapshot(filename: "island-v3-desk-shelf-dark.png")

                proofHost.selectPluginCompartment("builtin.flow.quickRuns")
                await proofHost.refreshActiveIslandWidgetSnapshotsNow()
                try renderIslandSnapshot(filename: "island-v3-plugin-compartment-dark.png")

                // Capture Island 3.0 Step 2 live proof sheets: Quick Note + Calendar Bento & Dedicated Compartments.
                let now = Date()
                await controller.quickNotePlugin.seedItemsForTesting([
                    QuickNoteItem(text: "确认织岛 3.0 随手便签与日历样式", isDone: false),
                    QuickNoteItem(text: "导出 Universal Release 安装包", isDone: false),
                    QuickNoteItem(text: "完成 211 枚液态青玉图标验收", isDone: true)
                ])
                if let mockCal = controller.smokeMockCalendarProvider {
                    await mockCal.setState(
                        .authorized,
                        events: [
                            CalendarAgendaItem(
                                id: "proof-ev-1",
                                title: "织枢 3.0 视觉评审",
                                startDate: now.addingTimeInterval(14 * 60),
                                endDate: now.addingTimeInterval(44 * 60),
                                calendarTitle: "工作",
                                location: "玉琢会议室",
                                meetingURLString: "https://meet.example.com/weavepivot"
                            ),
                            CalendarAgendaItem(
                                id: "proof-ev-2",
                                title: "Swift 6 性能与渲染复盘",
                                startDate: now.addingTimeInterval(2 * 3600),
                                endDate: now.addingTimeInterval(3 * 3600),
                                calendarTitle: "工程"
                            ),
                            CalendarAgendaItem(
                                id: "proof-ev-3",
                                title: "周末户外徒步",
                                startDate: now.addingTimeInterval(5 * 3600),
                                endDate: now.addingTimeInterval(7 * 3600),
                                calendarTitle: "生活"
                            )
                        ]
                    )
                }

                var step2Prefs = IslandPreferences.defaults
                step2Prefs.widgetPlacements = [
                    IslandWidgetPlacementConfig(
                        widgetID: QuickNotePlugin.widgetID,
                        pluginID: QuickNotePlugin.pluginID,
                        enabled: true,
                        size: .wide2x1,
                        showInHub: true,
                        showAsCompartment: true
                    ),
                    IslandWidgetPlacementConfig(
                        widgetID: CalendarPlugin.widgetID,
                        pluginID: CalendarPlugin.pluginID,
                        enabled: true,
                        size: .wide2x1,
                        showInHub: true,
                        showAsCompartment: true
                    )
                ]
                proofHost.applyIslandPreferences(step2Prefs)
                proofHost.selectCompartment(.hub)
                await proofHost.refreshActiveIslandWidgetSnapshotsNow()
                try renderIslandSnapshot(filename: "island-v3-step2-bento-note-calendar-dark.png")

                // Capture full 4 × 2 horizontal 2D iPhone-proportioned Bento (`2×2` Quick Note left + stacked `2×1` Calendar & `2×1` Flow right).
                var full4x2Prefs = IslandPreferences.defaults
                full4x2Prefs.widgetPlacements = [
                    IslandWidgetPlacementConfig(
                        widgetID: QuickNotePlugin.widgetID,
                        pluginID: QuickNotePlugin.pluginID,
                        enabled: true,
                        size: .canvas2x2,
                        showInHub: true,
                        showAsCompartment: true
                    ),
                    IslandWidgetPlacementConfig(
                        widgetID: CalendarPlugin.widgetID,
                        pluginID: CalendarPlugin.pluginID,
                        enabled: true,
                        size: .wide2x1,
                        showInHub: true,
                        showAsCompartment: true
                    ),
                    IslandWidgetPlacementConfig(
                        widgetID: "builtin.flow.quickRuns",
                        pluginID: FlowPlugin.pluginID,
                        enabled: true,
                        size: .wide2x1,
                        showInHub: true,
                        showAsCompartment: false
                    )
                ]
                proofHost.applyIslandPreferences(full4x2Prefs)
                proofHost.selectCompartment(.hub)
                await proofHost.refreshActiveIslandWidgetSnapshotsNow()
                try renderIslandSnapshot(filename: "island-v3-step2-bento-4x2-full-dark.png")

                proofHost.selectPluginCompartment(QuickNotePlugin.widgetID)
                await proofHost.refreshActiveIslandWidgetSnapshotsNow()
                try renderIslandSnapshot(filename: "island-v3-step2-quicknote-compartment-dark.png")

                proofHost.selectPluginCompartment(CalendarPlugin.widgetID)
                await proofHost.refreshActiveIslandWidgetSnapshotsNow()
                try renderIslandSnapshot(filename: "island-v3-step2-calendar-compartment-dark.png")

                // Capture Island 3.0 Step 3 proof sheets:
                // (1) Full 4 × 2 horizontal Bento with ALL FOUR 2×1 widgets (Music + Calendar + QuickNote + Flow),
                // (2) Dedicated MediaControlPlugin compartment (468 × 204 pt),
                // (3) Dormant notched Island showing live Calendar 14m wing + Liquid Glass Satellite Pearl.
                if let mockMedia = controller.smokeMockMediaProvider {
                    await mockMedia.configure(
                        tracks: [
                            MediaPlaybackSnapshot(
                                player: .appleMusic,
                                state: .playing,
                                trackTitle: "Celadon Rain",
                                artist: "Primordial Ensemble",
                                album: "Jade Resonance",
                                automationState: .authorized
                            )
                        ],
                        automationState: .authorized
                    )
                }
                var fourWidePrefs = IslandPreferences.defaults
                fourWidePrefs.showsDormantLiveWings = true
                fourWidePrefs.widgetPlacements = [
                    IslandWidgetPlacementConfig(widgetID: MediaControlPlugin.widgetID, pluginID: MediaControlPlugin.pluginID, enabled: true, size: .wide2x1, showInHub: true, showAsCompartment: true),
                    IslandWidgetPlacementConfig(widgetID: CalendarPlugin.widgetID, pluginID: CalendarPlugin.pluginID, enabled: true, size: .wide2x1, showInHub: true, showAsCompartment: true),
                    IslandWidgetPlacementConfig(widgetID: QuickNotePlugin.widgetID, pluginID: QuickNotePlugin.pluginID, enabled: true, size: .wide2x1, showInHub: true, showAsCompartment: true),
                    IslandWidgetPlacementConfig(widgetID: "builtin.flow.quickRuns", pluginID: FlowPlugin.pluginID, enabled: true, size: .wide2x1, showInHub: true, showAsCompartment: false)
                ]
                proofHost.applyIslandPreferences(fourWidePrefs)
                proofHost.selectCompartment(.hub)
                await proofHost.refreshActiveIslandWidgetSnapshotsNow()
                try renderIslandSnapshot(filename: "island-v3-step3-bento-media-4x2-dark.png")

                proofHost.selectPluginCompartment(MediaControlPlugin.widgetID)
                await proofHost.refreshActiveIslandWidgetSnapshotsNow()
                try renderIslandSnapshot(filename: "island-v3-step3-media-compartment-dark.png")

                _ = proofHost.handleEscape()
                await proofHost.refreshIslandLiveWingsNow()
                try renderIslandSnapshot(filename: "island-v3-step3-dormant-live-wing-dark.png")

                if let mockMedia = controller.smokeMockMediaProvider {
                    await mockMedia.configure(tracks: [], automationState: .notDetermined)
                }

                // Capture Settings → Weave Island with active widgets (Hub/Compartment + 1×1/2×1/1×2/2×2 pills visible & selected).
                let previousIslandPrefs = controller.currentUserSettings.island
                controller.updateIslandPreferences { prefs in
                    prefs.widgetPlacements = [
                        IslandWidgetPlacementConfig(
                            widgetID: QuickNotePlugin.widgetID,
                            pluginID: QuickNotePlugin.pluginID,
                            enabled: true,
                            size: .wide2x1,
                            showInHub: true,
                            showAsCompartment: true
                        ),
                        IslandWidgetPlacementConfig(
                            widgetID: CalendarPlugin.widgetID,
                            pluginID: CalendarPlugin.pluginID,
                            enabled: true,
                            size: .small1x1,
                            showInHub: true,
                            showAsCompartment: false
                        ),
                        IslandWidgetPlacementConfig(
                            widgetID: "builtin.flow.quickRuns",
                            pluginID: FlowPlugin.pluginID,
                            enabled: true,
                            size: .canvas2x2,
                            showInHub: false,
                            showAsCompartment: true
                        )
                    ]
                }
                let activeSettingsView = NSHostingView(
                    rootView: VStack(alignment: .leading, spacing: 0) {
                        IslandSettingsView(controller: controller)
                    }
                    .padding(18)
                    .frame(width: 780, alignment: .topLeading)
                    .background(Color(red: 0.05, green: 0.09, blue: 0.08))
                    .environment(\.colorScheme, .dark)
                    .environment(\.jadeAppearance, darkPrefs)
                    .environment(\.jadeAccentMaterial, controller.accentMaterial)
                )
                activeSettingsView.appearance = AppearanceThemeMode.obsidianDark.nsAppearance
                let fitHeight = max(2180, activeSettingsView.fittingSize.height)
                activeSettingsView.frame = CGRect(origin: .zero, size: CGSize(width: 780, height: fitHeight))
                activeSettingsView.layoutSubtreeIfNeeded()
                if let activeBmp = activeSettingsView.bitmapImageRepForCachingDisplay(in: activeSettingsView.bounds) {
                    activeSettingsView.cacheDisplay(in: activeSettingsView.bounds, to: activeBmp)
                    if let activePNG = activeBmp.representation(using: .png, properties: [:]) {
                        try activePNG.write(
                            to: folder.appendingPathComponent("settings-island-widgets-active-dark-zh.png"),
                            options: .atomic
                        )
                    }
                }
                controller.updateIslandPreferences { $0 = previousIslandPrefs }

                await controller.quickNotePlugin.seedItemsForTesting([])
                if let mockCal = controller.smokeMockCalendarProvider {
                    await mockCal.setState(.notDetermined, events: [])
                }
            }
            return true
        } catch {
            return false
        }
    }

    /// Captures offscreen PNG snapshots of every refactored Weave Island state/compartment when
    /// `WEAVE_ISLAND_PROOF_DIR` is set during Debug `--smoke` visual verification.
    private static func captureIslandVisualProofs(controller: ApplicationController, outputDir: String) async -> Bool {
        let dirURL = URL(fileURLWithPath: outputDir, isDirectory: true)
        try? FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)

        guard let islandWindow = controller.islandHost.panel else { return false }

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

        func dump(_ name: String, window: NSWindow? = nil) async {
            try? await Task.sleep(nanoseconds: 280_000_000)
            let window = window ?? islandWindow
            window.contentView?.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            guard let view = window.contentView,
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

        let topPinned = await verifyIslandCompartmentTop(host: host, window: islandWindow)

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
        let weft = controller.weftHost
        weft.updateAssets([
            WeaveAsset(
                kind: .text,
                scopes: [.clipboardHistory],
                payloadLocation: .inlineText("黑金搜索样例"),
                contentFingerprint: "smoke-gold-search"
            )
        ])
        weft.reveal(on: NSScreen.main, openSearch: true, ignoreFullScreenCheck: true)
        if let panel = weft.panel {
            await dump("weft-01-search", window: panel)
        } else {
            // The offscreen host also renders the search editor's AppKit-backed content.
            let height = WeaveWeftLayout.photoMaxHeight(size: weft.weftSize) + 160
            let proofWindow = NSWindow(
                contentRect: CGRect(x: 0, y: 0, width: 720, height: height),
                styleMask: .borderless, backing: .buffered, defer: false
            )
            proofWindow.isReleasedWhenClosed = false
            proofWindow.isOpaque = false
            proofWindow.backgroundColor = .clear
            let view = NSHostingView(rootView: WeaveWeftView(host: weft))
            view.sizingOptions = []
            proofWindow.contentView = view
            await dump("weft-01-search", window: proofWindow)
            proofWindow.orderOut(nil)
        }
        weft.dismiss()
        controller.syncWeftAssets()
        try? await Task.sleep(nanoseconds: 200_000_000)
        return topPinned
    }

    private static func verifyIslandCompartmentTop(host: IslandStageHost, window: NSWindow) async -> Bool {
        guard host.layout.mode == .notchFused else {
            emit(["proof": "island-compartment-top", "mode": "detached", "samples": 0])
            return true
        }
        var samples = 0
        var darkSamples = 0
        for compartment: IslandCompartment in [.hub, .shelf, .activity, .hub] {
            host.selectCompartment(compartment)
            for _ in 0..<3 {
                try? await Task.sleep(for: .milliseconds(16))
                samples += 1
                guard abs(window.frame.maxY - host.layout.screenFrame.maxY) <= 0.25,
                      let view = window.contentView, let notch = host.layout.cameraExclusionRect else { continue }
                let strip = CGRect(
                    x: notch.midX - 3,
                    y: view.isFlipped ? view.bounds.minY : view.bounds.maxY - 2,
                    width: 6,
                    height: 2
                )
                guard view.bounds.contains(strip),
                      let bitmap = view.bitmapImageRepForCachingDisplay(in: strip) else { continue }
                view.cacheDisplay(in: strip, to: bitmap)
                let pixel = bitmap.colorAt(x: bitmap.pixelsWide / 2, y: bitmap.pixelsHigh / 2)?
                    .usingColorSpace(.sRGB)
                if let pixel, pixel.alphaComponent >= 0.97,
                   max(pixel.redComponent, pixel.greenComponent, pixel.blueComponent) <= 0.06 {
                    darkSamples += 1
                }
            }
        }
        emit(["proof": "island-compartment-top", "samples": samples, "opaqueBlackSamples": darkSamples])
        return darkSamples == samples
    }
}
#endif
