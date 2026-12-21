import Foundation
import os
import WeaveKernelCore
import WeavePluginKit

extension WeaveZhiweiPlugin {
    // MARK: - Phase 3 System Focus Filter, Finder Copy & Hardware Volume Key HUD Takeover

    /// Only release a shield we acquired and only after the last automatic source ends.
    @discardableResult
    func reconcileAutomaticMist() -> Bool {
        let alreadyEnabled = hostActions.isMistEnabled()
        let change: Bool? = lock.withLock {
            let required = isActivated && (systemFocusFilter.enableMistShield ||
                (config.autoMistOnScreenShareEnabled && screenShareState.isActive))
            if required {
                guard !ownsAutomaticMist && !alreadyEnabled else { return nil }
            } else if !ownsAutomaticMist { return nil }
            ownsAutomaticMist = required
            return required
        }
        if let change { hostActions.setAutoMistEnabled(change) }
        return change == true
    }

    /// Applies macOS System Focus Mode filter state pushed via `AppIntents.SetFocusFilterIntent`.
    public func applySystemFocusFilter(_ filter: ZhiweiSystemFocusFilterState) {
        let prev: ZhiweiSystemFocusFilterState = lock.withLock {
            let old = systemFocusFilter
            systemFocusFilter = filter
            revision &+= 1
            return old
        }

        reconcileAutomaticMist()

        if prev.quietPulses != filter.quietPulses {
            emitPulseIfEnabled(
                id: "zhiwei.systemFocus",
                iconName: "focusQuiet",
                label: hostActions.localize(filter.quietPulses ? "zhiwei.pulse.systemFocusOn" : "zhiwei.pulse.systemFocusOff"),
                value: hostActions.localize(filter.quietPulses ? "zhiwei.wing.quietOn" : "zhiwei.wing.quietOff"),
                progress: nil,
                tone: filter.quietPulses ? .amber : .muted,
                duration: 2.2,
                priority: 26,
                isSensitive: false,
                isUrgent: true
            )
        }
        hostActions.onLiveStateChanged()
    }

    func handleFinderCopyChange(_ entries: [ZhiweiDownloadEntry], newlyCompleted: ZhiweiDownloadEntry?) {
        let cfg = lock.withLock { () -> ZhiweiConfiguration in
            finderCopyEntries = entries
            cacheDownloadURLsLocked(entries)
            if let newlyCompleted {
                cacheDownloadURLsLocked([newlyCompleted])
            }
            revision &+= 1
            return config
        }
        if cfg.finderCopyProgressEnabled, let completed = newlyCompleted {
            emitCoalescedCompletionPulse(
                category: .finderCopy,
                completed: completed,
                singleValueKey: "zhiwei.pulse.finderCopyDone"
            )
        }
        hostActions.onLiveStateChanged()
    }

    func shouldConsumeHardwareKey(_ command: ZhiweiHardwareVolumeKeyCommand) -> Bool {
        let cfg = lock.withLock { config }
        guard cfg.volumeKeyHudTakeoverEnabled else { return false }
        switch command {
        case .volumeUp, .volumeDown, .toggleMute:
            return cfg.volumeEnabled
        case .brightnessUp, .brightnessDown:
            return cfg.brightnessEnabled && brightnessProvider.canControlDisplay
        case .keyboardBacklightUp, .keyboardBacklightDown, .keyboardBacklightToggle:
            return cfg.brightnessEnabled && brightnessProvider.canControlKeyboardBacklight
        }
    }

