import Foundation
import os
import WeaveKernelCore
import WeavePluginKit

extension WeaveZhiweiPlugin {
    // MARK: - Observer Wiring & Diff-Based Transient Pulses

    func reconcileObservers(requestBluetoothAuthorizationIfNeeded: Bool = false) {
        let (active, cfg, running, prevBluetoothEnhanced) = lock.withLock {
            (isActivated, config, activeObservers, activeBluetoothEnhancedMode)
        }
        guard active else { return }

        if cfg.powerEnabled {
            if !running.contains(.power) {
                let initial = powerProvider.currentSnapshot()
                lock.withLock {
                    powerState = initial
                    activeObservers.insert(.power)
                }
                powerProvider.startObserving { [weak self] next in
                    self?.handlePowerChange(next)
                }
            }
        } else if running.contains(.power) {
            powerProvider.stopObserving()
            lock.withLock {
                activeObservers.remove(.power)
                powerState = ZhiweiPowerSnapshot()
                lowBatteryAlertedForDrainCycle = false
            }
        }

        let wantsAudio = cfg.volumeEnabled || cfg.mediaHardwareEnabled || cfg.bluetoothEnabled
        if wantsAudio {
            if !running.contains(.audio) {
                let initial = audioProvider.currentSnapshot()
                lock.withLock {
                    audioState = initial
                    activeObservers.insert(.audio)
                }
                audioProvider.startObserving { [weak self] next in
                    self?.handleAudioChange(next, allowPulse: true)
                }
            }
        } else if running.contains(.audio) {
            audioProvider.stopObserving()
            lock.withLock {
                activeObservers.remove(.audio)
                audioState = ZhiweiAudioSnapshot()
            }
        }

        if cfg.bluetoothEnabled {
            let needsBluetoothStart = !running.contains(.bluetooth)
            let needsEnhancedRestart = running.contains(.bluetooth) && prevBluetoothEnhanced != cfg.bluetoothEnhancedBridgeEnabled
            if needsBluetoothStart {
                let initial = peripheralBatteryProvider.currentEntries()
                let initialHeadsets = headsetProvider.currentHeadsets()
                let awaitingAuth = cfg.bluetoothEnhancedBridgeEnabled
                    && !requestBluetoothAuthorizationIfNeeded
                    && !headsetProvider.isEnhancedBridgeAuthorized
                lock.withLock {
                    peripheralBatteries = initial
                    connectedHeadsets = initialHeadsets
                    activeObservers.insert(.bluetooth)
                    activeBluetoothEnhancedMode = cfg.bluetoothEnhancedBridgeEnabled
                    bluetoothEnhancedAwaitingAuth = awaitingAuth
                }
                peripheralBatteryProvider.startObserving { [weak self] entries in
                    self?.handlePeripheralBatteriesChange(entries)
                }
                headsetProvider.startObserving(
                    enhancedMode: cfg.bluetoothEnhancedBridgeEnabled,
                    requestAuthorizationIfNeeded: requestBluetoothAuthorizationIfNeeded,
                    onHeadsetsChanged: { [weak self] headsets, isInitialBaseline in
                        self?.handleHeadsetsChange(headsets, isInitialBaseline: isInitialBaseline)
                    },
                    onProximityCard: { [weak self] record in
                        self?.handleProximityHeadsetCard(record)
                    }
                )
            } else if needsEnhancedRestart {
                let awaitingAuth = cfg.bluetoothEnhancedBridgeEnabled
                    && !requestBluetoothAuthorizationIfNeeded
                    && !headsetProvider.isEnhancedBridgeAuthorized
                lock.withLock {
                    activeBluetoothEnhancedMode = cfg.bluetoothEnhancedBridgeEnabled
                    bluetoothEnhancedAwaitingAuth = awaitingAuth
                }
                headsetProvider.startObserving(
                    enhancedMode: cfg.bluetoothEnhancedBridgeEnabled,
                    requestAuthorizationIfNeeded: requestBluetoothAuthorizationIfNeeded,
                    onHeadsetsChanged: { [weak self] headsets, isInitialBaseline in
                        self?.handleHeadsetsChange(headsets, isInitialBaseline: isInitialBaseline)
                    },
                    onProximityCard: { [weak self] record in
                        self?.handleProximityHeadsetCard(record)
                    }
                )
            }
        } else if running.contains(.bluetooth) {
            peripheralBatteryProvider.stopObserving()
            headsetProvider.stopObserving()
            lock.withLock {
                activeObservers.remove(.bluetooth)
                activeBluetoothEnhancedMode = false
                bluetoothEnhancedAwaitingAuth = false
                peripheralBatteries = []
                connectedHeadsets = []
            }
        }

        if cfg.networkEnabled {
            if !running.contains(.network) {
                let initial = networkProvider.currentSnapshot()
                lock.withLock {
                    networkState = initial
                    hasReceivedInitialNetworkSnapshot = false
                    activeObservers.insert(.network)
                }
                networkProvider.startObserving { [weak self] next in
                    self?.handleNetworkChange(next)
                }
            }
        } else if running.contains(.network) {
            networkProvider.stopObserving()
            lock.withLock {
                activeObservers.remove(.network)
                networkState = ZhiweiNetworkSnapshot()
                hasReceivedInitialNetworkSnapshot = false
            }
        }

        if cfg.displayEnabled {
            if !running.contains(.display) {
                let initial = displayProvider.currentSnapshot()
                lock.withLock {
                    displayState = initial
                    activeObservers.insert(.display)
                }
                displayProvider.startObserving { [weak self] next in
                    self?.handleDisplayChange(next)
                }
            }
        } else if running.contains(.display) {
            displayProvider.stopObserving()
            lock.withLock {
                activeObservers.remove(.display)
                displayState = ZhiweiDisplaySnapshot()
            }
        }

        if cfg.inputSourceEnabled {
            if !running.contains(.input) {
                let initial = inputProvider.currentSnapshot()
                lock.withLock {
                    inputState = initial
                    activeObservers.insert(.input)
                }
                inputProvider.startObserving { [weak self] next in
                    self?.handleInputChange(next)
                }
            }
        } else if running.contains(.input) {
            inputProvider.stopObserving()
            lock.withLock {
                activeObservers.remove(.input)
                inputState = ZhiweiInputSnapshot()
            }
        }

        if cfg.externalVolumesEnabled {
            if !running.contains(.externalVolumes) {
                let initial = externalVolumeProvider.currentVolumes()
                lock.withLock {
                    externalVolumes = initial
                    cacheVolumeURLsLocked(initial)
                    activeObservers.insert(.externalVolumes)
                }
                externalVolumeProvider.startObserving { [weak self] next in
                    self?.handleExternalVolumesChange(next)
                }
            }
        } else if running.contains(.externalVolumes) {
            externalVolumeProvider.stopObserving()
            lock.withLock {
                activeObservers.remove(.externalVolumes)
                externalVolumes = []
            }
        }

        if cfg.agentHooksEnabled {
            let needsStart = !running.contains(.agentHooks)
            let needsSocketRestart = running.contains(.agentHooks) && lock.withLock({ activeAgentApprovalMode }) != cfg.agentInlineApprovalEnabled
            if needsStart || needsSocketRestart {
                let initial = agentHookProvider.currentEntries()
                let generation: UInt64 = lock.withLock {
                    agentObserverGeneration &+= 1
                    if needsStart {
                        agentEngine.seedBaseline(initial)
                        agentEntries = agentEngine.currentEntries
                    }
                    activeObservers.insert(.agentHooks)
                    activeAgentApprovalMode = cfg.agentInlineApprovalEnabled
                    return agentObserverGeneration
                }
                agentHookProvider.startObserving(
                    acceptsApprovals: cfg.agentInlineApprovalEnabled,
                    onSnapshotChange: { [weak self] next in
                        self?.handleAgentHooksChange(next, generation: generation)
                    },
                    onEvent: { [weak self] event in
                        self?.handleAgentHookEvent(event, generation: generation)
                    },
                    onApprovalCancelled: { [weak self] requestID in
                        self?.handleAgentApprovalCancelled(requestID: requestID, generation: generation)
                    },
                    onFrontmostAppActivated: { [weak self] bundleID in
                        self?.handleAgentFrontmostAppActivated(bundleID: bundleID, generation: generation)
                    }
                )
            }
        } else if running.contains(.agentHooks) {
            agentHookProvider.stopObserving()
            lock.withLock {
                agentObserverGeneration &+= 1
                activeObservers.remove(.agentHooks)
                activeAgentApprovalMode = false
                _ = agentEngine.clearAll()
                agentEntries = []
                revision &+= 1
            }
            hostActions.onDismissAgentPulses()
        }

        if cfg.autoMistOnScreenShareEnabled {
            if !running.contains(.screenShare) {
                let initial = screenShareProvider.currentSnapshot()
                lock.withLock {
                    screenShareState = initial
                    activeObservers.insert(.screenShare)
                }
                screenShareProvider.startObserving { [weak self] next in
                    self?.handleScreenShareChange(next)
                }
            }
        } else if running.contains(.screenShare) {
            screenShareProvider.stopObserving()
            lock.withLock {
                activeObservers.remove(.screenShare)
                screenShareState = ZhiweiScreenShareSnapshot()
            }
        }
        reconcileAutomaticMist()

        if cfg.finderCopyProgressEnabled {
            if !running.contains(.finderCopy) {
                let initial = finderCopyProvider.currentEntries()
                lock.withLock {
                    finderCopyEntries = initial
                    cacheDownloadURLsLocked(initial)
                    activeObservers.insert(.finderCopy)
                }
                finderCopyProvider.startObserving { [weak self] entries, completed in
                    self?.handleFinderCopyChange(entries, newlyCompleted: completed)
                }
            }
        } else if running.contains(.finderCopy) {
            finderCopyProvider.stopObserving()
            lock.withLock {
                activeObservers.remove(.finderCopy)
                finderCopyEntries = []
            }
        }

        if cfg.brightnessEnabled {
            if !running.contains(.brightness) {
                let initial = brightnessProvider.currentSnapshot()
                lock.withLock {
                    brightnessState = initial
                    activeObservers.insert(.brightness)
                }
                brightnessProvider.startObserving { [weak self] next in
                    self?.handleBrightnessChange(next, allowPulse: true)
                }
            }
        } else if running.contains(.brightness) {
            brightnessProvider.stopObserving()
            lock.withLock {
                activeObservers.remove(.brightness)
                brightnessState = ZhiweiBrightnessSnapshot()
            }
        }

        let wantsVolumeKeyHud = cfg.volumeKeyHudTakeoverEnabled && (cfg.volumeEnabled || cfg.brightnessEnabled)
        if wantsVolumeKeyHud {
            if !running.contains(.volumeKeyHud) || !volumeKeyInterceptor.isTapActive {
                let started = volumeKeyInterceptor.startIntercepting(
                    shouldConsume: { [weak self] cmd in
                        self?.shouldConsumeHardwareKey(cmd) ?? false
                    },
                    onCommand: { [weak self] cmd in
                        self?.handleHardwareVolumeKey(cmd)
                    }
                )
                lock.withLock {
                    if started {
                        activeObservers.insert(.volumeKeyHud)
                    } else {
                        activeObservers.remove(.volumeKeyHud)
                    }
                }
            }
        } else if running.contains(.volumeKeyHud) || volumeKeyInterceptor.isTapActive {
            volumeKeyInterceptor.stopIntercepting()
            lock.withLock { _ = activeObservers.remove(.volumeKeyHud) }
        }

        if cfg.mediaHardwareEnabled {
            if !running.contains(.camera) {
                let initial = cameraProvider.currentSnapshot()
                lock.withLock {
                    cameraState = initial
                    activeObservers.insert(.camera)
                }
                cameraProvider.startObserving { [weak self] next in
                    self?.handleCameraChange(next)
                }
            }
        } else if running.contains(.camera) {
            cameraProvider.stopObserving()
            lock.withLock {
                activeObservers.remove(.camera)
                cameraState = ZhiweiCameraSnapshot()
            }
        }

        if cfg.downloadsEnabled {
            if !running.contains(.downloads) {
                let initial = downloadProvider.currentEntries()
                lock.withLock {
                    downloadEntries = initial
                    cacheDownloadURLsLocked(initial)
                    activeObservers.insert(.downloads)
                }
                downloadProvider.startObserving { [weak self] entries, completed in
                    self?.handleDownloadsChange(entries, newlyCompleted: completed)
                }
            }
        } else if running.contains(.downloads) {
            downloadProvider.stopObserving()
            lock.withLock {
                activeObservers.remove(.downloads)
                downloadEntries = []
            }
        }

        if cfg.timerEnabled {
            if !running.contains(.timer) {
                lock.withLock { _ = activeObservers.insert(.timer) }
                timerController.setObserver { [weak self] state, didFinish in
                    self?.handleTimerUpdate(state, didFinish: didFinish)
                }
            }
        } else if running.contains(.timer) {
            lock.withLock { _ = activeObservers.remove(.timer) }
            timerController.setObserver(nil)
            timerController.stop()
        }
    }

