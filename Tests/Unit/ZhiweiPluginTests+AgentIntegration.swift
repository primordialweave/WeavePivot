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

        let sockPath = "/tmp/wp-br-\(UUID().uuidString.prefix(8)).sock"
        defer { _ = unlink(sockPath) }

        let installer = ZhiweiAgentHookInstaller(hooksDirectoryURL: tmpDir)
        let scriptURL = try installer.ensureBridgeScriptInstalled()

        let server = ZhiweiAgentUnixSocketServer(hooksDirectoryURL: tmpDir, socketPathOverride: sockPath)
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
        defer { Task { await plugin.deactivate() } }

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