    func handleBrightnessChange(
        _ next: ZhiweiBrightnessSnapshot,
        allowPulse: Bool,
        forceDisplayPulse: Bool = false,
        forceKeyboardPulse: Bool = false
    ) {
        let (prev, cfg): (ZhiweiBrightnessSnapshot, ZhiweiConfiguration) = lock.withLock {
            let old = brightnessState
            brightnessState = next
            revision &+= 1
            return (old, config)
        }
        guard cfg.brightnessEnabled else { return }
        if allowPulse {
            // Suppress macOS Ambient Light Sensor (ALS) auto-brightness drift and idle keyboard dimming (`ADR-038`):
            // - Hardware keys & Zhiwei sliders always pass `forceDisplayPulse` / `forceKeyboardPulse = true`.
            // - When hardware HUD takeover is active (`isTapActive`), passive DisplayServices / CoreBrightness
            //   callbacks only pop the Island if the user is actively dragging a Control Center / Settings slider
            //   (`isPrimaryMouseButtonDown()`).
            // - In pure observation mode (`!isTapActive`), passive callbacks require either an explicit step
            //   (`>= 4.5%`, covering macOS's 6.25% F1/F2 notch) or an active slider drag.
            let isTapControlling = cfg.volumeKeyHudTakeoverEnabled && volumeKeyInterceptor.isTapActive
            let isDraggingSlider = hostActions.isPrimaryMouseButtonDown()
            let passiveThreshold: Double = isDraggingSlider ? 0.008 : 0.045

            let displayChanged: Bool = if let n = next.displayBrightness {
                if forceDisplayPulse {
                    true
                } else if let p = prev.displayBrightness {
                    if isTapControlling {
                        isDraggingSlider && abs(p - n) >= 0.008
                    } else {
                        abs(p - n) >= passiveThreshold
                    }
                } else {
                    false
                }
            } else {
                false
            }
            let keyboardChanged: Bool = if let n = next.keyboardBacklight {
                if forceKeyboardPulse {
                    true
                } else if let p = prev.keyboardBacklight {
                    if isTapControlling {
                        isDraggingSlider && abs(p - n) >= 0.008
                    } else {
                        abs(p - n) >= passiveThreshold
                    }
                } else {
                    false
                }
            } else {
                false
            }

            if displayChanged, let level = next.displayBrightness {
                let pct = Int((level * 100).rounded())
                emitPulseIfEnabled(
                    id: "zhiwei.brightness.display",
                    iconName: "brightness",
                    label: hostActions.localize("zhiwei.pulse.brightness"),
                    value: "\(pct)%",
                    progress: level,
                    tone: .amber,
                    duration: 1.6,
                    priority: 28,
                    isSensitive: false
                )
            } else if keyboardChanged, let level = next.keyboardBacklight {
                let pct = Int((level * 100).rounded())
                emitPulseIfEnabled(
                    id: "zhiwei.brightness.keyboard",
                    iconName: "keyboardBacklight",
                    label: hostActions.localize("zhiwei.pulse.keyboardBacklight"),
                    value: "\(pct)%",
                    progress: level,
                    tone: .amber,
                    duration: 1.6,
                    priority: 28,
                    isSensitive: false
                )
            }
        }
        hostActions.onLiveStateChanged()
    }

    func handleHardwareVolumeKey(_ command: ZhiweiHardwareVolumeKeyCommand) {
        let cfg = lock.withLock { config }
        guard cfg.volumeKeyHudTakeoverEnabled else { return }
        switch command {
        case .volumeUp(let step):
            guard cfg.volumeEnabled else { return }
            let current = audioProvider.currentSnapshot()
            let target = min(1.0, max(0.0, (current.isOutputMuted ? 0.0 : current.outputVolume) + step))
            if current.isOutputMuted {
                _ = audioProvider.toggleOutputMute()
            }
            let updated = audioProvider.setOutputVolume(target)
            handleAudioChange(updated, allowPulse: true)
        case .volumeDown(let step):
            guard cfg.volumeEnabled else { return }
            let current = audioProvider.currentSnapshot()
            let target = min(1.0, max(0.0, current.outputVolume - step))
            let updated = audioProvider.setOutputVolume(target)
            handleAudioChange(updated, allowPulse: true)
        case .toggleMute:
            guard cfg.volumeEnabled else { return }
            let updated = audioProvider.toggleOutputMute()
            handleAudioChange(updated, allowPulse: true)
        case .brightnessUp(let step):
            guard cfg.brightnessEnabled && brightnessProvider.canControlDisplay else { return }
            let current = brightnessProvider.currentSnapshot().displayBrightness ?? lock.withLock { brightnessState.displayBrightness } ?? 0.5
            let target = min(1.0, max(0.0, current + step))
            let updated = brightnessProvider.setDisplayBrightness(target)
            handleBrightnessChange(updated, allowPulse: true, forceDisplayPulse: true)
        case .brightnessDown(let step):
            guard cfg.brightnessEnabled && brightnessProvider.canControlDisplay else { return }
            let current = brightnessProvider.currentSnapshot().displayBrightness ?? lock.withLock { brightnessState.displayBrightness } ?? 0.5
            let target = min(1.0, max(0.0, current - step))
            let updated = brightnessProvider.setDisplayBrightness(target)
            handleBrightnessChange(updated, allowPulse: true, forceDisplayPulse: true)
        case .keyboardBacklightUp(let step):
            guard cfg.brightnessEnabled && brightnessProvider.canControlKeyboardBacklight else { return }
            let current = brightnessProvider.currentSnapshot().keyboardBacklight ?? lock.withLock { brightnessState.keyboardBacklight } ?? 0.0
            let target = min(1.0, max(0.0, current + step))
            let updated = brightnessProvider.setKeyboardBacklight(target)
            handleBrightnessChange(updated, allowPulse: true, forceKeyboardPulse: true)
        case .keyboardBacklightDown(let step):
            guard cfg.brightnessEnabled && brightnessProvider.canControlKeyboardBacklight else { return }
            let current = brightnessProvider.currentSnapshot().keyboardBacklight ?? lock.withLock { brightnessState.keyboardBacklight } ?? 0.0
            let target = min(1.0, max(0.0, current - step))
            let updated = brightnessProvider.setKeyboardBacklight(target)
            handleBrightnessChange(updated, allowPulse: true, forceKeyboardPulse: true)
        case .keyboardBacklightToggle:
            guard cfg.brightnessEnabled && brightnessProvider.canControlKeyboardBacklight else { return }
            let updated = brightnessProvider.toggleKeyboardBacklight()
            handleBrightnessChange(updated, allowPulse: true, forceKeyboardPulse: true)
        }
    }