    func refreshLiveSnapshotsFromProviders() {
        let (activeAtStart, cfg, agentGenerationAtStart) = lock.withLock {
            (isActivated, config, agentObserverGeneration)
        }
        guard activeAtStart else { return }
        let p = cfg.powerEnabled ? powerProvider.currentSnapshot() : nil
        let a = (cfg.volumeEnabled || cfg.mediaHardwareEnabled || cfg.bluetoothEnabled) ? audioProvider.currentSnapshot() : nil
        let c = cfg.mediaHardwareEnabled ? cameraProvider.currentSnapshot() : nil
        let d = cfg.downloadsEnabled ? downloadProvider.currentEntries() : nil
        let bt = cfg.bluetoothEnabled ? peripheralBatteryProvider.currentEntries() : nil
        if cfg.bluetoothEnabled {
            headsetProvider.requestRefresh(allowEnhancedBridge: cfg.bluetoothEnhancedBridgeEnabled)
        }
        let hs = cfg.bluetoothEnabled ? headsetProvider.currentHeadsets() : nil
        let net = cfg.networkEnabled ? networkProvider.currentSnapshot() : nil
        let disp = cfg.displayEnabled ? displayProvider.currentSnapshot() : nil
        let inp = cfg.inputSourceEnabled ? inputProvider.currentSnapshot() : nil
        let vols = cfg.externalVolumesEnabled ? externalVolumeProvider.currentVolumes() : nil
        let diskAgents = cfg.agentHooksEnabled ? agentHookProvider.currentEntries() : nil
        let frontmost = cfg.agentHooksEnabled ? hostActions.frontmostAppBundleID() : nil
        let share = cfg.autoMistOnScreenShareEnabled ? screenShareProvider.currentSnapshot() : nil
        let bright = cfg.brightnessEnabled ? brightnessProvider.currentSnapshot() : nil
        let (stillActive, agentReaction): (Bool, ZhiweiAgentSessionEngine.Reaction?) = lock.withLock {
            guard isActivated else { return (false, nil) }
            if let p, config.powerEnabled { powerState = p }
            if let a, config.volumeEnabled || config.mediaHardwareEnabled || config.bluetoothEnabled { audioState = a }
            if let c, config.mediaHardwareEnabled { cameraState = c }
            if let d, config.downloadsEnabled { downloadEntries = d }
            if let bt, config.bluetoothEnabled { peripheralBatteries = bt }
            if let hs, config.bluetoothEnabled { connectedHeadsets = hs }
            if let net, config.networkEnabled { networkState = net }
            if let disp, config.displayEnabled { displayState = disp }
            if let inp, config.inputSourceEnabled { inputState = inp }
            if let vols, config.externalVolumesEnabled {
                externalVolumes = vols
                cacheVolumeURLsLocked(vols)
            }
            var reaction: ZhiweiAgentSessionEngine.Reaction?
            if let diskAgents,
               config.agentHooksEnabled,
               agentObserverGeneration == agentGenerationAtStart {
                let synced = agentEngine.syncSnapshotEntries(
                    diskAgents,
                    frontmostBundleID: frontmost,
                    suppressWhenFrontmost: config.agentSuppressWhenFrontmost,
                    now: Date()
                )
                agentEntries = synced.entries
                reaction = synced
            }
            if let share, config.autoMistOnScreenShareEnabled { screenShareState = share }
            if let bright, config.brightnessEnabled { brightnessState = bright }
            revision &+= 1
            return (true, reaction)
        }
        guard stillActive else { return }
        reconcileAutomaticMist()
        if let agentReaction {
            dispatchAgentReactionPulses(agentReaction)
        }
        hostActions.onLiveStateChanged()
    }

