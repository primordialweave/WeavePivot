import Foundation

// MARK: - Live Activities & System Pulse Deck (`知微`, ADR-034)

/// Spatial footprint layout for the native Obsidian Gold Live Pulse deck (`知微`, ADR-034).
public enum JadeLivePulseDeckLayout: String, Codable, Sendable, Equatable {
    case compact1x1
    case wide2x1
    case tall1x2
    case canvas2x2
    case compartment
}

/// Availability and privacy status for `JadeLivePulseDeckModel`.
public enum JadeLivePulseDeckStatus: String, Codable, Sendable, Equatable {
    case active
    case mistRedacted
}

/// Focus timing mode managed by `知微` (`ADR-034`).
public enum JadeLivePulseTimerMode: String, Codable, Sendable, Equatable, CaseIterable {
    case pomodoro
    case timer
    case stopwatch
}

/// Public IOKit power / charging / Low Power Mode snapshot (`ADR-034`).
public struct JadeLivePulsePowerState: Codable, Sendable, Equatable {
    public let hasBattery: Bool
    public let percentage: Int?
    public let isCharging: Bool
    public let isPluggedIn: Bool
    public let isLowPowerMode: Bool
    public let isLowBattery: Bool
    public let timeRemainingLabel: String?

    public init(
        hasBattery: Bool = true,
        percentage: Int? = nil,
        isCharging: Bool = false,
        isPluggedIn: Bool = false,
        isLowPowerMode: Bool = false,
        isLowBattery: Bool = false,
        timeRemainingLabel: String? = nil
    ) {
        self.hasBattery = hasBattery
        self.percentage = percentage.map { min(100, max(0, $0)) }
        self.isCharging = isCharging
        self.isPluggedIn = isPluggedIn
        self.isLowPowerMode = isLowPowerMode
        self.isLowBattery = isLowBattery
        self.timeRemainingLabel = timeRemainingLabel
    }
}

/// Public CoreAudio transport category for an output device (`ADR-034` Phase 2).
public enum JadeLivePulseAudioTransport: String, Codable, Sendable, Equatable {
    case builtIn
    case bluetooth
    case airPlay
    case usb
    case hdmi
    case other

    public var isWirelessHeadsetOrAudio: Bool {
        self == .bluetooth || self == .airPlay
    }
}

/// One selectable CoreAudio output device entry (`ADR-034`).
public struct JadeLivePulseAudioDevice: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let name: String
    public let isDefault: Bool
    public let transport: JadeLivePulseAudioTransport

    public init(
        id: String,
        name: String,
        isDefault: Bool,
        transport: JadeLivePulseAudioTransport = .other
    ) {
        self.id = id
        self.name = name
        self.isDefault = isDefault
        self.transport = transport
    }
}