    func networkMediumLabel(_ kind: JadeLivePulseNetworkKind) -> String {
        switch kind {
        case .wifi: hostActions.localize("zhiwei.network.wifi")
        case .wired: hostActions.localize("zhiwei.network.wired")
        case .hotspot: hostActions.localize("zhiwei.network.hotspot")
        case .offline: hostActions.localize("zhiwei.network.offline")
        case .other: hostActions.localize("zhiwei.network.other")
        }
    }

    func networkShortLabel(_ state: ZhiweiNetworkSnapshot) -> String {
        let base = networkMediumLabel(state.kind)
        return state.isVPNActive ? "\(base) · VPN" : base
    }

    func handleCameraChange(_ next: ZhiweiCameraSnapshot) {
        let (prev, cfg): (ZhiweiCameraSnapshot, ZhiweiConfiguration) = lock.withLock {
            let old = cameraState
            cameraState = next
            revision &+= 1
            return (old, config)
        }
        if cfg.mediaHardwareEnabled && !prev.isCameraInUse && next.isCameraInUse {
            emitPulseIfEnabled(
                id: "zhiwei.camera.live",
                iconName: "cameraLens",
                label: hostActions.localize("zhiwei.pulse.cameraActive"),
                value: hostActions.localize("zhiwei.wing.cam"),
                progress: nil,
                tone: .emerald,
                duration: 2.2,
                priority: 27,
                isSensitive: false,
                isUrgent: true
            )
        }
        hostActions.onLiveStateChanged()
    }

    func handleDownloadsChange(_ entries: [ZhiweiDownloadEntry], newlyCompleted: ZhiweiDownloadEntry?) {
        let cfg = lock.withLock { () -> ZhiweiConfiguration in
            downloadEntries = entries
            cacheDownloadURLsLocked(entries)
            if let newlyCompleted {
                cacheDownloadURLsLocked([newlyCompleted])
            }
            revision &+= 1
            return config
        }
        if cfg.downloadsEnabled, let completed = newlyCompleted {
            emitCoalescedCompletionPulse(
                category: .download,
                completed: completed,
                singleValueKey: "zhiwei.pulse.downloadDone"
            )
        }
        hostActions.onLiveStateChanged()
    }

