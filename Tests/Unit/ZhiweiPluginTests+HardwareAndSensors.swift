import AppKit
import CoreBluetooth
import SwiftUI
import XCTest
@testable import WeavePluginKit
@testable import WeaveKernelCore
@testable import WeaveDesignSystem
@testable import WeaveZhiweiPlugin

extension ZhiweiPluginTests {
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

        let focus = ZhiweiSystemFocusFilterState(isActive: true, enableMistShield: true)
        let mirror = ZhiweiScreenShareSnapshot(isDisplayMirrored: true, isSharingAgentRunning: false)
        plugin.applySystemFocusFilter(focus)
        shareMock.emit(mirror)
        plugin.applySystemFocusFilter(.init())
        XCTAssertTrue(mistBox.value)
        shareMock.emit(.init())
        XCTAssertFalse(mistBox.value)
        shareMock.emit(mirror)
        plugin.applySystemFocusFilter(focus)
        shareMock.emit(.init())
        XCTAssertTrue(mistBox.value)
        plugin.applySystemFocusFilter(.init())
        XCTAssertFalse(mistBox.value)
        await plugin.handleSettingChanged(key: WeaveZhiweiPlugin.SettingKey.autoMistOnScreenShareEnabled, value: .bool(false))
        shareMock.emit(mirror)
        await plugin.handleSettingChanged(key: WeaveZhiweiPlugin.SettingKey.autoMistOnScreenShareEnabled, value: .bool(true))
        XCTAssertTrue(mistBox.value, "Initial mirrored snapshot must arm protection")
        shareMock.emit(.init())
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
        //    and strictly excludes non-audio HID peripherals like Magic Mouse (0x004C / 0x0323).
        let spJSON = """
        {
          "SPBluetoothDataType": [
            {
              "device_connected": [
                {
                  "Magic Mouse": {
                    "device_address": "11:22:33:44:55:66",
                    "device_minorType": "Mouse",
                    "device_vendorID": "0x004C",
                    "device_productID": "0x0323",
                    "device_batteryLevelMain": "99%"
                  }
                },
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
        XCTAssertEqual(parsedSP.count, 1, "Non-audio HID peripherals like Magic Mouse must never enter headset list")
        XCTAssertEqual(parsedSP[0].modelName, "AirPods Pro 2 (USB-C)")
        XCTAssertEqual(parsedSP[0].leftPercent, 98)
        XCTAssertEqual(parsedSP[0].rightPercent, 96)
        XCTAssertEqual(parsedSP[0].casePercent, 40)
        XCTAssertTrue(ZhiweiHeadsetModelCatalog.isNonAudioHIDPeripheral(vendorID: 0x004C, productID: 0x0323, name: "Magic Mouse"))
        XCTAssertFalse(ZhiweiHeadsetModelCatalog.isNonAudioHIDPeripheral(vendorID: 0x004C, productID: 0x200E, name: "AirPods Pro"))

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

        XCTAssertFalse(headsetMock.enhancedModeActive, "Enhanced BLE bridge defaults off so cold launch triggers zero Bluetooth TCC prompts")
        XCTAssertFalse(headsetMock.lastRequestedAuthorizationIfNeeded)

        let alreadyConnectedAtLaunch = ZhiweiBluetoothHeadsetTelemetry(
            id: "bt:existing:pods",
            address: "00:11:22:33:44:55",
            name: "AirPods",
            vendorID: 0x004C,
            productID: 0x200F,
            isConnected: true,
            leftPercent: 85,
            rightPercent: 85,
            casePercent: 70
        )
        headsetMock.emitHeadsets([alreadyConnectedAtLaunch], isInitialBaseline: true)
        XCTAssertTrue(pulses.value.isEmpty, "Cold-start initial baseline scan must NOT pop a surprise card on app launch")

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

        // Proximity lid-open frame stays ignored until user opts in to enhanced BLE bridge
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
        XCTAssertNotEqual(pulses.value.last?.headsetCard?.isProximityLidOpen, true)

        await plugin.handleSettingChanged(
            key: WeaveZhiweiPlugin.SettingKey.bluetoothEnhancedBridgeEnabled,
            value: .bool(true)
        )
        XCTAssertTrue(headsetMock.enhancedModeActive)
        XCTAssertTrue(headsetMock.lastRequestedAuthorizationIfNeeded, "Explicitly toggling enhanced bridge on requests Bluetooth authorization on demand")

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
        XCTAssertGreaterThanOrEqual(cardLayout.islandRect.width, 380)
        XCTAssertEqual(cardLayout.islandRect.height, notch.safeAreaTop + 174, accuracy: 0.5)
        XCTAssertNotNil(cardLayout.transientPulseActionStripScreenRect)
    }

    func testSettingsResetPersistencePermissionsIncrementalObserversAndFinderCopySnapshot() async throws {
        final class InMemorySettingsBroker: @unchecked Sendable, PluginSettingsBroker {
            private let lock = NSLock()
            private var storage: [String: PluginSettingValue] = [:]

            func value(forKey key: String) async -> PluginSettingValue? {
                lock.withLock { storage[key] }
            }

            func allValues() async -> [String: PluginSettingValue] {
                lock.withLock { storage }
            }

            func setValue(_ value: PluginSettingValue?, forKey key: String) async throws {
                lock.withLock { storage[key] = value }
            }

            func changes() -> AsyncStream<PluginSettingChange> {
                AsyncStream { $0.finish() }
            }
        }

        final class CountingNetworkProvider: @unchecked Sendable, ZhiweiNetworkProviding {
            private let lock = NSLock()
            private var snapshotValue = ZhiweiNetworkSnapshot(
                kind: .wifi,
                isOnline: true,
                isVPNActive: false,
                isExpensive: false
            )
            private var handler: (@Sendable (ZhiweiNetworkSnapshot) -> Void)?
            var startCount: Int { lock.withLock { _startCount } }
            var stopCount: Int { lock.withLock { _stopCount } }
            private var _startCount = 0
            private var _stopCount = 0

            func currentSnapshot() -> ZhiweiNetworkSnapshot {
                lock.withLock { snapshotValue }
            }

            func startObserving(onChange: @escaping @Sendable (ZhiweiNetworkSnapshot) -> Void) {
                lock.withLock {
                    _startCount += 1
                    handler = onChange
                }
            }

            func stopObserving() {
                lock.withLock {
                    _stopCount += 1
                    handler = nil
                }
            }
        }

        let broker = InMemorySettingsBroker()
        let network = CountingNetworkProvider()
        let downloads = MockZhiweiDownloadProvider()
        let finderCopy = MockZhiweiFinderCopyProvider()
        let volumeKeyInterceptor = MockZhiweiHardwareVolumeKeyInterceptor(allowStart: false)
        let settingsChangedCount = LockedBox(0)

        let plugin = WeaveZhiweiPlugin(
            powerProvider: MockZhiweiPowerProvider(),
            audioProvider: MockZhiweiAudioProvider(),
            cameraProvider: MockZhiweiCameraProvider(),
            downloadProvider: downloads,
            peripheralBatteryProvider: MockZhiweiPeripheralBatteryProvider(),
            headsetProvider: MockZhiweiBluetoothHeadsetProvider(),
            networkProvider: network,
            displayProvider: MockZhiweiDisplayProvider(),
            inputProvider: MockZhiweiInputProvider(),
            externalVolumeProvider: MockZhiweiExternalVolumeProvider(),
            agentHookProvider: MockZhiweiAgentHookProvider(),
            screenShareProvider: MockZhiweiScreenShareProvider(),
            finderCopyProvider: finderCopy,
            brightnessProvider: MockZhiweiBrightnessProvider(),
            volumeKeyInterceptor: volumeKeyInterceptor,
            hostActions: ZhiweiPluginHostActions(
                localize: { $0 },
                onSettingsChanged: { settingsChangedCount.mutate { $0 += 1 } }
            )
        )

        // 1. Manifest declares optional Accessibility capability for HUD takeover,
        //    and settingsDescriptor groups all 24 keys into 4 sections with visibleWhen dependencies.
        XCTAssertTrue(plugin.manifest.optionalCapabilities.contains(.accessibilityEventPost))
        let descriptor = try XCTUnwrap(plugin.settingsDescriptor)
        guard case .declarative(let schema) = descriptor.presentation else {
            return XCTFail("Expected declarative schema presentation for Zhiwei settings")
        }
        let sections = schema.sections
        XCTAssertEqual(
            sections.map(\.id),
            ["zhiwei.alerts", "zhiwei.devices", "zhiwei.productivity", "zhiwei.automation"]
        )
        let allFields = sections.flatMap(\.fields)
        XCTAssertEqual(allFields.count, 24)
        let fieldsByID = Dictionary(uniqueKeysWithValues: allFields.map { ($0.id, $0) })
        XCTAssertEqual(fieldsByID[WeaveZhiweiPlugin.SettingKey.focusQuietEnabled]?.visibleWhen?.fieldID, WeaveZhiweiPlugin.SettingKey.transientPulsesEnabled)
        XCTAssertEqual(fieldsByID[WeaveZhiweiPlugin.SettingKey.lowBatteryThreshold]?.visibleWhen?.fieldID, WeaveZhiweiPlugin.SettingKey.powerEnabled)
        XCTAssertEqual(fieldsByID[WeaveZhiweiPlugin.SettingKey.bluetoothEnhancedBridgeEnabled]?.visibleWhen?.fieldID, WeaveZhiweiPlugin.SettingKey.bluetoothEnabled)
        XCTAssertEqual(fieldsByID[WeaveZhiweiPlugin.SettingKey.pomodoroMinutes]?.visibleWhen?.fieldID, WeaveZhiweiPlugin.SettingKey.timerEnabled)
        XCTAssertEqual(fieldsByID[WeaveZhiweiPlugin.SettingKey.shortBreakMinutes]?.visibleWhen?.fieldID, WeaveZhiweiPlugin.SettingKey.timerEnabled)
        XCTAssertEqual(fieldsByID[WeaveZhiweiPlugin.SettingKey.agentInlineApprovalEnabled]?.visibleWhen?.fieldID, WeaveZhiweiPlugin.SettingKey.agentHooksEnabled)
        XCTAssertEqual(fieldsByID[WeaveZhiweiPlugin.SettingKey.agentSuppressWhenFrontmost]?.visibleWhen?.fieldID, WeaveZhiweiPlugin.SettingKey.agentHooksEnabled)

        try await plugin.activate(
            context: PluginContext(
                pluginID: WeaveZhiweiPlugin.pluginID,
                grantedCapabilities: [],
                kernelVersion: SemanticVersion(major: 0, minor: 1, patch: 0),
                services: PluginContextServices(settings: broker)
            )
        )
        defer { Task { await plugin.deactivate() } }

        // 2. Incremental observer reconciliation: changing unrelated settings must NOT restart network observer.
        XCTAssertEqual(network.startCount, 1)
        XCTAssertEqual(network.stopCount, 0)
        await plugin.handleSettingChanged(key: WeaveZhiweiPlugin.SettingKey.pomodoroMinutes, value: .string("45"))
        await plugin.handleSettingChanged(key: WeaveZhiweiPlugin.SettingKey.lowBatteryThreshold, value: .string("10"))
        await plugin.handleSettingChanged(key: WeaveZhiweiPlugin.SettingKey.transientPulsesEnabled, value: .bool(false))
        XCTAssertEqual(network.startCount, 1, "Unrelated setting changes must not restart already-running observers")
        XCTAssertEqual(network.stopCount, 0)

        // Disabling network stops it once; resetting to default (nil) starts it back cleanly.
        await plugin.handleSettingChanged(key: WeaveZhiweiPlugin.SettingKey.networkEnabled, value: .bool(false))
        XCTAssertEqual(network.stopCount, 1)
        await plugin.handleSettingChanged(key: WeaveZhiweiPlugin.SettingKey.networkEnabled, value: nil)
        XCTAssertEqual(network.startCount, 2)

        // 3. Reset-to-default (value == nil) restores numeric dropdowns and toggles to defaults.
        await plugin.handleSettingChanged(key: WeaveZhiweiPlugin.SettingKey.pomodoroMinutes, value: nil)
        await plugin.handleSettingChanged(key: WeaveZhiweiPlugin.SettingKey.lowBatteryThreshold, value: nil)
        await plugin.handleSettingChanged(key: WeaveZhiweiPlugin.SettingKey.transientPulsesEnabled, value: nil)
        let afterResetSnap = await plugin.renderIslandWidget(
            widgetID: WeaveZhiweiPlugin.widgetID,
            size: .wide2x1,
            mode: .live,
            isCompartment: true,
            fieldValues: [:]
        )
        guard case .livePulseDeck(_, let afterResetModel) = afterResetSnap.nodes.first else {
            return XCTFail("Expected livePulseDeck node after reset")
        }
        XCTAssertEqual(afterResetModel.timer.mode, .pomodoro)
        XCTAssertEqual(afterResetModel.timer.displayText, "25:00", "Resetting pomodoroMinutes with nil must restore 25 min default")

        // 4. Focus Quiet toggle via both Island widget action and quick command persists to broker & bumps revision.
        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: WeaveZhiweiPlugin.pluginID,
                surfaceID: WeaveZhiweiPlugin.widgetID,
                actionID: WeaveZhiweiPlugin.ActionID.focusQuietToggle
            ),
            widgetID: WeaveZhiweiPlugin.widgetID,
            size: .wide2x1,
            isCompartment: true
        )
        let persistedAfterWidget = await broker.value(forKey: WeaveZhiweiPlugin.SettingKey.focusQuietEnabled)
        XCTAssertEqual(persistedAfterWidget, .bool(true))
        XCTAssertEqual(settingsChangedCount.value, 1)

        try await plugin.executeQuickCommand(commandID: WeaveZhiweiPlugin.ActionID.focusQuietToggle)
        let persistedAfterCommand = await broker.value(forKey: WeaveZhiweiPlugin.SettingKey.focusQuietEnabled)
        XCTAssertEqual(persistedAfterCommand, .bool(false))
        XCTAssertEqual(settingsChangedCount.value, 2)

        // 5. Permission recovery: enabling HUD takeover before Accessibility is granted stays inactive,
        //    then refreshAfterPermissionChange() activates it without restarting other observers.
        await plugin.handleSettingChanged(key: WeaveZhiweiPlugin.SettingKey.volumeKeyHudTakeoverEnabled, value: .bool(true))
        XCTAssertFalse(volumeKeyInterceptor.isTapActive)
        volumeKeyInterceptor.allowStart = true
        plugin.refreshAfterPermissionChange()
        XCTAssertTrue(volumeKeyInterceptor.isTapActive)
        XCTAssertEqual(network.startCount, 2, "Permission refresh must not restart unrelated observers")

        // 6. Finder copy progress stays visible even when browser downloads are turned off,
        //    and stale browser download rows are hidden once downloadsEnabled becomes false.
        XCTAssertFalse(downloads.isObserving, "Browser Downloads tracking must default off on cold launch")
        await plugin.handleSettingChanged(key: WeaveZhiweiPlugin.SettingKey.downloadsEnabled, value: .bool(true))
        XCTAssertTrue(downloads.isObserving)
        downloads.emit([
            ZhiweiDownloadEntry(
                id: "dl:1",
                fileName: "BrowserFile.dmg",
                browserLabel: "Safari",
                bytesCompleted: 500,
                bytesTotal: 1000,
                isCompleted: false
            )
        ])
        await plugin.handleSettingChanged(key: WeaveZhiweiPlugin.SettingKey.finderCopyProgressEnabled, value: .bool(true))
        finderCopy.emit([
            ZhiweiDownloadEntry(
                id: "finder:1",
                fileName: "BigArchive.zip",
                browserLabel: "Finder",
                bytesCompleted: 400,
                bytesTotal: 1000,
                isCompleted: false
            )
        ])
        await plugin.handleSettingChanged(key: WeaveZhiweiPlugin.SettingKey.downloadsEnabled, value: .bool(false))
        let finderOnlySnap = await plugin.renderIslandWidget(
            widgetID: WeaveZhiweiPlugin.widgetID,
            size: .wide2x1,
            mode: .live,
            isCompartment: true,
            fieldValues: [:]
        )
        guard case .livePulseDeck(_, let finderOnlyModel) = finderOnlySnap.nodes.first else {
            return XCTFail("Expected livePulseDeck node for Finder copy progress")
        }
        XCTAssertTrue(finderOnlyModel.downloadsEnabled, "Transfer section must remain visible while Finder copy tracking is enabled")
        XCTAssertEqual(finderOnlyModel.downloads.map(\.fileName), ["BigArchive.zip"], "Browser downloads must be cleared/hidden when downloadsEnabled is false")
    }

    func testBluetoothHeadsetProviderBoundedProcessTimeoutAndSuccess() {
        let fastData = LiveBluetoothHeadsetProvider.runBoundedProcess(
            executableURL: URL(fileURLWithPath: "/bin/echo"),
            arguments: ["weave-ok"],
            timeoutSeconds: 2.0
        )
        XCTAssertEqual(
            fastData.flatMap { String(data: $0, encoding: .utf8) }?.trimmingCharacters(in: .whitespacesAndNewlines),
            "weave-ok"
        )

        let startedAt = ProcessInfo.processInfo.systemUptime
        let timedOutData = LiveBluetoothHeadsetProvider.runBoundedProcess(
            executableURL: URL(fileURLWithPath: "/bin/sleep"),
            arguments: ["10"],
            timeoutSeconds: 0.25
        )
        let elapsed = ProcessInfo.processInfo.systemUptime - startedAt
        XCTAssertNil(timedOutData, "Hanging helper subprocess must return nil after bounded timeout")
        XCTAssertLessThan(elapsed, 2.5, "Watchdog must terminate hanging subprocess promptly instead of blocking refresh")
    }

    func testNativeProvidersRepeatedStartStopDeinitCycleIsSafe() {
        for _ in 0..<3 {
            let diskProvider = LiveDiskArbitrationVolumeProvider()
            diskProvider.startObserving { _ in }
            diskProvider.stopObserving()

            let iokitProvider = LiveIOKitPeripheralBatteryProvider()
            iokitProvider.startObserving { _ in }
            iokitProvider.stopObserving()

            let screenShareProvider = LiveScreenShareProvider()
            screenShareProvider.startObserving { _ in }
            screenShareProvider.stopObserving()

            let volumeInterceptor = LiveHardwareVolumeKeyInterceptor()
            _ = volumeInterceptor.startIntercepting(shouldConsume: { _ in false }, onCommand: { _ in })
            volumeInterceptor.stopIntercepting()
            XCTAssertFalse(volumeInterceptor.isTapActive)
        }
    }

    @MainActor
    func testBluetoothEnhancedBridgeZeroTCCOnLaunchAndPermissionRecovery() async throws {
        // 1. Pure CBCentralManager instantiation guard across all CBManagerAuthorization states
        XCTAssertFalse(LiveBluetoothHeadsetProvider.shouldInstantiateCentralManager(enhancedMode: false, authorization: .allowedAlways, requestAuthorizationIfNeeded: true))
        XCTAssertFalse(LiveBluetoothHeadsetProvider.shouldInstantiateCentralManager(enhancedMode: true, authorization: .notDetermined, requestAuthorizationIfNeeded: false))
        XCTAssertTrue(LiveBluetoothHeadsetProvider.shouldInstantiateCentralManager(enhancedMode: true, authorization: .notDetermined, requestAuthorizationIfNeeded: true))
        XCTAssertTrue(LiveBluetoothHeadsetProvider.shouldInstantiateCentralManager(enhancedMode: true, authorization: .allowedAlways, requestAuthorizationIfNeeded: false))
        XCTAssertFalse(LiveBluetoothHeadsetProvider.shouldInstantiateCentralManager(enhancedMode: true, authorization: .denied, requestAuthorizationIfNeeded: true))
        XCTAssertFalse(LiveBluetoothHeadsetProvider.shouldInstantiateCentralManager(enhancedMode: true, authorization: .restricted, requestAuthorizationIfNeeded: true))

        // 2. Persisted enhanced setting after TCC reset must NOT prompt on cold launch,
        //    and refreshAfterPermissionChange() must re-attach once granted.
        final class PresetSettingsBroker: @unchecked Sendable, PluginSettingsBroker {
            private let values: [String: PluginSettingValue]
            init(_ values: [String: PluginSettingValue]) { self.values = values }
            func value(forKey key: String) async -> PluginSettingValue? { values[key] }
            func allValues() async -> [String: PluginSettingValue] { values }
            func setValue(_ value: PluginSettingValue?, forKey key: String) async {}
            func changes() -> AsyncStream<PluginSettingChange> { AsyncStream { $0.finish() } }
        }

        let headset = MockZhiweiBluetoothHeadsetProvider()
        headset.isEnhancedBridgeAuthorized = false
        let plugin = WeaveZhiweiPlugin(
            powerProvider: MockZhiweiPowerProvider(),
            audioProvider: MockZhiweiAudioProvider(),
            cameraProvider: MockZhiweiCameraProvider(),
            downloadProvider: MockZhiweiDownloadProvider(),
            peripheralBatteryProvider: MockZhiweiPeripheralBatteryProvider(),
            headsetProvider: headset,
            networkProvider: MockZhiweiNetworkProvider(),
            displayProvider: MockZhiweiDisplayProvider(),
            inputProvider: MockZhiweiInputProvider(),
            externalVolumeProvider: MockZhiweiExternalVolumeProvider(),
            agentHookProvider: MockZhiweiAgentHookProvider(),
            screenShareProvider: MockZhiweiScreenShareProvider(),
            finderCopyProvider: MockZhiweiFinderCopyProvider(),
            brightnessProvider: MockZhiweiBrightnessProvider(),
            volumeKeyInterceptor: MockZhiweiHardwareVolumeKeyInterceptor(),
            hostActions: ZhiweiPluginHostActions(localize: { $0 })
        )
        try await plugin.activate(
            context: PluginContext(
                pluginID: WeaveZhiweiPlugin.pluginID,
                grantedCapabilities: [],
                kernelVersion: SemanticVersion(major: 0, minor: 1, patch: 0),
                services: PluginContextServices(settings: PresetSettingsBroker([
                    WeaveZhiweiPlugin.SettingKey.bluetoothEnhancedBridgeEnabled: .bool(true),
                ]))
            )
        )
        defer { Task { await plugin.deactivate() } }

        XCTAssertEqual(headset.startCount, 1)
        XCTAssertTrue(headset.enhancedModeActive)
        XCTAssertFalse(headset.lastRequestedAuthorizationIfNeeded, "Persisted setting must not trigger an unsolicited Bluetooth TCC prompt on cold launch")

        headset.isEnhancedBridgeAuthorized = true
        plugin.refreshAfterPermissionChange()
        XCTAssertEqual(headset.startCount, 2, "Granting Bluetooth permission later must re-attach enhanced bridge")
        XCTAssertFalse(headset.lastRequestedAuthorizationIfNeeded)
    }
}