    func handlePowerChange(_ next: ZhiweiPowerSnapshot) {
        let (prev, cfg, shouldWarnLow): (ZhiweiPowerSnapshot, ZhiweiConfiguration, Bool) = lock.withLock {
            let old = powerState
            powerState = next
            revision &+= 1
            if next.isCharging || next.isPluggedIn {
                lowBatteryAlertedForDrainCycle = false
            }
            let warn = next.isLowBattery(threshold: config.lowBatteryThreshold) && !lowBatteryAlertedForDrainCycle
            if warn {
                lowBatteryAlertedForDrainCycle = true
            }
            return (old, config, warn)
        }
        guard cfg.powerEnabled else { return }

        if prev.isPluggedIn != next.isPluggedIn || prev.isCharging != next.isCharging {
            let pctText = next.percentage.map { "\($0)%" }
            let pctFraction = next.percentage.map { Double($0) / 100.0 }
            let labelKey = next.isCharging
                ? "zhiwei.pulse.charging"
                : (next.isPluggedIn ? "zhiwei.pulse.pluggedIn" : "zhiwei.pulse.onBattery")
            emitPulseIfEnabled(
                id: "zhiwei.power",
                iconName: "batteryCharge",
                label: hostActions.localize(labelKey),
                value: pctText,
                progress: pctFraction,
                tone: next.isCharging ? .emerald : .amber,
                duration: 2.3,
                priority: 26,
                isSensitive: false
            )
        } else if shouldWarnLow, let pct = next.percentage {
            emitPulseIfEnabled(
                id: "zhiwei.power.low",
                iconName: "batteryCharge",
                label: hostActions.localize("zhiwei.pulse.lowBattery"),
                value: "\(pct)%",
                progress: Double(pct) / 100.0,
                tone: .destructive,
                duration: 3.0,
                priority: 30,
                isSensitive: false,
                isUrgent: true
            )
        }
        hostActions.onLiveStateChanged()
    }