/// Connected Bluetooth audio or wireless HID peripheral with model, per-bud/case battery, charging & ANC telemetry (`ADR-034`, `ADR-036`).
public struct JadeLivePulseBluetoothDevice: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let name: String
    public let modelName: String?
    public let silhouette: JadeHeadsetSilhouetteKind
    public let address: String?
    public let isAudioDevice: Bool
    public let isActiveOutput: Bool
    public let batteryPercent: Int?
    public let leftPercent: Int?
    public let rightPercent: Int?
    public let casePercent: Int?
    public let isSingleCharging: Bool
    public let isLeftCharging: Bool
    public let isRightCharging: Bool
    public let isCaseCharging: Bool
    public let supportsANC: Bool
    public let listeningMode: JadeHeadsetListeningMode?

    public init(
        id: String,
        name: String,
        modelName: String? = nil,
        silhouette: JadeHeadsetSilhouetteKind = .genericEarbuds,
        address: String? = nil,
        isAudioDevice: Bool = false,
        isActiveOutput: Bool = false,
        batteryPercent: Int? = nil,
        leftPercent: Int? = nil,
        rightPercent: Int? = nil,
        casePercent: Int? = nil,
        isSingleCharging: Bool = false,
        isLeftCharging: Bool = false,
        isRightCharging: Bool = false,
        isCaseCharging: Bool = false,
        supportsANC: Bool = false,
        listeningMode: JadeHeadsetListeningMode? = nil
    ) {
        self.id = id
        self.name = name
        self.modelName = modelName
        self.silhouette = silhouette
        self.address = address
        self.isAudioDevice = isAudioDevice
        self.isActiveOutput = isActiveOutput
        self.batteryPercent = batteryPercent.map { min(100, max(0, $0)) }
        self.leftPercent = leftPercent.map { min(100, max(0, $0)) }
        self.rightPercent = rightPercent.map { min(100, max(0, $0)) }
        self.casePercent = casePercent.map { min(100, max(0, $0)) }
        self.isSingleCharging = isSingleCharging
        self.isLeftCharging = isLeftCharging
        self.isRightCharging = isRightCharging
        self.isCaseCharging = isCaseCharging
        self.supportsANC = supportsANC
        self.listeningMode = listeningMode
    }

    public var primaryBatteryPercent: Int? {
        if let batteryPercent { return batteryPercent }
        let buds = [leftPercent, rightPercent].compactMap { $0 }
        return buds.min() ?? casePercent
    }

    public var batterySummaryLabel: String? {
        let lBolt = isLeftCharging ? "⚡" : ""
        let rBolt = isRightCharging ? "⚡" : ""
        let cBolt = isCaseCharging ? "⚡" : ""
        let sBolt = isSingleCharging ? "⚡" : ""
        if let left = leftPercent, let right = rightPercent {
            if let box = casePercent {
                return "L\(left)\(lBolt)·R\(right)\(rBolt)·C\(box)\(cBolt)"
            }
            return "L\(left)\(lBolt)·R\(right)\(rBolt)"
        }
        if let left = leftPercent { return "L\(left)%\(lBolt)" }
        if let right = rightPercent { return "R\(right)%\(rBolt)" }
        if let single = batteryPercent { return "\(single)%\(sBolt)" }
        if let box = casePercent { return "C\(box)%\(cBolt)" }
        return nil
    }
}

/// Public `NWPathMonitor` network medium classification (`ADR-034` Phase 2).
public enum JadeLivePulseNetworkKind: String, Codable, Sendable, Equatable {
    case wifi
    case wired
    case hotspot
    case offline
    case other
}

/// Public local network path & VPN tunnel snapshot (`ADR-034` Phase 2; zero outbound traffic).
public struct JadeLivePulseNetworkState: Codable, Sendable, Equatable {
    public let kind: JadeLivePulseNetworkKind
    public let isOnline: Bool
    public let isVPNActive: Bool
    public let isExpensive: Bool
    public let interfaceName: String?

    public init(
        kind: JadeLivePulseNetworkKind = .wifi,
        isOnline: Bool = true,
        isVPNActive: Bool = false,
        isExpensive: Bool = false,
        interfaceName: String? = nil
    ) {
        self.kind = kind
        self.isOnline = isOnline
        self.isVPNActive = isVPNActive
        self.isExpensive = isExpensive
        self.interfaceName = interfaceName
    }
}

/// Public CoreGraphics display topology snapshot (`ADR-034` Phase 2).
public struct JadeLivePulseDisplayState: Codable, Sendable, Equatable {
    public let totalCount: Int
    public let externalCount: Int
    public let primaryExternalSummary: String?

    public init(
        totalCount: Int = 1,
        externalCount: Int = 0,
        primaryExternalSummary: String? = nil
    ) {
        self.totalCount = max(0, totalCount)
        self.externalCount = max(0, externalCount)
        self.primaryExternalSummary = primaryExternalSummary
    }
}

/// One mounted external / removable volume observed via public `DiskArbitration` (`ADR-034` Phase 2).
public struct JadeLivePulseExternalVolume: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let name: String
    public let canEject: Bool

    public init(id: String, name: String, canEject: Bool = true) {
        self.id = id
        self.name = name
        self.canEject = canEject
    }
}

