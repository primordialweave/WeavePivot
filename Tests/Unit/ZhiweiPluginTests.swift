import AppKit
import SwiftUI
import XCTest
@testable import WeavePluginKit
@testable import WeaveKernelCore
@testable import WeaveDesignSystem
@testable import WeaveZhiweiPlugin

final class ZhiweiPluginTests: XCTestCase {
    // MARK: - 1. Pure Timer / Stopwatch / Pomodoro State Machine

    func testTimerStateMachinePomodoroCyclesAndModeTransitions() {
        var machine = ZhiweiTimerStateMachine(mode: .pomodoro, pomodoroWorkMinutes: 1, pomodoroBreakMinutes: 1)
        XCTAssertEqual(machine.displayText, "01:00")
        XCTAssertFalse(machine.isRunning)
        XCTAssertEqual(machine.completedCycles, 0)

        machine.toggleRun()
        XCTAssertTrue(machine.isRunning)
        XCTAssertFalse(machine.advance(by: 59))
        XCTAssertEqual(machine.displayText, "00:01")
        XCTAssertTrue(machine.advance(by: 1))
        XCTAssertFalse(machine.isRunning)
        XCTAssertTrue(machine.isFinished)
        XCTAssertEqual(machine.completedCycles, 1)
        XCTAssertTrue(machine.isBreakPhase)
        XCTAssertEqual(machine.displayText, "01:00")

        // Switch to stopwatch and verify upward counting
        machine.selectMode(.stopwatch)
        XCTAssertEqual(machine.displayText, "00:00")
        machine.toggleRun()
        XCTAssertFalse(machine.advance(by: 65))
        XCTAssertEqual(machine.displayText, "01:05")

        // Switch to countdown preset
        machine.selectPreset(minutes: 5)
        XCTAssertEqual(machine.mode, .timer)
        XCTAssertEqual(machine.displayText, "05:00")
        machine.toggleRun()
        XCTAssertFalse(machine.advance(by: 120))
        XCTAssertEqual(machine.displayText, "03:00")
        machine.reset()
        XCTAssertFalse(machine.isRunning)
        XCTAssertEqual(machine.displayText, "05:00")
    }

    // MARK: - 2. Browser Download Parser (Safari Plist + Chromium/Firefox)

    func testDownloadParserClassifiesPartialsAndParsesSafariInfoPlist() throws {
        let safariMatch = try XCTUnwrap(ZhiweiDownloadParser.classifyPartialFileName("Xcode.xip.download"))
        XCTAssertEqual(safariMatch.finalFileName, "Xcode.xip")
        XCTAssertEqual(safariMatch.browserLabel, "Safari")
        XCTAssertTrue(safariMatch.isSafariBundle)

        let chromeMatch = try XCTUnwrap(ZhiweiDownloadParser.classifyPartialFileName("Archive.zip.crdownload"))
        XCTAssertEqual(chromeMatch.finalFileName, "Archive.zip")
        XCTAssertEqual(chromeMatch.browserLabel, "Chromium")
        XCTAssertFalse(chromeMatch.isSafariBundle)

        let firefoxMatch = try XCTUnwrap(ZhiweiDownloadParser.classifyPartialFileName("Notes.pdf.part"))
        XCTAssertEqual(firefoxMatch.finalFileName, "Notes.pdf")
        XCTAssertEqual(firefoxMatch.browserLabel, "Firefox")

        XCTAssertNil(ZhiweiDownloadParser.classifyPartialFileName("RegularFile.pdf"))

        let plistDict: [String: Any] = [
            "DownloadEntryPath": "/tmp/WeavePivot-v1.dmg",
            "DownloadEntryProgressBytesSoFar": NSNumber(value: 31_457_280),
            "DownloadEntryProgressTotalToLoad": NSNumber(value: 62_914_560),
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: plistDict, format: .binary, options: 0)
        let parsed = try XCTUnwrap(ZhiweiDownloadParser.parseSafariDownloadPlist(data: data, fallbackFileName: "Fallback.dmg"))
        XCTAssertEqual(parsed.fileName, "WeavePivot-v1.dmg")
        XCTAssertEqual(parsed.bytesCompleted, 31_457_280)
        XCTAssertEqual(parsed.bytesTotal, 62_914_560)
    }

    // MARK: - 3. Protocol Existential Dispatch, 5 Sensors, Live Wings & Transient Pulses

    func testPluginProtocolExistentialActionsLiveWingsAndPulses() async throws {
        let power = MockZhiweiPowerProvider(
            snapshot: ZhiweiPowerSnapshot(hasBattery: true, percentage: 75, isCharging: false, isPluggedIn: false, isLowPowerMode: false, timeRemainingMinutes: 180)
        )
        let audio = MockZhiweiAudioProvider()
        let camera = MockZhiweiCameraProvider()
        let downloads = MockZhiweiDownloadProvider()

        final class Collector: @unchecked Sendable {
            let lock = NSLock()
            var pulses: [IslandTransientPulse] = []
            var openedURLs: [URL] = []
            var revealedURLs: [URL] = []
            var collectedURLs: [URL] = []
            var dismissedCount = 0
            var mistEnabled = false
        }
        let collector = Collector()

        let plugin = WeaveZhiweiPlugin(
            powerProvider: power,
            audioProvider: audio,
            cameraProvider: camera,
            downloadProvider: downloads,
            headsetProvider: MockZhiweiBluetoothHeadsetProvider(),
            hostActions: ZhiweiPluginHostActions(
                isMistEnabled: { collector.lock.withLock { collector.mistEnabled } },
                localize: { $0 },
                onLiveStateChanged: {},
                onTransientPulse: { pulse in
                    collector.lock.withLock { collector.pulses.append(pulse) }
                },
                onDismissTransientPulses: {
                    collector.lock.withLock { collector.dismissedCount += 1 }
                },
                openFile: { url in
                    collector.lock.withLock { collector.openedURLs.append(url) }
                    return true
                },
                revealInFinder: { url in
                    collector.lock.withLock { collector.revealedURLs.append(url) }
                },
                collectFileToDesk: { url in
                    collector.lock.withLock { collector.collectedURLs.append(url) }
                    return true
                }
            )
        )

        try await plugin.activate(
            context: PluginContext(
                pluginID: WeaveZhiweiPlugin.pluginID,
                grantedCapabilities: [],
                kernelVersion: SemanticVersion(major: 0, minor: 1, patch: 0)
            )
        )
        XCTAssertTrue(power.isObserving)
        XCTAssertTrue(audio.isObserving)
        XCTAssertTrue(camera.isObserving)
        XCTAssertTrue(downloads.isObserving)

        // Dispatch strictly through `any IslandWidgetContributing` existential (`HANDOFF.MD` guard)
        let contributor: any IslandWidgetContributing = plugin

        // Preview mode renders rich sample data
        let previewSnap = await contributor.renderIslandWidget(
            widgetID: WeaveZhiweiPlugin.widgetID,
            size: .wide2x1,
            mode: .preview,
            isCompartment: false,
            fieldValues: [:]
        )
        guard case .livePulseDeck(_, let previewModel) = previewSnap.nodes.first else {
            return XCTFail("Expected livePulseDeck node")
        }
        XCTAssertTrue(previewModel.isPreviewMode)
        XCTAssertEqual(previewModel.power.percentage, 86)

        // Codable round-trip verification for `.livePulseDeck`
        let encoded = try JSONEncoder().encode(previewSnap)
        let decoded = try JSONDecoder().decode(JadeDeclarativeViewSnapshot.self, from: encoded)
        XCTAssertEqual(decoded, previewSnap)

        // Low battery triggers low-battery live wing + pulse
        power.emit(ZhiweiPowerSnapshot(hasBattery: true, percentage: 15, isCharging: false, isPluggedIn: false))
        let lowWing = await contributor.islandLiveWingSnapshot(widgetID: WeaveZhiweiPlugin.widgetID)
        XCTAssertEqual(lowWing?.iconName, "batteryCharge")
        XCTAssertEqual(lowWing?.rightLabel, "15%")
        XCTAssertEqual(collector.lock.withLock { collector.pulses.last?.id }, "zhiwei.power.low")

        // Active download outranks low battery (priority 24 > 20)
        let tempFile = URL(fileURLWithPath: "/tmp/sample-release.dmg")
        downloads.emit([
            ZhiweiDownloadEntry(
                id: "dl.1",
                fileName: "sample-release.dmg",
                browserLabel: "Safari",
                bytesCompleted: 50_000_000,
                bytesTotal: 100_000_000,
                bytesPerSecond: 5_000_000,
                isCompleted: false,
                targetURL: tempFile
            )
        ])
        let dlWing = await contributor.islandLiveWingSnapshot(widgetID: WeaveZhiweiPlugin.widgetID)
        XCTAssertEqual(dlWing?.iconName, "download")
        XCTAssertEqual(dlWing?.rightLabel, "50%")

        // Running timer outranks active download (priority 28 > 24)
        let afterStart = await contributor.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(pluginID: WeaveZhiweiPlugin.pluginID, surfaceID: WeaveZhiweiPlugin.widgetID, actionID: WeaveZhiweiPlugin.ActionID.timerToggle),
            widgetID: WeaveZhiweiPlugin.widgetID,
            size: .wide2x1,
            isCompartment: false
        )
        guard case .livePulseDeck(_, let runningModel) = afterStart?.nodes.first else {
            return XCTFail("Expected updated livePulseDeck")
        }
        XCTAssertTrue(runningModel.timer.isRunning)
        let timerWing = await contributor.islandLiveWingSnapshot(widgetID: WeaveZhiweiPlugin.widgetID)
        XCTAssertEqual(timerWing?.iconName, "stopwatch")

        // Camera + Mic in use outranks everything (priority 32 > 28)
        camera.emit(ZhiweiCameraSnapshot(isCameraInUse: true, activeDeviceCount: 1))
        audio.emit(ZhiweiAudioSnapshot(
            outputVolume: 0.68,
            isOutputMuted: false,
            defaultOutputDeviceID: "macbook-speakers",
            defaultOutputDeviceName: "MacBook Pro Speakers",
            outputDevices: audio.currentSnapshot().outputDevices,
            isMicrophoneInUse: true,
            isMicrophoneMuted: false
        ))
        let camMicWing = await contributor.islandLiveWingSnapshot(widgetID: WeaveZhiweiPlugin.widgetID)
        XCTAssertEqual(camMicWing?.priority, 32)
        XCTAssertEqual(camMicWing?.iconName, "cameraLens")

