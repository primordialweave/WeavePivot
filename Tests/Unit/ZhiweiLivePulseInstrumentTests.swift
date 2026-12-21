import AppKit
import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import XCTest
@testable import WeaveDesignSystem
@testable import WeaveKernelCore
@testable import WeavePluginKit
@testable import WeaveZhiweiPlugin

final class ZhiweiLivePulseInstrumentTests: XCTestCase {

    private final class MockBrightnessProvider: ZhiweiBrightnessProviding, @unchecked Sendable {
        private let lock = NSLock()
        let canControlDisplay: Bool
        let canControlKeyboardBacklight: Bool
        private var snapshot: ZhiweiBrightnessSnapshot
        private var onChange: (@Sendable (ZhiweiBrightnessSnapshot) -> Void)?

        init(
            canControlDisplay: Bool = true,
            canControlKeyboardBacklight: Bool = true,
            displayBrightness: Double? = 0.85,
            keyboardBacklight: Double? = 0.64
        ) {
            self.canControlDisplay = canControlDisplay
            self.canControlKeyboardBacklight = canControlKeyboardBacklight
            self.snapshot = ZhiweiBrightnessSnapshot(
                displayBrightness: canControlDisplay ? displayBrightness : nil,
                canControlDisplay: canControlDisplay,
                keyboardBacklight: canControlKeyboardBacklight ? keyboardBacklight : nil,
                canControlKeyboardBacklight: canControlKeyboardBacklight
            )
        }

        func currentSnapshot() -> ZhiweiBrightnessSnapshot {
            lock.withLock { snapshot }
        }

        func startObserving(onChange: @escaping @Sendable (ZhiweiBrightnessSnapshot) -> Void) {
            lock.withLock { self.onChange = onChange }
        }

        func stopObserving() {
            lock.withLock { self.onChange = nil }
        }

        @discardableResult
        func setDisplayBrightness(_ value: Double) -> ZhiweiBrightnessSnapshot {
            let clamped = min(1.0, max(0.0, value))
            let (next, cb): (ZhiweiBrightnessSnapshot, (@Sendable (ZhiweiBrightnessSnapshot) -> Void)?) = lock.withLock {
                guard canControlDisplay else { return (snapshot, nil) }
                let updated = ZhiweiBrightnessSnapshot(
                    displayBrightness: clamped,
                    canControlDisplay: canControlDisplay,
                    keyboardBacklight: snapshot.keyboardBacklight,
                    canControlKeyboardBacklight: canControlKeyboardBacklight
                )
                snapshot = updated
                return (updated, onChange)
            }
            cb?(next)
            return next
        }

        @discardableResult
        func setKeyboardBacklight(_ value: Double) -> ZhiweiBrightnessSnapshot {
            let clamped = min(1.0, max(0.0, value))
            let (next, cb): (ZhiweiBrightnessSnapshot, (@Sendable (ZhiweiBrightnessSnapshot) -> Void)?) = lock.withLock {
                guard canControlKeyboardBacklight else { return (snapshot, nil) }
                let updated = ZhiweiBrightnessSnapshot(
                    displayBrightness: snapshot.displayBrightness,
                    canControlDisplay: canControlDisplay,
                    keyboardBacklight: clamped,
                    canControlKeyboardBacklight: canControlKeyboardBacklight
                )
                snapshot = updated
                return (updated, onChange)
            }
            cb?(next)
            return next
        }

        @discardableResult
        func toggleKeyboardBacklight() -> ZhiweiBrightnessSnapshot {
            let current = lock.withLock { snapshot.keyboardBacklight ?? 0 }
            return setKeyboardBacklight(current > 0.05 ? 0 : 0.65)
        }
    }

