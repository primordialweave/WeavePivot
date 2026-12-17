import AppKit
import Darwin
import Foundation
import SwiftUI
import XCTest
@testable import WeavePluginKit
@testable import WeaveKernelCore
@testable import WeaveDesignSystem
@testable import WeaveZhiweiPlugin

extension ZhiweiPluginTests {
    // MARK: - ADR-038: Auto-Brightness ALS Drift Suppression & Full AI Coding Agent Integration

    @MainActor
    func testAutoBrightnessALSDriftSuppressionAndExplicitControlPreservation() async throws {
        let pulses = LockedBox<[IslandTransientPulse]>([])
        let mouseDownBox = LockedBox<Bool>(false)
        let brightnessMock = MockZhiweiBrightnessProvider(
            snapshot: ZhiweiBrightnessSnapshot(
                displayBrightness: 0.50,
                canControlDisplay: true,
                keyboardBacklight: 0.40,
                canControlKeyboardBacklight: true
            )
        )
        let volTapMock = MockZhiweiHardwareVolumeKeyInterceptor()

        let plugin = WeaveZhiweiPlugin(
            powerProvider: MockZhiweiPowerProvider(),
            audioProvider: MockZhiweiAudioProvider(),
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
            finderCopyProvider: MockZhiweiFinderCopyProvider(),
            brightnessProvider: brightnessMock,
            volumeKeyInterceptor: volTapMock,
            hostActions: ZhiweiPluginHostActions(
                localize: { $0 },
                onTransientPulse: { pulse in pulses.mutate { $0.append(pulse) } },
                isPrimaryMouseButtonDown: { mouseDownBox.value }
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

        // 1. Pure observation mode (`isTapActive == false`): subtle ALS ambient drift (1%–2%) MUST NOT pop Island
        brightnessMock.emit(ZhiweiBrightnessSnapshot(displayBrightness: 0.485, canControlDisplay: true, keyboardBacklight: 0.40, canControlKeyboardBacklight: true))
        brightnessMock.emit(ZhiweiBrightnessSnapshot(displayBrightness: 0.485, canControlDisplay: true, keyboardBacklight: 0.385, canControlKeyboardBacklight: true))
        XCTAssertTrue(pulses.value.isEmpty, "Ambient auto-brightness / idle keyboard micro-drifts must be silently suppressed")

        // 2. Pure observation mode: standard F1/F2 step (6.25% >= 4.5%) DOES pop Island
        brightnessMock.emit(ZhiweiBrightnessSnapshot(displayBrightness: 0.5475, canControlDisplay: true, keyboardBacklight: 0.385, canControlKeyboardBacklight: true))
        XCTAssertEqual(pulses.value.last?.id, "zhiwei.brightness.display")

        // 3. Hardware HUD takeover active (`isTapActive == true`):
        //    Passive DisplayServices callbacks without mouse drag (e.g. ALS big step) MUST NOT pop Island
        await plugin.handleSettingChanged(key: WeaveZhiweiPlugin.SettingKey.volumeKeyHudTakeoverEnabled, value: .bool(true))
        XCTAssertTrue(volTapMock.isTapActive)
        let countBeforeALS = pulses.value.count
        brightnessMock.emit(ZhiweiBrightnessSnapshot(displayBrightness: 0.34, canControlDisplay: true, keyboardBacklight: 0.0, canControlKeyboardBacklight: true))
        XCTAssertEqual(pulses.value.count, countBeforeALS, "Passive ALS/idle updates must not pop when hardware HUD takeover is active and mouse is up")

        // 4. Dragging Control Center / System Settings brightness slider (`mouseDown == true`) DOES emit
        mouseDownBox.mutate { $0 = true }
        brightnessMock.emit(ZhiweiBrightnessSnapshot(displayBrightness: 0.42, canControlDisplay: true, keyboardBacklight: 0.0, canControlKeyboardBacklight: true))
        XCTAssertEqual(pulses.value.count, countBeforeALS + 1)
        XCTAssertEqual(pulses.value.last?.id, "zhiwei.brightness.display")
        mouseDownBox.mutate { $0 = false }

        // 5. Explicit hardware key via CGEventTap always emits via `forceDisplayPulse = true`
        XCTAssertTrue(volTapMock.simulate(.brightnessUp(step: ZhiweiHardwareMediaKeyDecoder.standardStep)))
        XCTAssertEqual(pulses.value.count, countBeforeALS + 2)
        XCTAssertEqual(pulses.value.last?.id, "zhiwei.brightness.display")
    }

    func testAgentSessionEngineFourGateAntiSpamContract() {
        var engine = ZhiweiAgentSessionEngine()
        let t0 = Date(timeIntervalSince1970: 1_750_000_000)

        // Gate 2a: SubagentStop & stop_hook_active are dropped as noise
        let subagentStop = ZhiweiAgentHookEvent(
            eventID: "e-sub",
            sessionID: "s1",
            agentName: "Claude",
            hookEventName: "SubagentStop",
            phase: .done,
            isSubagent: true,
            timestamp: t0
        )
        let rSub = engine.ingest(event: subagentStop, frontmostBundleID: "com.apple.Safari", suppressWhenFrontmost: true, now: t0)
        XCTAssertNil(rSub.pulseEntry)
        XCTAssertTrue(rSub.entries.isEmpty)

        let reentrantStop = ZhiweiAgentHookEvent(
            eventID: "e-re",
            sessionID: "s1",
            agentName: "Claude",
            hookEventName: "Stop",
            phase: .done,
            stopHookActive: true,
            timestamp: t0
        )
        let rRe = engine.ingest(event: reentrantStop, frontmostBundleID: "com.apple.Safari", suppressWhenFrontmost: true, now: t0)
        XCTAssertNil(rRe.pulseEntry)

        // Gate 3a: Short trivial turn (< 5s, no tools) suppresses completion popup
        _ = engine.ingest(
            event: ZhiweiAgentHookEvent(
                eventID: "e-start-short",
                sessionID: "s-short",
                agentName: "Claude",
                hookEventName: "UserPromptSubmit",
                phase: .thinking,
                projectName: "WeavePivot",
                terminalBundleID: "com.superlogical.rex",
                terminalName: "Rex",
                isTurnStart: true,
                timestamp: t0
            ),
            frontmostBundleID: "com.apple.Safari",
            suppressWhenFrontmost: true,
            now: t0
        )
        let rShortDone = engine.ingest(
            event: ZhiweiAgentHookEvent(
                eventID: "e-done-short",
                sessionID: "s-short",
                agentName: "Claude",
                hookEventName: "Stop",
                phase: .done,
                projectName: "WeavePivot",
                terminalBundleID: "com.superlogical.rex",
                terminalName: "Rex",
                timestamp: t0.addingTimeInterval(2.0)
            ),
            frontmostBundleID: "com.apple.Safari",
            suppressWhenFrontmost: true,
            now: t0.addingTimeInterval(2.0)
        )
        XCTAssertNil(rShortDone.pulseEntry, "Trivial <5s replies without tool execution must stay silent")
        XCTAssertTrue(rShortDone.entries.isEmpty)

        // Gate 3b: Long background turn (>= 5s) when another app is frontmost emits completion card
        _ = engine.ingest(
            event: ZhiweiAgentHookEvent(
                eventID: "e-start-long",
                sessionID: "s-long",
                agentName: "Claude",
                hookEventName: "UserPromptSubmit",
                phase: .thinking,
                projectName: "WeavePivot",
                terminalBundleID: "com.superlogical.rex",
                terminalName: "Rex",
                isTurnStart: true,
                timestamp: t0
            ),
            frontmostBundleID: "com.apple.Safari",
            suppressWhenFrontmost: true,
            now: t0
        )
        let rLongDone = engine.ingest(
            event: ZhiweiAgentHookEvent(
                eventID: "e-done-long",
                sessionID: "s-long",
                agentName: "Claude",
                hookEventName: "Stop",
                phase: .done,
                detailPreview: "All 48 gates green",
                projectName: "WeavePivot",
                terminalBundleID: "com.superlogical.rex",
                terminalName: "Rex",
                timestamp: t0.addingTimeInterval(18.0)
            ),
            frontmostBundleID: "com.apple.Safari",
            suppressWhenFrontmost: true,
            now: t0.addingTimeInterval(18.0)
        )
        XCTAssertEqual(rLongDone.pulseEntry?.phase, .done)
        XCTAssertEqual(rLongDone.pulseEntry?.durationLabel, "18s")
        XCTAssertEqual(rLongDone.pulseEntry?.projectName, "WeavePivot")

        // Gate 2c: Re-delivering the exact same (sessionID, eventID) is idempotently ignored
        let rDup = engine.ingest(
            event: ZhiweiAgentHookEvent(
                eventID: "e-done-long",
                sessionID: "s-long",
                agentName: "Claude",
                hookEventName: "Stop",
                phase: .done,
                timestamp: t0.addingTimeInterval(19.0)
            ),
            frontmostBundleID: "com.apple.Safari",
            suppressWhenFrontmost: true,
            now: t0.addingTimeInterval(19.0)
        )
        XCTAssertNil(rDup.pulseEntry, "Duplicate eventID must never re-fire done banner")

        // Gate 4: Returning focus to Rex immediately clears `.done` session and dismisses agent pulses
        let rFocus = engine.handleFrontmostAppActivated(bundleID: "com.superlogical.rex", now: t0.addingTimeInterval(20.0))
        XCTAssertTrue(rFocus.shouldDismissAgentPulses)
        XCTAssertTrue(rFocus.entries.isEmpty)

        // Gate 3c: When terminal IS already frontmost, even a tool-running turn suppresses done banner
        _ = engine.ingest(
            event: ZhiweiAgentHookEvent(
                eventID: "e-tool",
                sessionID: "s-fg",
                agentName: "Claude",
                hookEventName: "PreToolUse",
                phase: .tool,
                riskLevel: .command,
                toolName: "Bash",
                terminalBundleID: "com.mitchellh.ghostty",
                terminalName: "Ghostty",
                timestamp: t0.addingTimeInterval(30.0)
            ),
            frontmostBundleID: "com.mitchellh.ghostty",
            suppressWhenFrontmost: true,
            now: t0.addingTimeInterval(30.0)
        )
        let rFgDone = engine.ingest(
            event: ZhiweiAgentHookEvent(
                eventID: "e-fg-done",
                sessionID: "s-fg",
                agentName: "Claude",
                hookEventName: "Stop",
                phase: .done,
                terminalBundleID: "com.mitchellh.ghostty",
                terminalName: "Ghostty",
                timestamp: t0.addingTimeInterval(55.0)
            ),
            frontmostBundleID: "com.mitchellh.ghostty",
            suppressWhenFrontmost: true,
            now: t0.addingTimeInterval(55.0)
        )
        XCTAssertNil(rFgDone.pulseEntry, "Frontmost terminal must suppress redundant completion banner")
        XCTAssertTrue(rFgDone.entries.isEmpty)
    }

    func testAgentUnixSocketServerEndToEndBidirectionalApprovalAndEOFCancel() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("wp-agent-sock-\(UUID().uuidString.prefix(8))", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let sockPath = "/tmp/wp-t-\(UUID().uuidString.prefix(8)).sock"
        defer { _ = unlink(sockPath) }

        let receivedEvents = LockedBox<[ZhiweiAgentHookEvent]>([])
        let cancelledIDs = LockedBox<[String]>([])
        let eventArrived = expectation(description: "approval event received over AF_UNIX")
        let eofCancelled = expectation(description: "approval cancelled on peer EOF")

        let server = ZhiweiAgentUnixSocketServer(hooksDirectoryURL: tmpDir, socketPathOverride: sockPath)
        defer { server.stop() }
        XCTAssertTrue(
            server.start(
                onEvent: { event in
                    receivedEvents.mutate { $0.append(event) }
                    if event.approvalRequestID == "req-allow-1" {
                        eventArrived.fulfill()
                    }
                },
                onApprovalCancelled: { reqID in
                    cancelledIDs.mutate { $0.append(reqID) }
                    if reqID == "req-eof-2" {
                        eofCancelled.fulfill()
                    }
                }
            )
        )
        XCTAssertTrue(server.isListening)

        // 1. Real POSIX AF_UNIX client sends PermissionRequest and blocks for inline Allow decision
        let clientFD = Self.connectUnixSocket(path: sockPath)
        XCTAssertGreaterThanOrEqual(clientFD, 0)
        defer { if clientFD >= 0 { Darwin.close(clientFD) } }

        let allowPayload = #"{"hook_event_name":"PermissionRequest","session_id":"s-sock","tool_name":"Bash","tool_input":{"command":"swift test"},"cwd":"/tmp/WeavePivot","terminal_bundle_id":"com.superlogical.rex","expect_decision":true,"request_id":"req-allow-1"}"# + "\n"
        _ = allowPayload.withCString { ptr in
            Darwin.send(clientFD, ptr, strlen(ptr), 0)
        }

        wait(for: [eventArrived], timeout: 3.0)
        let firstEvent = try XCTUnwrap(receivedEvents.value.first)
        XCTAssertEqual(firstEvent.phase, .waitingApproval)
        XCTAssertEqual(firstEvent.riskLevel, .command)
        XCTAssertEqual(firstEvent.projectName, "WeavePivot")
        XCTAssertEqual(firstEvent.terminalName, "Rex")
        XCTAssertEqual(firstEvent.detailPreview, "swift test")

        XCTAssertTrue(server.respondToApproval(requestID: "req-allow-1", decision: .allow))

        var respBuf = [UInt8](repeating: 0, count: 1024)
        let readCount = Darwin.recv(clientFD, &respBuf, respBuf.count, 0)
        XCTAssertGreaterThan(readCount, 0)
        let respJSON = try XCTUnwrap(
            try JSONSerialization.jsonObject(with: Data(respBuf[0..<readCount])) as? [String: Any]
        )
        let hookOutput = try XCTUnwrap(respJSON["hookSpecificOutput"] as? [String: Any])
        let decisionObj = try XCTUnwrap(hookOutput["decision"] as? [String: Any])
        XCTAssertEqual(hookOutput["hookEventName"] as? String, "PermissionRequest")
        XCTAssertEqual(decisionObj["behavior"] as? String, "allow")

        // 2. Peer closes socket early (user answered directly in terminal) -> server detects EOF immediately
        let clientFD2 = Self.connectUnixSocket(path: sockPath)
        XCTAssertGreaterThanOrEqual(clientFD2, 0)
        let eofPayload = #"{"hook_event_name":"PermissionRequest","session_id":"s-sock","tool_name":"Edit","expect_decision":true,"request_id":"req-eof-2"}"# + "\n"
        _ = eofPayload.withCString { ptr in
            Darwin.send(clientFD2, ptr, strlen(ptr), 0)
        }
        // Small pause to let server register pending FD, then close peer cleanly
        Thread.sleep(forTimeInterval: 0.12)
        Darwin.close(clientFD2)

        wait(for: [eofCancelled], timeout: 3.0)
        XCTAssertEqual(cancelledIDs.value, ["req-eof-2"])

        let notice = expectation(description: "ordinary notifications still delivered")
        XCTAssertTrue(server.start(acceptsApprovals: false, onEvent: { event in
            XCTAssertNil(event.approvalRequestID)
            notice.fulfill()
        }, onApprovalCancelled: { _ in }))
        let noticeFD = Self.connectUnixSocket(path: sockPath)
        guard noticeFD >= 0 else { return XCTFail("No notification channel") }
        defer { Darwin.close(noticeFD) }
        let payload = #"{"type":"agent-turn-complete","thread-id":"test","last-assistant-message":"done"}"# + "\n"
        _ = payload.withCString { Darwin.send(noticeFD, $0, strlen($0), 0) }
        wait(for: [notice], timeout: 3)
        let disabledFD = Self.connectUnixSocket(path: sockPath)
        guard disabledFD >= 0 else { return XCTFail("No notification channel") }
        defer { Darwin.close(disabledFD) }
        _ = allowPayload.withCString { Darwin.send(disabledFD, $0, strlen($0), 0) }
        var descriptor = pollfd(fd: disabledFD, events: Int16(POLLIN), revents: 0)
        guard poll(&descriptor, 1, 2000) > 0 else { return XCTFail("Approval client blocked") }
        XCTAssertEqual(Darwin.recv(disabledFD, &respBuf, respBuf.count, 0), 0)
    }

    func testAgentHookInstallerNonDestructiveClaudeAndCodexRoundTrip() throws {
        let tmpRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("wp-hook-inst-\(UUID().uuidString.prefix(8))", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpRoot) }

        let hooksDir = tmpRoot.appendingPathComponent("agent-hooks", isDirectory: true)
        let claudeSettings = tmpRoot.appendingPathComponent(".claude/settings.json")
        let codexConfig = tmpRoot.appendingPathComponent(".codex/config.toml")
        try FileManager.default.createDirectory(at: claudeSettings.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: codexConfig.deletingLastPathComponent(), withIntermediateDirectories: true)

        // Seed realistic Claude settings with existing rtk & rex hooks
        let initialClaude: [String: Any] = [
            "model": "test-model",
            "hooks": [
                "PreToolUse": [
                    ["matcher": "Bash", "hooks": [["type": "command", "command": "rtk hook claude"]]]
                ],
                "SessionStart": [
                    ["hooks": [["type": "command", "command": "rex __internal session-start", "timeout": 5]]]
                ],
            ],
        ]
        try JSONSerialization.data(withJSONObject: initialClaude, options: [.prettyPrinted]).write(to: claudeSettings)

        // Seed realistic Codex config with existing SkyComputerUseClient notify
        let originalNotifyLine = #"notify = [ "/Applications/CodexHelper", "turn-ended", "--previous-notify", "[\"node\",\"notify.js\"]" ]"#
        let initialCodex = """
        model = "gpt-test"
        \(originalNotifyLine)
        sandbox_mode = "danger-full-access"

        [features]
        experimental = true
        """
        try Data(initialCodex.utf8).write(to: codexConfig)

        let installer = ZhiweiAgentHookInstaller(
            hooksDirectoryURL: hooksDir,
            claudeSettingsURL: claudeSettings,
            codexConfigURL: codexConfig
        )
        XCTAssertFalse(installer.currentStatus().claudeCodeInstalled)
        XCTAssertFalse(installer.currentStatus().codexCLIInstalled)

        // Install Claude Code hooks twice (must be idempotent and preserve rtk/rex)
        try installer.installClaudeCode(includeInlineApproval: true)
        try installer.installClaudeCode(includeInlineApproval: true)
        XCTAssertTrue(installer.currentStatus().claudeCodeInstalled)
        XCTAssertTrue(FileManager.default.fileExists(atPath: installer.bridgeScriptURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: claudeSettings.path + ".weavepivot.bak"))

        let installedClaude = try XCTUnwrap(
            try JSONSerialization.jsonObject(with: Data(contentsOf: claudeSettings)) as? [String: Any]
        )
        XCTAssertEqual(installedClaude["model"] as? String, "test-model")
        let claudeHooks = try XCTUnwrap(installedClaude["hooks"] as? [String: Any])
        XCTAssertNil(claudeHooks["SubagentStop"], "SubagentStop must never be registered")
        XCTAssertNotNil(claudeHooks["PermissionRequest"])
        let preToolGroups = try XCTUnwrap(claudeHooks["PreToolUse"] as? [[String: Any]])
        XCTAssertEqual(preToolGroups.count, 2, "Must preserve rtk and add exactly one WeavePivot hook")

        // Uninstall Claude Code hooks -> rtk & rex remain untouched, WeavePivot hooks completely gone
        try installer.uninstallClaudeCode()
        XCTAssertFalse(installer.currentStatus().claudeCodeInstalled)
        let uninstalledClaude = try XCTUnwrap(
            try JSONSerialization.jsonObject(with: Data(contentsOf: claudeSettings)) as? [String: Any]
        )
        let remainingHooks = try XCTUnwrap(uninstalledClaude["hooks"] as? [String: Any])
        XCTAssertEqual((remainingHooks["PreToolUse"] as? [[String: Any]])?.count, 1)
        XCTAssertEqual((remainingHooks["SessionStart"] as? [[String: Any]])?.count, 1)
        XCTAssertNil(remainingHooks["PermissionRequest"])
        XCTAssertNil(remainingHooks["Stop"])

        // Install Codex CLI hook -> preserves original notify chain and restores exact line on uninstall
        try installer.installCodexCLI()
        XCTAssertTrue(installer.currentStatus().codexCLIInstalled)
        let installedCodexText = try String(contentsOf: codexConfig, encoding: .utf8)
        XCTAssertTrue(installedCodexText.contains(ZhiweiAgentHookInstaller.bridgeMarker))
        XCTAssertTrue(installedCodexText.contains("--chain-codex-file"))
        XCTAssertTrue(installedCodexText.contains("[features]"))

        try installer.uninstallCodexCLI()
        XCTAssertFalse(installer.currentStatus().codexCLIInstalled)
        let restoredCodexText = try String(contentsOf: codexConfig, encoding: .utf8)
        XCTAssertTrue(restoredCodexText.contains(originalNotifyLine))
        XCTAssertFalse(restoredCodexText.contains(ZhiweiAgentHookInstaller.bridgeMarker))
        XCTAssertFalse(FileManager.default.fileExists(atPath: installer.codexPreviousNotifyURL.path))
        for raw in ["notify = ['demo', 'notify']", "notify = [\r\n  'demo', # a comment\r\n  \"notify\",\r\n]"] {
            let original = raw + " # preserve\r\n[features]\r\nexperimental = true"
            try Data(original.utf8).write(to: codexConfig)
            try installer.installCodexCLI()
            try installer.installCodexCLI()
            let saved = try JSONSerialization.jsonObject(with: Data(contentsOf: installer.codexPreviousNotifyURL)) as? [String: Any]
            XCTAssertEqual(saved?["argv"] as? [String], ["demo", "notify"])
            try installer.uninstallCodexCLI()
            XCTAssertEqual(try Data(contentsOf: codexConfig), Data(original.utf8))
        }
        let partial = Data("notify = [\"broken\",".utf8)
        try partial.write(to: codexConfig)
        XCTAssertThrowsError(try installer.installCodexCLI())
        XCTAssertEqual(try Data(contentsOf: codexConfig), partial)
        let ambiguous = Data("description = \"\"\"\nnotify = [\"embedded\", \"text\"]\n\"\"\"\nnotify = [\"real\", \"notify\"]\n".utf8)
        try ambiguous.write(to: codexConfig)
        XCTAssertThrowsError(try installer.installCodexCLI())
        XCTAssertEqual(try Data(contentsOf: codexConfig), ambiguous)
    }

    @MainActor
    func testAgentPluginEndToEndApprovalFocusDismissAndMistShield() async throws {
        let pulses = LockedBox<[IslandTransientPulse]>([])
        let dismissAgentCount = LockedBox<Int>(0)
        let activatedApps = LockedBox<[(String?, String?)]>([])
        let mistBox = LockedBox<Bool>(false)
        let frontmostBox = LockedBox<String?>("com.apple.Safari")

        let agentMock = MockZhiweiAgentHookProvider()
        let plugin = WeaveZhiweiPlugin(
            powerProvider: MockZhiweiPowerProvider(),
            audioProvider: MockZhiweiAudioProvider(),
            cameraProvider: MockZhiweiCameraProvider(),
            downloadProvider: MockZhiweiDownloadProvider(),
            peripheralBatteryProvider: MockZhiweiPeripheralBatteryProvider(),
            headsetProvider: MockZhiweiBluetoothHeadsetProvider(),
            networkProvider: MockZhiweiNetworkProvider(),
            displayProvider: MockZhiweiDisplayProvider(),
            inputProvider: MockZhiweiInputProvider(),
            externalVolumeProvider: MockZhiweiExternalVolumeProvider(),
            agentHookProvider: agentMock,
            screenShareProvider: MockZhiweiScreenShareProvider(),
            finderCopyProvider: MockZhiweiFinderCopyProvider(),
            brightnessProvider: MockZhiweiBrightnessProvider(),
            volumeKeyInterceptor: MockZhiweiHardwareVolumeKeyInterceptor(),
            hostActions: ZhiweiPluginHostActions(
                isMistEnabled: { mistBox.value },
                localize: { $0 },
                onTransientPulse: { pulse in pulses.mutate { $0.append(pulse) } },
                onDismissAgentPulses: { dismissAgentCount.mutate { $0 += 1 } },
                frontmostAppBundleID: { frontmostBox.value },
                activateApplication: { bid, name in
                    activatedApps.mutate { $0.append((bid, name)) }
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
        defer { Task { await plugin.deactivate() } }

        // 1. Live PermissionRequest arrives -> emits interactive agentCard pulse with 3 actions
        agentMock.emitEvent(
            ZhiweiAgentHookEvent(
                eventID: "evt-perm-1",
                sessionID: "sess-1",
                agentName: "Claude",
                hookEventName: "PermissionRequest",
                phase: .waitingApproval,
                riskLevel: .command,
                toolName: "Bash",
                detailPreview: "swift test --filter ZhiweiPluginTests",
                projectName: "WeavePivot",
                terminalBundleID: "com.superlogical.rex",
                terminalName: "Rex",
                approvalRequestID: "req-99"
            )
        )
        let waitingPulse = try XCTUnwrap(pulses.value.last)
        XCTAssertEqual(waitingPulse.id, "zhiwei.agent.waiting")
        XCTAssertEqual(waitingPulse.agentCard?.canApproveInline, true)
        XCTAssertEqual(waitingPulse.agentCard?.projectName, "WeavePivot")
        XCTAssertEqual(waitingPulse.durationSeconds, 118.0, accuracy: 0.1)
        XCTAssertEqual(waitingPulse.actions.map(\.id), ["approve", "deny", "focus"])

        // Verify Island geometry for `.agentCard`
        let cardSpec = IslandSizeSpec.spec(
            for: .dormant,
            gapWidth: 185,
            mode: .notchFused,
            hasLiveDormantWings: true,
            transientPulseMode: .agentCard
        )
        XCTAssertGreaterThanOrEqual(cardSpec.width, 420)
        XCTAssertEqual(cardSpec.belowNeckHeight, 114)

        // 2. Mist Shield redacts sensitive project/tool/summary fields in live deck snapshot
        mistBox.mutate { $0 = true }
        let mistSnap = await plugin.renderIslandWidget(
            widgetID: WeaveZhiweiPlugin.widgetID,
            size: .canvas2x2,
            mode: .live,
            isCompartment: true,
            fieldValues: [:]
        )
        if case .livePulseDeck(_, let model) = mistSnap.nodes.first {
            XCTAssertEqual(model.agentSessions.first?.agentName, "zhiwei.mist.agent")
            XCTAssertNil(model.agentSessions.first?.projectName)
            XCTAssertNil(model.agentSessions.first?.summary)
            XCTAssertEqual(model.agentSessions.first?.canJumpToTerminal, false)
        } else {
            XCTFail("Expected livePulseDeck node")
        }
        mistBox.mutate { $0 = false }

        // 3. Clicking Approve sends `.allow` to provider and dismisses agent pulse
        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: WeaveZhiweiPlugin.pluginID,
                surfaceID: WeaveZhiweiPlugin.widgetID,
                actionID: WeaveZhiweiPlugin.ActionID.agentApprovePrefix + "req-99"
            ),
            widgetID: WeaveZhiweiPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        XCTAssertEqual(agentMock.recordedDecisions.last?.requestID, "req-99")
        XCTAssertEqual(agentMock.recordedDecisions.last?.decision, .allow)
        XCTAssertGreaterThanOrEqual(dismissAgentCount.value, 1)

        // 4. Clicking Jump to Terminal activates hosting terminal (`com.superlogical.rex`)
        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: WeaveZhiweiPlugin.pluginID,
                surfaceID: WeaveZhiweiPlugin.widgetID,
                actionID: WeaveZhiweiPlugin.ActionID.agentFocusPrefix + "sess-1"
            ),
            widgetID: WeaveZhiweiPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        XCTAssertEqual(activatedApps.value.last?.0, "com.superlogical.rex")
        XCTAssertEqual(activatedApps.value.last?.1, "Rex")

        // 5. Toggling agentHooksEnabled OFF immediately stops observer & dismisses in-flight agent pulses
        let beforeDisableDismiss = dismissAgentCount.value
        await plugin.handleSettingChanged(key: WeaveZhiweiPlugin.SettingKey.agentHooksEnabled, value: .bool(false))
        XCTAssertFalse(agentMock.isObserving)
        XCTAssertGreaterThan(dismissAgentCount.value, beforeDisableDismiss)
    }

    func testGeneratedPerlBridgeScriptEndToEndWithLiveUnixSocket() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("wp-bridge-e2e-\(UUID().uuidString.prefix(8))", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let installer = ZhiweiAgentHookInstaller(hooksDirectoryURL: tmpDir)
        let scriptURL = try installer.ensureBridgeScriptInstalled()

        let server = ZhiweiAgentUnixSocketServer(hooksDirectoryURL: tmpDir)
        defer { server.stop() }
        let approvedExp = expectation(description: "bridge script approval round-trip")
        XCTAssertTrue(
            server.start(
                onEvent: { event in
                    if let reqID = event.approvalRequestID {
                        XCTAssertEqual(event.agentName, "Claude")
                        XCTAssertEqual(event.terminalBundleID, "com.superlogical.rex")
                        XCTAssertEqual(event.projectName, "WeavePivot")
                        _ = server.respondToApproval(requestID: reqID, decision: .deny, denyReason: "Blocked by test")
                        approvedExp.fulfill()
                    }
                },
                onApprovalCancelled: { _ in }
            )
        )

        let proc = Process()
        proc.executableURL = scriptURL
        proc.arguments = ["--agent", "claude", "--approve"]
        var env = ProcessInfo.processInfo.environment
        env["__CFBundleIdentifier"] = "com.superlogical.rex"
        env["TERM_PROGRAM"] = "Rex"
        proc.environment = env

        let inPipe = Pipe()
        let outPipe = Pipe()
        proc.standardInput = inPipe
        proc.standardOutput = outPipe
        try proc.run()

        let stdinPayload = #"{"hook_event_name":"PermissionRequest","session_id":"s-perl","tool_name":"Bash","tool_input":{"command":"rm -rf /tmp/demo"},"cwd":"/tmp/WeavePivot"}"#
        inPipe.fileHandleForWriting.write(Data(stdinPayload.utf8))
        inPipe.fileHandleForWriting.closeFile()

        wait(for: [approvedExp], timeout: 4.0)
        proc.waitUntilExit()
        XCTAssertEqual(proc.terminationStatus, 0)
        let stdoutData = outPipe.fileHandleForReading.readDataToEndOfFile()
        let obj = try XCTUnwrap(try JSONSerialization.jsonObject(with: stdoutData) as? [String: Any])
        let hookOut = try XCTUnwrap(obj["hookSpecificOutput"] as? [String: Any])
        let decision = try XCTUnwrap(hookOut["decision"] as? [String: Any])
        XCTAssertEqual(decision["behavior"] as? String, "deny")
        XCTAssertEqual(decision["message"] as? String, "Blocked by test")
    }

    func testAgentUnixSocketLongPathUsesPrivate0700FallbackAndPerlRejectsInsecureSocket() throws {
        let longComponent = String(repeating: "a", count: 80)
        let deepHooksDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("wp-long-\(UUID().uuidString.prefix(6))", isDirectory: true)
            .appendingPathComponent(longComponent, isDirectory: true)
        try FileManager.default.createDirectory(at: deepHooksDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: deepHooksDir.deletingLastPathComponent()) }

        let server = ZhiweiAgentUnixSocketServer(hooksDirectoryURL: deepHooksDir)
        defer { server.stop() }
        XCTAssertTrue(server.start(onEvent: { _ in }, onApprovalCancelled: { _ in }))

        let boundPath = server.socketPath
        let boundDir = URL(fileURLWithPath: boundPath).deletingLastPathComponent().path
        XCTAssertNotEqual(boundDir, "/tmp", "Long-path fallback must never bind directly in world-writable /tmp")
        XCTAssertNotEqual(boundDir, "/private/tmp", "Long-path fallback must never bind directly in world-writable /private/tmp")

        var dirStat = stat()
        XCTAssertEqual(lstat(boundDir, &dirStat), 0)
        XCTAssertEqual(dirStat.st_mode & S_IFMT, S_IFDIR)
        XCTAssertEqual(dirStat.st_uid, getuid())
        XCTAssertEqual(dirStat.st_mode & 0o077, 0, "Fallback socket parent directory must be 0700")

        var sockStat = stat()
        XCTAssertEqual(lstat(boundPath, &sockStat), 0)
        XCTAssertEqual(sockStat.st_mode & S_IFMT, S_IFSOCK)
        XCTAssertEqual(sockStat.st_uid, getuid())
        XCTAssertEqual(sockStat.st_mode & 0o077, 0, "Agent socket must be 0600")

        // Verify the generated Perl bridge refuses to connect to a socket placed in world-writable /tmp.
        let insecureHooksDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("wp-insec-\(UUID().uuidString.prefix(8))", isDirectory: true)
        try FileManager.default.createDirectory(at: insecureHooksDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: insecureHooksDir) }

        let installer = ZhiweiAgentHookInstaller(hooksDirectoryURL: insecureHooksDir)
        let scriptURL = try installer.ensureBridgeScriptInstalled()

        let rogueSocketPath = "/tmp/wp-rogue-\(UUID().uuidString.prefix(8)).sock"
        defer { _ = unlink(rogueSocketPath) }

        let rogueServer = ZhiweiAgentUnixSocketServer(hooksDirectoryURL: insecureHooksDir, socketPathOverride: rogueSocketPath)
        defer { rogueServer.stop() }
        let rogueHit = LockedBox<Bool>(false)
        XCTAssertTrue(
            rogueServer.start(
                onEvent: { event in
                    rogueHit.mutate { $0 = true }
                    if let reqID = event.approvalRequestID {
                        _ = rogueServer.respondToApproval(requestID: reqID, decision: .allow)
                    }
                },
                onApprovalCancelled: { _ in }
            )
        )

        let proc = Process()
        proc.executableURL = scriptURL
        proc.arguments = ["--agent", "claude", "--approve"]
        let inPipe = Pipe()
        let outPipe = Pipe()
        proc.standardInput = inPipe
        proc.standardOutput = outPipe
        try proc.run()

        let payload = #"{"hook_event_name":"PermissionRequest","session_id":"s-rogue","tool_name":"Bash","tool_input":{"command":"id"}}"#
        try inPipe.fileHandleForWriting.write(contentsOf: Data(payload.utf8))
        try? inPipe.fileHandleForWriting.close()
        proc.waitUntilExit()

        XCTAssertEqual(proc.terminationStatus, 0)
        let stdoutData = outPipe.fileHandleForReading.readDataToEndOfFile()
        XCTAssertTrue(stdoutData.isEmpty, "Perl bridge must refuse approval responses from sockets in world-writable /tmp")
        XCTAssertFalse(rogueHit.value, "Perl bridge must not transmit payload to an insecure socket directory")
    }