        // One-click global mic mute via widget action & shortcut
        _ = await contributor.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(pluginID: WeaveZhiweiPlugin.pluginID, surfaceID: WeaveZhiweiPlugin.widgetID, actionID: WeaveZhiweiPlugin.ActionID.micToggleMute),
            widgetID: WeaveZhiweiPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: false
        )
        XCTAssertTrue(audio.currentSnapshot().isMicrophoneMuted)

        // Volume step & output switch
        let beforeVol = audio.currentSnapshot().outputVolume
        _ = await contributor.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(pluginID: WeaveZhiweiPlugin.pluginID, surfaceID: WeaveZhiweiPlugin.widgetID, actionID: WeaveZhiweiPlugin.ActionID.volumeUp),
            widgetID: WeaveZhiweiPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: false
        )
        XCTAssertGreaterThan(audio.currentSnapshot().outputVolume, beforeVol)

        _ = await contributor.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: WeaveZhiweiPlugin.pluginID,
                surfaceID: WeaveZhiweiPlugin.widgetID,
                actionID: WeaveZhiweiPlugin.ActionID.selectAudioOutputPrefix + "airpods-pro"
            ),
            widgetID: WeaveZhiweiPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        XCTAssertEqual(audio.currentSnapshot().defaultOutputDeviceID, "airpods-pro")

        // Completed download triggers sensitive pulse & supports Open / Reveal / Collect to Desk
        let doneEntry = ZhiweiDownloadEntry(
            id: "dl.done",
            fileName: "PrivateDoc.pdf",
            browserLabel: "Safari",
            bytesCompleted: 1_048_576,
            bytesTotal: 1_048_576,
            isCompleted: true,
            targetURL: tempFile
        )
        downloads.emit([doneEntry], newlyCompleted: doneEntry)
        XCTAssertEqual(collector.lock.withLock { collector.pulses.last?.isSensitive }, true)

        _ = await contributor.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(pluginID: WeaveZhiweiPlugin.pluginID, surfaceID: WeaveZhiweiPlugin.widgetID, actionID: WeaveZhiweiPlugin.ActionID.downloadOpenPrefix + "dl.done"),
            widgetID: WeaveZhiweiPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        _ = await contributor.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(pluginID: WeaveZhiweiPlugin.pluginID, surfaceID: WeaveZhiweiPlugin.widgetID, actionID: WeaveZhiweiPlugin.ActionID.downloadRevealPrefix + "dl.done"),
            widgetID: WeaveZhiweiPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        _ = await contributor.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(pluginID: WeaveZhiweiPlugin.pluginID, surfaceID: WeaveZhiweiPlugin.widgetID, actionID: WeaveZhiweiPlugin.ActionID.downloadCollectPrefix + "dl.done"),
            widgetID: WeaveZhiweiPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        XCTAssertEqual(collector.lock.withLock { collector.openedURLs }, [tempFile])
        XCTAssertEqual(collector.lock.withLock { collector.revealedURLs }, [tempFile])
        XCTAssertEqual(collector.lock.withLock { collector.collectedURLs }, [tempFile])

        // Mist Shield redaction (`ADR-006`)
        collector.lock.withLock { collector.mistEnabled = true }
        let mistWing = await contributor.islandLiveWingSnapshot(widgetID: WeaveZhiweiPlugin.widgetID)
        XCTAssertNil(mistWing)
        let mistSnap = await contributor.renderIslandWidget(
            widgetID: WeaveZhiweiPlugin.widgetID,
            size: .canvas2x2,
            mode: .live,
            isCompartment: false,
            fieldValues: [:]
        )
        guard case .livePulseDeck(_, let mistModel) = mistSnap.nodes.first else {
            return XCTFail("Expected livePulseDeck under Mist")
        }
        XCTAssertEqual(mistModel.status, .mistRedacted)
        XCTAssertEqual(mistModel.audio.outputDeviceName, "zhiwei.mist.device")
        XCTAssertEqual(mistModel.downloads.first?.fileName, "zhiwei.mist.downloadItem")
        XCTAssertEqual(mistModel.downloads.first?.canOpen, false)

        // Sub-sensor disable stops only that provider (`ADR-016`)
        await plugin.handleSettingChanged(key: WeaveZhiweiPlugin.SettingKey.downloadsEnabled, value: .bool(false))
        XCTAssertFalse(downloads.isObserving)
        XCTAssertTrue(power.isObserving)

        // Deactivate stops all providers and clears transient pulses (0% idle CPU)
        await plugin.deactivate()
        XCTAssertFalse(power.isObserving)
        XCTAssertFalse(audio.isObserving)
        XCTAssertFalse(camera.isObserving)
        XCTAssertFalse(downloads.isObserving)
        XCTAssertGreaterThanOrEqual(collector.lock.withLock { collector.dismissedCount }, 1)
    }

    // MARK: - 4. Island Transient Pulse Wing Channel (Non-Focus-Stealing & Mist Safe)

    @MainActor
    func testIslandStageHostTransientPulsePriorityMistRedactionAndCleanup() {
        _ = NSApplication.shared
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }

        let host = IslandStageHost(
            haptics: IslandStageTests.SilentTestHaptics(),
            localize: { $0 },
            onOpenHub: {},
            onOpenSettings: {},
            dragPasteboard: board
        )
        host.install(liveMonitoring: false)
        defer { host.shutDown() }

        let highPulse = IslandTransientPulse(
            id: "zhiwei.power.low",
            pluginID: WeaveZhiweiPlugin.pluginID,
            widgetID: WeaveZhiweiPlugin.widgetID,
            iconName: "batteryCharge",
            label: "Low Battery",
            value: "15%",
            progress: 0.15,
            tone: .destructive,
            durationSeconds: 3.0,
            priority: 30,
            isSensitive: false
        )
        host.presentTransientPulse(highPulse)
        XCTAssertEqual(host.activeTransientPulse, highPulse)
        XCTAssertFalse(host.context.holdsKey)
        XCTAssertTrue(host.hasLiveDormantWings)

        // Lower-priority pulse does not clobber higher-priority pulse
        let lowerPulse = IslandTransientPulse(
            id: "zhiwei.volume",
            pluginID: WeaveZhiweiPlugin.pluginID,
            widgetID: WeaveZhiweiPlugin.widgetID,
            iconName: "volume",
            label: "Volume",
            value: "50%",
            progress: 0.5,
            durationSeconds: 2.0,
            priority: 22,
            isSensitive: false
        )
        host.presentTransientPulse(lowerPulse)
        XCTAssertEqual(host.activeTransientPulse?.id, "zhiwei.power.low")

        // Sensitive pulse redacts under Mist Shield
        host.dismissTransientPulse()
        host.setMistEnabled(true)
        let sensitivePulse = IslandTransientPulse(
            id: "zhiwei.download.done",
            pluginID: WeaveZhiweiPlugin.pluginID,
            widgetID: WeaveZhiweiPlugin.widgetID,
            iconName: "download",
            label: "SecretContract.pdf",
            value: "Ready",
            progress: 1.0,
            durationSeconds: 2.5,
            priority: 26,
            isSensitive: true
        )
        host.presentTransientPulse(sensitivePulse)
        let indicators = IslandWingStatusView.indicators(for: host)
        let pulseIndicator = indicators.first(where: { $0.id == "pulse.zhiwei.download.done" })
        XCTAssertNotNil(pulseIndicator)
        XCTAssertEqual(pulseIndicator?.title, MistShieldMask.fixedPlaceholder)
        XCTAssertNil(pulseIndicator?.value)

        host.dismissTransientPulses(forPluginID: WeaveZhiweiPlugin.pluginID)
        XCTAssertNil(host.activeTransientPulse)
    }

    // MARK: - 5. Multi-Size Obsidian Gold Bento Pixel-Budget Non-Overflow Audit

    @MainActor
    func testJadeObsidianLivePulseDeckFitsAllBentoPixelBudgetsWithoutOverflow() async throws {
        _ = NSApplication.shared
        let plugin = WeaveZhiweiPlugin(
            powerProvider: MockZhiweiPowerProvider(),
            audioProvider: MockZhiweiAudioProvider(),
            cameraProvider: MockZhiweiCameraProvider(),
            downloadProvider: MockZhiweiDownloadProvider(),
            headsetProvider: MockZhiweiBluetoothHeadsetProvider()
        )
        let contributor: any IslandWidgetContributing = plugin

        // Real usable Bento interior pixel budgets from `HANDOFF.MD`
        let budgets: [(IslandWidgetSize, CGSize)] = [
            (.small1x1, CGSize(width: 124, height: 80)),
            (.wide2x1, CGSize(width: 282, height: 80)),
            (.tall1x2, CGSize(width: 124, height: 190)),
            (.canvas2x2, CGSize(width: 282, height: 190)),
        ]

        for (size, budget) in budgets {
            let snap = await contributor.renderIslandWidget(
                widgetID: WeaveZhiweiPlugin.widgetID,
                size: size,
                mode: .preview,
                isCompartment: false,
                fieldValues: [:]
            )
            guard case .livePulseDeck(_, let model) = snap.nodes.first else {
                return XCTFail("Expected livePulseDeck for size \(size.rawValue)")
            }
            let view = JadeObsidianLivePulseDeckView(
                pluginID: WeaveZhiweiPlugin.pluginID,
                surfaceID: WeaveZhiweiPlugin.widgetID,
                model: model,
                resolveText: { key in
                    // Representative short localized labels
                    switch key {
                    case "zhiwei.timer.mode.pomodoro": "番茄"
                    case "zhiwei.timer.mode.timer": "倒计时"
                    case "zhiwei.timer.mode.stopwatch": "秒表"
                    case "zhiwei.wing.mic": "麦"
                    case "zhiwei.wing.mutedShort": "静音"
                    default: "知微"
                    }
                },
                onAction: { _ in }
            )
            let hosting = NSHostingView(rootView: view)
            hosting.sizingOptions = [.minSize]
            hosting.frame = CGRect(origin: .zero, size: budget)
            hosting.layoutSubtreeIfNeeded()
            let minFit = hosting.fittingSize
            XCTAssertLessThanOrEqual(
                minFit.height,
                budget.height + 1.0,
                "LivePulseDeck \(size.rawValue) minHeight \(minFit.height) exceeds Bento interior budget \(budget.height)"
            )
            XCTAssertLessThanOrEqual(
                minFit.width,
                budget.width + 1.0,
                "LivePulseDeck \(size.rawValue) minWidth \(minFit.width) exceeds Bento interior budget \(budget.width)"
            )
        }
    }

    // MARK: - 6. Real-Machine Regression Coverage (Timer Wing, Volume Bar HUD, Chromium Downloads & Action Banner)

    @MainActor
    func testDormantIslandShowsTimerTimeVolumeProgressBarAndActionableDownloadBanner() async throws {
        let notch = IslandScreenTop(
            displayID: 1,
            screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            visibleFrame: CGRect(x: 0, y: 0, width: 1512, height: 945),
            safeAreaTop: 37,
            auxLeft: CGRect(x: 0, y: 945, width: 663.5, height: 37),
            auxRight: CGRect(x: 848.5, y: 945, width: 663.5, height: 37),
            backingScale: 2.0
        )

        // 1. Unified compact symmetric dormant live wing fits timer "24:58" inside the 40.5 pt right wing.
        let timerLayout = try XCTUnwrap(
            IslandLayoutEngine.layout(state: .dormant, on: notch, hasLiveDormantWings: true)
        )
        let timerRightWidth = try XCTUnwrap(timerLayout.rightWingRect).width
        XCTAssertEqual(timerLayout.islandRect.width, 286, accuracy: 0.5)
        XCTAssertEqual(timerRightWidth, 40.5, accuracy: 0.5)

        // 2. Volume progress bar HUD expands below the notch (+18 pt chin) across all modes with iconless right readout.
        let volumeLayout = try XCTUnwrap(
            IslandLayoutEngine.layout(
                state: .dormant,
                on: notch,
                hasLiveDormantWings: true,
                transientPulseMode: .wingHUD
            )
        )
        let volumeRightWidth = try XCTUnwrap(volumeLayout.rightWingRect).width
        XCTAssertEqual(volumeLayout.islandRect.width, 286, accuracy: 0.5)
        XCTAssertEqual(volumeLayout.islandRect.height, notch.safeAreaTop + 18, accuracy: 0.5)
        XCTAssertEqual(volumeRightWidth, 40.5, accuracy: 0.5)

        // 3. Actionable download completion banner drops a clickable 44 pt strip below the notch.
        let bannerLayout = try XCTUnwrap(
            IslandLayoutEngine.layout(
                state: .dormant,
                on: notch,
                hasLiveDormantWings: true,
                transientPulseMode: .actionBanner
            )
        )
        let stripRect = try XCTUnwrap(bannerLayout.transientPulseActionStripScreenRect)
        XCTAssertGreaterThanOrEqual(stripRect.height, 40)

        // 4. IslandStageHost admits builtin.zhiwei.live even when not mounted in Hub Bento, and routes banner actions.
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let host = IslandStageHost(
            haptics: IslandStageTests.SilentTestHaptics(),
            localize: { $0 },
            onOpenHub: {},
            onOpenSettings: {},
            dragPasteboard: board
        )
        host.install(liveMonitoring: false)
        defer { host.shutDown() }

        // Even with empty widgetPlacements/bentoSlots, Zhiwei running timer surfaces on the dormant Island wing.
        host.islandPreferences.bentoSlots = []
        host.islandPreferences.widgetPlacements = []
        host.onFetchIslandLiveWingSnapshots = {
            [
                IslandWidgetLiveWingSnapshot(
                    widgetID: WeaveZhiweiPlugin.widgetID,
                    iconName: "stopwatch",
                    leftLabel: nil,
                    rightLabel: "24:58",
                    priority: 28
                )
            ]
        }
        await host.refreshIslandLiveWingsNow()
        XCTAssertTrue(host.hasLiveDormantWings)
        XCTAssertEqual(host.activeWidgetLiveWing?.rightLabel, "24:58")
        let timerIndicator = IslandWingStatusView.indicators(for: host).first(where: { $0.id == "widget" })
        XCTAssertEqual(timerIndicator?.value, "24:58")

        // Actionable download completion pulse exposes banner strip, exempts strip clicks from opening Island, and dispatches action.
        var handledActionID: String?
        host.onHandleTransientPulseAction = { _, action in
            handledActionID = action.actionID
        }
        let dlPulse = IslandTransientPulse(
            id: "zhiwei.download.done",
            pluginID: WeaveZhiweiPlugin.pluginID,
            widgetID: WeaveZhiweiPlugin.widgetID,
            iconName: "download",
            label: "WeavePivot.dmg",
            value: "Done",
            progress: 1.0,
            tone: .emerald,
            durationSeconds: 6.0,
            priority: 29,
            isSensitive: true,
            actions: [
                IslandTransientPulseAction(id: "open", title: "Open", iconName: "openExternal", actionID: "zhiwei.download.open:1"),
                IslandTransientPulseAction(id: "reveal", title: "Finder", iconName: "folderOpen", actionID: "zhiwei.download.reveal:1"),
                IslandTransientPulseAction(id: "collect", title: "Desk", iconName: "saveToDesk", actionID: "zhiwei.download.collect:1"),
            ]
        )
        host.presentTransientPulse(dlPulse)
        XCTAssertTrue(host.showsTransientPulseActionStrip)
        XCTAssertEqual(host.activeDormantTransientPulseMode, .actionBanner)
        XCTAssertNil(host.activeSatelliteBadge)
        if let actionRect = host.layout.transientPulseActionStripScreenRect {
            let buttonPoint = CGPoint(x: actionRect.midX, y: actionRect.midY)
            XCTAssertFalse(host.containsDormantOrAwakeClickPoint(buttonPoint))
        }

        // Mist Shield hides actionable banner for sensitive download pulses.
        host.setMistEnabled(true)
        XCTAssertFalse(host.showsTransientPulseActionStrip)
        host.setMistEnabled(false)
        XCTAssertTrue(host.showsTransientPulseActionStrip)

        host.triggerTransientPulseAction(dlPulse.actions[2])
        try? await Task.sleep(for: .milliseconds(30))
        XCTAssertEqual(handledActionID, "zhiwei.download.collect:1")
        XCTAssertNil(host.activeTransientPulse)
    }

    func testLiveDownloadsMonitorTracksChromiumUnconfirmedRenameAndCompletion() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("weavepivot-zhiwei-dl-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        // Pre-existing file before observing starts must NOT trigger a spurious completion.
        let preexisting = tempDir.appendingPathComponent("OldFile.txt")
        try Data("preexisting".utf8).write(to: preexisting)

        final class Collector: @unchecked Sendable {
            let lock = NSLock()
            var sawActive = false
            var completed: ZhiweiDownloadEntry?
        }
        let collector = Collector()

        let monitor = LiveDownloadsMonitorProvider(downloadsURL: tempDir)
        monitor.startObserving { entries, newlyCompleted in
            collector.lock.withLock {
                if entries.contains(where: { !$0.isCompleted }) {
                    collector.sawActive = true
                }
                if let newlyCompleted {
                    collector.completed = newlyCompleted
                }
            }
        }
        defer { monitor.stopObserving() }

        // 1. Chromium starts with `Unconfirmed <id>.crdownload`
        let partialURL = tempDir.appendingPathComponent("Unconfirmed 482910.crdownload")
        try Data(repeating: 0x41, count: 65_536).write(to: partialURL)

        for _ in 0..<20 {
            if collector.lock.withLock({ collector.sawActive }) { break }
            try await Task.sleep(for: .milliseconds(40))
        }
        XCTAssertTrue(collector.lock.withLock { collector.sawActive }, "Monitor should detect active Chromium .crdownload partial")

        // 2. Chromium finishes by atomically renaming to the actual filename
        let finalURL = tempDir.appendingPathComponent("QuarterlyReport.pdf")
        try FileManager.default.moveItem(at: partialURL, to: finalURL)

        for _ in 0..<25 {
            if collector.lock.withLock({ collector.completed != nil }) { break }
            try await Task.sleep(for: .milliseconds(40))
        }
        let finished = collector.lock.withLock { collector.completed }
        XCTAssertEqual(finished?.fileName, "QuarterlyReport.pdf")
        XCTAssertEqual(finished?.isCompleted, true)
        XCTAssertEqual(finished?.targetURL?.lastPathComponent, "QuarterlyReport.pdf")
        XCTAssertEqual(finished?.browserLabel, "Chromium")
    }

    @MainActor
    func testCompletedDownloadEmitsActionableThreeButtonPulseAndFitsWide2x1Budget() async throws {
        _ = NSApplication.shared
        final class PulseSink: @unchecked Sendable {
            let lock = NSLock()
            var pulses: [IslandTransientPulse] = []
        }
        let sink = PulseSink()
        let dlProvider = MockZhiweiDownloadProvider()
        let plugin = WeaveZhiweiPlugin(
            powerProvider: MockZhiweiPowerProvider(),
            audioProvider: MockZhiweiAudioProvider(),
            cameraProvider: MockZhiweiCameraProvider(),
            downloadProvider: dlProvider,
            headsetProvider: MockZhiweiBluetoothHeadsetProvider(),
            hostActions: ZhiweiPluginHostActions(
                localize: { key in
                    switch key {
                    case "zhiwei.downloads.openShort": "打开"
                    case "zhiwei.downloads.revealShort": "访达"
                    case "zhiwei.downloads.collectShort": "入织台"
                    default: key
                    }
                },
                onTransientPulse: { pulse in
                    sink.lock.withLock { sink.pulses.append(pulse) }
                }
            )
        )
        try await plugin.activate(
            context: PluginContext(
                pluginID: WeaveZhiweiPlugin.pluginID,
                grantedCapabilities: [],
                kernelVersion: SemanticVersion(major: 0, minor: 1, patch: 0)
            )
        )
        defer { Task { await plugin.deactivate() } }

        let fileURL = URL(fileURLWithPath: "/tmp/ReleaseBuild.dmg")
        let done = ZhiweiDownloadEntry(
            id: "done-1",
            fileName: "ReleaseBuild.dmg",
            browserLabel: "Chromium",
            bytesCompleted: 42_000_000,
            bytesTotal: 42_000_000,
            isCompleted: true,
            targetURL: fileURL
        )
        dlProvider.emit([done], newlyCompleted: done)

        let emitted = sink.lock.withLock { sink.pulses.last }
        XCTAssertEqual(emitted?.id, "zhiwei.download.done")
        XCTAssertEqual(emitted?.actions.map(\.id), ["open", "reveal", "collect"])
        XCTAssertEqual(emitted?.actions.map(\.title), ["打开", "访达", "入织台"])

        // Ensure wide2x1 with completed 3-button download row still fits strictly within 282×80 pt Bento budget.
        let snap = await plugin.renderIslandWidget(
            widgetID: WeaveZhiweiPlugin.widgetID,
            size: .wide2x1,
            mode: .live,
            isCompartment: false,
            fieldValues: [:]
        )
        guard case .livePulseDeck(_, let model) = snap.nodes.first else {
            return XCTFail("Expected livePulseDeck")
        }
        XCTAssertEqual(model.downloads.first?.fileName, "ReleaseBuild.dmg")
        let view = JadeObsidianLivePulseDeckView(
            pluginID: WeaveZhiweiPlugin.pluginID,
            surfaceID: WeaveZhiweiPlugin.widgetID,
            model: model,
            resolveText: { $0 },
            onAction: { _ in }
        )
        let hosting = NSHostingView(rootView: view)
        hosting.sizingOptions = [.minSize]
        hosting.frame = CGRect(x: 0, y: 0, width: 282, height: 80)
        hosting.layoutSubtreeIfNeeded()
        XCTAssertLessThanOrEqual(hosting.fittingSize.width, 283)
        XCTAssertLessThanOrEqual(hosting.fittingSize.height, 81)
    }

    @MainActor
    func testIslandPanelHostingViewAcceptsFirstMouseAndNSProgressMergesChromeDownload() async throws {
        _ = NSApplication.shared
        // 1. Regression lock: IslandPanel's NSHostingView MUST accept first mouse so non-key dormant
        //    download banner buttons (Open / Reveal in Finder / Collect to Desk) fire immediately while Chrome is active.
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let host = IslandStageHost(
            haptics: IslandStageTests.SilentTestHaptics(),
            localize: { $0 },
            onOpenHub: {},
            onOpenSettings: {},
            dragPasteboard: board
        )
        host.install(liveMonitoring: false)
        defer { host.shutDown() }

        let contentView = try XCTUnwrap(host.panel?.contentView)
        XCTAssertTrue(contentView.acceptsFirstMouse(for: nil))
        let hostingSubview = try XCTUnwrap(contentView.subviews.first)
        XCTAssertTrue(
            hostingSubview.acceptsFirstMouse(for: nil),
            "IslandPanel's NSHostingView must return true from acceptsFirstMouse(for:) so non-key dormant banner buttons work on first click"
        )

        // 2. Pure merge lock: Chrome `Unconfirmed *.crdownload` + NSProgress merges into a single row with real filename & exact progress.
        let dlDir = URL(fileURLWithPath: "/tmp/weavepivot-merge-test", isDirectory: true)
        let fsPartial = ZhiweiDownloadEntry(
            id: "active:Unconfirmed 482910.crdownload",
            fileName: "Unconfirmed 482910",
            browserLabel: "Chromium",
            bytesCompleted: 12_000_000,
            bytesTotal: nil,
            isCompleted: false,
            targetURL: dlDir.appendingPathComponent("Unconfirmed 482910.crdownload")
        )
        let chromeProgress = ZhiweiProgressObservation(
            id: "prog-1",
            fileURL: dlDir.appendingPathComponent("WeavePivot-v0.1.1-universal.dmg"),
            fileName: "WeavePivot-v0.1.1-universal.dmg",
            operationLabel: nil,
            bytesCompleted: 14_000_000,
            bytesTotal: 28_000_000,
            fractionCompleted: 0.50,
            bytesPerSecond: 7_500_000
        )
        let merged = ZhiweiDownloadParser.mergeActiveEntries(
            filesystemEntries: [fsPartial],
            progressObservations: [chromeProgress],
            downloadsDirectoryURL: dlDir
        )
        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged.first?.fileName, "WeavePivot-v0.1.1-universal.dmg")
        XCTAssertEqual(merged.first?.bytesCompleted, 14_000_000)
        XCTAssertEqual(merged.first?.bytesTotal, 28_000_000)
        XCTAssertEqual(merged.first?.progress ?? -1, 0.50, accuracy: 0.001)
        XCTAssertEqual(merged.first?.bytesPerSecond ?? -1, 7_500_000, accuracy: 1.0)

        // 3. Live Foundation `Progress.addSubscriber(forFileURL:)` round-trip inside a temp directory.
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("weavepivot-nsprogress-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        final class ProgressSink: @unchecked Sendable {
            let lock = NSLock()
            var latestProgress: Double?
            var latestName: String?
        }
        let sink = ProgressSink()
        let monitor = LiveDownloadsMonitorProvider(downloadsURL: tempDir)
        monitor.startObserving { entries, _ in
            if let active = entries.first(where: { !$0.isCompleted }) {
                sink.lock.withLock {
                    sink.latestProgress = active.progress
                    sink.latestName = active.fileName
                }
            }
        }
        defer { monitor.stopObserving() }

        let published = Progress(totalUnitCount: 20_000_000)
        published.kind = .file
        published.fileOperationKind = .downloading
        published.fileURL = tempDir.appendingPathComponent("ChromeArchive.zip.crdownload")
        published.completedUnitCount = 13_000_000
        published.publish()
        defer { published.unpublish() }

        for _ in 0..<25 {
            if sink.lock.withLock({ sink.latestProgress != nil }) { break }
            try await Task.sleep(for: .milliseconds(30))
        }
        XCTAssertEqual(sink.lock.withLock { sink.latestName }, "ChromeArchive.zip")
        XCTAssertEqual(sink.lock.withLock { sink.latestProgress } ?? -1, 0.65, accuracy: 0.02)
    }

    @MainActor
    func testRealIslandPanelClickOnDormantDownloadBannerButtonsFiresAction() async throws {
        _ = NSApplication.shared
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }

        let host = IslandStageHost(
            haptics: IslandStageTests.SilentTestHaptics(),
            localize: { $0 },
            onOpenHub: {},
            onOpenSettings: {},
            dragPasteboard: board
        )
        host.install(liveMonitoring: false)
        defer { host.shutDown() }

        var firedActionIDs: [String] = []
        host.onHandleTransientPulseAction = { _, action in
            firedActionIDs.append(action.actionID)
        }

        let dlPulse = IslandTransientPulse(
            id: "zhiwei.download.done",
            pluginID: WeaveZhiweiPlugin.pluginID,
            widgetID: WeaveZhiweiPlugin.widgetID,
            iconName: "download",
            label: "WeavePivot-universal.zip",
            value: "已完成",
            progress: 1.0,
            tone: .emerald,
            durationSeconds: 6.0,
            priority: 29,
            isSensitive: true,
            actions: [
                IslandTransientPulseAction(id: "open", title: "打开", iconName: "openExternal", actionID: "zhiwei.download.open:1"),
                IslandTransientPulseAction(id: "reveal", title: "访达", iconName: "folderOpen", actionID: "zhiwei.download.reveal:1"),
                IslandTransientPulseAction(id: "collect", title: "入织台", iconName: "saveToDesk", actionID: "zhiwei.download.collect:1"),
            ]
        )
        host.presentTransientPulse(dlPulse)
        let panel = try XCTUnwrap(host.panel)
        panel.ignoresMouseEvents = false
        panel.contentView?.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(100))
        panel.contentView?.layoutSubtreeIfNeeded()

        let stripScreen = try XCTUnwrap(host.layout.transientPulseActionStripScreenRect)
        // Verify each of the 3 banner buttons (`打开`, `访达`, `入织台`) fires its exact actionID individually,
        // including after pointerEntered (real live-hover flow on a notched display), and clicking non-button
        // banner background never hijacks into `.compact`.
        host.debugDispatchForProof(.pointerEntered)
        let afterHoverStrip = try XCTUnwrap(host.layout.transientPulseActionStripScreenRect)
        XCTAssertEqual(afterHoverStrip, stripScreen)

        // Click non-button filename background: must NOT hijack to open `.compact`
        let bgScreenPt = CGPoint(x: stripScreen.minX + stripScreen.width * 0.25, y: stripScreen.midY)
        let bgWinPt = panel.convertPoint(fromScreen: bgScreenPt)
        panel.sendEvent(NSEvent.mouseEvent(
            with: .leftMouseDown,
            location: bgWinPt,
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: panel.windowNumber,
            context: nil,
            eventNumber: 8,
            clickCount: 1,
            pressure: 1
        )!)
        panel.sendEvent(NSEvent.mouseEvent(
            with: .leftMouseUp,
            location: bgWinPt,
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime + 0.02,
            windowNumber: panel.windowNumber,
            context: nil,
            eventNumber: 9,
            clickCount: 1,
            pressure: 0
        )!)
        try await Task.sleep(for: .milliseconds(40))
        XCTAssertEqual(host.context.state, .dormant, "Clicking banner filename background must not open compact Island")
        XCTAssertNotNil(host.activeTransientPulse)

        var seenActions = Set<String>()
        var trace: [String] = []
        for fractionX in [0.60, 0.72, 0.88] {
            if host.context.state != .dormant {
                host.debugDispatchForProof(.outsideClicked)
                try await Task.sleep(for: .milliseconds(80))
                panel.contentView?.layoutSubtreeIfNeeded()
            }
            if host.activeTransientPulse == nil {
                host.presentTransientPulse(dlPulse)
                panel.ignoresMouseEvents = false
                panel.contentView?.layoutSubtreeIfNeeded()
                try await Task.sleep(for: .milliseconds(60))
            }
            guard host.context.state == .dormant else {
                trace.append("skip@\(fractionX):state=\(host.context.state)")
                continue
            }
            let beforeCount = firedActionIDs.count
            let screenPt = CGPoint(
                x: stripScreen.minX + stripScreen.width * fractionX,
                y: stripScreen.midY
            )
            XCTAssertFalse(
                host.containsDormantOrAwakeClickPoint(screenPt),
                "Point inside action banner strip must NOT be hijacked as a dormant Island-open tap"
            )
            let winPt = panel.convertPoint(fromScreen: screenPt)
            let down = NSEvent.mouseEvent(
                with: .leftMouseDown,
                location: winPt,
                modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: panel.windowNumber,
                context: nil,
                eventNumber: 10,
                clickCount: 1,
                pressure: 1
            )!
            let up = NSEvent.mouseEvent(
                with: .leftMouseUp,
                location: winPt,
                modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime + 0.02,
                windowNumber: panel.windowNumber,
                context: nil,
                eventNumber: 11,
                clickCount: 1,
                pressure: 0
            )!
            panel.sendEvent(down)
            panel.sendEvent(up)
            try await Task.sleep(for: .milliseconds(50))
            let newFired = Array(firedActionIDs.dropFirst(beforeCount))
            trace.append("\(fractionX)->fired=\(newFired),state=\(host.context.state)")
            for id in newFired { seenActions.insert(id) }
        }
        XCTAssertTrue(seenActions.contains("zhiwei.download.open:1"), "Missing open; trace=\(trace)")
        XCTAssertTrue(seenActions.contains("zhiwei.download.reveal:1"), "Missing reveal (访达); trace=\(trace)")
        XCTAssertTrue(seenActions.contains("zhiwei.download.collect:1"), "Missing collect; trace=\(trace)")
    }

    @MainActor
    func testWukongSymmetricDormantLiveWingsAndFeatureExpressions() throws {
        _ = NSApplication.shared
        let notch = IslandScreenTop(
            displayID: 1,
            screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            visibleFrame: CGRect(x: 0, y: 0, width: 1512, height: 945),
            safeAreaTop: 32,
            auxLeft: CGRect(x: 0, y: 950, width: 663.5, height: 32),
            auxRight: CGRect(x: 848.5, y: 950, width: 663.5, height: 32),
            backingScale: 2.0
        )

        // 1. Unified compact symmetric dormant live wing, wingHUD, and hover keep exact symmetric 286 pt wings across ALL modes,
        //    and `.wingHUD` expands vertically below the notch (+18 pt) for the dedicated progress bar / Ruyi morph chin.
        let wukongLive = try XCTUnwrap(
            IslandLayoutEngine.layout(state: .dormant, on: notch, hasLiveDormantWings: true, hasResidentCompanion: true)
        )
        let wukongHUD = try XCTUnwrap(
            IslandLayoutEngine.layout(state: .dormant, on: notch, hasLiveDormantWings: true, hasResidentCompanion: true, transientPulseMode: .wingHUD)
        )
        let classicIdle = try XCTUnwrap(
            IslandLayoutEngine.layout(state: .dormant, on: notch, hasLiveDormantWings: false, hasResidentCompanion: false)
        )
        let classicLive = try XCTUnwrap(
            IslandLayoutEngine.layout(state: .dormant, on: notch, hasLiveDormantWings: true, hasResidentCompanion: false)
        )
        let classicHUD = try XCTUnwrap(
            IslandLayoutEngine.layout(state: .dormant, on: notch, hasLiveDormantWings: true, hasResidentCompanion: false, transientPulseMode: .wingHUD)
        )
        let hoverLayout = try XCTUnwrap(
            IslandLayoutEngine.layout(state: .dormant, on: notch, hasLiveDormantWings: true, hasResidentCompanion: true, isPointerHoveringDormant: true)
        )
        XCTAssertEqual(wukongLive.islandRect.width, 286, accuracy: 0.5)
        XCTAssertEqual(wukongLive.islandRect.height, notch.safeAreaTop, accuracy: 0.5)
        XCTAssertEqual(wukongHUD.islandRect.width, wukongLive.islandRect.width, accuracy: 0.5)
        XCTAssertEqual(wukongHUD.islandRect.height, notch.safeAreaTop + 18, accuracy: 0.5)
        XCTAssertNil(classicIdle.externalCompanionRect)
        XCTAssertEqual(classicLive.islandRect.width, 286, accuracy: 0.5)
        XCTAssertEqual(classicHUD.islandRect.width, 286, accuracy: 0.5)
        XCTAssertEqual(classicHUD.islandRect.height, notch.safeAreaTop + 18, accuracy: 0.5)
        XCTAssertEqual(hoverLayout.islandRect.width, wukongLive.islandRect.width, accuracy: 0.5)
        XCTAssertEqual(hoverLayout.islandRect.height, wukongLive.islandRect.height, accuracy: 0.5)
        let leftW = try XCTUnwrap(wukongLive.leftWingRect).width
        let rightW = try XCTUnwrap(wukongLive.rightWingRect).width
        XCTAssertEqual(leftW, rightW, accuracy: 0.5, "Left Wukong wing and right content wing must be strictly symmetric")
        XCTAssertEqual(rightW, 40.5, accuracy: 0.5, "Right wing must match Wukong's 40 pt companion width")

        // 1b. `.goldenZen` (hasResidentCompanion == false, usesWukongSymmetricWings == true) keeps idle wingless notch
        //     without external perch, yet renders compact 286 pt symmetric live wings & 18 pt below-notch HUD progress.
        let goldenIdle = try XCTUnwrap(
            IslandLayoutEngine.layout(
                state: .dormant,
                on: notch,
                hasLiveDormantWings: false,
                hasResidentCompanion: false,
                usesWukongSymmetricWings: true
            )
        )
        let goldenLive = try XCTUnwrap(
            IslandLayoutEngine.layout(
                state: .dormant,
                on: notch,
                hasLiveDormantWings: true,
                hasResidentCompanion: false,
                usesWukongSymmetricWings: true
            )
        )
        let goldenHUD = try XCTUnwrap(
            IslandLayoutEngine.layout(
                state: .dormant,
                on: notch,
                hasLiveDormantWings: true,
                hasResidentCompanion: false,
                usesWukongSymmetricWings: true,
                transientPulseMode: .wingHUD
            )
        )
        XCTAssertNil(goldenIdle.externalCompanionRect)
        XCTAssertEqual(goldenLive.islandRect.width, 286, accuracy: 0.5)
        XCTAssertEqual(try XCTUnwrap(goldenLive.leftWingRect).width, 40.5, accuracy: 0.5)
        XCTAssertEqual(try XCTUnwrap(goldenLive.rightWingRect).width, 40.5, accuracy: 0.5)
        XCTAssertEqual(goldenHUD.islandRect.width, 286, accuracy: 0.5)
        XCTAssertEqual(goldenHUD.islandRect.height, notch.safeAreaTop + 18, accuracy: 0.5)

        // 2. Wukong expressions + iconless right-wing projection + below-notch progress bar for Music + all Zhiwei Phase 1 features.
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let host = IslandStageHost(
            haptics: IslandStageTests.SilentTestHaptics(),
            localize: { $0 },
            onOpenHub: {},
            onOpenSettings: {},
            dragPasteboard: board
        )
        host.install(liveMonitoring: false)
        defer { host.shutDown() }
        host.islandPreferences.companionMode = .wukong

        // Music playing -> Wukong `.groove` + right-wing jumping waveform (no music icon, no below-notch progress bar)
        host.activeWidgetLiveWing = IslandWidgetLiveWingSnapshot(
            widgetID: "builtin.media.nowPlaying",
            iconName: "music",
            leftLabel: "Test Track",
            rightLabel: "♪",
            priority: 18
        )
        XCTAssertEqual(host.currentWukongVisorExpression, .groove)
        let musicIndicator = try XCTUnwrap(IslandWingStatusView.indicators(for: host).first)
        XCTAssertTrue(musicIndicator.usesWukongFeatureExpression)
        XCTAssertTrue(musicIndicator.isMusicWaveform)
        XCTAssertNil(IslandWingStatusView.belowNotchProgressIndicator(for: host))

        // Classic mode parity -> keeps symmetric iconless jumping waveform & compact wing geometry
        host.islandPreferences.companionMode = .classic
        let classicMusic = try XCTUnwrap(IslandWingStatusView.indicators(for: host).first)
        XCTAssertTrue(classicMusic.usesWukongFeatureExpression)
        XCTAssertTrue(classicMusic.isMusicWaveform)
        host.islandPreferences.companionMode = .wukong

        // Running Timer -> Wukong `.focusClock` + iconless time `"24:58"` (no below-notch progress bar)
        host.activeWidgetLiveWing = IslandWidgetLiveWingSnapshot(
            widgetID: WeaveZhiweiPlugin.widgetID,
            iconName: "stopwatch",
            leftLabel: nil,
            rightLabel: "24:58",
            priority: 28
        )
        XCTAssertEqual(host.currentWukongVisorExpression, .focusClock)
        let timerInd = try XCTUnwrap(IslandWingStatusView.indicators(for: host).first)
        XCTAssertTrue(timerInd.usesWukongFeatureExpression)
        XCTAssertFalse(timerInd.isMusicWaveform)
        XCTAssertEqual(timerInd.value, "24:58")
        XCTAssertNil(IslandWingStatusView.belowNotchProgressIndicator(for: host))

        // Active Download -> Wukong `.downloadFlow` + iconless percentage + below-notch progress strip
        host.activeWidgetLiveWing = IslandWidgetLiveWingSnapshot(
            widgetID: WeaveZhiweiPlugin.widgetID,
            iconName: "download",
            leftLabel: nil,
            rightLabel: "65%",
            progress: 0.65,
            priority: 26
        )
        XCTAssertEqual(host.currentWukongVisorExpression, .downloadFlow)
        let dlInd = try XCTUnwrap(IslandWingStatusView.indicators(for: host).first)
        XCTAssertTrue(dlInd.usesWukongFeatureExpression)
        XCTAssertEqual(dlInd.progress ?? -1, 0.65, accuracy: 0.001)
        let dlBelow = try XCTUnwrap(IslandWingStatusView.belowNotchProgressIndicator(for: host))
        XCTAssertEqual(dlBelow.progress ?? -1, 0.65, accuracy: 0.001)

        // Low Battery wing -> Wukong `.lowBattery` + below-notch progress strip
        host.activeWidgetLiveWing = IslandWidgetLiveWingSnapshot(
            widgetID: WeaveZhiweiPlugin.widgetID,
            iconName: "batteryCharge",
            leftLabel: nil,
            rightLabel: "14%",
            progress: 0.14,
            priority: 20
        )
        XCTAssertEqual(host.currentWukongVisorExpression, .lowBattery)
        let batBelow = try XCTUnwrap(IslandWingStatusView.belowNotchProgressIndicator(for: host))
        XCTAssertEqual(batBelow.progress ?? -1, 0.14, accuracy: 0.001)

        // Camera / Mic -> Wukong `.sentinel` (no progress strip)
        host.activeWidgetLiveWing = IslandWidgetLiveWingSnapshot(
            widgetID: WeaveZhiweiPlugin.widgetID,
            iconName: "cameraLens",
            leftLabel: "镜",
            rightLabel: nil,
            priority: 31
        )
        XCTAssertEqual(host.currentWukongVisorExpression, .sentinel)
        XCTAssertNil(IslandWingStatusView.belowNotchProgressIndicator(for: host))

        // Volume pulse -> Wukong `.acoustic` + below-notch progress strip (and hides strip while Weft is open)
        host.presentTransientPulse(IslandTransientPulse(
            id: "zhiwei.volume",
            pluginID: WeaveZhiweiPlugin.pluginID,
            widgetID: WeaveZhiweiPlugin.widgetID,
            iconName: "volume",
            label: "Volume",
            value: "72%",
            progress: 0.72,
            tone: .blue,
            durationSeconds: 2.0,
            priority: 28,
            isSensitive: false
        ))
        XCTAssertEqual(host.currentWukongVisorExpression, .acoustic)
        XCTAssertTrue(try XCTUnwrap(IslandWingStatusView.indicators(for: host).first).usesWukongFeatureExpression)
        let volBelow = try XCTUnwrap(IslandWingStatusView.belowNotchProgressIndicator(for: host))
        XCTAssertEqual(volBelow.progress ?? -1, 0.72, accuracy: 0.001)
        host.isWeftVisible = true
        XCTAssertNil(IslandWingStatusView.belowNotchProgressIndicator(for: host))
        host.isWeftVisible = false

        // Muted volume pulse -> Wukong `.acousticMuted` + muted 0% below-notch progress track
        host.presentTransientPulse(IslandTransientPulse(
            id: "zhiwei.volume",
            pluginID: WeaveZhiweiPlugin.pluginID,
            widgetID: WeaveZhiweiPlugin.widgetID,
            iconName: "volumeMuted",
            label: "Muted",
            value: "静音",
            progress: 0,
            tone: .muted,
            durationSeconds: 2.0,
            priority: 28,
            isSensitive: false
        ))
        XCTAssertEqual(host.currentWukongVisorExpression, .acousticMuted)
        let muteBelow = try XCTUnwrap(IslandWingStatusView.belowNotchProgressIndicator(for: host))
        XCTAssertEqual(muteBelow.progress ?? -1, 0.0, accuracy: 0.001)

        // Charging pulse -> Wukong `.charging` + below-notch progress strip
        host.presentTransientPulse(IslandTransientPulse(
            id: "zhiwei.power",
            pluginID: WeaveZhiweiPlugin.pluginID,
            widgetID: WeaveZhiweiPlugin.widgetID,
            iconName: "batteryCharge",
            label: "Charging",
            value: "86%",
            progress: 0.86,
            tone: .emerald,
            durationSeconds: 2.3,
            priority: 29,
            isSensitive: false
        ))
        XCTAssertEqual(host.currentWukongVisorExpression, .charging)
        let chgBelow = try XCTUnwrap(IslandWingStatusView.belowNotchProgressIndicator(for: host))
        XCTAssertEqual(chgBelow.progress ?? -1, 0.86, accuracy: 0.001)

        // Mist Shield redacts Wukong expression back to `.doze`
        host.setMistEnabled(true)
        XCTAssertEqual(host.currentWukongVisorExpression, .doze)

        // End-to-end `.goldenZen` host check: un-mist and present a `.wingHUD` volume pulse -> compact width + below-notch progress chin
        host.setMistEnabled(false)
        host.islandPreferences.companionMode = .goldenZen
        host.activeWidgetLiveWing = nil
        host.presentTransientPulse(IslandTransientPulse(
            id: "zhiwei.volume",
            pluginID: WeaveZhiweiPlugin.pluginID,
            widgetID: WeaveZhiweiPlugin.widgetID,
            iconName: "volume",
            label: "Volume",
            value: "64%",
            progress: 0.64,
            tone: .blue,
            durationSeconds: 2.0,
            priority: 28,
            isSensitive: false
        ))
        XCTAssertTrue(host.isWukongVisorEnabled)
        XCTAssertFalse(host.showsResidentWukong)
        XCTAssertEqual(host.activeDormantTransientPulseMode, .wingHUD)
        XCTAssertNotNil(IslandWingStatusView.belowNotchProgressIndicator(for: host))
        let goldenResolvedWidth = IslandSizeSpec.spec(
            for: .dormant,
            gapWidth: 185,
            mode: .notchFused,
            hasLiveDormantWings: host.hasLiveDormantWings,
            hasResidentCompanion: host.showsResidentWukong,
            usesWukongSymmetricWings: host.isWukongVisorEnabled,
            isPointerHoveringDormant: host.isHoveringDormantIsland,
            isWeftVisible: host.isWeftVisible,
            transientPulseMode: host.activeDormantTransientPulseMode
        )
        XCTAssertEqual(goldenResolvedWidth.width, 286, accuracy: 0.5)
        XCTAssertEqual(goldenResolvedWidth.belowNeckHeight, 18, accuracy: 0.5)
        if host.layout.mode == .notchFused {
            XCTAssertEqual(host.layout.islandRect.width, 286, accuracy: 0.5)
            XCTAssertEqual(host.layout.islandRect.height, host.layout.safeAreaTop + 18, accuracy: 0.5)
        } else {
            XCTAssertEqual(host.layout.islandRect.width, 132, accuracy: 0.5)
            XCTAssertEqual(host.layout.islandRect.height, 54, accuracy: 0.5)
        }

        // Classic mode (.classic / 素墨) mirrors the exact compact symmetric `.wingHUD` geometry + below-notch progress bar
        host.islandPreferences.companionMode = .classic
        host.recomputeLayout(for: host.activeScreen())
        XCTAssertFalse(host.isWukongVisorEnabled)
        XCTAssertNotNil(IslandWingStatusView.belowNotchProgressIndicator(for: host))
        if host.layout.mode == .notchFused {
            XCTAssertEqual(host.layout.islandRect.width, 286, accuracy: 0.5)
            XCTAssertEqual(host.layout.islandRect.height, host.layout.safeAreaTop + 18, accuracy: 0.5)
        } else {
            XCTAssertEqual(host.layout.islandRect.width, 132, accuracy: 0.5)
            XCTAssertEqual(host.layout.islandRect.height, 54, accuracy: 0.5)
        }
    }

    @MainActor
    func testDormantWingHUDRetractsCleanlyAcrossAllCompanionModesAndDeferredHoverFlows() async throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }

        let host = IslandStageHost(
            haptics: IslandStageTests.SilentTestHaptics(),
            localize: { $0 },
            onOpenHub: {},
            onOpenSettings: {},
            dragPasteboard: board
        )
        host.install(liveMonitoring: false)
        defer { host.shutDown() }

        let volumePulse = IslandTransientPulse(
            id: "zhiwei.volume",
            pluginID: WeaveZhiweiPlugin.pluginID,
            widgetID: WeaveZhiweiPlugin.widgetID,
            iconName: "volume",
            label: "Volume",
            value: "70%",
            progress: 0.70,
            tone: .blue,
            durationSeconds: 1.5,
            priority: 28,
            isSensitive: false
        )

        // 1. All 3 companion modes expand into `.wingHUD` cleanly and retract back to exact resting idle.
        for mode in IslandCompanionMode.allCases {
            var prefs = host.islandPreferences
            prefs.companionMode = mode
            host.applyIslandPreferences(prefs)
            host.activeWidgetLiveWing = nil
            host.dismissTransientPulse()
            host.recomputeLayout(for: host.activeScreen())
            let resting = host.layout
            XCTAssertEqual(
                resting.externalCompanionRect != nil,
                mode == .wukong && !(host.layout.mode == .detachedCapsule && prefs.detachedStyle == .autoHideThread)
            )

            host.presentTransientPulse(volumePulse)
            XCTAssertEqual(host.activeDormantTransientPulseMode, .wingHUD)
            XCTAssertNil(host.layout.externalCompanionRect, "Wing HUD puts Wukong inside left wing for \(mode)")
            XCTAssertEqual(
                host.layout.islandRect.height,
                host.layout.mode == .notchFused ? host.layout.safeAreaTop + 18 : 54,
                accuracy: 0.5
            )

            host.dismissTransientPulse(id: volumePulse.id)
            XCTAssertNil(host.activeTransientPulse)
            XCTAssertFalse(host.hasLiveDormantWings)
            XCTAssertEqual(host.layout, resting, "Dismissing wingHUD must restore exact idle layout for \(mode)")
        }

        // 2. Deferred pulse dismissal across hover -> Weft reveal -> Weft dismiss with pointer outside.
        var wukongPrefs = host.islandPreferences
        wukongPrefs.companionMode = .wukong
        host.applyIslandPreferences(wukongPrefs)
        let wukongRest = host.layout

        host.presentTransientPulse(volumePulse)
        host.debugDispatchForProof(.pointerEntered)
        host.transientPulseDeferredDismiss = true
        host.setWeftVisible(true)
        XCTAssertTrue(host.isWeftVisible)
        host.setWeftVisible(false)
        XCTAssertFalse(host.isWeftVisible)
        // Simulate pointer already moved outside notch before Weft closed
        if host.context.pointerInside {
            host.debugDispatchForProof(.pointerLeft)
        }
        try await Task.sleep(for: .milliseconds(980))
        XCTAssertNil(host.activeTransientPulse, "Deferred wingHUD dismiss must complete after Weft closes")
        XCTAssertEqual(host.layout, wukongRest, "Wukong Island must retract back to 185x32 with external perch after deferred dismiss")

        // 3. Download wing ending via `performIslandLiveWingsRefresh` returning empty must retract both width and height.
        final class DownloadFlagBox: @unchecked Sendable {
            var active = true
        }
        let downloadFlag = DownloadFlagBox()
        host.onFetchIslandLiveWingSnapshots = {
            downloadFlag.active ? [
                IslandWidgetLiveWingSnapshot(
                    widgetID: WeaveZhiweiPlugin.widgetID,
                    iconName: "download",
                    leftLabel: nil,
                    rightLabel: "64%",
                    progress: 0.64,
                    priority: 26
                )
            ] : []
        }
        await host.refreshIslandLiveWingsNow()
        XCTAssertEqual(host.activeDormantTransientPulseMode, .wingHUD)
        XCTAssertNil(host.layout.externalCompanionRect)
        downloadFlag.active = false
        await host.refreshIslandLiveWingsNow()
        XCTAssertEqual(host.layout, wukongRest, "Ending active download wing must restore exact Wukong idle geometry")
    }

    @MainActor
    func testWukongLiveExpressionPhaseAdvancesAndHibernatesCleanly() {
        let motion = IslandMotionTransientState()
        XCTAssertEqual(motion.wukongLivePhase, 0)

        motion.stepWukongPhysics(dt: 1.0 / 60.0, isAudioWaveActive: false, isLiveExpressionActive: true)
        XCTAssertGreaterThan(motion.wukongLivePhase, 0)
        XCTAssertEqual(motion.wukongAudioPhase, 0)

        motion.stepWukongPhysics(dt: 1.0 / 60.0, isAudioWaveActive: false, isLiveExpressionActive: false)
        XCTAssertEqual(motion.wukongLivePhase, 0, "Hibernating resets wukongLivePhase cleanly")

        motion.stepWukongPhysics(dt: 1.0 / 60.0, isAudioWaveActive: false, isLiveExpressionActive: true)
        motion.snapWukongToDormantRest()
        XCTAssertEqual(motion.wukongLivePhase, 0)
    }

    @MainActor
    func testDormantHoverAndWeftPreserveMusicGrooveWaveformAndShowWeftIconWhenEmpty() async throws {
        _ = NSApplication.shared
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }

        let host = IslandStageHost(
            haptics: IslandStageTests.SilentTestHaptics(),
            localize: { $0 },
            onOpenHub: {},
            onOpenSettings: {},
            dragPasteboard: board
        )
        host.install(liveMonitoring: false)
        defer { host.shutDown() }

        host.islandPreferences.companionMode = .wukong
        host.recomputeLayout(for: host.activeScreen())

        // 1. With music playing during Golden Weft, Wukong keeps `.groove` headphones
        //    instead of falling back to `.curious` so the right-wing waveform keeps jumping.
        host.activeWidgetLiveWing = IslandWidgetLiveWingSnapshot(
            widgetID: "builtin.media.nowPlaying",
            iconName: "music",
            leftLabel: "Test Track",
            rightLabel: "♪",
            priority: 18
        )
        host.hasMediaPlaybackLiveWing = true
        host.setWeftVisible(true)
        host.motion.cancelWukongBackflip()
        host.motion.wukongOverrideTemperament = nil
        XCTAssertEqual(host.currentWukongVisorExpression, .groove)

        // With live activity present (`hasStatus == true`), the empty-hover Weft icon stays hidden.
        let view = NSHostingView(rootView: IslandStageView(host: host).environment(\.accessibilityEnabled, true))
        let window = NSWindow(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        defer { window.orderOut(nil) }

        func element(_ id: String, in object: AnyObject) -> AnyObject? {
            if object.accessibilityIdentifier?() == id { return object }
            for child in object.accessibilityChildren?() ?? [] {
                if let found = element(id, in: child as AnyObject) { return found }
            }
            return nil
        }

        let geometry = try XCTUnwrap(host.layout)
        window.setFrame(CGRect(origin: CGPoint(x: 80, y: 80), size: geometry.panelFrame.size), display: true)
        window.orderBack(nil)
        view.layoutSubtreeIfNeeded()
        XCTAssertNil(element("island.collar.weft", in: view), "Right wing must not add .goldenWeft icon when status/waveform is active")

        // 2. When no other live activity exists while hovering / Golden Weft is open (`hasStatus == false`),
        //    the right wing shows `.goldenWeft` so the right collar never sits empty black,
        //    and Wukong settles to `.curious` when music stops.
        host.activeWidgetLiveWing = nil
        host.hasMediaPlaybackLiveWing = false
        XCTAssertEqual(host.currentWukongVisorExpression, .curious)
        for _ in 0..<40 {
            view.layoutSubtreeIfNeeded()
            if element("island.collar.weft", in: view) != nil { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertNotNil(element("island.collar.weft", in: view), "Right wing should display Golden Weft icon when hovering with no other active indicator")
    }

    private final class LockedBox<T>: @unchecked Sendable {
        private let lock = NSLock()
        private var storage: T
        init(_ initial: T) { self.storage = initial }
        var value: T { lock.withLock { storage } }
        func mutate(_ body: (inout T) -> Void) { lock.withLock { body(&storage) } }
    }

    @MainActor
    func testPhase2BluetoothPeripheralBatteryParserAndWirelessConnectPulse() async throws {
        // 1. Pure parser validates wireless HID / per-bud battery properties and rejects wired FIFO devices.
        XCTAssertNil(
            ZhiweiPeripheralBatteryParser.parse(properties: [
                "Product": "Apple Internal Keyboard",
                "Transport": "FIFO",
                "BatteryPercent": 100,
            ])
        )
        let podsEntry = try XCTUnwrap(
            ZhiweiPeripheralBatteryParser.parse(properties: [
                "Product": "AirPods Pro",
                "Transport": "Bluetooth",
                "BatteryPercentLeft": 95,
                "BatteryPercentRight": 90,
                "BatteryPercentCase": 80,
                "DeviceAddress": "AA-BB-CC",
            ])
        )
        let keyboardEntry = try XCTUnwrap(
            ZhiweiPeripheralBatteryParser.parse(properties: [
                "Product": "Magic Keyboard",
                "Transport": "Bluetooth",
                "BatteryPercent": 100,
                "SerialNumber": "MK-001",
            ])
        )

        let audioDevices = [
            JadeLivePulseAudioDevice(id: "1", name: "MacBook Pro Speakers", isDefault: false, transport: .builtIn),
            JadeLivePulseAudioDevice(id: "2", name: "AirPods Pro", isDefault: true, transport: .bluetooth),
        ]
        let merged = ZhiweiPeripheralBatteryParser.merge(
            audioDevices: audioDevices,
            peripheralBatteries: [podsEntry, keyboardEntry]
        )
        XCTAssertEqual(merged.count, 2)
        XCTAssertEqual(merged[0].name, "AirPods Pro")
        XCTAssertTrue(merged[0].isAudioDevice)
        XCTAssertTrue(merged[0].isActiveOutput)
        XCTAssertEqual(merged[0].batterySummaryLabel, "L95·R90·C80")
        XCTAssertEqual(merged[0].primaryBatteryPercent, 90)
        XCTAssertEqual(merged[1].name, "Magic Keyboard")
        XCTAssertEqual(merged[1].batterySummaryLabel, "100%")

        // 2. Live plugin emits `.headphones` pulse with battery progress & Wukong `.headset` -> `.groove` mapping.
        let pulses = LockedBox<[IslandTransientPulse]>([])
        let audioMock = MockZhiweiAudioProvider(
            snapshot: ZhiweiAudioSnapshot(
                outputVolume: 0.5,
                defaultOutputDeviceID: "1",
                defaultOutputDeviceName: "MacBook Pro Speakers",
                outputDevices: [audioDevices[0]]
            )
        )
        let btMock = MockZhiweiPeripheralBatteryProvider(entries: [podsEntry, keyboardEntry])
        let netMock = MockZhiweiNetworkProvider()
        let dispMock = MockZhiweiDisplayProvider()

        let plugin = WeaveZhiweiPlugin(
            powerProvider: MockZhiweiPowerProvider(),
            audioProvider: audioMock,
            cameraProvider: MockZhiweiCameraProvider(),
            downloadProvider: MockZhiweiDownloadProvider(),
            peripheralBatteryProvider: btMock,
            headsetProvider: MockZhiweiBluetoothHeadsetProvider(),
            networkProvider: netMock,
            displayProvider: dispMock,
            hostActions: ZhiweiPluginHostActions(
                localize: { $0 },
                onTransientPulse: { pulse in pulses.mutate { $0.append(pulse) } }
            )
        )
        try await plugin.activate(context: PluginContext(pluginID: WeaveZhiweiPlugin.pluginID, grantedCapabilities: [], kernelVersion: SemanticVersion(major: 0, minor: 1, patch: 0)))
        defer { Task { await plugin.deactivate() } }

        audioMock.emit(
            ZhiweiAudioSnapshot(
                outputVolume: 0.5,
                defaultOutputDeviceID: "2",
                defaultOutputDeviceName: "AirPods Pro",
                outputDevices: audioDevices
            )
        )
        let lastPulse = try XCTUnwrap(pulses.value.last)
        XCTAssertEqual(lastPulse.id, "zhiwei.bluetooth.audio")
        XCTAssertEqual(lastPulse.iconName, "headphones")
        XCTAssertEqual(lastPulse.label, "AirPods Pro")
        XCTAssertEqual(lastPulse.value, "L95·R90·C80")
        XCTAssertEqual(lastPulse.progress ?? -1, 0.90, accuracy: 0.001)

        XCTAssertEqual(
            IslandStageHost.wukongLiveActivityHint(iconName: "headphones", isDestructive: false, isTransientPulse: true),
            .headset
        )
        XCTAssertEqual(
            WukongVisorExpression.resolve(temperament: .calmAlert, state: .dormant, liveActivityHint: .headset),
            .headsetConnect
        )
        XCTAssertEqual(
            WukongVisorExpression.resolve(temperament: .calmAlert, state: .dormant, liveActivityHint: .network),
            .networkPulse
        )
        XCTAssertEqual(
            WukongVisorExpression.resolve(temperament: .calmAlert, state: .dormant, liveActivityHint: .networkOffline),
            .networkOffline
        )
        XCTAssertEqual(
            WukongVisorExpression.resolve(temperament: .calmAlert, state: .dormant, liveActivityHint: .display),
            .displayLink
        )
        XCTAssertEqual(
            WukongVisorExpression.resolve(temperament: .calmAlert, state: .dormant, liveActivityHint: .focusQuiet),
            .focusQuiet
        )
        for expr in [WukongVisorExpression.headsetConnect, .networkPulse, .networkOffline, .displayLink, .focusQuiet] {
            XCTAssertTrue(expr.hasContinuousLiveAnimation)
        }
    }

    @MainActor
    func testPhase2NetworkVPNExternalDisplayPulsesAndFocusQuietSuppression() async throws {
        let pulses = LockedBox<[IslandTransientPulse]>([])
        let powerMock = MockZhiweiPowerProvider(
            snapshot: ZhiweiPowerSnapshot(hasBattery: true, percentage: 60, isCharging: false, isPluggedIn: false)
        )
        let audioMock = MockZhiweiAudioProvider(
            snapshot: ZhiweiAudioSnapshot(outputVolume: 0.5, defaultOutputDeviceID: "1", defaultOutputDeviceName: "Built-in")
        )
        let btMock = MockZhiweiPeripheralBatteryProvider()
        let netMock = MockZhiweiNetworkProvider(snapshot: ZhiweiNetworkSnapshot(kind: .wifi, isOnline: true, isVPNActive: false))
        let dispMock = MockZhiweiDisplayProvider(
            snapshot: ZhiweiDisplaySnapshot(displays: [
                ZhiweiDisplayEntry(id: 1, isBuiltIn: true, pixelWidth: 3456, pixelHeight: 2234, refreshRateHz: 120)
            ])
        )

        let plugin = WeaveZhiweiPlugin(
            powerProvider: powerMock,
            audioProvider: audioMock,
            cameraProvider: MockZhiweiCameraProvider(),
            downloadProvider: MockZhiweiDownloadProvider(),
            peripheralBatteryProvider: btMock,
            headsetProvider: MockZhiweiBluetoothHeadsetProvider(),
            networkProvider: netMock,
            displayProvider: dispMock,
            hostActions: ZhiweiPluginHostActions(
                localize: { $0 },
                onTransientPulse: { pulse in pulses.mutate { $0.append(pulse) } }
            )
        )
        try await plugin.activate(context: PluginContext(pluginID: WeaveZhiweiPlugin.pluginID, grantedCapabilities: [], kernelVersion: SemanticVersion(major: 0, minor: 1, patch: 0)))
        defer { Task { await plugin.deactivate() } }

        // 1. Initial network callback sets baseline without cold-start spam.
        netMock.emit(ZhiweiNetworkSnapshot(kind: .wifi, isOnline: true, isVPNActive: false))
        XCTAssertTrue(pulses.value.isEmpty)

        // 2. Online -> Offline emits urgent `wifiOffline` pulse and dormant offline live wing.
        netMock.emit(ZhiweiNetworkSnapshot(kind: .offline, isOnline: false, isVPNActive: false))
        XCTAssertEqual(pulses.value.last?.iconName, "wifiOffline")
        XCTAssertEqual(pulses.value.last?.tone, .destructive)
        let offlineWing = await plugin.islandLiveWingSnapshot(widgetID: WeaveZhiweiPlugin.widgetID)
        XCTAssertEqual(offlineWing?.iconName, "wifiOffline")

        // 3. Offline -> Online + VPN toggle emit clean pulses.
        netMock.emit(ZhiweiNetworkSnapshot(kind: .wifi, isOnline: true, isVPNActive: false))
        XCTAssertEqual(pulses.value.last?.iconName, "wifi")
        netMock.emit(ZhiweiNetworkSnapshot(kind: .wifi, isOnline: true, isVPNActive: true))
        XCTAssertEqual(pulses.value.last?.iconName, "shield")
        XCTAssertEqual(pulses.value.last?.value, "VPN")

        // 4. External display connect & disconnect emit `desktop` pulses with resolution/Hz.
        dispMock.emit(ZhiweiDisplaySnapshot(displays: [
            ZhiweiDisplayEntry(id: 1, isBuiltIn: true, pixelWidth: 3456, pixelHeight: 2234, refreshRateHz: 120),
            ZhiweiDisplayEntry(id: 2, isBuiltIn: false, pixelWidth: 3840, pixelHeight: 2160, refreshRateHz: 120),
        ]))
        XCTAssertEqual(pulses.value.last?.iconName, "desktop")
        XCTAssertEqual(pulses.value.last?.value, "3840×2160 · 120Hz")

        // 5. Focus Quiet suppresses non-urgent pulses during an active focus timer, while urgent pulses still pass.
        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(pluginID: WeaveZhiweiPlugin.pluginID, surfaceID: "s", actionID: WeaveZhiweiPlugin.ActionID.focusQuietToggle),
            widgetID: WeaveZhiweiPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: false
        )
        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(pluginID: WeaveZhiweiPlugin.pluginID, surfaceID: "s", actionID: WeaveZhiweiPlugin.ActionID.timerToggle),
            widgetID: WeaveZhiweiPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: false
        )
        let countBeforeQuiet = pulses.value.count
        audioMock.emit(ZhiweiAudioSnapshot(outputVolume: 0.75, defaultOutputDeviceID: "1", defaultOutputDeviceName: "Built-in"))
        dispMock.emit(ZhiweiDisplaySnapshot(displays: [
            ZhiweiDisplayEntry(id: 1, isBuiltIn: true, pixelWidth: 3456, pixelHeight: 2234, refreshRateHz: 120),
        ]))
        XCTAssertEqual(pulses.value.count, countBeforeQuiet, "Non-urgent volume/display pulses must be suppressed during Focus Quiet")

        // Urgent low-battery & network-offline pulses bypass Focus Quiet.
        powerMock.emit(ZhiweiPowerSnapshot(hasBattery: true, percentage: 15, isCharging: false, isPluggedIn: false))
        XCTAssertEqual(pulses.value.last?.id, "zhiwei.power.low")

        // 6. Disabling Phase 2 toggles immediately stops system observers (0% idle CPU).
        await plugin.handleSettingChanged(key: WeaveZhiweiPlugin.SettingKey.bluetoothEnabled, value: .bool(false))
        await plugin.handleSettingChanged(key: WeaveZhiweiPlugin.SettingKey.networkEnabled, value: .bool(false))
        await plugin.handleSettingChanged(key: WeaveZhiweiPlugin.SettingKey.displayEnabled, value: .bool(false))
        XCTAssertFalse(btMock.isObserving)
        XCTAssertFalse(netMock.isObserving)
        XCTAssertFalse(dispMock.isObserving)
    }

    @MainActor
    func testPhase2CompletionInputCapsLockExternalDiskAgentHooksAndScreenShareAutoMist() async throws {
        // 1. Pure classifiers & parsers (Input source, External disk, Claude Code / Codex hooks)
        XCTAssertEqual(ZhiweiInputSourceFormatter.shortBadge(localizedName: "ABC", sourceID: "com.apple.keylayout.ABC"), "ABC")
        XCTAssertEqual(ZhiweiInputSourceFormatter.shortBadge(localizedName: "微信输入法", sourceID: "com.tencent.inputmethod.wetype.pinyin"), "拼")
        XCTAssertFalse(ZhiweiExternalVolumeClassifier.isEligibleExternalVolume(mountPath: "/", isInternal: true, isRemovable: false, isEjectable: false, isNetwork: false))
        XCTAssertTrue(ZhiweiExternalVolumeClassifier.isEligibleExternalVolume(mountPath: "/Volumes/StudioSSD", isInternal: false, isRemovable: true, isEjectable: true, isNetwork: false))

        let now = Date()
        let claudeToolJSON = Data(#"{"hook_event_name":"PreToolUse","tool_name":"Bash","session_id":"s1"}"#.utf8)
        let claudeParsed = try XCTUnwrap(ZhiweiAgentHookParser.parse(data: claudeToolJSON, fileName: "claude-code.json", modifiedAt: now, now: now))
        XCTAssertEqual(claudeParsed.agentName, "Claude")
        XCTAssertEqual(claudeParsed.phase, .tool)
        XCTAssertEqual(claudeParsed.toolName, "Bash")

        let codexDoneJSON = Data(#"{"type":"agent-turn-complete","thread-id":"t1","last-assistant-message":"All tests green"}"#.utf8)
        let codexParsed = try XCTUnwrap(ZhiweiAgentHookParser.parse(data: codexDoneJSON, fileName: "codex.json", modifiedAt: now, now: now))
        XCTAssertEqual(codexParsed.agentName, "Codex")
        XCTAssertEqual(codexParsed.phase, .done)
        XCTAssertEqual(codexParsed.summary, "All tests green")

        // Stale hook file (>15 min old) is automatically ignored.
        XCTAssertNil(ZhiweiAgentHookParser.parse(data: claudeToolJSON, fileName: "claude-code.json", modifiedAt: now.addingTimeInterval(-1200), now: now))

        // 2. End-to-end plugin reactions with deterministic mocks
        let pulses = LockedBox<[IslandTransientPulse]>([])
        let ejectedURLs = LockedBox<[URL]>([])
        let copiedTexts = LockedBox<[String]>([])
        let mistBox = LockedBox<Bool>(false)
        let chimeCount = LockedBox<Int>(0)

        let inputMock = MockZhiweiInputProvider(snapshot: ZhiweiInputSnapshot(sourceID: "com.apple.keylayout.ABC", localizedName: "ABC", isCapsLockOn: false))
        let diskMock = MockZhiweiExternalVolumeProvider()
        let agentMock = MockZhiweiAgentHookProvider()
        let shareMock = MockZhiweiScreenShareProvider()

        let plugin = WeaveZhiweiPlugin(
            powerProvider: MockZhiweiPowerProvider(),
            audioProvider: MockZhiweiAudioProvider(),
            cameraProvider: MockZhiweiCameraProvider(),
            downloadProvider: MockZhiweiDownloadProvider(),
            peripheralBatteryProvider: MockZhiweiPeripheralBatteryProvider(),
            headsetProvider: MockZhiweiBluetoothHeadsetProvider(),
            networkProvider: MockZhiweiNetworkProvider(),
            displayProvider: MockZhiweiDisplayProvider(),
            inputProvider: inputMock,
            externalVolumeProvider: diskMock,
            agentHookProvider: agentMock,
            screenShareProvider: shareMock,
            hostActions: ZhiweiPluginHostActions(
                isMistEnabled: { mistBox.value },
                localize: { $0 },
                onTransientPulse: { pulse in pulses.mutate { $0.append(pulse) } },
                ejectVolume: { url in
                    ejectedURLs.mutate { $0.append(url) }
                    return true
                },
                setAutoMistEnabled: { enabled in mistBox.mutate { $0 = enabled } },
                copyTextToClipboard: { text in copiedTexts.mutate { $0.append(text) } },
                playCompletionFeedback: { chimeCount.mutate { $0 += 1 } }
            )
        )
        try await plugin.activate(context: PluginContext(pluginID: WeaveZhiweiPlugin.pluginID, grantedCapabilities: [], kernelVersion: SemanticVersion(major: 0, minor: 1, patch: 0)))
        defer { Task { await plugin.deactivate() } }

        // Input source & Caps Lock pulses
        inputMock.emit(ZhiweiInputSnapshot(sourceID: "com.tencent.inputmethod.wetype.pinyin", localizedName: "微信输入法", isCapsLockOn: false))
        XCTAssertEqual(pulses.value.last?.iconName, "inputMethod")
        XCTAssertEqual(pulses.value.last?.value, "拼")

        inputMock.emit(ZhiweiInputSnapshot(sourceID: "com.tencent.inputmethod.wetype.pinyin", localizedName: "微信输入法", isCapsLockOn: true))
        XCTAssertEqual(pulses.value.last?.iconName, "capsLock")
        XCTAssertEqual(pulses.value.last?.value, "CAPS")

        // External disk mount + eject action + unmount pulse
        let ssdURL = URL(fileURLWithPath: "/Volumes/StudioSSD")
        let ssd = ZhiweiExternalVolumeEntry(id: ssdURL.path, name: "StudioSSD", mountURL: ssdURL, isEjectable: true)
        diskMock.emit([ssd])
        XCTAssertEqual(pulses.value.last?.id, "zhiwei.disk.mounted")
        XCTAssertEqual(pulses.value.last?.actions.count, 2)

        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(pluginID: WeaveZhiweiPlugin.pluginID, surfaceID: "s", actionID: WeaveZhiweiPlugin.ActionID.volumeEjectPrefix + ssd.id),
            widgetID: WeaveZhiweiPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: false
        )
        XCTAssertEqual(ejectedURLs.value, [ssdURL])
        diskMock.emit([])
        XCTAssertEqual(pulses.value.last?.id, "zhiwei.disk.ejected")

        // AI Coding Agent Hook live wing, waiting approval pulse, completion pulse & copy setup snippet
        agentMock.emit([claudeParsed])
        let agentWing = await plugin.islandLiveWingSnapshot(widgetID: WeaveZhiweiPlugin.widgetID)
        XCTAssertEqual(agentWing?.iconName, "agentBot")
        XCTAssertEqual(agentWing?.rightLabel, "Bash")

        let waiting = ZhiweiAgentHookEntry(id: "s1", agentName: "Claude", phase: .waitingApproval, summary: "Approve rm command")
        agentMock.emit([waiting])
        XCTAssertEqual(pulses.value.last?.id, "zhiwei.agent.waiting")
        XCTAssertEqual(chimeCount.value, 1)

        agentMock.emit([codexParsed])
        XCTAssertEqual(pulses.value.last?.id, "zhiwei.agent.done")
        XCTAssertEqual(chimeCount.value, 2)

        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(pluginID: WeaveZhiweiPlugin.pluginID, surfaceID: "s", actionID: WeaveZhiweiPlugin.ActionID.copyAgentHook),
            widgetID: WeaveZhiweiPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: false
        )
        XCTAssertTrue(copiedTexts.value.last?.contains("claude-code.json") == true)
        XCTAssertTrue(copiedTexts.value.last?.contains("codex.json") == true)

        // Screen sharing automatically enables Mist Shield and restores it when sharing stops
        XCTAssertFalse(mistBox.value)
        shareMock.emit(ZhiweiScreenShareSnapshot(isDisplayMirrored: true, isSharingAgentRunning: false))
        XCTAssertTrue(mistBox.value)
        XCTAssertEqual(pulses.value.last?.id, "zhiwei.screenshare.mist")

        shareMock.emit(ZhiweiScreenShareSnapshot(isDisplayMirrored: false, isSharingAgentRunning: false))
        XCTAssertFalse(mistBox.value)

        // If user already had Mist Shield manually ON, ending screen share must NOT turn it off
        mistBox.mutate { $0 = true }
        shareMock.emit(ZhiweiScreenShareSnapshot(isDisplayMirrored: false, isSharingAgentRunning: true))
        shareMock.emit(ZhiweiScreenShareSnapshot(isDisplayMirrored: false, isSharingAgentRunning: false))
        XCTAssertTrue(mistBox.value, "Manual Mist Shield must stay enabled after screen sharing stops")

        // Wukong expression mapping for all 4 new Phase 2 completion animations
        XCTAssertEqual(IslandStageHost.wukongLiveActivityHint(iconName: "inputMethod", isDestructive: false, isTransientPulse: true), .inputSwitch)
        XCTAssertEqual(IslandStageHost.wukongLiveActivityHint(iconName: "externalDrive", isDestructive: false, isTransientPulse: true), .externalDrive)
        XCTAssertEqual(IslandStageHost.wukongLiveActivityHint(iconName: "agentBot", isDestructive: false, isTransientPulse: false), .agentWorking)
        XCTAssertEqual(IslandStageHost.wukongLiveActivityHint(iconName: "agentBot", isDestructive: false, isTransientPulse: true), .agentAttention)

        // Disabling toggles stops all 4 new observers cleanly (0% idle CPU)
        await plugin.handleSettingChanged(key: WeaveZhiweiPlugin.SettingKey.inputSourceEnabled, value: .bool(false))
        await plugin.handleSettingChanged(key: WeaveZhiweiPlugin.SettingKey.externalVolumesEnabled, value: .bool(false))
        await plugin.handleSettingChanged(key: WeaveZhiweiPlugin.SettingKey.agentHooksEnabled, value: .bool(false))
        await plugin.handleSettingChanged(key: WeaveZhiweiPlugin.SettingKey.autoMistOnScreenShareEnabled, value: .bool(false))
        XCTAssertFalse(inputMock.isObserving)
        XCTAssertFalse(diskMock.isObserving)
        XCTAssertFalse(agentMock.isObserving)
        XCTAssertFalse(shareMock.isObserving)
    }

    @MainActor
    func testPhase3SystemFocusFilterFinderCopyProgressAndUnifiedHardwareHudTakeover() async throws {
        // 1. Pure NX_SYSDEFINED hardware key decoder (Volume 0/1/7, Brightness 2/3, Keyboard Backlight 21/22/23;
        //    1/16 standard & 1/64 Option+Shift fine step; ignores key-up & unrelated play/pause keys)
        let soundUpDown = (0 << 16) | (0x0A << 8)
        let soundUpRelease = (0 << 16) | (0x0B << 8)
        let soundDownDown = (1 << 16) | (0x0A << 8)
        let brightUpDown = (2 << 16) | (0x0A << 8)
        let brightDownDown = (3 << 16) | (0x0A << 8)
        let muteDown = (7 << 16) | (0x0A << 8)
        let playPauseDown = (16 << 16) | (0x0A << 8)
        let kbUpDown = (21 << 16) | (0x0A << 8)
        let kbDownDown = (22 << 16) | (0x0A << 8)
        let kbToggleDown = (23 << 16) | (0x0A << 8)

        XCTAssertEqual(
            ZhiweiHardwareMediaKeyDecoder.decode(subtype: 8, data1: soundUpDown, isOptionHeld: false, isShiftHeld: false),
            .volumeUp(step: ZhiweiHardwareMediaKeyDecoder.standardStep)
        )
        XCTAssertEqual(
            ZhiweiHardwareMediaKeyDecoder.decode(subtype: 8, data1: soundDownDown, isOptionHeld: true, isShiftHeld: true),
            .volumeDown(step: ZhiweiHardwareMediaKeyDecoder.fineStep)
        )
        XCTAssertEqual(
            ZhiweiHardwareMediaKeyDecoder.decode(subtype: 8, data1: muteDown, isOptionHeld: false, isShiftHeld: false),
            .toggleMute
        )
        XCTAssertEqual(
            ZhiweiHardwareMediaKeyDecoder.decode(subtype: 8, data1: brightUpDown, isOptionHeld: false, isShiftHeld: false),
            .brightnessUp(step: ZhiweiHardwareMediaKeyDecoder.standardStep)
        )
        XCTAssertEqual(
            ZhiweiHardwareMediaKeyDecoder.decode(subtype: 8, data1: brightDownDown, isOptionHeld: true, isShiftHeld: true),
            .brightnessDown(step: ZhiweiHardwareMediaKeyDecoder.fineStep)
        )
        XCTAssertEqual(
            ZhiweiHardwareMediaKeyDecoder.decode(subtype: 8, data1: kbUpDown, isOptionHeld: false, isShiftHeld: false),
            .keyboardBacklightUp(step: ZhiweiHardwareMediaKeyDecoder.standardStep)
        )
        XCTAssertEqual(
            ZhiweiHardwareMediaKeyDecoder.decode(subtype: 8, data1: kbDownDown, isOptionHeld: true, isShiftHeld: true),
            .keyboardBacklightDown(step: ZhiweiHardwareMediaKeyDecoder.fineStep)
        )
        XCTAssertEqual(
            ZhiweiHardwareMediaKeyDecoder.decode(subtype: 8, data1: kbToggleDown, isOptionHeld: false, isShiftHeld: false),
            .keyboardBacklightToggle
        )
        XCTAssertNil(ZhiweiHardwareMediaKeyDecoder.decode(subtype: 8, data1: soundUpRelease, isOptionHeld: false, isShiftHeld: false))
        XCTAssertNil(ZhiweiHardwareMediaKeyDecoder.decode(subtype: 8, data1: playPauseDown, isOptionHeld: false, isShiftHeld: false))
        XCTAssertNil(ZhiweiHardwareMediaKeyDecoder.decode(subtype: 7, data1: soundUpDown, isOptionHeld: false, isShiftHeld: false))

        // 2. Live plugin Phase 3 + ADR-035 behaviors: Finder copy & Hardware HUD takeover default OFF; brightness observation defaults ON
        let pulses = LockedBox<[IslandTransientPulse]>([])
        let mistBox = LockedBox<Bool>(false)
        let audioMock = MockZhiweiAudioProvider(
            snapshot: ZhiweiAudioSnapshot(outputVolume: 0.50, isOutputMuted: false, defaultOutputDeviceID: "1", defaultOutputDeviceName: "Built-in")
        )
        let finderMock = MockZhiweiFinderCopyProvider()
        let brightnessMock = MockZhiweiBrightnessProvider(
            snapshot: ZhiweiBrightnessSnapshot(
                displayBrightness: 0.50,
                canControlDisplay: true,
                keyboardBacklight: 0.40,
                canControlKeyboardBacklight: true
            )
        )
        let volTapMock = MockZhiweiHardwareVolumeKeyInterceptor(allowStart: true)

        let plugin = WeaveZhiweiPlugin(
            powerProvider: MockZhiweiPowerProvider(),
            audioProvider: audioMock,
            cameraProvider: MockZhiweiCameraProvider(),
            downloadProvider: MockZhiweiDownloadProvider(),
            peripheralBatteryProvider: MockZhiweiPeripheralBatteryProvider(),
            headsetProvider: MockZhiweiBluetoothHeadsetProvider(),
            networkProvider: MockZhiweiNetworkProvider(),
            displayProvider: MockZhiweiDisplayProvider(),
            inputProvider: MockZhiweiInputProvider(),
            externalVolumeProvider: MockZhiweiExternalVolumeProvider(),
            agentHookProvider: MockZhiweiAgentHookProvider(),
            screenShareProvider: MockZhiweiScreenShareProvider(),
            finderCopyProvider: finderMock,
            brightnessProvider: brightnessMock,
            volumeKeyInterceptor: volTapMock,
            hostActions: ZhiweiPluginHostActions(
                isMistEnabled: { mistBox.value },
                localize: { $0 },
                onTransientPulse: { pulse in pulses.mutate { $0.append(pulse) } },
                setAutoMistEnabled: { enabled in mistBox.mutate { $0 = enabled } }
            )
        )
        try await plugin.activate(context: PluginContext(pluginID: WeaveZhiweiPlugin.pluginID, grantedCapabilities: [], kernelVersion: SemanticVersion(major: 0, minor: 1, patch: 0)))
        defer { Task { await plugin.deactivate() } }

        XCTAssertFalse(finderMock.isObserving, "Finder cross-directory copy progress must default OFF")
        XCTAssertFalse(volTapMock.isTapActive, "Hardware HUD takeover must default OFF")
        XCTAssertTrue(brightnessMock.isObserving, "Brightness & keyboard backlight observation defaults ON (zero TCC)")

        // 2b. Pure observation mode emits display brightness & keyboard backlight pulses with Ruyi progress bar
        brightnessMock.emit(ZhiweiBrightnessSnapshot(displayBrightness: 0.75, canControlDisplay: true, keyboardBacklight: 0.40, canControlKeyboardBacklight: true))
        XCTAssertEqual(pulses.value.last?.id, "zhiwei.brightness.display")
        XCTAssertEqual(pulses.value.last?.iconName, "brightness")
        XCTAssertEqual(pulses.value.last?.value, "75%")
        XCTAssertEqual(pulses.value.last?.progress ?? -1, 0.75, accuracy: 0.001)

        brightnessMock.emit(ZhiweiBrightnessSnapshot(displayBrightness: 0.75, canControlDisplay: true, keyboardBacklight: 0.65, canControlKeyboardBacklight: true))
        XCTAssertEqual(pulses.value.last?.id, "zhiwei.brightness.keyboard")
        XCTAssertEqual(pulses.value.last?.iconName, "keyboardBacklight")
        XCTAssertEqual(pulses.value.last?.value, "65%")
        XCTAssertEqual(pulses.value.last?.progress ?? -1, 0.65, accuracy: 0.001)

        // 3. Opt-in Finder Desktop/Documents copy progress emits live wing & completion banner
        await plugin.handleSettingChanged(key: WeaveZhiweiPlugin.SettingKey.finderCopyProgressEnabled, value: .bool(true))
        XCTAssertTrue(finderMock.isObserving)
        let copyURL = URL(fileURLWithPath: "/tmp/Archive-Large.zip")
        let activeCopy = ZhiweiDownloadEntry(id: "finder:1", fileName: "Archive-Large.zip", browserLabel: "Finder", bytesCompleted: 50_000_000, bytesTotal: 100_000_000, isCompleted: false, targetURL: copyURL)
        finderMock.emit([activeCopy])
        let wing = await plugin.islandLiveWingSnapshot(widgetID: WeaveZhiweiPlugin.widgetID)
        XCTAssertEqual(wing?.iconName, "download")
        XCTAssertEqual(wing?.rightLabel, "50%")

        let doneCopy = ZhiweiDownloadEntry(id: "finder:1", fileName: "Archive-Large.zip", browserLabel: "Finder", bytesCompleted: 100_000_000, bytesTotal: 100_000_000, isCompleted: true, targetURL: copyURL)
        finderMock.emit([], newlyCompleted: doneCopy)
        XCTAssertEqual(pulses.value.last?.id, "zhiwei.finderCopy.done")
        XCTAssertEqual(pulses.value.last?.actions.count, 3)

        // 4. Opt-in Unified Hardware HUD takeover controls Volume, Display Brightness & Keyboard Backlight
        await plugin.handleSettingChanged(key: WeaveZhiweiPlugin.SettingKey.volumeKeyHudTakeoverEnabled, value: .bool(true))
        XCTAssertTrue(volTapMock.isTapActive)
        XCTAssertTrue(volTapMock.simulate(.volumeUp(step: ZhiweiHardwareMediaKeyDecoder.standardStep)))
        XCTAssertEqual(audioMock.currentSnapshot().outputVolume, 0.50 + ZhiweiHardwareMediaKeyDecoder.standardStep, accuracy: 0.001)
        XCTAssertEqual(pulses.value.last?.id, "zhiwei.volume")

        XCTAssertTrue(volTapMock.simulate(.brightnessUp(step: ZhiweiHardwareMediaKeyDecoder.standardStep)))
        XCTAssertEqual(brightnessMock.currentSnapshot().displayBrightness ?? -1, 0.75 + ZhiweiHardwareMediaKeyDecoder.standardStep, accuracy: 0.001)
        XCTAssertEqual(pulses.value.last?.id, "zhiwei.brightness.display")

        XCTAssertTrue(volTapMock.simulate(.keyboardBacklightToggle))
        XCTAssertEqual(brightnessMock.currentSnapshot().keyboardBacklight ?? -1, 0.0, accuracy: 0.001)
        XCTAssertEqual(pulses.value.last?.id, "zhiwei.brightness.keyboard")
        XCTAssertEqual(pulses.value.last?.value, "0%")

        XCTAssertTrue(volTapMock.simulate(.keyboardBacklightToggle))
        XCTAssertEqual(brightnessMock.currentSnapshot().keyboardBacklight ?? -1, 0.65, accuracy: 0.001)

        // 4b. Fail-closed pass-through: when built-in display is not controllable (e.g. external non-Apple monitor),
        //     brightness keys MUST NOT be consumed so macOS/DDC tools handle them natively.
        brightnessMock.emit(ZhiweiBrightnessSnapshot(displayBrightness: nil, canControlDisplay: false, keyboardBacklight: 0.65, canControlKeyboardBacklight: true))
        XCTAssertFalse(volTapMock.simulate(.brightnessDown(step: ZhiweiHardwareMediaKeyDecoder.standardStep)))

        // 4c. Wukong expression mapping for `.sunBright` & `.keyGlow`
        XCTAssertEqual(IslandStageHost.wukongLiveActivityHint(iconName: "brightness", isDestructive: false, isTransientPulse: true), .sunBright)
        XCTAssertEqual(IslandStageHost.wukongLiveActivityHint(iconName: "keyboardBacklight", isDestructive: false, isTransientPulse: true), .keyGlow)

        // 4d. Read-only probe of live ObjC brightness bridge (never mutates host display/keyboard brightness)
        let liveSnapshot = LiveDisplayBrightnessProvider().currentSnapshot()
        if let d = liveSnapshot.displayBrightness {
            XCTAssertTrue((0.0...1.0).contains(d))
        }
        if let k = liveSnapshot.keyboardBacklight {
            XCTAssertTrue((0.0...1.0).contains(k))
        }

        // 5. System Focus Filter (`SetFocusFilterIntent`) silences non-urgent pulses & auto-manages Mist Shield
        plugin.applySystemFocusFilter(ZhiweiSystemFocusFilterState(isActive: true, quietPulses: true, enableMistShield: true))
        XCTAssertTrue(mistBox.value)
        XCTAssertEqual(pulses.value.last?.id, "zhiwei.systemFocus")

        let countDuringFocus = pulses.value.count
        _ = volTapMock.simulate(.volumeDown(step: ZhiweiHardwareMediaKeyDecoder.standardStep))
        XCTAssertEqual(pulses.value.count, countDuringFocus, "Non-urgent volume pulse must be silenced during System Focus Filter")

        // Exiting System Focus Filter restores auto-enabled Mist Shield cleanly
        plugin.applySystemFocusFilter(ZhiweiSystemFocusFilterState(isActive: false, quietPulses: false, enableMistShield: false))
        XCTAssertFalse(mistBox.value)

        // Disabling Phase 3 toggles stops providers cleanly
        await plugin.handleSettingChanged(key: WeaveZhiweiPlugin.SettingKey.finderCopyProgressEnabled, value: .bool(false))
        await plugin.handleSettingChanged(key: WeaveZhiweiPlugin.SettingKey.brightnessEnabled, value: .bool(false))
        await plugin.handleSettingChanged(key: WeaveZhiweiPlugin.SettingKey.volumeKeyHudTakeoverEnabled, value: .bool(false))
        XCTAssertFalse(finderMock.isObserving)
        XCTAssertFalse(brightnessMock.isObserving)
        XCTAssertFalse(volTapMock.isTapActive)
    }

    @MainActor
    func testADR036BluetoothHeadsetModelBLEContinuitySPParserCardLayoutAndANCSwitch() async throws {
        // 1. Apple Bluetooth ProductID catalog covers AirPods & Beats families cleanly
        let pro1 = ZhiweiHeadsetModelCatalog.resolve(vendorID: 0x004C, productID: 0x200E)
        XCTAssertEqual(pro1.modelName, "AirPods Pro")
        XCTAssertEqual(pro1.silhouette, .airPodsPro)
        XCTAssertTrue(pro1.isDualBudWithCase)

        let pro2USBC = ZhiweiHeadsetModelCatalog.resolve(vendorID: 0x004C, productID: 0x2024)
        XCTAssertEqual(pro2USBC.modelName, "AirPods Pro 2 (USB-C)")
        XCTAssertEqual(pro2USBC.silhouette, .airPodsPro)

        let airpodsMax = ZhiweiHeadsetModelCatalog.resolve(vendorID: 0x004C, productID: 0x200A)
        XCTAssertEqual(airpodsMax.modelName, "AirPods Max")
        XCTAssertEqual(airpodsMax.silhouette, .airPodsMax)
        XCTAssertFalse(airpodsMax.isDualBudWithCase)

        // 2. Apple Continuity BLE 0x004C / 0x07 parser decodes model, L/R/Case battery, charging ⚡ bits & lid-open state
        //    Model: 0x0E 0x20 -> 0x200E (AirPods Pro)
        //    Status 0x22 -> not flipped (bit 0x20 set), primary in-ear (0x02)
        //    Buds 0xA8 -> primary/left=10 (100%), secondary/right=8 (80%)
        //    Charge/Case 0x54 -> primary charging (0x1) + case charging (0x4), case=4 (40%)
        //    Lid byte 0x01 -> lid open (bit 0x08 == 0), counter=1
        let rawBLE = Data([0x4C, 0x00, 0x07, 0x19, 0x01, 0x0E, 0x20, 0x22, 0xA8, 0x54, 0x01])
        let bleFrame = try XCTUnwrap(ZhiweiAppleContinuityBLEParser.parse(manufacturerData: rawBLE, rssi: -52))
        XCTAssertEqual(bleFrame.productID, 0x200E)
        XCTAssertEqual(bleFrame.modelInfo.modelName, "AirPods Pro")
        XCTAssertEqual(bleFrame.leftPercent, 100)
        XCTAssertEqual(bleFrame.rightPercent, 80)
        XCTAssertEqual(bleFrame.casePercent, 40)
        XCTAssertTrue(bleFrame.isLeftCharging)
        XCTAssertFalse(bleFrame.isRightCharging)
        XCTAssertTrue(bleFrame.isCaseCharging)
        XCTAssertTrue(bleFrame.isLeftInEar)
        XCTAssertFalse(bleFrame.isRightInEar)
        XCTAssertTrue(bleFrame.isLidOpen)

        // Non-Apple or short frame returns nil
        XCTAssertNil(ZhiweiAppleContinuityBLEParser.parse(manufacturerData: Data([0x06, 0x00, 0x07, 0x19, 0x01, 0x0E, 0x20, 0x22, 0xA8, 0x54, 0x01]), rssi: -50))

        // 3. Zero-TCC `system_profiler SPBluetoothDataType -json` parser extracts exact model & 1% L/R/Case battery
        let spJSON = """
        {
          "SPBluetoothDataType": [
            {
              "device_connected": [
                {
                  "Studio AirPods": {
                    "device_address": "AA:BB:CC:DD:EE:FF",
                    "device_minorType": "Headphones",
                    "device_vendorID": "0x004C",
                    "device_productID": "0x2024",
                    "device_batteryLevelLeft": "98%",
                    "device_batteryLevelRight": "96%",
                    "device_batteryLevelCase": "40%"
                  }
                }
              ]
            }
          ]
        }
        """.data(using: .utf8)!
        let parsedSP = ZhiweiSystemProfilerBluetoothParser.parseConnectedHeadsets(jsonData: spJSON)
        XCTAssertEqual(parsedSP.count, 1)
        XCTAssertEqual(parsedSP[0].modelName, "AirPods Pro 2 (USB-C)")
        XCTAssertEqual(parsedSP[0].leftPercent, 98)
        XCTAssertEqual(parsedSP[0].rightPercent, 96)
        XCTAssertEqual(parsedSP[0].casePercent, 40)

        // 4. Smart paired vs split L/R display rule
        let pairedCard = IslandTransientPulseHeadsetCard(
            deviceName: "AirPods Pro",
            modelName: "AirPods Pro",
            silhouette: .airPodsPro,
            leftPercent: 100,
            rightPercent: 98,
            casePercent: 40,
            isLeftCharging: true,
            isRightCharging: true,
            isCaseCharging: false
        )
        XCTAssertFalse(pairedCard.shouldSplitEarbuds, "Difference < 5% with matching charging state renders paired buds + case")
        XCTAssertEqual(pairedCard.combinedBudsPercent, 98)
        XCTAssertTrue(pairedCard.combinedBudsCharging)

        let splitCard = IslandTransientPulseHeadsetCard(
            deviceName: "AirPods Pro",
            modelName: "AirPods Pro",
            silhouette: .airPodsPro,
            leftPercent: 100,
            rightPercent: 80,
            casePercent: 40,
            isLeftCharging: true,
            isRightCharging: false
        )
        XCTAssertTrue(splitCard.shouldSplitEarbuds, "Difference >= 5% or differing charging state splits into L / R columns")

        // 5. Live plugin integration: connect card, BLE lid-open proximity card, ANC toggle & Island geometry
        let pulses = LockedBox<[IslandTransientPulse]>([])
        let headsetMock = MockZhiweiBluetoothHeadsetProvider()
        let plugin = WeaveZhiweiPlugin(
            powerProvider: MockZhiweiPowerProvider(),
            audioProvider: MockZhiweiAudioProvider(),
            cameraProvider: MockZhiweiCameraProvider(),
            downloadProvider: MockZhiweiDownloadProvider(),
            peripheralBatteryProvider: MockZhiweiPeripheralBatteryProvider(),
            headsetProvider: headsetMock,
            networkProvider: MockZhiweiNetworkProvider(),
            displayProvider: MockZhiweiDisplayProvider(),
            inputProvider: MockZhiweiInputProvider(),
            externalVolumeProvider: MockZhiweiExternalVolumeProvider(),
            agentHookProvider: MockZhiweiAgentHookProvider(),
            screenShareProvider: MockZhiweiScreenShareProvider(),
            finderCopyProvider: MockZhiweiFinderCopyProvider(),
            brightnessProvider: MockZhiweiBrightnessProvider(),
            volumeKeyInterceptor: MockZhiweiHardwareVolumeKeyInterceptor(),
            hostActions: ZhiweiPluginHostActions(
                localize: { $0 },
                onTransientPulse: { pulse in pulses.mutate { $0.append(pulse) } }
            )
        )
        try await plugin.activate(context: PluginContext(pluginID: WeaveZhiweiPlugin.pluginID, grantedCapabilities: [], kernelVersion: SemanticVersion(major: 0, minor: 1, patch: 0)))
        defer { Task { await plugin.deactivate() } }

        let connectedPods = ZhiweiBluetoothHeadsetTelemetry(
            id: "bt:aa:bb:cc:dd:ee:ff",
            address: "AA:BB:CC:DD:EE:FF",
            name: "Studio AirPods",
            vendorID: 0x004C,
            productID: 0x2024,
            isConnected: true,
            leftPercent: 100,
            rightPercent: 100,
            casePercent: 40,
            isLeftCharging: true,
            isRightCharging: true,
            isCaseCharging: false,
            supportsANC: true,
            listeningMode: .anc
        )
        headsetMock.emitHeadsets([connectedPods])
        let emitted = try XCTUnwrap(pulses.value.last)
        XCTAssertEqual(emitted.id, "zhiwei.bluetooth.audio")
        XCTAssertEqual(emitted.headsetCard?.modelName, "AirPods Pro 2 (USB-C)")
        XCTAssertEqual(emitted.headsetCard?.casePercent, 40)
        XCTAssertEqual(emitted.headsetCard?.isLeftCharging, true)
        XCTAssertEqual(emitted.actions.count, 3, "ANC-capable headset card exposes Off / ANC / Transparency pills")

        // Clicking ANC Transparency pill forwards to bridge and refreshes card
        let transparencyAction = try XCTUnwrap(emitted.actions.first(where: { $0.id == "transparency" }))
        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(pluginID: WeaveZhiweiPlugin.pluginID, surfaceID: WeaveZhiweiPlugin.widgetID, actionID: transparencyAction.actionID),
            widgetID: WeaveZhiweiPlugin.widgetID,
            size: .wide2x1,
            isCompartment: false
        )
        XCTAssertEqual(headsetMock.lastSetListeningMode?.mode, .transparency)
        XCTAssertEqual(headsetMock.lastSetListeningMode?.address, "AA:BB:CC:DD:EE:FF")
        XCTAssertEqual(pulses.value.last?.headsetCard?.listeningMode, .transparency)

        // Proximity lid-open frame triggers card even when not yet connected as audio output
        let lidOpenPods = ZhiweiBluetoothHeadsetTelemetry(
            id: "ble:8206",
            name: "AirPods Pro",
            vendorID: 0x004C,
            productID: 0x200E,
            isConnected: false,
            leftPercent: 100,
            rightPercent: 80,
            casePercent: 40,
            isLeftCharging: true,
            isRightCharging: false,
            isProximityLidOpen: true
        )
        headsetMock.emitProximity(lidOpenPods)
        XCTAssertEqual(pulses.value.last?.headsetCard?.isProximityLidOpen, true)
        XCTAssertEqual(pulses.value.last?.headsetCard?.shouldSplitEarbuds, true)

        // Island geometry for `.headsetCard` allocates spacious below-notch card & interactive hit rect
        let notch = IslandScreenTop(
            displayID: 1,
            screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            visibleFrame: CGRect(x: 0, y: 0, width: 1512, height: 945),
            safeAreaTop: 32,
            auxLeft: CGRect(x: 0, y: 950, width: 663.5, height: 32),
            auxRight: CGRect(x: 848.5, y: 950, width: 663.5, height: 32),
            backingScale: 2.0
        )
        let cardLayout = try XCTUnwrap(
            IslandLayoutEngine.layout(state: .dormant, on: notch, hasLiveDormantWings: true, hasResidentCompanion: true, transientPulseMode: .headsetCard)
        )
        XCTAssertGreaterThanOrEqual(cardLayout.islandRect.width, 356)
        XCTAssertEqual(cardLayout.islandRect.height, notch.safeAreaTop + 152, accuracy: 0.5)
        XCTAssertNotNil(cardLayout.transientPulseActionStripScreenRect)
    }
}