    func handleAudioChange(_ next: ZhiweiAudioSnapshot, allowPulse: Bool) {
        let (prev, cfg, scrubbing): (ZhiweiAudioSnapshot, ZhiweiConfiguration, Bool) = lock.withLock {
            let old = audioState
            audioState = next
            revision &+= 1
            return (old, config, isScrubbingVolumeInDeck)
        }
        let effectiveAllowPulse = allowPulse && !scrubbing
        let prevWirelessIDs = Set(prev.outputDevices.filter(\.transport.isWirelessHeadsetOrAudio).map(\.id))
        let newlyConnectedWireless = next.outputDevices.first {
            $0.transport.isWirelessHeadsetOrAudio && !prevWirelessIDs.contains($0.id)
        }
        if cfg.bluetoothEnabled && newlyConnectedWireless != nil {
            let latestBatteries = peripheralBatteryProvider.currentEntries()
            lock.withLock { peripheralBatteries = latestBatteries }
        }

        if effectiveAllowPulse {
            let volumeChanged = abs(prev.outputVolume - next.outputVolume) >= 0.008 || prev.isOutputMuted != next.isOutputMuted
            let outputSwitched = !prev.defaultOutputDeviceID.isEmpty && prev.defaultOutputDeviceID != next.defaultOutputDeviceID
            let micUseChanged = prev.isMicrophoneInUse != next.isMicrophoneInUse
            let micMuteChanged = prev.isMicrophoneMuted != next.isMicrophoneMuted
            let activeWirelessDefault = next.outputDevices.first {
                $0.id == next.defaultOutputDeviceID && $0.transport.isWirelessHeadsetOrAudio
            }

            if cfg.mediaHardwareEnabled && micMuteChanged {
                emitPulseIfEnabled(
                    id: "zhiwei.mic.mute",
                    iconName: next.isMicrophoneMuted ? "microphoneMuted" : "microphone",
                    label: hostActions.localize(next.isMicrophoneMuted ? "zhiwei.pulse.micMuted" : "zhiwei.pulse.micUnmuted"),
                    value: hostActions.localize(next.isMicrophoneMuted ? "zhiwei.wing.mutedShort" : "zhiwei.wing.mic"),
                    progress: nil,
                    tone: next.isMicrophoneMuted ? .destructive : .emerald,
                    duration: 2.0,
                    priority: 28,
                    isSensitive: false,
                    isUrgent: true
                )
            } else if cfg.mediaHardwareEnabled && micUseChanged && next.isMicrophoneInUse {
                emitPulseIfEnabled(
                    id: "zhiwei.mic.live",
                    iconName: next.isMicrophoneMuted ? "microphoneMuted" : "microphone",
                    label: hostActions.localize("zhiwei.pulse.micActive"),
                    value: hostActions.localize(next.isMicrophoneMuted ? "zhiwei.wing.mutedShort" : "zhiwei.wing.mic"),
                    progress: nil,
                    tone: .amber,
                    duration: 2.2,
                    priority: 27,
                    isSensitive: false,
                    isUrgent: true
                )
            } else if cfg.bluetoothEnabled, let wireless = newlyConnectedWireless ?? (outputSwitched ? activeWirelessDefault : nil) {
                headsetProvider.requestRefresh(allowEnhancedBridge: cfg.bluetoothEnhancedBridgeEnabled)
                let (batteries, headsets) = lock.withLock { (peripheralBatteries, connectedHeadsets) }
                if let matched = headsets.first(where: {
                    ZhiweiHeadsetStateReconciler.namesLikelyMatch(wireless.name, $0.name)
                        || ZhiweiHeadsetStateReconciler.namesLikelyMatch(wireless.name, $0.modelName)
                }) {
                    emitHeadsetCardPulse(for: matched, duration: 5.2)
                } else {
                    let merged = ZhiweiHeadsetStateReconciler.mergeForDeck(
                        audioDevices: [wireless],
                        headsets: headsets,
                        peripheralBatteries: batteries
                    ).first
                    let fallbackTelemetry = ZhiweiBluetoothHeadsetTelemetry(
                        id: "audio:\(wireless.id)",
                        address: merged?.address,
                        name: wireless.name,
                        modelName: merged?.modelName,
                        silhouette: merged?.silhouette,
                        isConnected: true,
                        singlePercent: merged?.batteryPercent,
                        leftPercent: merged?.leftPercent,
                        rightPercent: merged?.rightPercent,
                        casePercent: merged?.casePercent,
                        isSingleCharging: merged?.isSingleCharging ?? false,
                        isLeftCharging: merged?.isLeftCharging ?? false,
                        isRightCharging: merged?.isRightCharging ?? false,
                        isCaseCharging: merged?.isCaseCharging ?? false,
                        supportsANC: merged?.supportsANC ?? false,
                        listeningMode: merged?.listeningMode
                    )
                    emitHeadsetCardPulse(for: fallbackTelemetry, duration: 5.2)
                }
            } else if cfg.volumeEnabled && outputSwitched {
                emitPulseIfEnabled(
                    id: "zhiwei.audio.route",
                    iconName: "volume",
                    label: next.defaultOutputDeviceName,
                    value: "\(Int((next.outputVolume * 100).rounded()))%",
                    progress: next.isOutputMuted ? 0 : next.outputVolume,
                    tone: .blue,
                    duration: 2.2,
                    priority: 27,
                    isSensitive: true
                )
            } else if cfg.volumeEnabled && volumeChanged {
                let pct = Int((next.outputVolume * 100).rounded())
                let muted = next.isOutputMuted || pct == 0
                emitPulseIfEnabled(
                    id: "zhiwei.volume",
                    iconName: muted ? "volumeMuted" : "volume",
                    label: hostActions.localize(muted ? "zhiwei.pulse.muted" : "zhiwei.pulse.volume"),
                    value: muted ? hostActions.localize("zhiwei.wing.mutedShort") : "\(pct)%",
                    progress: muted ? 0 : next.outputVolume,
                    tone: muted ? .muted : .blue,
                    duration: 1.6,
                    priority: 28,
                    isSensitive: false
                )
            }
        }
        hostActions.onLiveStateChanged()
    }