    func testAgentUnixSocketRapidStopAndDuplicateRequestIDDoNotTrapOrSpin() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("wp-race-\(UUID().uuidString.prefix(8))", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let server = ZhiweiAgentUnixSocketServer(hooksDirectoryURL: tmpDir)
        defer { server.stop() }

        // 1. Rapid start/stop cycles while approval clients connect must never trap libdispatch on suspended sources.
        for cycle in 0..<8 {
            XCTAssertTrue(server.start(onEvent: { _ in }, onApprovalCancelled: { _ in }))
            let path = server.socketPath
            let fd = Self.connectUnixSocket(path: path)
            if fd >= 0 {
                let line = #"{"hook_event_name":"PermissionRequest","session_id":"s-race","tool_name":"Bash","expect_decision":true,"request_id":"req-race-\#(cycle)"}"# + "\n"
                _ = line.withCString { Darwin.send(fd, $0, strlen($0), 0) }
                server.stop()
                Darwin.close(fd)
            } else {
                server.stop()
            }
        }

        // 2. Duplicate request_id rejects the colliding second client (protecting the active approval),
        //    and stray trailing bytes after newline on the original client do not level-spin.
        let arrivedFirst = expectation(description: "first request arrives")
        let duplicateRejected = expectation(description: "colliding duplicate client receives immediate EOF")
        let trailingEOF = expectation(description: "original client with trailing bytes cancels cleanly on EOF")
        let seenCount = LockedBox<Int>(0)

        XCTAssertTrue(
            server.start(
                onEvent: { event in
                    if event.approvalRequestID == "req-dup" {
                        var current = 0
                        seenCount.mutate { value in
                            value += 1
                            current = value
                        }
                        if current == 1 {
                            arrivedFirst.fulfill()
                        }
                    }
                },
                onApprovalCancelled: { reqID in
                    if reqID == "req-dup" {
                        trailingEOF.fulfill()
                    }
                }
            )
        )

        let fd1 = Self.connectUnixSocket(path: server.socketPath)
        XCTAssertGreaterThanOrEqual(fd1, 0)
        let dupPayload = #"{"hook_event_name":"PermissionRequest","session_id":"s-dup","tool_name":"Edit","expect_decision":true,"request_id":"req-dup"}"# + "\n"
        let firstWithTrailing = dupPayload + "   "
        _ = firstWithTrailing.withCString { Darwin.send(fd1, $0, strlen($0), 0) }
        wait(for: [arrivedFirst], timeout: 3.0)

        let fd2 = Self.connectUnixSocket(path: server.socketPath)
        XCTAssertGreaterThanOrEqual(fd2, 0)
        defer { if fd2 >= 0 { Darwin.close(fd2) } }
        _ = dupPayload.withCString { Darwin.send(fd2, $0, strlen($0), 0) }

        DispatchQueue.global().async {
            var buf = [UInt8](repeating: 0, count: 64)
            let n = Darwin.recv(fd2, &buf, buf.count, 0)
            if n == 0 {
                duplicateRejected.fulfill()
            }
        }
        wait(for: [duplicateRejected], timeout: 3.0)
        XCTAssertEqual(seenCount.value, 1, "Colliding duplicate request_id must be rejected without invoking onEvent")

        // Close original client after sending stray trailing bytes -> server drains and fires EOF cancel cleanly.
        Darwin.close(fd1)
        wait(for: [trailingEOF], timeout: 3.0)
    }