/// Lifecycle phase of a local AI Coding Agent hook session (Claude Code / Codex / custom, `ADR-034` Phase 2).
public enum JadeLivePulseAgentPhase: String, Codable, Sendable, Equatable {
    case thinking
    case tool
    case waitingApproval
    case done
    case error
    case idle

    public var isActiveWork: Bool {
        self == .thinking || self == .tool || self == .waitingApproval
    }
}

/// Sanitized snapshot of one local AI Coding Agent session reported via local hook / AF_UNIX bridge (`ADR-034`, `ADR-038`).
public struct JadeLivePulseAgentSession: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let agentName: String
    public let projectName: String?
    public let phase: JadeLivePulseAgentPhase
    public let riskLevel: JadeAgentToolRiskLevel
    public let toolName: String?
    public let summary: String?
    public let durationLabel: String?
    public let terminalName: String?
    public let pendingApprovalRequestID: String?
    public let canJumpToTerminal: Bool
    public let progress: Double?

    public init(
        id: String,
        agentName: String,
        projectName: String? = nil,
        phase: JadeLivePulseAgentPhase,
        riskLevel: JadeAgentToolRiskLevel = .unknown,
        toolName: String? = nil,
        summary: String? = nil,
        durationLabel: String? = nil,
        terminalName: String? = nil,
        pendingApprovalRequestID: String? = nil,
        canJumpToTerminal: Bool = false,
        progress: Double? = nil
    ) {
        self.id = id
        self.agentName = agentName
        self.projectName = projectName
        self.phase = phase
        self.riskLevel = riskLevel
        self.toolName = toolName
        self.summary = summary
        self.durationLabel = durationLabel
        self.terminalName = terminalName
        self.pendingApprovalRequestID = pendingApprovalRequestID
        self.canJumpToTerminal = canJumpToTerminal
        self.progress = progress.map { min(1.0, max(0.0, $0)) }
    }

    enum CodingKeys: String, CodingKey {
        case id, agentName, projectName, phase, riskLevel, toolName, summary, durationLabel, terminalName, pendingApprovalRequestID, canJumpToTerminal, progress
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try c.decode(String.self, forKey: .id),
            agentName: try c.decode(String.self, forKey: .agentName),
            projectName: try c.decodeIfPresent(String.self, forKey: .projectName),
            phase: try c.decode(JadeLivePulseAgentPhase.self, forKey: .phase),
            riskLevel: try c.decodeIfPresent(JadeAgentToolRiskLevel.self, forKey: .riskLevel) ?? .unknown,
            toolName: try c.decodeIfPresent(String.self, forKey: .toolName),
            summary: try c.decodeIfPresent(String.self, forKey: .summary),
            durationLabel: try c.decodeIfPresent(String.self, forKey: .durationLabel),
            terminalName: try c.decodeIfPresent(String.self, forKey: .terminalName),
            pendingApprovalRequestID: try c.decodeIfPresent(String.self, forKey: .pendingApprovalRequestID),
            canJumpToTerminal: try c.decodeIfPresent(Bool.self, forKey: .canJumpToTerminal) ?? false,
            progress: try c.decodeIfPresent(Double.self, forKey: .progress)
        )
    }
}

/// Public CoreAudio & CoreMediaIO live state (`ADR-034`, pure observation mode).
public struct JadeLivePulseAudioState: Codable, Sendable, Equatable {
    public let outputVolume: Double
    public let isOutputMuted: Bool
    public let outputDeviceName: String
    public let outputDevices: [JadeLivePulseAudioDevice]
    public let isMicrophoneInUse: Bool
    public let isMicrophoneMuted: Bool
    public let isCameraInUse: Bool

    public init(
        outputVolume: Double = 0.5,
        isOutputMuted: Bool = false,
        outputDeviceName: String = "",
        outputDevices: [JadeLivePulseAudioDevice] = [],
        isMicrophoneInUse: Bool = false,
        isMicrophoneMuted: Bool = false,
        isCameraInUse: Bool = false
    ) {
        self.outputVolume = min(1.0, max(0.0, outputVolume))
        self.isOutputMuted = isOutputMuted
        self.outputDeviceName = outputDeviceName
        self.outputDevices = outputDevices
        self.isMicrophoneInUse = isMicrophoneInUse
        self.isMicrophoneMuted = isMicrophoneMuted
        self.isCameraInUse = isCameraInUse
    }
}