    private func emitCoalescedCompletionPulse(
        category: ZhiweiPulseCoalescer.Category,
        completed: ZhiweiDownloadEntry,
        singleValueKey: String
    ) {
        let now = uptimeNow()
        let entry = ZhiweiPulseCoalescer.Entry(
            id: completed.id,
            fileName: completed.fileName,
            url: completed.targetURL
        )
        let outcome = lock.withLock {
            pulseCoalescer.recordCompletion(category: category, entry: entry, now: now)
        }

        switch outcome.mode {
        case .singleBanner(let duration):
            var pulseActions: [IslandTransientPulseAction] = []
            if completed.targetURL != nil {
                pulseActions = [
                    IslandTransientPulseAction(
                        id: "open",
                        title: hostActions.localize("zhiwei.downloads.openShort"),
                        iconName: "openExternal",
                        actionID: ActionID.downloadOpenPrefix + completed.id
                    ),
                    IslandTransientPulseAction(
                        id: "reveal",
                        title: hostActions.localize("zhiwei.downloads.revealShort"),
                        iconName: "folderOpen",
                        actionID: ActionID.downloadRevealPrefix + completed.id
                    ),
                    IslandTransientPulseAction(
                        id: "collect",
                        title: hostActions.localize("zhiwei.downloads.collectShort"),
                        iconName: "saveToDesk",
                        actionID: ActionID.downloadCollectPrefix + completed.id
                    ),
                ]
            }
            emitPulseIfEnabled(
                id: category.rawValue,
                iconName: "download",
                label: completed.fileName,
                value: hostActions.localize(singleValueKey),
                progress: 1.0,
                tone: .emerald,
                duration: duration,
                priority: 29,
                isSensitive: true,
                isUrgent: true,
                actions: pulseActions
            )

        case .coalescedBanner(let totalCount, let batchToken, let duration):
            let batchLabel = formatCoalescedBatchLabel(
                leadFileName: outcome.leadEntry.fileName,
                totalCount: totalCount
            )
            var pulseActions: [IslandTransientPulseAction] = []
            if !outcome.batchURLs.isEmpty {
                pulseActions = [
                    IslandTransientPulseAction(
                        id: "reveal",
                        title: hostActions.localize("zhiwei.downloads.revealShort"),
                        iconName: "folderOpen",
                        actionID: ActionID.downloadBatchRevealPrefix + batchToken
                    ),
                    IslandTransientPulseAction(
                        id: "collect",
                        title: hostActions.localize("zhiwei.downloads.collectShort"),
                        iconName: "saveToDesk",
                        actionID: ActionID.downloadBatchCollectPrefix + batchToken
                    ),
                ]
            }
            emitPulseIfEnabled(
                id: category.rawValue,
                iconName: "download",
                label: batchLabel,
                value: formatCoalescedBatchDoneValue(totalCount: totalCount),
                progress: 1.0,
                tone: .emerald,
                duration: duration,
                priority: 29,
                isSensitive: true,
                isUrgent: true,
                actions: pulseActions
            )

        case .quietWingSummary(let totalCount, let duration):
            let batchLabel = formatCoalescedBatchLabel(
                leadFileName: outcome.leadEntry.fileName,
                totalCount: totalCount
            )
            emitPulseIfEnabled(
                id: category.rawValue,
                iconName: "download",
                label: batchLabel,
                value: formatCoalescedBatchDoneValue(totalCount: totalCount),
                progress: nil,
                tone: .emerald,
                duration: duration,
                priority: 29,
                isSensitive: true,
                isUrgent: true,
                actions: []
            )
        }
    }

    private func formatCoalescedBatchLabel(leadFileName: String, totalCount: Int) -> String {
        let format = hostActions.localize("zhiwei.pulse.batchLabel")
        if format.contains("%@") && format.contains("%lld") {
            let numericArg: Int64 = format.contains("+") ? Int64(max(1, totalCount - 1)) : Int64(totalCount)
            return String(format: format, leadFileName, numericArg)
        }
        return "\(leadFileName) +\(max(1, totalCount - 1))"
    }

    private func formatCoalescedBatchDoneValue(totalCount: Int) -> String {
        let format = hostActions.localize("zhiwei.pulse.batchDoneValue")
        if format.contains("%lld") {
            return String(format: format, Int64(totalCount))
        }
        return "\(totalCount)"
    }

    func handleTimerUpdate(_ state: JadeLivePulseTimerState, didFinish: Bool) {
        lock.withLock { revision &+= 1 }
        if didFinish {
            let labelKey = state.mode == .pomodoro
                ? (state.isBreakPhase ? "zhiwei.pulse.pomodoroWorkDone" : "zhiwei.pulse.pomodoroBreakDone")
                : "zhiwei.pulse.timerDone"
            emitPulseIfEnabled(
                id: "zhiwei.timer.done",
                iconName: "stopwatch",
                label: hostActions.localize(labelKey),
                value: state.displayText,
                progress: 1.0,
                tone: .amber,
                duration: 3.4,
                priority: 30,
                isSensitive: false,
                isUrgent: true
            )
            if lock.withLock({ config.completionChimeEnabled }) {
                hostActions.playCompletionFeedback()
            }
        }
        hostActions.onLiveStateChanged()
    }