    func testAgentUnixSocketSlowLorisDoesNotBlockConcurrentClientAndCapsPendingApprovals() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("wp-slow-\(UUID().uuidString.prefix(8))", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let server = ZhiweiAgentUnixSocketServer(hooksDirectoryURL: tmpDir)
        defer { server.stop() }

        let fastArrived = expectation(description: "normal client arrives without waiting for slow-loris")
        let slowClosed = expectation(description: "slow-loris client closed after read deadline")
        let capArrived = expectation(description: "16 pending approvals accepted")
        capArrived.expectedFulfillmentCount = 16
        let overflowRejected = expectation(description: "17th pending approval immediately closed")
        let approvalEventCount = LockedBox<Int>(0)

        XCTAssertTrue(
            server.start(
                onEvent: { event in
                    if event.sessionID == "s-fast" {
                        fastArrived.fulfill()
                    } else if event.sessionID.hasPrefix("s-cap-") {
                        approvalEventCount.mutate { $0 += 1 }
                        capArrived.fulfill()
                    }
                },
                onApprovalCancelled: { _ in }
            )
        )

        // 1. Slow-loris client sends partial JSON without newline and stalls.
        let slowFD = Self.connectUnixSocket(path: server.socketPath)
        XCTAssertGreaterThanOrEqual(slowFD, 0)
        defer { if slowFD >= 0 { Darwin.close(slowFD) } }
        let partial = #"{"hook_event_name":"PreToolUse","session_id":"s-slow""#
        _ = partial.withCString { Darwin.send(slowFD, $0, strlen($0), 0) }

        // 2. Concurrent normal client must complete well before the 1.5s slow-loris read deadline.
        let fastStart = Date()
        let fastFD = Self.connectUnixSocket(path: server.socketPath)
        XCTAssertGreaterThanOrEqual(fastFD, 0)
        defer { if fastFD >= 0 { Darwin.close(fastFD) } }
        let fastPayload = #"{"hook_event_name":"PreToolUse","session_id":"s-fast","tool_name":"Read"}"# + "\n"
        _ = fastPayload.withCString { Darwin.send(fastFD, $0, strlen($0), 0) }
        wait(for: [fastArrived], timeout: 3.0)
        XCTAssertLessThan(Date().timeIntervalSince(fastStart), 1.4, "Slow-loris must not stall concurrent accept/read")

        // 3. Slow-loris client must be disconnected by server once total wall-clock deadline (1.5s) elapses.
        DispatchQueue.global().async {
            var buf = [UInt8](repeating: 0, count: 16)
            let n = Darwin.recv(slowFD, &buf, buf.count, 0)
            if n == 0 {
                slowClosed.fulfill()
            }
        }
        wait(for: [slowClosed], timeout: 3.5)

        // 4. Fill all 16 pending approval slots, then verify the 17th is immediately rejected.
        var capFDs: [Int32] = []
        defer { for fd in capFDs where fd >= 0 { Darwin.close(fd) } }
        for idx in 0..<16 {
            let fd = Self.connectUnixSocket(path: server.socketPath)
            XCTAssertGreaterThanOrEqual(fd, 0)
            capFDs.append(fd)
            let msg = #"{"hook_event_name":"PermissionRequest","session_id":"s-cap-\#(idx)","tool_name":"Bash","expect_decision":true,"request_id":"req-cap-\#(idx)"}"# + "\n"
            _ = msg.withCString { Darwin.send(fd, $0, strlen($0), 0) }
        }
        wait(for: [capArrived], timeout: 3.0)

        let overflowFD = Self.connectUnixSocket(path: server.socketPath)
        XCTAssertGreaterThanOrEqual(overflowFD, 0)
        defer { if overflowFD >= 0 { Darwin.close(overflowFD) } }
        let overflowMsg = #"{"hook_event_name":"PermissionRequest","session_id":"s-cap-overflow","tool_name":"Bash","expect_decision":true,"request_id":"req-cap-overflow"}"# + "\n"
        _ = overflowMsg.withCString { Darwin.send(overflowFD, $0, strlen($0), 0) }
        DispatchQueue.global().async {
            var buf = [UInt8](repeating: 0, count: 16)
            let n = Darwin.recv(overflowFD, &buf, buf.count, 0)
            if n == 0 {
                overflowRejected.fulfill()
            }
        }
        wait(for: [overflowRejected], timeout: 2.0)
        XCTAssertEqual(approvalEventCount.value, 16)
    }