    func handlePeripheralBatteriesChange(_ entries: [ZhiweiPeripheralBatteryEntry]) {
        let cfg = lock.withLock { () -> ZhiweiConfiguration in
            peripheralBatteries = entries
            revision &+= 1
            return config
        }
        guard cfg.bluetoothEnabled else { return }
        hostActions.onLiveStateChanged()
    }

    func handleHeadsetsChange(_ next: [ZhiweiBluetoothHeadsetTelemetry], isInitialBaseline: Bool = false) {
        let (prev, cfg): ([ZhiweiBluetoothHeadsetTelemetry], ZhiweiConfiguration) = lock.withLock {
            let old = connectedHeadsets
            connectedHeadsets = next
            revision &+= 1
            return (old, config)
        }
        guard cfg.bluetoothEnabled else { return }
        // Cold-start baseline scan only seeds already-connected devices without popping a surprise card on launch.
        if !isInitialBaseline {
            let prevIDs = Set(prev.map(\.id))
            if let newlyConnected = next.first(where: { !prevIDs.contains($0.id) && $0.isConnected }) {
                emitHeadsetCardPulse(for: newlyConnected, duration: 5.5)
            }
        }
        hostActions.onLiveStateChanged()
    }

    func handleProximityHeadsetCard(_ record: ZhiweiBluetoothHeadsetTelemetry) {
        let cfg = lock.withLock { config }
        guard cfg.bluetoothEnabled && cfg.bluetoothEnhancedBridgeEnabled else { return }
        emitHeadsetCardPulse(for: record, duration: 6.0)
    }

    func emitHeadsetCardPulse(for headset: ZhiweiBluetoothHeadsetTelemetry, duration: Double) {
        let card = headset.makeHeadsetCard()
        let batterySummary: String = {
            let lBolt = headset.isLeftCharging ? "⚡" : ""
            let rBolt = headset.isRightCharging ? "⚡" : ""
            let cBolt = headset.isCaseCharging ? "⚡" : ""
            let sBolt = headset.isSingleCharging ? "⚡" : ""
            if let l = headset.leftPercent, let r = headset.rightPercent {
                if let c = headset.casePercent {
                    return "L\(l)\(lBolt)·R\(r)\(rBolt)·C\(c)\(cBolt)"
                }
                return "L\(l)\(lBolt)·R\(r)\(rBolt)"
            }
            if let l = headset.leftPercent { return "L\(l)%\(lBolt)" }
            if let r = headset.rightPercent { return "R\(r)%\(rBolt)" }
            if let s = headset.singlePercent { return "\(s)%\(sBolt)" }
            if let c = headset.casePercent { return "C\(c)%\(cBolt)" }
            return hostActions.localize("zhiwei.pulse.connectedShort")
        }()
        let progress = card.combinedBudsPercent.map { Double($0) / 100.0 }
        var actions: [IslandTransientPulseAction] = []
        if headset.supportsANC, let address = headset.address, !address.isEmpty {
            actions = [
                IslandTransientPulseAction(
                    id: "off",
                    title: hostActions.localize("zhiwei.headset.anc.off"),
                    iconName: "headphones",
                    actionID: "\(ActionID.headsetListeningModePrefix)\(address)|\(JadeHeadsetListeningMode.off.rawValue)"
                ),
                IslandTransientPulseAction(
                    id: "anc",
                    title: hostActions.localize("zhiwei.headset.anc.noiseCancellation"),
                    iconName: "headphones",
                    actionID: "\(ActionID.headsetListeningModePrefix)\(address)|\(JadeHeadsetListeningMode.anc.rawValue)"
                ),
                IslandTransientPulseAction(
                    id: "transparency",
                    title: hostActions.localize("zhiwei.headset.anc.transparency"),
                    iconName: "headphones",
                    actionID: "\(ActionID.headsetListeningModePrefix)\(address)|\(JadeHeadsetListeningMode.transparency.rawValue)"
                ),
            ]
        }
        emitPulseIfEnabled(
            id: "zhiwei.bluetooth.audio",
            iconName: "headphones",
            label: headset.modelName,
            value: batterySummary,
            progress: progress,
            tone: .blue,
            duration: duration,
            priority: 29,
            isSensitive: true,
            actions: actions,
            headsetCard: card
        )
    }