    func emitPulseIfEnabled(
        id: String,
        iconName: String,
        label: String,
        value: String?,
        progress: Double?,
        tone: JadeDeclarativeTone,
        duration: Double,
        priority: Int,
        isSensitive: Bool,
        isUrgent: Bool = false,
        actions: [IslandTransientPulseAction] = [],
        headsetCard: IslandTransientPulseHeadsetCard? = nil,
        agentCard: IslandTransientPulseAgentCard? = nil
    ) {
        let (allowed, focusQuiet, systemFocusQuiet): (Bool, Bool, Bool) = lock.withLock {
            (isActivated && config.transientPulsesEnabled, config.focusQuietEnabled, systemFocusFilter.quietPulses)
        }
        guard allowed else { return }
        if !isUrgent {
            if systemFocusQuiet {
                return
            }
            if focusQuiet {
                let timer = timerController.snapshot()
                if timer.isRunning && !timer.isBreakPhase {
                    return
                }
            }
        }
        hostActions.onTransientPulse(
            IslandTransientPulse(
                id: id,
                pluginID: Self.pluginID,
                widgetID: Self.widgetID,
                iconName: iconName,
                label: label,
                value: value,
                progress: progress,
                tone: tone,
                durationSeconds: duration,
                priority: priority,
                isSensitive: isSensitive,
                actions: actions,
                headsetCard: headsetCard,
                agentCard: agentCard
            )
        )
    }

    func bumpRevisionAndNotify() {
        lock.withLock { revision &+= 1 }
        hostActions.onLiveStateChanged()
    }

    func cacheDownloadURLsLocked(_ entries: [ZhiweiDownloadEntry]) {
        for entry in entries {
            guard let url = entry.targetURL else { continue }
            if recentDownloadURLsByID[entry.id] == nil {
                recentDownloadIDOrder.append(entry.id)
            }
            recentDownloadURLsByID[entry.id] = url
        }
        while recentDownloadIDOrder.count > 24 {
            let evicted = recentDownloadIDOrder.removeFirst()
            recentDownloadURLsByID.removeValue(forKey: evicted)
        }
    }

    func downloadURL(forEntryID id: String) -> URL? {
        lock.withLock {
            if let live = downloadEntries.first(where: { $0.id == id })?.targetURL {
                return live
            }
            return recentDownloadURLsByID[id]
        }
    }

    func cacheVolumeURLsLocked(_ volumes: [ZhiweiExternalVolumeEntry]) {
        for vol in volumes {
            recentVolumeURLsByID[vol.id] = vol.mountURL
        }
    }

    func volumeURL(forID id: String) -> URL? {
        lock.withLock {
            if let live = externalVolumes.first(where: { $0.id == id })?.mountURL {
                return live
            }
            return recentVolumeURLsByID[id]
        }
    }

    // MARK: - Snapshot Projection

    func resolveLayout(size: IslandWidgetSize, isCompartment: Bool) -> JadeLivePulseDeckLayout {
        if isCompartment { return .compartment }
        switch size {
        case .small1x1: return .compact1x1
        case .wide2x1: return .wide2x1
        case .tall1x2: return .tall1x2
        case .canvas2x2: return .canvas2x2
        }
    }