    @MainActor
    func testSocketBackedAgentSessionSurvivesEmptyDiskSnapshotAndRefresh() async throws {
        // 1. Unit level: `ZhiweiAgentSessionEngine.syncSnapshotEntries([])` must preserve live socket-backed sessions.
        var engine = ZhiweiAgentSessionEngine()
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        _ = engine.ingest(
            event: ZhiweiAgentHookEvent(
                eventID: "evt-sock-1",
                sessionID: "sess-live-socket",
                agentName: "Claude",
                hookEventName: "PreToolUse",
                phase: .tool,
                toolName: "Edit",
                projectName: "WeavePivot",
                timestamp: t0
            ),
            frontmostBundleID: nil,
            suppressWhenFrontmost: false,
            now: t0
        )
        _ = engine.syncSnapshotEntries(
            [],
            frontmostBundleID: nil,
            suppressWhenFrontmost: false,
            now: t0.addingTimeInterval(2)
        )
        XCTAssertEqual(engine.currentEntries.map(\.id), ["sess-live-socket"], "Empty disk snapshot must not erase socket-backed sessions")

        // 2. Plugin level: `refreshLiveSnapshotsFromProviders()` (triggered by settings/timer) must not overwrite live socket sessions.
        let agentMock = MockZhiweiAgentHookProvider()
        let plugin = WeaveZhiweiPlugin(
            powerProvider: MockZhiweiPowerProvider(),
            audioProvider: MockZhiweiAudioProvider(),
            cameraProvider: MockZhiweiCameraProvider(),
            downloadProvider: MockZhiweiDownloadProvider(),
            peripheralBatteryProvider: MockZhiweiPeripheralBatteryProvider(),
            headsetProvider: MockZhiweiBluetoothHeadsetProvider(),
            networkProvider: MockZhiweiNetworkProvider(),
            displayProvider: MockZhiweiDisplayProvider(),
            inputProvider: MockZhiweiInputProvider(),
            externalVolumeProvider: MockZhiweiExternalVolumeProvider(),
            agentHookProvider: agentMock,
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
                kernelVersion: SemanticVersion(major: 0, minor: 2, patch: 0)
            )
        )