/// One active or recently completed browser download item (`ADR-034`).
public struct JadeLivePulseDownloadItem: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let fileName: String
    public let browserLabel: String?
    public let progress: Double?
    public let bytesLabel: String
    public let speedLabel: String?
    public let isCompleted: Bool
    public let canOpen: Bool
    public let canCollectToDesk: Bool

    public init(
        id: String,
        fileName: String,
        browserLabel: String? = nil,
        progress: Double? = nil,
        bytesLabel: String,
        speedLabel: String? = nil,
        isCompleted: Bool = false,
        canOpen: Bool = false,
        canCollectToDesk: Bool = false
    ) {
        self.id = id
        self.fileName = fileName
        self.browserLabel = browserLabel
        self.progress = progress.map { min(1.0, max(0.0, $0)) }
        self.bytesLabel = bytesLabel
        self.speedLabel = speedLabel
        self.isCompleted = isCompleted
        self.canOpen = canOpen
        self.canCollectToDesk = canCollectToDesk
    }
}

/// Live timer / stopwatch / Pomodoro state projected into `JadeLivePulseDeckModel`.
public struct JadeLivePulseTimerState: Codable, Sendable, Equatable {
    public let mode: JadeLivePulseTimerMode
    public let isRunning: Bool
    public let isFinished: Bool
    public let displayText: String
    public let progress: Double
    public let presetMinutes: Int
    public let isBreakPhase: Bool
    public let completedCycles: Int

    public init(
        mode: JadeLivePulseTimerMode = .pomodoro,
        isRunning: Bool = false,
        isFinished: Bool = false,
        displayText: String = "25:00",
        progress: Double = 0,
        presetMinutes: Int = 25,
        isBreakPhase: Bool = false,
        completedCycles: Int = 0
    ) {
        self.mode = mode
        self.isRunning = isRunning
        self.isFinished = isFinished
        self.displayText = displayText
        self.progress = min(1.0, max(0.0, progress))
        self.presetMinutes = max(1, presetMinutes)
        self.isBreakPhase = isBreakPhase
        self.completedCycles = max(0, completedCycles)
    }
}

/// Complete declarative payload for the native Obsidian Gold `知微` Live Activities deck (`ADR-034`).
/// Pure Foundation (`BKD-01`), powering `1×1`, `2×1`, `1×2`, `2×2` Bento tiles and the dedicated compartment.
public struct JadeLivePulseDeckModel: Codable, Sendable, Equatable {
    public let layout: JadeLivePulseDeckLayout
    public let status: JadeLivePulseDeckStatus
    public let title: String
    public let isPreviewMode: Bool
    public let power: JadeLivePulsePowerState
    public let audio: JadeLivePulseAudioState
    public let timer: JadeLivePulseTimerState
    public let downloads: [JadeLivePulseDownloadItem]
    public let bluetoothDevices: [JadeLivePulseBluetoothDevice]
    public let network: JadeLivePulseNetworkState
    public let display: JadeLivePulseDisplayState
    public let inputSourceLabel: String?
    public let isCapsLockOn: Bool
    public let externalVolumes: [JadeLivePulseExternalVolume]
    public let agentSessions: [JadeLivePulseAgentSession]
    public let isScreenSharingActive: Bool
    public let powerEnabled: Bool
    public let mediaHardwareEnabled: Bool
    public let volumeEnabled: Bool
    public let downloadsEnabled: Bool
    public let timerEnabled: Bool
    public let bluetoothEnabled: Bool
    public let networkEnabled: Bool
    public let displayEnabled: Bool
    public let inputSourceEnabled: Bool
    public let externalVolumesEnabled: Bool
    public let agentHooksEnabled: Bool
    public let autoMistOnScreenShareEnabled: Bool
    public let focusQuietEnabled: Bool
    public let isFocusQuietActive: Bool
    public let timerToggleActionID: String
    public let timerResetActionID: String
    public let timerModeActionPrefix: String
    public let timerPresetActionPrefix: String
    public let micToggleMuteActionID: String
    public let volumeStepDownActionID: String
    public let volumeStepUpActionID: String
    public let volumeToggleMuteActionID: String
    public let volumeSetActionPrefix: String
    public let selectAudioOutputActionPrefix: String
    public let downloadOpenActionPrefix: String
    public let downloadRevealActionPrefix: String
    public let downloadCollectActionPrefix: String
    public let downloadClearActionID: String
    public let volumeOpenActionPrefix: String
    public let volumeEjectActionPrefix: String
    public let copyAgentHookActionID: String
    public let agentClearActionID: String
    public let agentApproveActionPrefix: String
    public let agentDenyActionPrefix: String
    public let agentFocusActionPrefix: String
    public let agentSocketActive: Bool
    public let focusQuietToggleActionID: String
    public let refreshActionID: String
    public let displayBrightness: Double?
    public let canControlDisplayBrightness: Bool?
    public let brightnessSetActionPrefix: String?
    public let controlCenterTileSize: ControlCenterTileSize?