    func makeLiveSnapshot(
        layout: JadeLivePulseDeckLayout,
        isMist: Bool,
        controlCenterTileSize: ControlCenterTileSize? = nil
    ) -> JadeDeclarativeViewSnapshot {
        let state = lock.withLock {
            (config, powerState, audioState, cameraState, downloadEntries, peripheralBatteries, networkState, displayState, revision)
        }
        let cfg = state.0
        let power = state.1
        let audio = state.2
        let camera = state.3
        let downloads = state.4
        let batteries = state.5
        let network = state.6
        let display = state.7
        let rev = state.8
        let timer = timerController.snapshot()

        let deckPower = JadeLivePulsePowerState(
            hasBattery: power.hasBattery,
            percentage: power.percentage,
            isCharging: power.isCharging,
            isPluggedIn: power.isPluggedIn,
            isLowPowerMode: power.isLowPowerMode,
            isLowBattery: power.isLowBattery(threshold: cfg.lowBatteryThreshold),
            timeRemainingLabel: ZhiweiFormatters.formatTimeRemaining(minutes: power.timeRemainingMinutes)
        )

        let safeOutputName = isMist ? hostActions.localize("zhiwei.mist.device") : audio.defaultOutputDeviceName
        let safeOutputDevices: [JadeLivePulseAudioDevice] = isMist
            ? []
            : Array(audio.outputDevices.prefix(5))

        let deckAudio = JadeLivePulseAudioState(
            outputVolume: audio.outputVolume,
            isOutputMuted: audio.isOutputMuted,
            outputDeviceName: safeOutputName,
            outputDevices: safeOutputDevices,
            isMicrophoneInUse: audio.isMicrophoneInUse,
            isMicrophoneMuted: audio.isMicrophoneMuted,
            isCameraInUse: camera.isCameraInUse
        )

        let mergedTransfers: [ZhiweiDownloadEntry] = lock.withLock {
            let fc = cfg.finderCopyProgressEnabled ? finderCopyEntries : []
            let dl = cfg.downloadsEnabled ? downloads : []
            return fc + dl
        }
        let deckDownloads: [JadeLivePulseDownloadItem] = mergedTransfers.prefix(4).map { entry in
            let isUnconfirmedPartial = !entry.isCompleted && entry.fileName.lowercased().hasPrefix("unconfirmed ")
            let safeName: String = if isMist {
                hostActions.localize("zhiwei.mist.downloadItem")
            } else if isUnconfirmedPartial {
                hostActions.localize("zhiwei.downloads.inProgress")
            } else {
                entry.fileName
            }
            let bytesLabel: String = if let total = entry.bytesTotal, !entry.isCompleted {
                "\(ZhiweiFormatters.formatBytes(entry.bytesCompleted)) / \(ZhiweiFormatters.formatBytes(total))"
            } else {
                ZhiweiFormatters.formatBytes(entry.bytesCompleted)
            }
            return JadeLivePulseDownloadItem(
                id: entry.id,
                fileName: safeName,
                browserLabel: isMist ? nil : entry.browserLabel,
                progress: entry.progress,
                bytesLabel: bytesLabel,
                speedLabel: ZhiweiFormatters.formatRate(entry.bytesPerSecond),
                isCompleted: entry.isCompleted,
                canOpen: !isMist && entry.isCompleted && entry.targetURL != nil,
                canCollectToDesk: !isMist && entry.isCompleted && entry.targetURL != nil
            )
        }

        let mergedBluetooth: [JadeLivePulseBluetoothDevice] = if isMist || !cfg.bluetoothEnabled {
            []
        } else {
            Array(
                ZhiweiHeadsetStateReconciler.mergeForDeck(
                    audioDevices: audio.outputDevices,
                    headsets: lock.withLock { connectedHeadsets },
                    peripheralBatteries: batteries
                ).prefix(4)
            )
        }

        let extraState = lock.withLock { (inputState, externalVolumes, agentEntries, screenShareState) }
        let safeVolumes: [JadeLivePulseExternalVolume] = (isMist || !cfg.externalVolumesEnabled)
            ? []
            : Array(extraState.1.prefix(3).map(\.declarativeItem))
        let safeAgents: [JadeLivePulseAgentSession] = if !cfg.agentHooksEnabled {
            []
        } else if isMist {
            Array(extraState.2.prefix(4).map {
                JadeLivePulseAgentSession(
                    id: $0.id,
                    agentName: hostActions.localize("zhiwei.mist.agent"),
                    projectName: nil,
                    phase: $0.phase,
                    riskLevel: $0.riskLevel,
                    toolName: nil,
                    summary: nil,
                    durationLabel: $0.durationLabel,
                    terminalName: nil,
                    pendingApprovalRequestID: $0.pendingApprovalRequestID,
                    canJumpToTerminal: false,
                    progress: $0.progress
                )
            })
        } else {
            Array(extraState.2.prefix(4).map(\.declarativeSession))
        }

        let currentBrightness: Double? = brightnessProvider.currentSnapshot().displayBrightness
            ?? lock.withLock { brightnessState.displayBrightness }
        let canAdjustDisplay = cfg.brightnessEnabled && brightnessProvider.canControlDisplay

        let model = JadeLivePulseDeckModel(
            layout: layout,
            status: isMist ? .mistRedacted : .active,
            title: "zhiwei.widget.title",
            isPreviewMode: false,
            power: deckPower,
            audio: deckAudio,
            timer: timer,
            downloads: deckDownloads,
            bluetoothDevices: mergedBluetooth,
            network: network.declarativeState,
            display: display.declarativeState,
            inputSourceLabel: cfg.inputSourceEnabled ? (extraState.0.shortBadge.isEmpty ? nil : extraState.0.shortBadge) : nil,
            isCapsLockOn: cfg.inputSourceEnabled && extraState.0.isCapsLockOn,
            externalVolumes: safeVolumes,
            agentSessions: safeAgents,
            isScreenSharingActive: cfg.autoMistOnScreenShareEnabled && extraState.3.isActive,
            powerEnabled: cfg.powerEnabled,
            mediaHardwareEnabled: cfg.mediaHardwareEnabled,
            volumeEnabled: cfg.volumeEnabled,
            downloadsEnabled: cfg.downloadsEnabled || cfg.finderCopyProgressEnabled,
            timerEnabled: cfg.timerEnabled,
            bluetoothEnabled: cfg.bluetoothEnabled,
            networkEnabled: cfg.networkEnabled,
            displayEnabled: cfg.displayEnabled,
            inputSourceEnabled: cfg.inputSourceEnabled,
            externalVolumesEnabled: cfg.externalVolumesEnabled,
            agentHooksEnabled: cfg.agentHooksEnabled,
            autoMistOnScreenShareEnabled: cfg.autoMistOnScreenShareEnabled,
            focusQuietEnabled: cfg.focusQuietEnabled || lock.withLock({ systemFocusFilter.quietPulses }),
            isFocusQuietActive: (cfg.focusQuietEnabled && timer.isRunning && !timer.isBreakPhase)
                || lock.withLock({ systemFocusFilter.quietPulses }),
            agentSocketActive: cfg.agentHooksEnabled && agentHookProvider.isSocketListening,
            displayBrightness: currentBrightness,
            canControlDisplayBrightness: canAdjustDisplay,
            brightnessSetActionPrefix: ActionID.brightnessSetPrefix,
            controlCenterTileSize: controlCenterTileSize
        )

        return JadeDeclarativeViewSnapshot(
            title: "zhiwei.widget.title",
            iconName: "zhiweiPulse",
            nodes: [.livePulseDeck(id: "zhiwei.deck.\(layout.rawValue)", model: model)],
            revision: rev
        )
    }