        agentMock.emitEvent(
            ZhiweiAgentHookEvent(
                eventID: "evt-live-2",
                sessionID: "sess-plugin-socket",
                agentName: "Claude",
                hookEventName: "PreToolUse",
                phase: .tool,
                toolName: "Bash",
                projectName: "WeavePivot"
            )
        )
        // Disk snapshot provider stays empty; trigger a settings-driven refresh that calls `refreshLiveSnapshotsFromProviders()`.
        await plugin.handleSettingChanged(key: WeaveZhiweiPlugin.SettingKey.downloadsEnabled, value: .bool(false))
        let snap = await plugin.renderIslandWidget(
            widgetID: WeaveZhiweiPlugin.widgetID,
            size: .canvas2x2,
            mode: .live,
            isCompartment: true,
            fieldValues: [:]
        )
        guard case .livePulseDeck(_, let model) = snap.nodes.first else {
            await plugin.deactivate()
            return XCTFail("Expected livePulseDeck node")
        }
        XCTAssertEqual(model.agentSessions.map(\.id), ["sess-plugin-socket"])
        await plugin.deactivate()
    }

    func testDownloadEntryEquatableIgnoresUpdatedAtTimestamp() {
        let t1 = Date(timeIntervalSince1970: 1_700_000_000)
        let t2 = t1.addingTimeInterval(42)
        let a = ZhiweiDownloadEntry(
            id: "archive.zip",
            fileName: "archive.zip",
            browserLabel: "Safari",
            bytesCompleted: 1024,
            bytesTotal: 4096,
            bytesPerSecond: 512,
            isCompleted: false,
            updatedAt: t1
        )
        let b = ZhiweiDownloadEntry(
            id: "archive.zip",
            fileName: "archive.zip",
            browserLabel: "Safari",
            bytesCompleted: 1024,
            bytesTotal: 4096,
            bytesPerSecond: 512,
            isCompleted: false,
            updatedAt: t2
        )
        XCTAssertEqual(a, b, "Download equality must ignore volatile updatedAt so stalled downloads do not churn SwiftUI")

        let c = ZhiweiDownloadEntry(
            id: "archive.zip",
            fileName: "archive.zip",
            browserLabel: "Safari",
            bytesCompleted: 2048,
            bytesTotal: 4096,
            bytesPerSecond: 512,
            isCompleted: false,
            updatedAt: t2
        )
        XCTAssertNotEqual(a, c)
    }

    func testLivePowerAndDisplayProvidersStopObservingOffMainThreadSafely() {
        let done = expectation(description: "off-main teardown completes cleanly")
        DispatchQueue.global(qos: .utility).async {
            let power = LiveIOKitPowerProvider()
            power.startObserving { _ in }
            power.stopObserving()

            let display = LiveDisplayConfigProvider()
            display.startObserving { _ in }
            display.stopObserving()

            DispatchQueue.main.async {
                done.fulfill()
            }
        }
        wait(for: [done], timeout: 3.0)
    }

    @MainActor
    func testInteractiveVolumeScrubActionAndRedesignedCompartmentFitsWidthBudget() async throws {
        let pulses = LockedBox<[IslandTransientPulse]>([])
        let audioMock = MockZhiweiAudioProvider(
            snapshot: ZhiweiAudioSnapshot(
                outputVolume: 0.25,
                isOutputMuted: true,
                defaultOutputDeviceID: "mac",
                defaultOutputDeviceName: "MacBook Pro"
            )
        )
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
            finderCopyProvider: MockZhiweiFinderCopyProvider(),
            brightnessProvider: MockZhiweiBrightnessProvider(),
            volumeKeyInterceptor: MockZhiweiHardwareVolumeKeyInterceptor(),
            hostActions: ZhiweiPluginHostActions(
                localize: { $0 },
                onTransientPulse: { pulse in pulses.mutate { $0.append(pulse) } }
            )
        )
        try await plugin.activate(
            context: PluginContext(
                pluginID: WeaveZhiweiPlugin.pluginID,
                grantedCapabilities: [],
                kernelVersion: SemanticVersion(major: 0, minor: 1, patch: 0)
            )
        )

        // Direct scrub unmutes and sets exact volume without popping a redundant dormant transient pulse
        let updatedSnap = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: WeaveZhiweiPlugin.pluginID,
                surfaceID: WeaveZhiweiPlugin.widgetID,
                actionID: WeaveZhiweiPlugin.ActionID.volumeSetPrefix + "0.640"
            ),
            widgetID: WeaveZhiweiPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        XCTAssertEqual(audioMock.currentSnapshot().outputVolume, 0.64, accuracy: 0.005)
        XCTAssertFalse(audioMock.currentSnapshot().isOutputMuted)
        XCTAssertTrue(pulses.value.isEmpty)

        // Verify redesigned dedicated compartment fits cleanly inside 540pt usable width (564 - 24 inset padding)
        let previewCompartment = await plugin.renderIslandWidget(
            widgetID: WeaveZhiweiPlugin.widgetID,
            size: .canvas2x2,
            mode: .preview,
            isCompartment: true,
            fieldValues: [:]
        )
        guard let node = previewCompartment.nodes.first,
              case .livePulseDeck(_, let previewModel) = node else {
            await plugin.deactivate()
            return XCTFail("Expected livePulseDeck node")
        }
        _ = NSApplication.shared
        let compartmentView = JadeObsidianLivePulseDeckView(
            pluginID: WeaveZhiweiPlugin.pluginID,
            surfaceID: WeaveZhiweiPlugin.widgetID,
            model: previewModel,
            resolveText: { key in
                switch key {
                case "zhiwei.timer.mode.pomodoro": "番茄"
                case "zhiwei.timer.mode.timer": "倒计时"
                case "zhiwei.timer.mode.stopwatch": "秒表"
                case "zhiwei.timer.pause": "暂停"
                case "zhiwei.timer.start": "开始"
                case "zhiwei.timer.presetMinutes": "%lldm"
                case "zhiwei.wing.mic": "麦"
                default: "知微"
                }
            },
            onAction: { _ in }
        )
        let hosting = NSHostingView(rootView: compartmentView)
        hosting.sizingOptions = [.minSize]
        hosting.frame = CGRect(x: 0, y: 0, width: 540, height: 248)
        hosting.layoutSubtreeIfNeeded()
        XCTAssertLessThanOrEqual(hosting.fittingSize.width, 541, "Compartment minWidth must fit 540pt interior budget")
        XCTAssertNotNil(updatedSnap)
        await plugin.deactivate()
    }

    func testHookInstallerHardensBackupPermissionsRejectsSymlinksEscapesTOMLAndUninstallsMultilineCodex() throws {
        let fm = FileManager.default
        let tempHome = fm.temporaryDirectory.appendingPathComponent("wp-hook-p2-\(UUID().uuidString)", isDirectory: true)
        let hooksDir = tempHome.appendingPathComponent("hooks", isDirectory: true)
        let claudeDir = tempHome.appendingPathComponent(".claude", isDirectory: true)
        let codexDir = tempHome.appendingPathComponent(".codex", isDirectory: true)
        try fm.createDirectory(at: hooksDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: claudeDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: codexDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempHome) }

        let settingsURL = claudeDir.appendingPathComponent("settings.json")
        let codexConfigURL = codexDir.appendingPathComponent("config.toml")
        let installer = ZhiweiAgentHookInstaller(
            hooksDirectoryURL: hooksDir,
            claudeSettingsURL: settingsURL,
            codexConfigURL: codexConfigURL
        )

        // 1. One-time backup is created exclusively with 0600 permissions.
        try Data("{\"env\":{\"SECRET\":\"keep\"}}\n".utf8).write(to: settingsURL)
        try installer.installClaudeCode()
        let backupURL = claudeDir.appendingPathComponent("settings.json.weavepivot.bak")
        let backupAttrs = try fm.attributesOfItem(atPath: backupURL.path)
        let perms = (backupAttrs[.posixPermissions] as? NSNumber)?.uint16Value ?? 0
        XCTAssertEqual(perms & 0o777, 0o600, "Dotfile backup must be created with 0600 permissions")

        // 2. TOML string escaping handles standard escapes plus all ASCII control characters.
        let escaped = ZhiweiAgentHookInstaller.escapeTOMLString("a\\b\"c\nd\re\tf\u{00}\u{1B}\u{7F}")
        XCTAssertEqual(escaped, #"a\\b\"c\nd\re\tf\u0000\u001B\u007F"#)

        // 3. Codex CLI install + uninstall succeeds with `[table]` multiline strings,
        //    and uninstall also succeeds if a top-level multiline string is later added.
        let initialCodex = """
        model = "o3"

        [profiles.review]
        instructions = \"\"\"
        line one
        line two
        \"\"\"
        """
        try Data(initialCodex.utf8).write(to: codexConfigURL)
        try installer.installCodexCLI()
        let afterInstall = try String(contentsOf: codexConfigURL, encoding: .utf8)
        XCTAssertTrue(afterInstall.contains("notify = ["))
        XCTAssertTrue(afterInstall.contains("line two"))

        // Inject a top-level multiline string after install — uninstall must still cleanly strip the managed notify line.
        let withTopLevelMultiline = """
        banner = \"\"\"
        top-level multiline
        \"\"\"
        """ + "\n" + afterInstall
        try Data(withTopLevelMultiline.utf8).write(to: codexConfigURL)
        try installer.uninstallCodexCLI()
        let afterUninstall = try String(contentsOf: codexConfigURL, encoding: .utf8)
        XCTAssertFalse(afterUninstall.contains("notify = ["))
        XCTAssertTrue(afterUninstall.contains("top-level multiline"))
        XCTAssertTrue(afterUninstall.contains("line two"))

        // 4. Symlinked settings.json and config.toml are rejected with POSIXError(.ELOOP) without touching targets.
        let sentinel = tempHome.appendingPathComponent("sentinel-target.txt")
        let sentinelBytes = Data("UNTOUCHED_SENTINEL".utf8)
        try sentinelBytes.write(to: sentinel)

        try fm.removeItem(at: settingsURL)
        try fm.createSymbolicLink(at: settingsURL, withDestinationURL: sentinel)
        XCTAssertThrowsError(try installer.installClaudeCode()) { error in
            XCTAssertEqual((error as? POSIXError)?.code, .ELOOP)
        }
        XCTAssertThrowsError(try installer.uninstallClaudeCode()) { error in
            XCTAssertEqual((error as? POSIXError)?.code, .ELOOP)
        }

        try fm.removeItem(at: codexConfigURL)
        try fm.createSymbolicLink(at: codexConfigURL, withDestinationURL: sentinel)
        XCTAssertThrowsError(try installer.installCodexCLI()) { error in
            XCTAssertEqual((error as? POSIXError)?.code, .ELOOP)
        }
        XCTAssertThrowsError(try installer.uninstallCodexCLI()) { error in
            XCTAssertEqual((error as? POSIXError)?.code, .ELOOP)
        }
        XCTAssertEqual(try Data(contentsOf: sentinel), sentinelBytes)
    }

    func testLiveInputAndCapsLockProviderStopObservingOffMainThreadSafely() {
        let done = expectation(description: "off-main input provider stopObserving completes cleanly")
        DispatchQueue.global(qos: .utility).async {
            let provider = LiveInputAndCapsLockProvider()
            provider.stopObserving()
            DispatchQueue.main.async {
                done.fulfill()
            }
        }
        wait(for: [done], timeout: 3.0)
    }

    @MainActor
    func testLivePulseDeckBlocksAgentApproveAndFocusUnderMistShieldAndAllowsDeny() async throws {
        let mistEnabled = LockedBox<Bool>(true)
        let focusedBundleIDs = LockedBox<[String]>([])
        let agentMock = MockZhiweiAgentHookProvider()
        let plugin = WeaveZhiweiPlugin(
            powerProvider: MockZhiweiPowerProvider(),
            audioProvider: MockZhiweiAudioProvider(),
            cameraProvider: MockZhiweiCameraProvider(),
            downloadProvider: MockZhiweiDownloadProvider(),
            peripheralBatteryProvider: MockZhiweiPeripheralBatteryProvider(),
            headsetProvider: MockZhiweiBluetoothHeadsetProvider(),
            networkProvider: MockZhiweiNetworkProvider(),
            displayProvider: MockZhiweiDisplayProvider(),
            inputProvider: MockZhiweiInputProvider(),
            externalVolumeProvider: MockZhiweiExternalVolumeProvider(),
            agentHookProvider: agentMock,
            screenShareProvider: MockZhiweiScreenShareProvider(),
            finderCopyProvider: MockZhiweiFinderCopyProvider(),
            brightnessProvider: MockZhiweiBrightnessProvider(),
            volumeKeyInterceptor: MockZhiweiHardwareVolumeKeyInterceptor(),
            hostActions: ZhiweiPluginHostActions(
                isMistEnabled: { mistEnabled.value },
                localize: { $0 },
                activateApplication: { bundleID, _ in
                    if let bundleID {
                        focusedBundleIDs.mutate { $0.append(bundleID) }
                    }
                    return true
                }
            )
        )
        try await plugin.activate(
            context: PluginContext(
                pluginID: WeaveZhiweiPlugin.pluginID,
                grantedCapabilities: [],
                kernelVersion: SemanticVersion(major: 0, minor: 2, patch: 0)
            )
        )

        agentMock.emitEvent(
            ZhiweiAgentHookEvent(
                eventID: "evt-mist-approve-1",
                sessionID: "sess-mist-1",
                agentName: "Claude",
                hookEventName: "PermissionRequest",
                phase: .waitingApproval,
                riskLevel: .command,
                toolName: "Bash",
                detailPreview: "rm -rf /tmp/demo",
                projectName: "SecretRepo",
                terminalBundleID: "com.apple.Terminal",
                terminalName: "Terminal",
                approvalRequestID: "req-mist-1"
            )
        )

        // Under Mist Shield, approve and focus widget actions must be blocked (fail-closed).
        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: WeaveZhiweiPlugin.pluginID,
                surfaceID: WeaveZhiweiPlugin.widgetID,
                actionID: WeaveZhiweiPlugin.ActionID.agentApprovePrefix + "req-mist-1"
            ),
            widgetID: WeaveZhiweiPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: WeaveZhiweiPlugin.pluginID,
                surfaceID: WeaveZhiweiPlugin.widgetID,
                actionID: WeaveZhiweiPlugin.ActionID.agentFocusPrefix + "sess-mist-1"
            ),
            widgetID: WeaveZhiweiPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        XCTAssertTrue(agentMock.recordedDecisions.isEmpty, "Blind approval must be blocked while Mist Shield is active")
        XCTAssertTrue(focusedBundleIDs.value.isEmpty, "Terminal focus jump must be blocked while Mist Shield is active")

        // Deny remains permitted under Mist Shield so the user can reject safely.
        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: WeaveZhiweiPlugin.pluginID,
                surfaceID: WeaveZhiweiPlugin.widgetID,
                actionID: WeaveZhiweiPlugin.ActionID.agentDenyPrefix + "req-mist-1"
            ),
            widgetID: WeaveZhiweiPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        XCTAssertEqual(agentMock.recordedDecisions.count, 1)
        XCTAssertEqual(agentMock.recordedDecisions.first?.requestID, "req-mist-1")
        XCTAssertEqual(agentMock.recordedDecisions.first?.decision, .deny)

        await plugin.deactivate()
    }

    func testCodexTOMLParserIgnoresTripleQuotesInsideCommentsAndOppositeStrings() throws {
        let fm = FileManager.default
        let tempHome = fm.temporaryDirectory.appendingPathComponent("wp-hook-toml-p2-\(UUID().uuidString)", isDirectory: true)
        let hooksDir = tempHome.appendingPathComponent("hooks", isDirectory: true)
        let claudeDir = tempHome.appendingPathComponent(".claude", isDirectory: true)
        let codexDir = tempHome.appendingPathComponent(".codex", isDirectory: true)
        try fm.createDirectory(at: hooksDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: claudeDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: codexDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempHome) }

        let codexConfigURL = codexDir.appendingPathComponent("config.toml")
        let initialTOML = """
        model = "o3" # inline comment containing \"\"\" triple quotes
        note = "single-line string with ''' triple apostrophes"
        literal = 'single-line literal with \"\"\" triple quotes'
        """ + "\n"
        try Data(initialTOML.utf8).write(to: codexConfigURL)

        let installer = ZhiweiAgentHookInstaller(
            hooksDirectoryURL: hooksDir,
            claudeSettingsURL: claudeDir.appendingPathComponent("settings.json"),
            codexConfigURL: codexConfigURL
        )

        try installer.installCodexCLI()
        XCTAssertTrue(installer.currentStatus().codexCLIInstalled)
        try installer.uninstallCodexCLI()
        XCTAssertFalse(installer.currentStatus().codexCLIInstalled)
        let restored = try String(contentsOf: codexConfigURL, encoding: .utf8)
        XCTAssertTrue(restored.contains("model = \"o3\""))
        XCTAssertTrue(restored.contains("note = \"single-line string with ''' triple apostrophes\""))
        XCTAssertTrue(restored.contains("literal = 'single-line literal with \"\"\" triple quotes'"))
    }

    func testAgentBridgeServerReadJSONLineRejectsOversizedAndWriteAllRecoversFromEAGAIN() throws {
        // 1. `readJSONLine` rejects payloads exceeding `maxBytes` without a newline rather than truncating.
        var pair1: [Int32] = [-1, -1]
        XCTAssertEqual(Darwin.socketpair(AF_UNIX, SOCK_STREAM, 0, &pair1), 0)
        defer {
            Darwin.close(pair1[0])
            Darwin.close(pair1[1])
        }
        let f1 = fcntl(pair1[0], F_GETFL, 0)
        XCTAssertEqual(fcntl(pair1[0], F_SETFL, f1 | O_NONBLOCK), 0)
        let oversized = Data(repeating: UInt8(ascii: "a"), count: 65) + Data([0x0A])
        oversized.withUnsafeBytes { raw in
            _ = Darwin.send(pair1[1], raw.baseAddress!, raw.count, 0)
        }
        XCTAssertNil(
            ZhiweiAgentUnixSocketServer.readJSONLine(from: pair1[0], maxBytes: 64, totalTimeoutSeconds: 0.5),
            "Lines exceeding maxBytes must be rejected rather than returned truncated"
        )

        // Exact `maxBytes` followed by newline succeeds cleanly.
        var pair2: [Int32] = [-1, -1]
        XCTAssertEqual(Darwin.socketpair(AF_UNIX, SOCK_STREAM, 0, &pair2), 0)
        defer {
            Darwin.close(pair2[0])
            Darwin.close(pair2[1])
        }
        let f2 = fcntl(pair2[0], F_GETFL, 0)
        XCTAssertEqual(fcntl(pair2[0], F_SETFL, f2 | O_NONBLOCK), 0)
        let exactBody = Data(repeating: UInt8(ascii: "b"), count: 64)
        let exactLine = exactBody + Data([0x0A])
        exactLine.withUnsafeBytes { raw in
            _ = Darwin.send(pair2[1], raw.baseAddress!, raw.count, 0)
        }
        XCTAssertEqual(
            ZhiweiAgentUnixSocketServer.readJSONLine(from: pair2[0], maxBytes: 64, totalTimeoutSeconds: 0.5),
            exactBody
        )

        // 2. `writeAll` polls `POLLOUT` on non-blocking sockets when the send buffer hits `EAGAIN`.
        var pair3: [Int32] = [-1, -1]
        XCTAssertEqual(Darwin.socketpair(AF_UNIX, SOCK_STREAM, 0, &pair3), 0)
        defer {
            Darwin.close(pair3[0])
            Darwin.close(pair3[1])
        }
        var smallBuf: Int32 = 4096
        _ = setsockopt(pair3[0], SOL_SOCKET, SO_SNDBUF, &smallBuf, socklen_t(MemoryLayout<Int32>.size))
        _ = setsockopt(pair3[1], SOL_SOCKET, SO_RCVBUF, &smallBuf, socklen_t(MemoryLayout<Int32>.size))
        let f3 = fcntl(pair3[0], F_GETFL, 0)
        XCTAssertEqual(fcntl(pair3[0], F_SETFL, f3 | O_NONBLOCK), 0)

        let largePayload = Data(repeating: UInt8(ascii: "x"), count: 128 * 1024)
        let readerDone = expectation(description: "reader drains full payload written across EAGAIN")
        let readCount = LockedBox<Int>(0)
        let readFD = pair3[1]
        DispatchQueue.global(qos: .userInitiated).async {
            var buf = [UInt8](repeating: 0, count: 4096)
            var total = 0
            while total < largePayload.count {
                let n = Darwin.recv(readFD, &buf, buf.count, 0)
                if n <= 0 { break }
                total += n
            }
            readCount.mutate { $0 = total }
            readerDone.fulfill()
        }

        XCTAssertTrue(
            ZhiweiAgentUnixSocketServer.writeAll(largePayload, to: pair3[0], totalTimeoutSeconds: 3.0),
            "writeAll must recover from EAGAIN via poll(POLLOUT)"
        )
        wait(for: [readerDone], timeout: 3.0)
        XCTAssertEqual(readCount.value, largePayload.count)
    }

    @MainActor
    func testZhiweiRefreshLiveSnapshotsDispatchesAgentReactionPulses() async throws {
        final class PullOnlyAgentHookProvider: @unchecked Sendable, ZhiweiAgentHookProviding {
            private let lock = NSLock()
            private let backing = MockZhiweiAgentHookProvider()
            private var storedEntries: [ZhiweiAgentHookEntry] = []

            var hooksDirectoryPath: String { backing.hooksDirectoryPath }
            var isSocketListening: Bool { backing.isSocketListening }

            func setEntriesWithoutCallback(_ next: [ZhiweiAgentHookEntry]) {
                lock.withLock { storedEntries = next }
            }

            func currentEntries() -> [ZhiweiAgentHookEntry] {
                lock.withLock { storedEntries }
            }

            func startObserving(onChange: @escaping @Sendable ([ZhiweiAgentHookEntry]) -> Void) {
                backing.startObserving(onChange: onChange)
            }

            func startObserving(
                acceptsApprovals: Bool,
                onSnapshotChange: @escaping @Sendable ([ZhiweiAgentHookEntry]) -> Void,
                onEvent: @escaping @Sendable (ZhiweiAgentHookEvent) -> Void,
                onApprovalCancelled: @escaping @Sendable (String) -> Void,
                onFrontmostAppActivated: @escaping @Sendable (String?) -> Void
            ) {
                backing.startObserving(
                    acceptsApprovals: acceptsApprovals,
                    onSnapshotChange: onSnapshotChange,
                    onEvent: onEvent,
                    onApprovalCancelled: onApprovalCancelled,
                    onFrontmostAppActivated: onFrontmostAppActivated
                )
            }

            func stopObserving() { backing.stopObserving() }
            func clearAllEntries() -> [ZhiweiAgentHookEntry] {
                lock.withLock { storedEntries = [] }
                return []
            }
            func respondToApproval(requestID: String, decision: ZhiweiAgentApprovalDecision) -> Bool {
                backing.respondToApproval(requestID: requestID, decision: decision)
            }
            func hookInstallStatus() -> ZhiweiAgentHookInstallStatus { backing.hookInstallStatus() }
            func installHook(target: ZhiweiAgentHookTarget, includeInlineApproval: Bool) throws -> ZhiweiAgentHookInstallStatus {
                try backing.installHook(target: target, includeInlineApproval: includeInlineApproval)
            }
            func uninstallHook(target: ZhiweiAgentHookTarget) throws -> ZhiweiAgentHookInstallStatus {
                try backing.uninstallHook(target: target)
            }
        }

        let pulses = LockedBox<[IslandTransientPulse]>([])
        let waitingEntry = ZhiweiAgentHookEntry(
            id: "sess-refresh-pulse",
            agentName: "Claude",
            projectName: "WeavePivot",
            phase: .waitingApproval,
            riskLevel: .command,
            toolName: "Bash",
            summary: "swift test",
            pendingApprovalRequestID: "req-refresh-1",
            updatedAt: Date()
        )
        let agentMock = PullOnlyAgentHookProvider()
        let plugin = WeaveZhiweiPlugin(
            powerProvider: MockZhiweiPowerProvider(),
            audioProvider: MockZhiweiAudioProvider(),
            cameraProvider: MockZhiweiCameraProvider(),
            downloadProvider: MockZhiweiDownloadProvider(),
            peripheralBatteryProvider: MockZhiweiPeripheralBatteryProvider(),
            headsetProvider: MockZhiweiBluetoothHeadsetProvider(),
            networkProvider: MockZhiweiNetworkProvider(),
            displayProvider: MockZhiweiDisplayProvider(),
            inputProvider: MockZhiweiInputProvider(),
            externalVolumeProvider: MockZhiweiExternalVolumeProvider(),
            agentHookProvider: agentMock,
            screenShareProvider: MockZhiweiScreenShareProvider(),
            finderCopyProvider: MockZhiweiFinderCopyProvider(),
            brightnessProvider: MockZhiweiBrightnessProvider(),
            volumeKeyInterceptor: MockZhiweiHardwareVolumeKeyInterceptor(),
            hostActions: ZhiweiPluginHostActions(
                localize: { $0 },
                onTransientPulse: { pulse in pulses.mutate { $0.append(pulse) } }
            )
        )
        try await plugin.activate(
            context: PluginContext(
                pluginID: WeaveZhiweiPlugin.pluginID,
                grantedCapabilities: [],
                kernelVersion: SemanticVersion(major: 0, minor: 2, patch: 0)
            )
        )

        // Mutate provider state without emitting a push callback, then trigger manual refresh.
        agentMock.setEntriesWithoutCallback([waitingEntry])
        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: WeaveZhiweiPlugin.pluginID,
                surfaceID: WeaveZhiweiPlugin.widgetID,
                actionID: WeaveZhiweiPlugin.ActionID.refresh
            ),
            widgetID: WeaveZhiweiPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )

        XCTAssertTrue(
            pulses.value.contains(where: { $0.agentCard?.sessionID == "sess-refresh-pulse" }),
            "refreshLiveSnapshotsFromProviders must dispatch agent reaction pulses rather than discarding them"
        )

        // Toggling agentHooksEnabled OFF must prevent refresh from resurrecting disk entries or emitting pulses.
        await plugin.handleSettingChanged(key: WeaveZhiweiPlugin.SettingKey.agentHooksEnabled, value: .bool(false))
        let countAfterDisable = pulses.value.count
        agentMock.setEntriesWithoutCallback([
            ZhiweiAgentHookEntry(
                id: "sess-after-disable",
                agentName: "Claude",
                projectName: "WeavePivot",
                phase: .waitingApproval,
                riskLevel: .command,
                toolName: "Bash",
                summary: "echo should-not-appear",
                pendingApprovalRequestID: "req-disabled-1",
                updatedAt: Date()
            )
        ])
        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: WeaveZhiweiPlugin.pluginID,
                surfaceID: WeaveZhiweiPlugin.widgetID,
                actionID: WeaveZhiweiPlugin.ActionID.refresh
            ),
            widgetID: WeaveZhiweiPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        XCTAssertEqual(pulses.value.count, countAfterDisable, "Disabled agentHooksEnabled must not emit pulses on refresh")
        let disabledSnap = await plugin.renderIslandWidget(
            widgetID: WeaveZhiweiPlugin.widgetID,
            size: .canvas2x2,
            mode: .live,
            isCompartment: true,
            fieldValues: [:]
        )
        if case .livePulseDeck(_, let disabledModel) = disabledSnap.nodes.first {
            XCTAssertTrue(disabledModel.agentSessions.isEmpty, "Disabled agentHooksEnabled must not resurrect disk agents on refresh")
        }

        // Re-enable hooks, then deactivate: post-deactivate refresh must be a strict no-op with zero pulses.
        await plugin.handleSettingChanged(key: WeaveZhiweiPlugin.SettingKey.agentHooksEnabled, value: .bool(true))
        await plugin.deactivate()
        let countAfterDeactivate = pulses.value.count
        agentMock.setEntriesWithoutCallback([
            ZhiweiAgentHookEntry(
                id: "sess-after-deactivate",
                agentName: "Claude",
                projectName: "WeavePivot",
                phase: .waitingApproval,
                riskLevel: .command,
                toolName: "Bash",
                summary: "echo post-deactivate",
                pendingApprovalRequestID: "req-post-deact-1",
                updatedAt: Date()
            )
        ])
        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: WeaveZhiweiPlugin.pluginID,
                surfaceID: WeaveZhiweiPlugin.widgetID,
                actionID: WeaveZhiweiPlugin.ActionID.refresh
            ),
            widgetID: WeaveZhiweiPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        XCTAssertEqual(pulses.value.count, countAfterDeactivate, "Deactivated Zhiwei plugin must not emit agent pulses on refresh")
    }

    private static func connectUnixSocket(path: String) -> Int32 {
        let fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return -1 }
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        withUnsafeMutableBytes(of: &addr.sun_path) { buf in
            buf.initializeMemory(as: UInt8.self, repeating: 0)
            for (i, b) in bytes.enumerated() where i < buf.count - 1 {
                buf[i] = b
            }
        }
        let pathOffset = MemoryLayout<sockaddr_un>.offset(of: \.sun_path) ?? 2
        let addrLen = socklen_t(pathOffset + bytes.count + 1)
        addr.sun_len = UInt8(min(Int(UInt8.max), Int(addrLen)))
        let rc = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                Darwin.connect(fd, sockPtr, addrLen)
            }
        }
        if rc != 0 {
            Darwin.close(fd)
            return -1
        }
        return fd
    }
}