    @MainActor
    func testZhiweiSupportsFourSizesBrightnessActionControlCenterMistAndCompartmentDrawer() async throws {
        let brightness = MockBrightnessProvider(canControlDisplay: true, displayBrightness: 0.85)
        let audio = MockZhiweiAudioProvider(
            snapshot: ZhiweiAudioSnapshot(
                outputVolume: 0.72,
                isOutputMuted: false,
                defaultOutputDeviceID: "speakers",
                defaultOutputDeviceName: "MacBook Pro Speakers",
                outputDevices: [
                    JadeLivePulseAudioDevice(id: "speakers", name: "MacBook Pro Speakers", isDefault: true)
                ],
                isMicrophoneInUse: false,
                isMicrophoneMuted: true
            )
        )
        let power = MockZhiweiPowerProvider(
            snapshot: ZhiweiPowerSnapshot(
                hasBattery: true,
                percentage: 74,
                isCharging: false,
                isPluggedIn: false,
                isLowPowerMode: false,
                timeRemainingMinutes: 210
            )
        )

        let plugin = WeaveZhiweiPlugin(
            powerProvider: power,
            audioProvider: audio,
            cameraProvider: MockZhiweiCameraProvider(),
            downloadProvider: MockZhiweiDownloadProvider(),
            headsetProvider: MockZhiweiBluetoothHeadsetProvider(),
            brightnessProvider: brightness
        )

        let widget = try XCTUnwrap(plugin.islandWidgets.first)
        XCTAssertEqual(
            widget.supportedSizes,
            [.small1x1, .wide2x1, .tall1x2, .canvas2x2],
            "Zhiwei must support all four Island Bento footprints including 1×2 Vertical Brass Console"
        )

        let ctx = PluginContext(
            pluginID: WeaveZhiweiPlugin.pluginID,
            grantedCapabilities: [],
            kernelVersion: SemanticVersion(major: 1, minor: 0, patch: 0)
        )
        try await plugin.activate(context: ctx)
        defer { Task { await plugin.deactivate() } }

        // 1. 1×2 snapshot carries displayBrightness, canControlDisplayBrightness, and brightnessSetActionPrefix
        let tallSnap = await plugin.renderIslandWidget(
            widgetID: WeaveZhiweiPlugin.widgetID,
            size: .tall1x2,
            isCompartment: false,
            fieldValues: [:]
        )
        guard case .livePulseDeck(_, let tallModel) = tallSnap.nodes.first else {
            return XCTFail("Expected .livePulseDeck for 1×2 Vertical Brass Console")
        }
        XCTAssertEqual(tallModel.layout, .tall1x2)
        XCTAssertEqual(tallModel.displayBrightness ?? -1, 0.85, accuracy: 0.001)
        XCTAssertEqual(tallModel.canControlDisplayBrightness, true)
        XCTAssertEqual(tallModel.brightnessSetActionPrefix, WeaveZhiweiPlugin.ActionID.brightnessSetPrefix)

        // 2. Dispatching zhiwei.brightness.set:0.62 updates brightnessProvider and projects updated brightness
        let updatedSnap = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: WeaveZhiweiPlugin.pluginID,
                surfaceID: WeaveZhiweiPlugin.widgetID,
                actionID: "\(WeaveZhiweiPlugin.ActionID.brightnessSetPrefix)0.62"
            ),
            widgetID: WeaveZhiweiPlugin.widgetID,
            size: .wide2x1,
            isCompartment: true
        )
        XCTAssertEqual(brightness.currentSnapshot().displayBrightness ?? -1, 0.62, accuracy: 0.001)
        if case .livePulseDeck(_, let updatedModel) = updatedSnap?.nodes.first {
            XCTAssertEqual(updatedModel.displayBrightness ?? -1, 0.62, accuracy: 0.001)
        } else {
            XCTFail("Expected .livePulseDeck after brightness set action")
        }

        // 3. Non-controllable display brightness fallback propagates cleanly
        let externalDisplayPlugin = WeaveZhiweiPlugin(
            powerProvider: power,
            audioProvider: audio,
            cameraProvider: MockZhiweiCameraProvider(),
            downloadProvider: MockZhiweiDownloadProvider(),
            headsetProvider: MockZhiweiBluetoothHeadsetProvider(),
            brightnessProvider: MockBrightnessProvider(canControlDisplay: false, displayBrightness: nil)
        )
        try await externalDisplayPlugin.activate(context: ctx)
        defer { Task { await externalDisplayPlugin.deactivate() } }
        let lockedSnap = await externalDisplayPlugin.renderIslandWidget(
            widgetID: WeaveZhiweiPlugin.widgetID,
            size: .wide2x1,
            isCompartment: false,
            fieldValues: [:]
        )
        if case .livePulseDeck(_, let lockedModel) = lockedSnap.nodes.first {
            XCTAssertEqual(lockedModel.canControlDisplayBrightness, false)
        } else {
            XCTFail("Expected .livePulseDeck for non-controllable display fallback")
        }

        // 4. Control Center 2×2, 4×2 & Mist Shutter redaction (zero private leakage)
        let cc2x2 = await plugin.controlCenterState(
            for: ControlCenterBuiltInID.zhiweiLivePulse,
            size: .card2x2,
            mistEnabled: false
        )
        XCTAssertFalse(cc2x2.isMistRedacted)
        if case .livePulseDeck(_, let m2x2) = cc2x2.cardSnapshot?.nodes.first {
            XCTAssertEqual(m2x2.controlCenterTileSize, .card2x2)
        } else {
            XCTFail("Expected .livePulseDeck for Control Center 2×2")
        }

        let cc4x2 = await plugin.controlCenterState(
            for: ControlCenterBuiltInID.zhiweiLivePulse,
            size: .wide4x2,
            mistEnabled: false
        )
        if case .livePulseDeck(_, let m4x2) = cc4x2.cardSnapshot?.nodes.first {
            XCTAssertEqual(m4x2.controlCenterTileSize, .wide4x2)
        } else {
            XCTFail("Expected .livePulseDeck for Control Center 4×2")
        }

        let ccMist = await plugin.controlCenterState(
            for: ControlCenterBuiltInID.zhiweiLivePulse,
            size: .card2x2,
            mistEnabled: true
        )
        XCTAssertTrue(ccMist.isMistRedacted)
        if case .livePulseDeck(_, let mistModel) = ccMist.cardSnapshot?.nodes.first {
            XCTAssertEqual(mistModel.status, .mistRedacted)
            XCTAssertTrue(mistModel.downloads.isEmpty)
            XCTAssertTrue(mistModel.agentSessions.isEmpty)
            XCTAssertTrue(mistModel.externalVolumes.isEmpty)
        } else {
            XCTFail("Expected .mistRedacted .livePulseDeck for Mist Shutter")
        }

        // 5. Compartment State 01 / State 02 equal height, ≤ 540 pt interior width budget, and expandable Chronometer Drawer
        let compModel = Self.makePrototypeCompartmentModel(includeApproval: true)
        let s1Host = NSHostingController(
            rootView: JadeObsidianLivePulseDeckView(
                pluginID: WeaveZhiweiPlugin.pluginID,
                surfaceID: WeaveZhiweiPlugin.widgetID,
                model: compModel,
                initialApprovalGate: false,
                initialChronoDrawerOpen: false,
                resolveText: Self.resolveSampleText,
                onAction: { _ in }
            )
            .environment(\.jadeSurfacePalette, .obsidianGold)
        )
        let s2Host = NSHostingController(
            rootView: JadeObsidianLivePulseDeckView(
                pluginID: WeaveZhiweiPlugin.pluginID,
                surfaceID: WeaveZhiweiPlugin.widgetID,
                model: compModel,
                initialApprovalGate: true,
                initialChronoDrawerOpen: false,
                resolveText: Self.resolveSampleText,
                onAction: { _ in }
            )
            .environment(\.jadeSurfacePalette, .obsidianGold)
        )
        let drawerHost = NSHostingController(
            rootView: JadeObsidianLivePulseDeckView(
                pluginID: WeaveZhiweiPlugin.pluginID,
                surfaceID: WeaveZhiweiPlugin.widgetID,
                model: compModel,
                initialApprovalGate: false,
                initialChronoDrawerOpen: true,
                resolveText: Self.resolveSampleText,
                onAction: { _ in }
            )
            .environment(\.jadeSurfacePalette, .obsidianGold)
        )
        let s1Size = s1Host.sizeThatFits(in: CGSize(width: 584, height: 500))
        let s2Size = s2Host.sizeThatFits(in: CGSize(width: 584, height: 500))
        let drawerSize = drawerHost.sizeThatFits(in: CGSize(width: 584, height: 500))
        XCTAssertLessThanOrEqual(s1Size.width, 584.5)
        XCTAssertEqual(s1Size.height, s2Size.height, accuracy: 1.5, "State 01 and State 02 must morph in place with zero vertical jump")
        XCTAssertGreaterThan(drawerSize.height, s1Size.height + 30, "Opening Chronometer Drawer must expand smoothly")
    }

    @MainActor
    func testZhiweiHorologicalInstrumentsVisualProofSheets() throws {
        let proofDir = ProcessInfo.processInfo.environment["WEAVE_ZHIWEI_PROOF_DIR"]
            ?? ProcessInfo.processInfo.environment["TEST_RUNNER_WEAVE_ZHIWEI_PROOF_DIR"]

        let bentoModel1x1 = Self.makePrototypeBentoModel(layout: .compact1x1, includeApproval: false, micMuted: false)
        let bentoModel2x1 = Self.makePrototypeBentoModel(layout: .wide2x1, includeApproval: true, micMuted: true)
        let bentoModel1x2 = Self.makePrototypeBentoModel(layout: .tall1x2, includeApproval: true, micMuted: true)
        let bentoModel2x2 = Self.makePrototypeBentoModel(layout: .canvas2x2, includeApproval: true, micMuted: true)

        // Sheet 1: 4-Size Island Bento Matrix (Obsidian Gold)
        let bentoBoard = ZStack {
            Color(red: 0.04, green: 0.045, blue: 0.055)
            VStack(alignment: .leading, spacing: 20) {
                Text("ZHIWEI // 知微 · 4-SIZE ISLAND BENTO MATRIX (2× RETINA)")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .tracking(1.6)
                    .foregroundStyle(Color(red: 0.89, green: 0.76, blue: 0.48))

                HStack(alignment: .top, spacing: 20) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("1×1 POCKET CHRONOGRAPH")
                            .font(.system(size: 9, weight: .medium, design: .rounded))
                            .tracking(1.0)
                            .foregroundStyle(Color.white.opacity(0.60))
                        JadeObsidianLivePulseDeckView(
                            pluginID: WeaveZhiweiPlugin.pluginID,
                            surfaceID: WeaveZhiweiPlugin.widgetID,
                            model: bentoModel1x1,
                            resolveText: Self.resolveSampleText,
                            onAction: { _ in }
                        )
                        .environment(\.jadeSurfacePalette, .obsidianGold)
                        .frame(width: 136, height: 136)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("2×1 DUAL-GAUGE TELEMETRY BAR")
                            .font(.system(size: 9, weight: .medium, design: .rounded))
                            .tracking(1.0)
                            .foregroundStyle(Color.white.opacity(0.60))
                        JadeObsidianLivePulseDeckView(
                            pluginID: WeaveZhiweiPlugin.pluginID,
                            surfaceID: WeaveZhiweiPlugin.widgetID,
                            model: bentoModel2x1,
                            resolveText: Self.resolveSampleText,
                            onAction: { _ in }
                        )
                        .environment(\.jadeSurfacePalette, .obsidianGold)
                        .frame(width: 284, height: 136)
                    }
                }

                HStack(alignment: .top, spacing: 20) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("1×2 VERTICAL BRASS CONSOLE")
                            .font(.system(size: 9, weight: .medium, design: .rounded))
                            .tracking(1.0)
                            .foregroundStyle(Color.white.opacity(0.60))
                        JadeObsidianLivePulseDeckView(
                            pluginID: WeaveZhiweiPlugin.pluginID,
                            surfaceID: WeaveZhiweiPlugin.widgetID,
                            model: bentoModel1x2,
                            resolveText: Self.resolveSampleText,
                            onAction: { _ in }
                        )
                        .environment(\.jadeSurfacePalette, .obsidianGold)
                        .frame(width: 136, height: 284)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("2×2 MASTER TELEMETRY CONSOLE")
                            .font(.system(size: 9, weight: .medium, design: .rounded))
                            .tracking(1.0)
                            .foregroundStyle(Color.white.opacity(0.60))
                        JadeObsidianLivePulseDeckView(
                            pluginID: WeaveZhiweiPlugin.pluginID,
                            surfaceID: WeaveZhiweiPlugin.widgetID,
                            model: bentoModel2x2,
                            resolveText: Self.resolveSampleText,
                            onAction: { _ in }
                        )
                        .environment(\.jadeSurfacePalette, .obsidianGold)
                        .frame(width: 284, height: 284)
                    }
                }
            }
            .padding(24)
        }
        let bentoImage = renderRetinaImage(bentoBoard, size: CGSize(width: 488, height: 530))
        XCTAssertGreaterThan(bentoImage.width, 0)

        // Sheet 2: Independent Compartment (State 01 Quiet Cockpit · State 02 Deployed Approval Gate · Drawer Open)
        let compQuiet = Self.makePrototypeCompartmentModel(includeApproval: false)
        let compAlert = Self.makePrototypeCompartmentModel(includeApproval: true)
        let compartmentBoard = ZStack {
            Color(red: 0.04, green: 0.045, blue: 0.055)
            VStack(alignment: .leading, spacing: 18) {
                Text("STATE 01 // QUIET TELEMETRY COCKPIT — HOROLOGICAL INSTRUMENT")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .tracking(1.3)
                    .foregroundStyle(Color(red: 0.89, green: 0.76, blue: 0.48))

                JadeObsidianLivePulseDeckView(
                    pluginID: WeaveZhiweiPlugin.pluginID,
                    surfaceID: WeaveZhiweiPlugin.widgetID,
                    model: compQuiet,
                    initialApprovalGate: false,
                    initialChronoDrawerOpen: false,
                    resolveText: Self.resolveSampleText,
                    onAction: { _ in }
                )
                .environment(\.jadeSurfacePalette, .obsidianGold)
                .frame(width: 584)

                Text("STATE 02 // LIVE PULSE ALERT — DEPLOYED APPROVAL GATE")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .tracking(1.3)
                    .foregroundStyle(Color(red: 0.96, green: 0.72, blue: 0.34))

                JadeObsidianLivePulseDeckView(
                    pluginID: WeaveZhiweiPlugin.pluginID,
                    surfaceID: WeaveZhiweiPlugin.widgetID,
                    model: compAlert,
                    initialApprovalGate: true,
                    initialChronoDrawerOpen: false,
                    resolveText: Self.resolveSampleText,
                    onAction: { _ in }
                )
                .environment(\.jadeSurfacePalette, .obsidianGold)
                .frame(width: 584)

                Text("STATE 01 + CHRONOMETER DRAWER EXPANDED")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .tracking(1.3)
                    .foregroundStyle(Color.white.opacity(0.65))

                JadeObsidianLivePulseDeckView(
                    pluginID: WeaveZhiweiPlugin.pluginID,
                    surfaceID: WeaveZhiweiPlugin.widgetID,
                    model: compQuiet,
                    initialApprovalGate: false,
                    initialChronoDrawerOpen: true,
                    resolveText: Self.resolveSampleText,
                    onAction: { _ in }
                )
                .environment(\.jadeSurfacePalette, .obsidianGold)
                .frame(width: 584)
            }
            .padding(24)
        }
        let compartmentImage = renderRetinaImage(compartmentBoard, size: CGSize(width: 632, height: 676))
        XCTAssertGreaterThan(compartmentImage.width, 0)

        // Sheet 3: Menu Bar Control Center (Light Song Celadon & Dark Obsidian Celadon)
        let ccBoard = HStack(spacing: 20) {
            Self.makeControlCenterColumn(scheme: .light)
            Self.makeControlCenterColumn(scheme: .dark)
        }
        .padding(20)
        .background(Color(red: 0.52, green: 0.58, blue: 0.59))
        let ccImage = renderRetinaImage(ccBoard, size: CGSize(width: 820, height: 640))
        XCTAssertGreaterThan(ccImage.width, 0)

        if let proofDir, !proofDir.isEmpty {
            let dirURL = URL(fileURLWithPath: proofDir, isDirectory: true)
            try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
            try writePNG(bentoImage, to: dirURL.appendingPathComponent("zhiwei-bento-matrix.png"))
            try writePNG(compartmentImage, to: dirURL.appendingPathComponent("zhiwei-compartment-states.png"))
            try writePNG(ccImage, to: dirURL.appendingPathComponent("zhiwei-control-center.png"))
        }
    }

    // MARK: - Control Center Proof Column

    @MainActor
    private static func makeControlCenterColumn(scheme: ColorScheme) -> some View {
        let isDark = scheme == .dark
        let cardModel2x2 = makePrototypeBentoModel(layout: .compact1x1, controlCenterTileSize: .card2x2)
        let cardModel4x2 = makePrototypeBentoModel(layout: .wide2x1, controlCenterTileSize: .wide4x2)
        let mistModel = JadeLivePulseDeckModel(
            layout: .compact1x1,
            status: .mistRedacted,
            title: "zhiwei.widget.title",
            controlCenterTileSize: .card2x2
        )

        return VStack(alignment: .leading, spacing: 10) {
            Text(isDark ? "DARK CELADON // 玄墨青玉" : "LIGHT CELADON // 宋瓷青玉")
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .tracking(1.2)
                .foregroundStyle(isDark ? Color(red: 0.89, green: 0.76, blue: 0.48) : Color(red: 0.16, green: 0.25, blue: 0.23))

            // Top row: 3 bespoke horological 2×1 toggle instruments (MIC MUTE / FOCUS QUIET / POMODORO)
            HStack(spacing: 8) {
                ZhiweiControlCenterToggleTile(
                    kind: .micMute,
                    title: "MIC MUTE",
                    subtitle: "Muted",
                    size: .pill2x1,
                    isActive: true,
                    action: {}
                )
                .frame(width: 112, height: 64)

                ZhiweiControlCenterToggleTile(
                    kind: .focusQuiet,
                    title: "FOCUS QUIET",
                    subtitle: "On",
                    size: .pill2x1,
                    isActive: true,
                    action: {}
                )
                .frame(width: 112, height: 64)

                ZhiweiControlCenterToggleTile(
                    kind: .pomodoro,
                    title: "POMODORO",
                    subtitle: "24:18",
                    size: .pill2x1,
                    isActive: true,
                    action: {}
                )
                .frame(width: 112, height: 64)
            }

            // 3 Full-Width 4×1 Song Celadon Knurled Counterweight Sliders
            JadeControlSliderTile(
                title: "VOLUME",
                value: 0.76,
                displayValue: "76%",
                minIcon: .volume,
                maxIcon: .volume,
                onChanged: { _ in }
            )
            .frame(width: 352, height: 58)

            JadeControlSliderTile(
                title: "DISPLAY BRIGHTNESS",
                value: 0.64,
                displayValue: "64%",
                minIcon: .brightness,
                maxIcon: .brightness,
                onChanged: { _ in }
            )
            .frame(width: 352, height: 58)

            JadeControlSliderTile(
                title: "KEYBOARD BACKLIGHT",
                value: 0.64,
                displayValue: "64%",
                minIcon: .keyboardBacklight,
                maxIcon: .keyboardBacklight,
                onChanged: { _ in }
            )
            .frame(width: 352, height: 58)

            // 2×2 Celadon Chronograph & Pulse Card + 2×2 Mist Privacy Shutter
            HStack(spacing: 12) {
                JadeObsidianLivePulseDeckView(
                    pluginID: WeaveZhiweiPlugin.pluginID,
                    surfaceID: WeaveZhiweiPlugin.widgetID,
                    model: cardModel2x2,
                    compactControlCenterCard: true,
                    resolveText: resolveSampleText,
                    onAction: { _ in }
                )
                .frame(width: 170, height: 136)

                JadeObsidianLivePulseDeckView(
                    pluginID: WeaveZhiweiPlugin.pluginID,
                    surfaceID: WeaveZhiweiPlugin.widgetID,
                    model: mistModel,
                    compactControlCenterCard: true,
                    resolveText: resolveSampleText,
                    onAction: { _ in }
                )
                .frame(width: 170, height: 136)
            }

            // 4×2 Wide Celadon Telemetry Bar
            JadeObsidianLivePulseDeckView(
                pluginID: WeaveZhiweiPlugin.pluginID,
                surfaceID: WeaveZhiweiPlugin.widgetID,
                model: cardModel4x2,
                compactControlCenterCard: true,
                resolveText: resolveSampleText,
                onAction: { _ in }
            )
            .frame(width: 352, height: 112)
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(isDark ? Color(red: 0.08, green: 0.11, blue: 0.11) : Color(red: 0.85, green: 0.90, blue: 0.90))
        )
        .environment(\.jadeSurfacePalette, .celadon)
        .environment(\.colorScheme, scheme)
    }

    // MARK: - Prototype Fixture Builders

    private static func makePrototypeBentoModel(
        layout: JadeLivePulseDeckLayout,
        controlCenterTileSize: ControlCenterTileSize? = nil,
        includeApproval: Bool = true,
        micMuted: Bool = true
    ) -> JadeLivePulseDeckModel {
        let approvalSessions: [JadeLivePulseAgentSession] = includeApproval
            ? [
                JadeLivePulseAgentSession(
                    id: "agent-1",
                    agentName: "Claude Code",
                    projectName: "WeavePivot",
                    phase: .waitingApproval,
                    riskLevel: .edit,
                    toolName: "run_command",
                    summary: "swift test",
                    durationLabel: "00:12",
                    pendingApprovalRequestID: "req-42"
                )
            ]
            : []
        return JadeLivePulseDeckModel(
            layout: layout,
            status: .active,
            title: "zhiwei.widget.title",
            power: JadeLivePulsePowerState(hasBattery: true, percentage: 74, isCharging: false, isPluggedIn: false),
            audio: JadeLivePulseAudioState(
                outputVolume: 0.62,
                isOutputMuted: false,
                outputDeviceName: "MacBook Pro Speakers",
                isMicrophoneInUse: false,
                isMicrophoneMuted: micMuted,
                isCameraInUse: false
            ),
            timer: JadeLivePulseTimerState(
                mode: .pomodoro,
                isRunning: true,
                displayText: "24:18",
                progress: 0.72,
                completedCycles: 1
            ),
            agentSessions: approvalSessions,
            focusQuietEnabled: true,
            isFocusQuietActive: true,
            displayBrightness: 0.58,
            canControlDisplayBrightness: true,
            controlCenterTileSize: controlCenterTileSize
        )
    }

    private static func makePrototypeCompartmentModel(includeApproval: Bool) -> JadeLivePulseDeckModel {
        let sessions: [JadeLivePulseAgentSession] = includeApproval
            ? [
                JadeLivePulseAgentSession(
                    id: "agent-1",
                    agentName: "Claude Code",
                    projectName: "WeavePivot",
                    phase: .waitingApproval,
                    riskLevel: .command,
                    toolName: "run_command",
                    summary: "Build release archive",
                    durationLabel: "00:08",
                    pendingApprovalRequestID: "req-99"
                )
            ]
            : []
        return JadeLivePulseDeckModel(
            layout: .compartment,
            status: .active,
            title: "zhiwei.widget.title",
            power: JadeLivePulsePowerState(hasBattery: true, percentage: 76, isCharging: false, isPluggedIn: false),
            audio: JadeLivePulseAudioState(
                outputVolume: 0.72,
                isOutputMuted: false,
                outputDeviceName: "MacBook Pro Speakers",
                isMicrophoneInUse: false,
                isMicrophoneMuted: true,
                isCameraInUse: false
            ),
            timer: JadeLivePulseTimerState(
                mode: .pomodoro,
                isRunning: true,
                displayText: "24:18",
                progress: 0.72,
                completedCycles: 1
            ),
            agentSessions: sessions,
            focusQuietEnabled: true,
            isFocusQuietActive: true,
            displayBrightness: includeApproval ? 0.83 : 0.85,
            canControlDisplayBrightness: true
        )
    }

    private static func resolveSampleText(_ key: String) -> String {
        switch key {
        case "zhiwei.widget.title": return "ZHIWEI"
        case "zhiwei.label.volume": return "VOLUME"
        case "zhiwei.label.display": return "DISPLAY"
        case "zhiwei.label.volumeShort": return "VOL"
        case "zhiwei.label.brightnessShort": return "BRT"
        case "zhiwei.label.micShort": return "MIC"
        case "zhiwei.label.quietShort": return "QUIET"
        case "zhiwei.label.compartmentTitle": return "ZHIWEI COMPARTMENT"
        case "zhiwei.agent.approvalGateTitle": return "AGENT ACTION · CONFIRM"
        case "zhiwei.agent.approvalShort": return "AGENT · APPROVAL"
        case "zhiwei.agent.liveState": return "LIVE AGENT STATE"
        case "zhiwei.telemetry.strip": return "TELEMETRY & STATUS STRIP"
        case "zhiwei.agent.approve": return "ALLOW"
        case "zhiwei.agent.deny": return "DENY"
        case "zhiwei.timer.mode.pomodoro": return "Pomodoro"
        case "zhiwei.timer.mode.timer": return "Timer"
        case "zhiwei.timer.mode.stopwatch": return "Stopwatch"
        case "zhiwei.timer.presetMinutes": return "%lldm"
        case "zhiwei.timer.start": return "Start"
        case "zhiwei.timer.pause": return "Pause"
        case "zhiwei.timer.reset": return "Reset"
        case "zhiwei.action.muteMic": return "Mute Mic"
        case "zhiwei.action.unmuteMic": return "Unmute Mic"
        case "zhiwei.action.focusQuietOn": return "Enable Focus Quiet"
        case "zhiwei.action.focusQuietOff": return "Disable Focus Quiet"
        case "zhiwei.wing.mistOnShort": return "Mist Shield"
        default: return key
        }
    }

    @MainActor
    private func renderRetinaImage<V: View>(_ view: V, size: CGSize) -> CGImage {
        let scale: CGFloat = 2.0
        let hosting = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
        hosting.frame = CGRect(origin: .zero, size: size)
        hosting.wantsLayer = true
        hosting.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        hosting.layoutSubtreeIfNeeded()

        let pixelW = Int(size.width * scale)
        let pixelH = Int(size.height * scale)
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixelW,
            pixelsHigh: pixelH,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            fatalError("Unable to allocate Retina bitmap rep")
        }
        rep.size = size
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        guard let cg = rep.cgImage else {
            fatalError("Unable to extract CGImage from bitmap rep")
        }
        return cg
    }

    private func writePNG(_ image: CGImage, to url: URL) throws {
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else {
            throw CocoaError(.fileWriteUnknown)
        }
    }
}