    func handleNetworkChange(_ next: ZhiweiNetworkSnapshot) {
        let (prev, hadInitial, cfg): (ZhiweiNetworkSnapshot, Bool, ZhiweiConfiguration) = lock.withLock {
            let old = networkState
            let wasInitialized = hasReceivedInitialNetworkSnapshot
            networkState = next
            hasReceivedInitialNetworkSnapshot = true
            revision &+= 1
            return (old, wasInitialized, config)
        }
        guard cfg.networkEnabled else { return }
        if hadInitial && prev != next {
            if prev.isOnline && !next.isOnline {
                emitPulseIfEnabled(
                    id: "zhiwei.network",
                    iconName: "wifiOffline",
                    label: hostActions.localize("zhiwei.pulse.networkOffline"),
                    value: hostActions.localize("zhiwei.wing.offlineShort"),
                    progress: nil,
                    tone: .destructive,
                    duration: 3.0,
                    priority: 29,
                    isSensitive: false,
                    isUrgent: true
                )
            } else if !prev.isOnline && next.isOnline {
                emitPulseIfEnabled(
                    id: "zhiwei.network",
                    iconName: "wifi",
                    label: hostActions.localize("zhiwei.pulse.networkOnline"),
                    value: networkShortLabel(next),
                    progress: nil,
                    tone: .emerald,
                    duration: 2.3,
                    priority: 26,
                    isSensitive: false
                )
            } else if prev.isVPNActive != next.isVPNActive {
                emitPulseIfEnabled(
                    id: "zhiwei.network.vpn",
                    iconName: "shield",
                    label: hostActions.localize(next.isVPNActive ? "zhiwei.pulse.vpnConnected" : "zhiwei.pulse.vpnDisconnected"),
                    value: next.isVPNActive ? "VPN" : hostActions.localize("zhiwei.wing.offShort"),
                    progress: nil,
                    tone: next.isVPNActive ? .emerald : .muted,
                    duration: 2.3,
                    priority: 26,
                    isSensitive: false
                )
            } else if prev.kind != next.kind {
                emitPulseIfEnabled(
                    id: "zhiwei.network.kind",
                    iconName: "wifi",
                    label: networkMediumLabel(next.kind),
                    value: networkShortLabel(next),
                    progress: nil,
                    tone: .blue,
                    duration: 2.2,
                    priority: 24,
                    isSensitive: false
                )
            }
        }
        hostActions.onLiveStateChanged()
    }

    func handleDisplayChange(_ next: ZhiweiDisplaySnapshot) {
        let (prev, cfg): (ZhiweiDisplaySnapshot, ZhiweiConfiguration) = lock.withLock {
            let old = displayState
            displayState = next
            revision &+= 1
            return (old, config)
        }
        guard cfg.displayEnabled else { return }
        let prevExt = prev.externalDisplays.count
        let nextExt = next.externalDisplays.count
        if nextExt > prevExt {
            emitPulseIfEnabled(
                id: "zhiwei.display",
                iconName: "desktop",
                label: hostActions.localize("zhiwei.pulse.displayConnected"),
                value: next.externalDisplays.first?.summaryLabel ?? "\(nextExt)",
                progress: nil,
                tone: .blue,
                duration: 2.6,
                priority: 25,
                isSensitive: false
            )
        } else if nextExt < prevExt {
            emitPulseIfEnabled(
                id: "zhiwei.display",
                iconName: "desktop",
                label: hostActions.localize("zhiwei.pulse.displayDisconnected"),
                value: nextExt > 0 ? "\(nextExt)" : nil,
                progress: nil,
                tone: .muted,
                duration: 2.2,
                priority: 24,
                isSensitive: false
            )
        }
        hostActions.onLiveStateChanged()
    }

    func handleInputChange(_ next: ZhiweiInputSnapshot) {
        let (prev, cfg): (ZhiweiInputSnapshot, ZhiweiConfiguration) = lock.withLock {
            let old = inputState
            inputState = next
            revision &+= 1
            return (old, config)
        }
        guard cfg.inputSourceEnabled else { return }
        if prev.isCapsLockOn != next.isCapsLockOn {
            emitPulseIfEnabled(
                id: "zhiwei.input.caps",
                iconName: "capsLock",
                label: hostActions.localize(next.isCapsLockOn ? "zhiwei.pulse.capsLockOn" : "zhiwei.pulse.capsLockOff"),
                value: next.isCapsLockOn ? "CAPS" : hostActions.localize("zhiwei.wing.offShort"),
                progress: nil,
                tone: next.isCapsLockOn ? .amber : .muted,
                duration: 1.5,
                priority: 25,
                isSensitive: false
            )
        } else if !prev.sourceID.isEmpty && prev.sourceID != next.sourceID {
            emitPulseIfEnabled(
                id: "zhiwei.input.source",
                iconName: "inputMethod",
                label: next.localizedName.isEmpty ? next.shortBadge : next.localizedName,
                value: next.shortBadge,
                progress: nil,
                tone: .blue,
                duration: 1.5,
                priority: 24,
                isSensitive: false
            )
        }
        hostActions.onLiveStateChanged()
    }

    func handleExternalVolumesChange(_ next: [ZhiweiExternalVolumeEntry]) {
        let (prev, cfg): ([ZhiweiExternalVolumeEntry], ZhiweiConfiguration) = lock.withLock {
            let old = externalVolumes
            externalVolumes = next
            cacheVolumeURLsLocked(next)
            revision &+= 1
            return (old, config)
        }
        guard cfg.externalVolumesEnabled else { return }
        let prevIDs = Set(prev.map(\.id))
        let nextIDs = Set(next.map(\.id))
        if let mounted = next.first(where: { !prevIDs.contains($0.id) }) {
            var actions: [IslandTransientPulseAction] = [
                IslandTransientPulseAction(
                    id: "open",
                    title: hostActions.localize("zhiwei.downloads.openShort"),
                    iconName: "folderOpen",
                    actionID: ActionID.volumeOpenPrefix + mounted.id
                )
            ]
            if mounted.isEjectable {
                actions.append(
                    IslandTransientPulseAction(
                        id: "eject",
                        title: hostActions.localize("zhiwei.disk.ejectShort"),
                        iconName: "externalDrive",
                        actionID: ActionID.volumeEjectPrefix + mounted.id
                    )
                )
            }
            emitPulseIfEnabled(
                id: "zhiwei.disk.mounted",
                iconName: "externalDrive",
                label: mounted.name,
                value: hostActions.localize("zhiwei.pulse.diskMounted"),
                progress: nil,
                tone: .blue,
                duration: 5.0,
                priority: 27,
                isSensitive: true,
                actions: actions
            )
        } else if let unmounted = prev.first(where: { !nextIDs.contains($0.id) }) {
            emitPulseIfEnabled(
                id: "zhiwei.disk.ejected",
                iconName: "externalDrive",
                label: unmounted.name,
                value: hostActions.localize("zhiwei.pulse.diskEjected"),
                progress: nil,
                tone: .emerald,
                duration: 2.2,
                priority: 24,
                isSensitive: true
            )
        }
        hostActions.onLiveStateChanged()
    }