    func makePreviewSnapshot(layout: JadeLivePulseDeckLayout) -> JadeDeclarativeViewSnapshot {
        let model = JadeLivePulseDeckModel(
            layout: layout,
            status: .active,
            title: "zhiwei.widget.title",
            isPreviewMode: true,
            power: JadeLivePulsePowerState(
                hasBattery: true,
                percentage: 86,
                isCharging: true,
                isPluggedIn: true,
                isLowPowerMode: false,
                isLowBattery: false,
                timeRemainingLabel: "28m"
            ),
            audio: JadeLivePulseAudioState(
                outputVolume: 0.72,
                isOutputMuted: false,
                outputDeviceName: "MacBook Pro",
                outputDevices: [
                    JadeLivePulseAudioDevice(id: "preview.mac", name: "MacBook Pro", isDefault: true, transport: .builtIn),
                    JadeLivePulseAudioDevice(id: "preview.pods", name: "AirPods Pro", isDefault: false, transport: .bluetooth),
                ],
                isMicrophoneInUse: true,
                isMicrophoneMuted: false,
                isCameraInUse: false
            ),
            timer: JadeLivePulseTimerState(
                mode: .pomodoro,
                isRunning: true,
                isFinished: false,
                displayText: "24:18",
                progress: 0.28,
                presetMinutes: 25,
                isBreakPhase: false,
                completedCycles: 2
            ),
            downloads: [
                JadeLivePulseDownloadItem(
                    id: "preview.dl.1",
                    fileName: "WeavePivot-Release.dmg",
                    browserLabel: "Safari",
                    progress: 0.68,
                    bytesLabel: "42.3 MB / 62.0 MB",
                    speedLabel: "8.4 MB/s",
                    isCompleted: false,
                    canOpen: false,
                    canCollectToDesk: false
                )
            ],
            bluetoothDevices: [
                JadeLivePulseBluetoothDevice(
                    id: "preview.bt.pods",
                    name: "AirPods Pro",
                    isAudioDevice: true,
                    isActiveOutput: false,
                    leftPercent: 95,
                    rightPercent: 92,
                    casePercent: 80
                )
            ],
            network: JadeLivePulseNetworkState(kind: .wifi, isOnline: true, isVPNActive: true),
            display: JadeLivePulseDisplayState(totalCount: 2, externalCount: 1, primaryExternalSummary: "3840×2160 · 120Hz"),
            inputSourceLabel: "拼",
            isCapsLockOn: false,
            externalVolumes: [
                JadeLivePulseExternalVolume(id: "preview.vol.1", name: "Studio SSD", canEject: true)
            ],
            agentSessions: [
                JadeLivePulseAgentSession(
                    id: "preview.agent.1",
                    agentName: "Claude",
                    projectName: "WeavePivot",
                    phase: .tool,
                    riskLevel: .command,
                    toolName: "SwiftTest",
                    summary: "Running unit tests",
                    terminalName: "Rex",
                    canJumpToTerminal: true,
                    progress: 0.72
                )
            ],
            focusQuietEnabled: true,
            isFocusQuietActive: true,
            agentSocketActive: true,
            displayBrightness: 0.85,
            canControlDisplayBrightness: true,
            brightnessSetActionPrefix: ActionID.brightnessSetPrefix
        )
        return JadeDeclarativeViewSnapshot(
            title: "zhiwei.widget.title",
            iconName: "zhiweiPulse",
            nodes: [.livePulseDeck(id: "zhiwei.preview.\(layout.rawValue)", model: model)],
            revision: 1
        )
    }