    public init(
        layout: JadeLivePulseDeckLayout,
        status: JadeLivePulseDeckStatus = .active,
        title: String = "zhiwei.widget.title",
        isPreviewMode: Bool = false,
        power: JadeLivePulsePowerState = JadeLivePulsePowerState(),
        audio: JadeLivePulseAudioState = JadeLivePulseAudioState(),
        timer: JadeLivePulseTimerState = JadeLivePulseTimerState(),
        downloads: [JadeLivePulseDownloadItem] = [],
        bluetoothDevices: [JadeLivePulseBluetoothDevice] = [],
        network: JadeLivePulseNetworkState = JadeLivePulseNetworkState(),
        display: JadeLivePulseDisplayState = JadeLivePulseDisplayState(),
        inputSourceLabel: String? = nil,
        isCapsLockOn: Bool = false,
        externalVolumes: [JadeLivePulseExternalVolume] = [],
        agentSessions: [JadeLivePulseAgentSession] = [],
        isScreenSharingActive: Bool = false,
        powerEnabled: Bool = true,
        mediaHardwareEnabled: Bool = true,
        volumeEnabled: Bool = true,
        downloadsEnabled: Bool = true,
        timerEnabled: Bool = true,
        bluetoothEnabled: Bool = true,
        networkEnabled: Bool = true,
        displayEnabled: Bool = true,
        inputSourceEnabled: Bool = true,
        externalVolumesEnabled: Bool = true,
        agentHooksEnabled: Bool = true,
        autoMistOnScreenShareEnabled: Bool = true,
        focusQuietEnabled: Bool = false,
        isFocusQuietActive: Bool = false,
        timerToggleActionID: String = "zhiwei.timer.toggle",
        timerResetActionID: String = "zhiwei.timer.reset",
        timerModeActionPrefix: String = "zhiwei.timer.mode:",
        timerPresetActionPrefix: String = "zhiwei.timer.preset:",
        micToggleMuteActionID: String = "zhiwei.mic.toggleMute",
        volumeStepDownActionID: String = "zhiwei.volume.down",
        volumeStepUpActionID: String = "zhiwei.volume.up",
        volumeToggleMuteActionID: String = "zhiwei.volume.toggleMute",
        volumeSetActionPrefix: String = "zhiwei.volume.set:",
        selectAudioOutputActionPrefix: String = "zhiwei.audio.select:",
        downloadOpenActionPrefix: String = "zhiwei.download.open:",
        downloadRevealActionPrefix: String = "zhiwei.download.reveal:",
        downloadCollectActionPrefix: String = "zhiwei.download.collect:",
        downloadClearActionID: String = "zhiwei.download.clear",
        volumeOpenActionPrefix: String = "zhiwei.disk.open:",
        volumeEjectActionPrefix: String = "zhiwei.disk.eject:",
        copyAgentHookActionID: String = "zhiwei.agent.copyHook",
        agentClearActionID: String = "zhiwei.agent.clear",
        agentApproveActionPrefix: String = "zhiwei.agent.approve:",
        agentDenyActionPrefix: String = "zhiwei.agent.deny:",
        agentFocusActionPrefix: String = "zhiwei.agent.focus:",
        agentSocketActive: Bool = false,
        focusQuietToggleActionID: String = "zhiwei.focusQuiet.toggle",
        refreshActionID: String = "zhiwei.refresh",
        displayBrightness: Double? = nil,
        canControlDisplayBrightness: Bool? = nil,
        brightnessSetActionPrefix: String? = "zhiwei.brightness.set:",
        controlCenterTileSize: ControlCenterTileSize? = nil
    ) {
        self.layout = layout
        self.status = status
        self.title = title
        self.isPreviewMode = isPreviewMode
        self.power = power
        self.audio = audio
        self.timer = timer
        self.downloads = downloads
        self.bluetoothDevices = bluetoothDevices
        self.network = network
        self.display = display
        self.inputSourceLabel = inputSourceLabel
        self.isCapsLockOn = isCapsLockOn
        self.externalVolumes = externalVolumes
        self.agentSessions = agentSessions
        self.isScreenSharingActive = isScreenSharingActive
        self.powerEnabled = powerEnabled
        self.mediaHardwareEnabled = mediaHardwareEnabled
        self.volumeEnabled = volumeEnabled
        self.downloadsEnabled = downloadsEnabled
        self.timerEnabled = timerEnabled
        self.bluetoothEnabled = bluetoothEnabled
        self.networkEnabled = networkEnabled
        self.displayEnabled = displayEnabled
        self.inputSourceEnabled = inputSourceEnabled
        self.externalVolumesEnabled = externalVolumesEnabled
        self.agentHooksEnabled = agentHooksEnabled
        self.autoMistOnScreenShareEnabled = autoMistOnScreenShareEnabled
        self.focusQuietEnabled = focusQuietEnabled
        self.isFocusQuietActive = isFocusQuietActive
        self.timerToggleActionID = timerToggleActionID
        self.timerResetActionID = timerResetActionID
        self.timerModeActionPrefix = timerModeActionPrefix
        self.timerPresetActionPrefix = timerPresetActionPrefix
        self.micToggleMuteActionID = micToggleMuteActionID
        self.volumeStepDownActionID = volumeStepDownActionID
        self.volumeStepUpActionID = volumeStepUpActionID
        self.volumeToggleMuteActionID = volumeToggleMuteActionID
        self.volumeSetActionPrefix = volumeSetActionPrefix
        self.selectAudioOutputActionPrefix = selectAudioOutputActionPrefix
        self.downloadOpenActionPrefix = downloadOpenActionPrefix
        self.downloadRevealActionPrefix = downloadRevealActionPrefix
        self.downloadCollectActionPrefix = downloadCollectActionPrefix
        self.downloadClearActionID = downloadClearActionID
        self.volumeOpenActionPrefix = volumeOpenActionPrefix
        self.volumeEjectActionPrefix = volumeEjectActionPrefix
        self.copyAgentHookActionID = copyAgentHookActionID
        self.agentClearActionID = agentClearActionID
        self.agentApproveActionPrefix = agentApproveActionPrefix
        self.agentDenyActionPrefix = agentDenyActionPrefix
        self.agentFocusActionPrefix = agentFocusActionPrefix
        self.agentSocketActive = agentSocketActive
        self.focusQuietToggleActionID = focusQuietToggleActionID
        self.refreshActionID = refreshActionID
        self.displayBrightness = displayBrightness
        self.canControlDisplayBrightness = canControlDisplayBrightness
        self.brightnessSetActionPrefix = brightnessSetActionPrefix
        self.controlCenterTileSize = controlCenterTileSize
    }
}