    func handleAgentHooksChange(_ next: [ZhiweiAgentHookEntry], generation: UInt64? = nil) {
        let frontmost = hostActions.frontmostAppBundleID()
        let reaction: ZhiweiAgentSessionEngine.Reaction? = lock.withLock {
            guard config.agentHooksEnabled else { return nil }
            if let generation, generation != agentObserverGeneration { return nil }
            let r = agentEngine.syncSnapshotEntries(
                next,
                frontmostBundleID: frontmost,
                suppressWhenFrontmost: config.agentSuppressWhenFrontmost,
                now: Date()
            )
            agentEntries = r.entries
            revision &+= 1
            return r
        }
        guard let reaction else { return }
        applyAgentEngineReaction(reaction)
    }

    func handleAgentHookEvent(_ event: ZhiweiAgentHookEvent, generation: UInt64? = nil) {
        let frontmost = hostActions.frontmostAppBundleID()
        let reaction: ZhiweiAgentSessionEngine.Reaction? = lock.withLock {
            guard config.agentHooksEnabled else { return nil }
            if let generation, generation != agentObserverGeneration { return nil }
            let r = agentEngine.ingest(
                event: event,
                frontmostBundleID: frontmost,
                suppressWhenFrontmost: config.agentSuppressWhenFrontmost,
                now: Date()
            )
            agentEntries = r.entries
            revision &+= 1
            return r
        }
        guard let reaction else { return }
        applyAgentEngineReaction(reaction)
    }

    func handleAgentApprovalCancelled(requestID: String, generation: UInt64? = nil) {
        let reaction: ZhiweiAgentSessionEngine.Reaction? = lock.withLock {
            guard config.agentHooksEnabled else { return nil }
            if let generation, generation != agentObserverGeneration { return nil }
            let r = agentEngine.resolveApproval(requestID: requestID, decision: nil, now: Date())
            agentEntries = r.entries
            revision &+= 1
            return r
        }
        guard let reaction else { return }
        applyAgentEngineReaction(reaction)
    }

    func handleAgentFrontmostAppActivated(bundleID: String?, generation: UInt64? = nil) {
        let reaction: ZhiweiAgentSessionEngine.Reaction? = lock.withLock {
            guard config.agentHooksEnabled else { return nil }
            if let generation, generation != agentObserverGeneration { return nil }
            let r = agentEngine.handleFrontmostAppActivated(bundleID: bundleID, now: Date())
            agentEntries = r.entries
            revision &+= 1
            return r
        }
        guard let reaction else { return }
        if reaction.shouldDismissAgentPulses {
            hostActions.onDismissAgentPulses()
        }
        hostActions.onLiveStateChanged()
    }

    func handleAgentApprovalAction(requestID: String, decision: ZhiweiAgentApprovalDecision) {
        _ = agentHookProvider.respondToApproval(requestID: requestID, decision: decision)
        let reaction: ZhiweiAgentSessionEngine.Reaction = lock.withLock {
            let r = agentEngine.resolveApproval(requestID: requestID, decision: decision, now: Date())
            agentEntries = r.entries
            revision &+= 1
            return r
        }
        if reaction.shouldDismissAgentPulses {
            hostActions.onDismissAgentPulses()
        }
        hostActions.onLiveStateChanged()
    }

    func handleAgentFocusAction(sessionID: String) {
        let target: ZhiweiAgentHookEntry? = lock.withLock {
            agentEngine.session(forID: sessionID) ?? agentEntries.first(where: { $0.id == sessionID })
        }
        guard let target else { return }
        _ = hostActions.activateApplication(target.terminalBundleID, target.terminalName)
        if target.phase == .done || target.phase == .error {
            let reaction = lock.withLock { () -> ZhiweiAgentSessionEngine.Reaction in
                let r = agentEngine.handleFrontmostAppActivated(bundleID: target.terminalBundleID, now: Date())
                agentEntries = r.entries
                revision &+= 1
                return r
            }
            if reaction.shouldDismissAgentPulses {
                hostActions.onDismissAgentPulses()
            }
            hostActions.onLiveStateChanged()
        }
    }

    private func applyAgentEngineReaction(_ reaction: ZhiweiAgentSessionEngine.Reaction) {
        let (active, cfg) = lock.withLock { (isActivated, config) }
        guard active, cfg.agentHooksEnabled else { return }
        dispatchAgentReactionPulses(reaction, config: cfg)
        hostActions.onLiveStateChanged()
    }

    private func dispatchAgentReactionPulses(
        _ reaction: ZhiweiAgentSessionEngine.Reaction,
        config cfgOverride: ZhiweiConfiguration? = nil
    ) {
        let (active, cfg) = lock.withLock { (isActivated, cfgOverride ?? config) }
        guard active, cfg.agentHooksEnabled else { return }

        if let pulseEntry = reaction.pulseEntry {
            let activeCount = max(1, reaction.entries.filter(\.phase.isActiveWork).count)
            emitAgentCardPulse(for: pulseEntry, activeSessionCount: activeCount, chimeEnabled: cfg.completionChimeEnabled)
        } else if reaction.shouldDismissAgentPulses {
            hostActions.onDismissAgentPulses()
        }
    }