    // MARK: - Settings Persistence Loading

    func loadConfiguration(from services: PluginContextServices?) async -> ZhiweiConfiguration {
        var cfg = ZhiweiConfiguration.defaults
        guard let settings = services?.settings else { return cfg }
        if case .bool(let v) = await settings.value(forKey: SettingKey.powerEnabled) { cfg.powerEnabled = v }
        if case .bool(let v) = await settings.value(forKey: SettingKey.mediaHardwareEnabled) { cfg.mediaHardwareEnabled = v }
        if case .bool(let v) = await settings.value(forKey: SettingKey.volumeEnabled) { cfg.volumeEnabled = v }
        if case .bool(let v) = await settings.value(forKey: SettingKey.brightnessEnabled) { cfg.brightnessEnabled = v }
        if case .bool(let v) = await settings.value(forKey: SettingKey.downloadsEnabled) { cfg.downloadsEnabled = v }
        if case .bool(let v) = await settings.value(forKey: SettingKey.timerEnabled) { cfg.timerEnabled = v }
        if case .bool(let v) = await settings.value(forKey: SettingKey.bluetoothEnabled) { cfg.bluetoothEnabled = v }
        if case .bool(let v) = await settings.value(forKey: SettingKey.bluetoothEnhancedBridgeEnabled) { cfg.bluetoothEnhancedBridgeEnabled = v }
        if case .bool(let v) = await settings.value(forKey: SettingKey.networkEnabled) { cfg.networkEnabled = v }
        if case .bool(let v) = await settings.value(forKey: SettingKey.displayEnabled) { cfg.displayEnabled = v }
        if case .bool(let v) = await settings.value(forKey: SettingKey.inputSourceEnabled) { cfg.inputSourceEnabled = v }
        if case .bool(let v) = await settings.value(forKey: SettingKey.externalVolumesEnabled) { cfg.externalVolumesEnabled = v }
        if case .bool(let v) = await settings.value(forKey: SettingKey.agentHooksEnabled) { cfg.agentHooksEnabled = v }
        if case .bool(let v) = await settings.value(forKey: SettingKey.agentInlineApprovalEnabled) { cfg.agentInlineApprovalEnabled = v }
        if case .bool(let v) = await settings.value(forKey: SettingKey.agentSuppressWhenFrontmost) { cfg.agentSuppressWhenFrontmost = v }
        if case .bool(let v) = await settings.value(forKey: SettingKey.autoMistOnScreenShareEnabled) { cfg.autoMistOnScreenShareEnabled = v }
        if case .bool(let v) = await settings.value(forKey: SettingKey.focusQuietEnabled) { cfg.focusQuietEnabled = v }
        if case .bool(let v) = await settings.value(forKey: SettingKey.completionChimeEnabled) { cfg.completionChimeEnabled = v }
        if case .bool(let v) = await settings.value(forKey: SettingKey.finderCopyProgressEnabled) { cfg.finderCopyProgressEnabled = v }
        if case .bool(let v) = await settings.value(forKey: SettingKey.volumeKeyHudTakeoverEnabled) { cfg.volumeKeyHudTakeoverEnabled = v }
        if case .bool(let v) = await settings.value(forKey: SettingKey.transientPulsesEnabled) { cfg.transientPulsesEnabled = v }
        if case .string(let raw) = await settings.value(forKey: SettingKey.lowBatteryThreshold), let num = Int(raw) {
            cfg.lowBatteryThreshold = min(35, max(5, num))
        }
        if case .string(let raw) = await settings.value(forKey: SettingKey.pomodoroMinutes), let num = Int(raw) {
            cfg.pomodoroMinutes = min(90, max(5, num))
        }
        if case .string(let raw) = await settings.value(forKey: SettingKey.shortBreakMinutes), let num = Int(raw) {
            cfg.shortBreakMinutes = min(30, max(1, num))
        }
        return cfg
    }
}
