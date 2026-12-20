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
        XCTAssertFalse(downloads.isObserving, "Browser Downloads tracking defaults off so first launch triggers zero Downloads TCC prompts")

        // Opting in to browser downloads starts the Downloads observer on demand
        await plugin.handleSettingChanged(key: WeaveZhiweiPlugin.SettingKey.downloadsEnabled, value: .bool(true))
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

        await plugin.handleSettingChanged(key: WeaveZhiweiPlugin.SettingKey.downloadsEnabled, value: .bool(true))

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
        let deferredDismissDeadline = ContinuousClock.now + .seconds(2.5)
        while host.activeTransientPulse != nil && ContinuousClock.now < deferredDismissDeadline {
            try await Task.sleep(for: .milliseconds(25))
        }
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

        // Once settled at rest, stepping physics must skip no-op @Observable mutations (no SwiftUI churn).
        motion.stepWukongPhysics(dt: 1.0 / 60.0, isAudioWaveActive: false, isLiveExpressionActive: false)
        let didMutateObservableField = LockedBox<Bool>(false)
        withObservationTracking {
            _ = motion.wukongEyeX
            _ = motion.wukongEyeY
            _ = motion.wukongEyeForeshortening
            _ = motion.wukongHeadX
            _ = motion.wukongHeadY
            _ = motion.wukongHeadTilt
            _ = motion.wukongEarBounce
            _ = motion.wukongTailSway
            _ = motion.wukongAudioPhase
            _ = motion.wukongLivePhase
        } onChange: {
            didMutateObservableField.mutate { $0 = true }
        }
        motion.stepWukongPhysics(dt: 1.0 / 60.0, isAudioWaveActive: false, isLiveExpressionActive: false)
        XCTAssertFalse(didMutateObservableField.value, "Settled Wukong physics must not churn @Observable properties")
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

    func testTenSecondPulseCoalescerInPlaceBatchBannerPostDismissQuietSummaryAndBatchActions() async throws {
        let clock = LockedBox<TimeInterval>(100.0)
        let pulses = LockedBox<[IslandTransientPulse]>([])
        let batchRevealed = LockedBox<[[URL]]>([])
        let batchCollected = LockedBox<[[URL]]>([])

        let downloads = MockZhiweiDownloadProvider()
        let plugin = WeaveZhiweiPlugin(
            powerProvider: MockZhiweiPowerProvider(snapshot: ZhiweiPowerSnapshot()),
            audioProvider: MockZhiweiAudioProvider(),
            cameraProvider: MockZhiweiCameraProvider(),
            downloadProvider: downloads,
            headsetProvider: MockZhiweiBluetoothHeadsetProvider(),
            hostActions: ZhiweiPluginHostActions(
                localize: { key in
                    switch key {
                    case "zhiwei.pulse.batchLabel": "%@ 等 %lld 项"
                    case "zhiwei.pulse.batchDoneValue": "已完成 %lld 项"
                    case "zhiwei.pulse.downloadDone": "已完成"
                    default: key
                    }
                },
                onTransientPulse: { pulse in
                    pulses.mutate { $0.append(pulse) }
                },
                revealFilesInFinder: { urls in
                    batchRevealed.mutate { $0.append(urls) }
                },
                collectFilesToDesk: { urls in
                    batchCollected.mutate { $0.append(urls) }
                    return true
                }
            ),
            uptimeNow: { clock.value }
        )

        try await plugin.activate(
            context: PluginContext(
                pluginID: WeaveZhiweiPlugin.pluginID,
                grantedCapabilities: [],
                kernelVersion: SemanticVersion(major: 0, minor: 1, patch: 0)
            )
        )
        await plugin.handleSettingChanged(key: WeaveZhiweiPlugin.SettingKey.downloadsEnabled, value: .bool(true))

        let url1 = URL(fileURLWithPath: "/tmp/weave-batch-1.pdf")
        let url2 = URL(fileURLWithPath: "/tmp/weave-batch-2.png")
        let url3 = URL(fileURLWithPath: "/tmp/weave-batch-3.zip")
        let e1 = ZhiweiDownloadEntry(id: "d1", fileName: "report.pdf", browserLabel: "Safari", bytesCompleted: 100, bytesTotal: 100, isCompleted: true, targetURL: url1)
        let e2 = ZhiweiDownloadEntry(id: "d2", fileName: "chart.png", browserLabel: "Safari", bytesCompleted: 100, bytesTotal: 100, isCompleted: true, targetURL: url2)
        let e3 = ZhiweiDownloadEntry(id: "d3", fileName: "bundle.zip", browserLabel: "Safari", bytesCompleted: 100, bytesTotal: 100, isCompleted: true, targetURL: url3)

        // 1. First arrival (t = 100.0): standard 6.0 s single-item action banner with [open, reveal, collect]
        downloads.emit([e1], newlyCompleted: e1)
        let p1 = try XCTUnwrap(pulses.value.last)
        XCTAssertEqual(p1.id, "zhiwei.download.done")
        XCTAssertEqual(p1.label, "report.pdf")
        XCTAssertEqual(p1.value, "已完成")
        XCTAssertEqual(p1.durationSeconds, 6.0, accuracy: 0.01)
        XCTAssertEqual(p1.actions.map(\.id), ["open", "reveal", "collect"])

        // 2. Second & third arrivals while banner is still live (t = 102.0, 104.0 < 106.0):
        //    in-place banner update ("report.pdf 等 3 项"), 3.5 s dwell renewal, batch [reveal, collect] actions.
        clock.mutate { $0 = 102.0 }
        downloads.emit([e1, e2], newlyCompleted: e2)
        clock.mutate { $0 = 104.0 }
        downloads.emit([e1, e2, e3], newlyCompleted: e3)
        let p3 = try XCTUnwrap(pulses.value.last)
        XCTAssertEqual(p3.id, "zhiwei.download.done")
        XCTAssertEqual(p3.label, "report.pdf 等 3 项")
        XCTAssertEqual(p3.value, "已完成 3 项")
        XCTAssertEqual(p3.durationSeconds, 3.5, accuracy: 0.01)
        XCTAssertEqual(p3.actions.map(\.id), ["reveal", "collect"])

        // 3. Post-dismiss arrival within 10 s window (banner expired at 104.0 + 3.5 = 107.5; t = 109.0 <= 114.0):
        //    must NOT re-pop actionBanner — downgrades to quiet wingHUD (`actions: []`, `duration: 2.4 s`).
        let url4 = URL(fileURLWithPath: "/tmp/weave-batch-4.txt")
        let e4 = ZhiweiDownloadEntry(id: "d4", fileName: "notes.txt", browserLabel: "Safari", bytesCompleted: 100, bytesTotal: 100, isCompleted: true, targetURL: url4)
        clock.mutate { $0 = 109.0 }
        downloads.emit([e1, e2, e3, e4], newlyCompleted: e4)
        let p4 = try XCTUnwrap(pulses.value.last)
        XCTAssertEqual(p4.label, "report.pdf 等 4 项")
        XCTAssertEqual(p4.value, "已完成 4 项")
        XCTAssertEqual(p4.durationSeconds, 2.4, accuracy: 0.01)
        XCTAssertTrue(p4.actions.isEmpty, "Post-dismiss arrival within 10 s must emit quiet wingHUD with zero action strip")

        // 4. Executing batch collect action forwards all 4 deduplicated URLs in a single call and resets window.
        let batchCollectActionID = try XCTUnwrap(p3.actions.first(where: { $0.id == "collect" })?.actionID)
        let contributor: any IslandWidgetContributing = plugin
        _ = await contributor.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: WeaveZhiweiPlugin.pluginID,
                surfaceID: WeaveZhiweiPlugin.widgetID,
                actionID: batchCollectActionID
            ),
            widgetID: WeaveZhiweiPlugin.widgetID,
            size: .wide2x1,
            isCompartment: true
        )
        XCTAssertEqual(batchCollected.value.count, 1)
        XCTAssertEqual(batchCollected.value.first?.count, 4)

        // 5. Next arrival after action reset (or > 10 s gap) starts a fresh single-item 6.0 s banner.
        let url5 = URL(fileURLWithPath: "/tmp/weave-batch-5.md")
        let e5 = ZhiweiDownloadEntry(id: "d5", fileName: "fresh.md", browserLabel: "Safari", bytesCompleted: 100, bytesTotal: 100, isCompleted: true, targetURL: url5)
        clock.mutate { $0 = 125.0 }
        downloads.emit([e5], newlyCompleted: e5)
        let p5 = try XCTUnwrap(pulses.value.last)
        XCTAssertEqual(p5.label, "fresh.md")
        XCTAssertEqual(p5.durationSeconds, 6.0, accuracy: 0.01)
        XCTAssertEqual(p5.actions.map(\.id), ["open", "reveal", "collect"])
    }

    final class LockedBox<T>: @unchecked Sendable {
        private let lock = NSLock()
        private var storage: T
        init(_ initial: T) { self.storage = initial }
        var value: T { lock.withLock { storage } }
        func mutate(_ body: (inout T) -> Void) { lock.withLock { body(&storage) } }
    }
}