    private func emitAgentCardPulse(
        for entry: ZhiweiAgentHookEntry,
        activeSessionCount: Int,
        chimeEnabled: Bool
    ) {
        let projectLabel = entry.projectName ?? entry.agentName
        let canJump = entry.terminalBundleID != nil || entry.terminalName != nil
        let jumpTitle = entry.terminalName ?? hostActions.localize("zhiwei.agent.jumpTerminalShort")
        let canApproveInline = entry.phase == .waitingApproval && entry.pendingApprovalRequestID != nil

        let card = IslandTransientPulseAgentCard(
            sessionID: entry.id,
            requestID: entry.pendingApprovalRequestID,
            agentName: entry.agentName,
            projectName: projectLabel,
            phase: entry.phase,
            riskLevel: entry.riskLevel,
            toolName: entry.toolName,
            detailPreview: entry.summary,
            durationLabel: entry.durationLabel,
            canApproveInline: canApproveInline,
            terminalName: entry.terminalName,
            activeSessionCount: activeSessionCount
        )

        switch entry.phase {
        case .waitingApproval:
            var actions: [IslandTransientPulseAction] = []
            if let reqID = entry.pendingApprovalRequestID {
                actions.append(
                    IslandTransientPulseAction(
                        id: "approve",
                        title: hostActions.localize("zhiwei.agent.approve"),
                        iconName: "check",
                        actionID: ActionID.agentApprovePrefix + reqID
                    )
                )
                actions.append(
                    IslandTransientPulseAction(
                        id: "deny",
                        title: hostActions.localize("zhiwei.agent.deny"),
                        iconName: "xmark",
                        actionID: ActionID.agentDenyPrefix + reqID
                    )
                )
                if canJump {
                    actions.append(
                        IslandTransientPulseAction(
                            id: "focus",
                            title: jumpTitle,
                            iconName: "terminalBridge",
                            actionID: ActionID.agentFocusPrefix + entry.id
                        )
                    )
                }
            } else {
                if canJump {
                    actions.append(
                        IslandTransientPulseAction(
                            id: "focus",
                            title: hostActions.localize("zhiwei.agent.jumpTerminal"),
                            iconName: "terminalBridge",
                            actionID: ActionID.agentFocusPrefix + entry.id
                        )
                    )
                }
                actions.append(
                    IslandTransientPulseAction(
                        id: "dismiss",
                        title: hostActions.localize("zhiwei.agent.ignore"),
                        iconName: "xmark",
                        actionID: ActionID.agentDismiss
                    )
                )
            }
            emitPulseIfEnabled(
                id: "zhiwei.agent.waiting",
                iconName: "agentBot",
                label: entry.summary ?? projectLabel,
                value: hostActions.localize("zhiwei.agent.waitingShort"),
                progress: entry.progress,
                tone: .amber,
                duration: canApproveInline ? 118.0 : 6.0,
                priority: 32,
                isSensitive: true,
                isUrgent: true,
                actions: actions,
                agentCard: card
            )
            if chimeEnabled {
                hostActions.playCompletionFeedback()
            }
        case .done:
            var actions: [IslandTransientPulseAction] = []
            if canJump {
                actions.append(
                    IslandTransientPulseAction(
                        id: "focus",
                        title: hostActions.localize("zhiwei.agent.jumpTerminal"),
                        iconName: "terminalBridge",
                        actionID: ActionID.agentFocusPrefix + entry.id
                    )
                )
            }
            actions.append(
                IslandTransientPulseAction(
                    id: "dismiss",
                    title: hostActions.localize("zhiwei.agent.close"),
                    iconName: "xmark",
                    actionID: ActionID.agentDismiss
                )
            )
            emitPulseIfEnabled(
                id: "zhiwei.agent.done",
                iconName: "agentBot",
                label: entry.summary ?? projectLabel,
                value: entry.durationLabel ?? hostActions.localize("zhiwei.agent.doneShort"),
                progress: 1.0,
                tone: .emerald,
                duration: 5.2,
                priority: 30,
                isSensitive: true,
                isUrgent: true,
                actions: actions,
                agentCard: card
            )
            if chimeEnabled {
                hostActions.playCompletionFeedback()
            }
        case .error:
            var actions: [IslandTransientPulseAction] = []
            if canJump {
                actions.append(
                    IslandTransientPulseAction(
                        id: "focus",
                        title: hostActions.localize("zhiwei.agent.jumpTerminal"),
                        iconName: "terminalBridge",
                        actionID: ActionID.agentFocusPrefix + entry.id
                    )
                )
            }
            actions.append(
                IslandTransientPulseAction(
                    id: "dismiss",
                    title: hostActions.localize("zhiwei.agent.close"),
                    iconName: "xmark",
                    actionID: ActionID.agentDismiss
                )
            )
            emitPulseIfEnabled(
                id: "zhiwei.agent.error",
                iconName: "agentBot",
                label: entry.summary ?? projectLabel,
                value: hostActions.localize("zhiwei.agent.errorShort"),
                progress: nil,
                tone: .destructive,
                duration: 6.0,
                priority: 31,
                isSensitive: true,
                isUrgent: true,
                actions: actions,
                agentCard: card
            )
            if chimeEnabled {
                hostActions.playCompletionFeedback()
            }
        case .thinking, .tool, .idle:
            break
        }
    }

    func handleScreenShareChange(_ next: ZhiweiScreenShareSnapshot) {
        let changed = lock.withLock {
            guard isActivated, activeObservers.contains(.screenShare),
                  config.autoMistOnScreenShareEnabled, screenShareState != next else { return false }
            screenShareState = next
            revision &+= 1
            return true
        }
        guard changed else { return }
        if reconcileAutomaticMist() {
            emitPulseIfEnabled(
                id: "zhiwei.screenshare.mist",
                iconName: "mistVeil",
                label: hostActions.localize("zhiwei.pulse.screenShareAutoMist"),
                value: hostActions.localize("zhiwei.wing.mistOnShort"),
                progress: nil,
                tone: .amber,
                duration: 3.0,
                priority: 30,
                isSensitive: false,
                isUrgent: true
            )
        }
        hostActions.onLiveStateChanged()
    }
}
