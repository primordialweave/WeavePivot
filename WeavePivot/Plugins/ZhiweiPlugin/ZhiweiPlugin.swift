import Foundation
import os
import WeaveKernelCore
import WeavePluginKit

/// 知微 (`WeaveZhiweiPlugin`) — Built-in System Live Activities & Focus Pulse plugin (`ADR-034`).
///
/// Phase 1 strictly uses 100% public macOS APIs (zero private frameworks, zero hardware key interception,
/// zero idle polling, zero sibling plugin coupling):
/// 1. Power / Charging / Low Battery / Low Power Mode (`IOKit.ps`)
/// 2. Output Volume Observation & Audio Device Switching (`CoreAudio`)
/// 3. System-Wide Camera & Microphone In-Use Detection + One-Click Global Mic Mute (`CoreMediaIO` / `CoreAudio`)
/// 4. Browser Downloads Live Progress (`~/Downloads` read-only `DispatchSource`: Safari `.download/Info.plist` + Chromium/Firefox partials)
/// 5. Timers, Stopwatch & Pomodoro (`ContinuousClock` + cancellable Swift `Task`)
public final class WeaveZhiweiPlugin: @unchecked Sendable,
    WeavePlugin,
    IslandWidgetContributing,
    SettingsContributing,
    PluginSettingsObserving,
    QuickCommandContributing,
    QuickCommandExecuting,
    ShortcutContributing,
    ShortcutExecuting,
    DiagnosticContributing
{
    public static let pluginID = BuiltInPluginID.zhiwei
    public static let widgetID = "builtin.zhiwei.live"
    static let logger = Logger(subsystem: "com.willxue.pw.weavepivot", category: "ZhiweiPlugin")

    public enum SettingKey {
        public static let powerEnabled = "powerEnabled"
        public static let mediaHardwareEnabled = "mediaHardwareEnabled"
        public static let volumeEnabled = "volumeEnabled"
        public static let brightnessEnabled = "brightnessEnabled"
        public static let downloadsEnabled = "downloadsEnabled"
        public static let timerEnabled = "timerEnabled"
        public static let bluetoothEnabled = "bluetoothEnabled"
        public static let bluetoothEnhancedBridgeEnabled = "bluetoothEnhancedBridgeEnabled"
        public static let networkEnabled = "networkEnabled"
        public static let displayEnabled = "displayEnabled"
        public static let inputSourceEnabled = "inputSourceEnabled"
        public static let externalVolumesEnabled = "externalVolumesEnabled"
        public static let agentHooksEnabled = "agentHooksEnabled"
        public static let agentInlineApprovalEnabled = "agentInlineApprovalEnabled"
        public static let agentSuppressWhenFrontmost = "agentSuppressWhenFrontmost"
        public static let autoMistOnScreenShareEnabled = "autoMistOnScreenShareEnabled"
        public static let focusQuietEnabled = "focusQuietEnabled"
        public static let completionChimeEnabled = "completionChimeEnabled"
        public static let finderCopyProgressEnabled = "finderCopyProgressEnabled"
        public static let volumeKeyHudTakeoverEnabled = "volumeKeyHudTakeoverEnabled"
        public static let transientPulsesEnabled = "transientPulsesEnabled"
        public static let lowBatteryThreshold = "lowBatteryThreshold"
        public static let pomodoroMinutes = "pomodoroMinutes"
        public static let shortBreakMinutes = "shortBreakMinutes"
    }

    public enum ActionID {
        public static let openCompartment = "zhiwei.openCompartment"
        public static let refresh = "zhiwei.refresh"
        public static let timerToggle = "zhiwei.timer.toggle"
        public static let timerReset = "zhiwei.timer.reset"
        public static let timerModePrefix = "zhiwei.timer.mode:"
        public static let timerPresetPrefix = "zhiwei.timer.preset:"
        public static let micToggleMute = "zhiwei.mic.toggleMute"
        public static let volumeDown = "zhiwei.volume.down"
        public static let volumeUp = "zhiwei.volume.up"
        public static let volumeToggleMute = "zhiwei.volume.toggleMute"
        public static let volumeSetPrefix = "zhiwei.volume.set:"
        public static let brightnessSetPrefix = "zhiwei.brightness.set:"
        public static let selectAudioOutputPrefix = "zhiwei.audio.select:"
        public static let downloadOpenPrefix = "zhiwei.download.open:"
        public static let downloadRevealPrefix = "zhiwei.download.reveal:"
        public static let downloadCollectPrefix = "zhiwei.download.collect:"
        public static let downloadBatchRevealPrefix = "zhiwei.download.batchReveal:"
        public static let downloadBatchCollectPrefix = "zhiwei.download.batchCollect:"
        public static let downloadClear = "zhiwei.download.clear"
        public static let volumeOpenPrefix = "zhiwei.disk.open:"
        public static let volumeEjectPrefix = "zhiwei.disk.eject:"
        public static let copyAgentHook = "zhiwei.agent.copyHook"
        public static let agentClear = "zhiwei.agent.clear"
        public static let agentApprovePrefix = "zhiwei.agent.approve:"
        public static let agentDenyPrefix = "zhiwei.agent.deny:"
        public static let agentFocusPrefix = "zhiwei.agent.focus:"
        public static let agentDismiss = "zhiwei.agent.dismiss"
        public static let focusQuietToggle = "zhiwei.focusQuiet.toggle"
        public static let headsetListeningModePrefix = "zhiwei.headset.anc:"
    }

    public let manifest: PluginManifest

    public let islandWidgets: [IslandWidgetDescriptor] = [
        IslandWidgetDescriptor(
            id: WeaveZhiweiPlugin.widgetID,
            pluginID: WeaveZhiweiPlugin.pluginID,
            displayNameKey: "zhiwei.widget.title",
            iconName: "zhiweiPulse",
            supportedSizes: [.small1x1, .wide2x1, .tall1x2, .canvas2x2],
            defaultSize: .wide2x1,
            placement: .both,
            supportsDormantLiveWing: true,
            preferredCompartmentWidth: 648,
            preferredCompartmentHeight: 186,
            order: 15
        )
    ]

    public let quickCommands: [QuickCommandDescriptor] = [
        QuickCommandDescriptor(
            id: ActionID.openCompartment,
            titleKey: "zhiwei.cmd.openCompartment",
            iconSystemName: "zhiweiPulse"
        ),
        QuickCommandDescriptor(
            id: ActionID.micToggleMute,
            titleKey: "zhiwei.cmd.toggleMicMute",
            iconSystemName: "microphoneMuted"
        ),
        QuickCommandDescriptor(
            id: ActionID.timerToggle,
            titleKey: "zhiwei.cmd.toggleTimer",
            iconSystemName: "stopwatch"
        ),
        QuickCommandDescriptor(
            id: ActionID.focusQuietToggle,
            titleKey: "zhiwei.cmd.toggleFocusQuiet",
            iconSystemName: "focusQuiet"
        ),
        QuickCommandDescriptor(
            id: ActionID.copyAgentHook,
            titleKey: "zhiwei.cmd.copyAgentHook",
            iconSystemName: "agentBot"
        ),
    ]

    public let shortcutDescriptors: [PluginShortcutDescriptor] = [
        PluginShortcutDescriptor(
            id: ActionID.micToggleMute,
            ownerPluginID: WeaveZhiweiPlugin.pluginID,
            titleKey: "zhiwei.shortcut.toggleMicMute",
            scope: .global
        ),
        PluginShortcutDescriptor(
            id: ActionID.timerToggle,
            ownerPluginID: WeaveZhiweiPlugin.pluginID,
            titleKey: "zhiwei.shortcut.toggleTimer",
            scope: .global
        ),
    ]

    public let settingsDescriptor = PluginSettingsDescriptor(
        pluginID: WeaveZhiweiPlugin.pluginID,
        titleKey: "zhiwei.plugin.title",
        iconName: "zhiweiPulse",
        order: 36,
        presentation: .declarative(
            PluginSettingsSchema(
                schemaVersion: 1,
                sections: [
                    PluginSettingSection(
                        id: "zhiwei.alerts",
                        titleKey: "zhiwei.settings.alertsSection",
                        fields: [
                            PluginSettingField(
                                id: SettingKey.transientPulsesEnabled,
                                titleKey: "zhiwei.settings.transientPulses",
                                control: .toggle(defaultValue: true)
                            ),
                            PluginSettingField(
                                id: SettingKey.focusQuietEnabled,
                                titleKey: "zhiwei.settings.focusQuiet",
                                control: .toggle(defaultValue: false),
                                visibleWhen: PluginSettingVisibilityCondition(
                                    fieldID: SettingKey.transientPulsesEnabled,
                                    matchingValues: ["true"]
                                )
                            ),
                            PluginSettingField(
                                id: SettingKey.completionChimeEnabled,
                                titleKey: "zhiwei.settings.completionChime",
                                control: .toggle(defaultValue: true)
                            ),
                        ]
                    ),
                    PluginSettingSection(
                        id: "zhiwei.devices",
                        titleKey: "zhiwei.settings.devicesSection",
                        fields: [
                            PluginSettingField(
                                id: SettingKey.powerEnabled,
                                titleKey: "zhiwei.settings.power",
                                control: .toggle(defaultValue: true)
                            ),
                            PluginSettingField(
                                id: SettingKey.lowBatteryThreshold,
                                titleKey: "zhiwei.settings.lowBatteryThreshold",
                                control: .dropdown(
                                    options: [
                                        PluginSettingOption(id: "10", titleKey: "zhiwei.settings.threshold.10"),
                                        PluginSettingOption(id: "15", titleKey: "zhiwei.settings.threshold.15"),
                                        PluginSettingOption(id: "20", titleKey: "zhiwei.settings.threshold.20"),
                                    ],
                                    defaultOptionID: "20"
                                ),
                                visibleWhen: PluginSettingVisibilityCondition(
                                    fieldID: SettingKey.powerEnabled,
                                    matchingValues: ["true"]
                                )
                            ),
                            PluginSettingField(
                                id: SettingKey.volumeEnabled,
                                titleKey: "zhiwei.settings.volume",
                                control: .toggle(defaultValue: true)
                            ),
                            PluginSettingField(
                                id: SettingKey.brightnessEnabled,
                                titleKey: "zhiwei.settings.brightness",
                                control: .toggle(defaultValue: true)
                            ),
                            PluginSettingField(
                                id: SettingKey.bluetoothEnabled,
                                titleKey: "zhiwei.settings.bluetooth",
                                control: .toggle(defaultValue: true)
                            ),
                            PluginSettingField(
                                id: SettingKey.bluetoothEnhancedBridgeEnabled,
                                titleKey: "zhiwei.settings.bluetoothEnhancedBridge",
                                control: .toggle(defaultValue: false),
                                visibleWhen: PluginSettingVisibilityCondition(
                                    fieldID: SettingKey.bluetoothEnabled,
                                    matchingValues: ["true"]
                                )
                            ),
                            PluginSettingField(
                                id: SettingKey.mediaHardwareEnabled,
                                titleKey: "zhiwei.settings.mediaHardware",
                                control: .toggle(defaultValue: true)
                            ),
                            PluginSettingField(
                                id: SettingKey.networkEnabled,
                                titleKey: "zhiwei.settings.network",
                                control: .toggle(defaultValue: true)
                            ),
                            PluginSettingField(
                                id: SettingKey.displayEnabled,
                                titleKey: "zhiwei.settings.display",
                                control: .toggle(defaultValue: true)
                            ),
                            PluginSettingField(
                                id: SettingKey.inputSourceEnabled,
                                titleKey: "zhiwei.settings.inputSource",
                                control: .toggle(defaultValue: true)
                            ),
                            PluginSettingField(
                                id: SettingKey.externalVolumesEnabled,
                                titleKey: "zhiwei.settings.externalVolumes",
                                control: .toggle(defaultValue: true)
                            ),
                        ]
                    ),
                    PluginSettingSection(
                        id: "zhiwei.productivity",
                        titleKey: "zhiwei.settings.productivitySection",
                        fields: [
                            PluginSettingField(
                                id: SettingKey.timerEnabled,
                                titleKey: "zhiwei.settings.timer",
                                control: .toggle(defaultValue: true)
                            ),
                            PluginSettingField(
                                id: SettingKey.pomodoroMinutes,
                                titleKey: "zhiwei.settings.pomodoroMinutes",
                                control: .dropdown(
                                    options: [
                                        PluginSettingOption(id: "15", titleKey: "zhiwei.settings.minutes.15"),
                                        PluginSettingOption(id: "25", titleKey: "zhiwei.settings.minutes.25"),
                                        PluginSettingOption(id: "30", titleKey: "zhiwei.settings.minutes.30"),
                                        PluginSettingOption(id: "45", titleKey: "zhiwei.settings.minutes.45"),
                                    ],
                                    defaultOptionID: "25"
                                ),
                                visibleWhen: PluginSettingVisibilityCondition(
                                    fieldID: SettingKey.timerEnabled,
                                    matchingValues: ["true"]
                                )
                            ),
                            PluginSettingField(
                                id: SettingKey.shortBreakMinutes,
                                titleKey: "zhiwei.settings.shortBreakMinutes",
                                control: .dropdown(
                                    options: [
                                        PluginSettingOption(id: "5", titleKey: "zhiwei.settings.minutes.5"),
                                        PluginSettingOption(id: "10", titleKey: "zhiwei.settings.minutes.10"),
                                    ],
                                    defaultOptionID: "5"
                                ),
                                visibleWhen: PluginSettingVisibilityCondition(
                                    fieldID: SettingKey.timerEnabled,
                                    matchingValues: ["true"]
                                )
                            ),
                            PluginSettingField(
                                id: SettingKey.downloadsEnabled,
                                titleKey: "zhiwei.settings.downloads",
                                control: .toggle(defaultValue: false)
                            ),
                            PluginSettingField(
                                id: SettingKey.finderCopyProgressEnabled,
                                titleKey: "zhiwei.settings.finderCopyProgress",
                                control: .toggle(defaultValue: false)
                            ),
                            PluginSettingField(
                                id: SettingKey.agentHooksEnabled,
                                titleKey: "zhiwei.settings.agentHooks",
                                control: .toggle(defaultValue: true)
                            ),
                            PluginSettingField(
                                id: SettingKey.agentInlineApprovalEnabled,
                                titleKey: "zhiwei.settings.agentInlineApproval",
                                control: .toggle(defaultValue: true),
                                visibleWhen: PluginSettingVisibilityCondition(
                                    fieldID: SettingKey.agentHooksEnabled,
                                    matchingValues: ["true"]
                                )
                            ),
                            PluginSettingField(
                                id: SettingKey.agentSuppressWhenFrontmost,
                                titleKey: "zhiwei.settings.agentSuppressFrontmost",
                                control: .toggle(defaultValue: true),
                                visibleWhen: PluginSettingVisibilityCondition(
                                    fieldID: SettingKey.agentHooksEnabled,
                                    matchingValues: ["true"]
                                )
                            ),
                        ]
                    ),
                    PluginSettingSection(
                        id: "zhiwei.automation",
                        titleKey: "zhiwei.settings.automationSection",
                        fields: [
                            PluginSettingField(
                                id: SettingKey.autoMistOnScreenShareEnabled,
                                titleKey: "zhiwei.settings.autoMistOnScreenShare",
                                control: .toggle(defaultValue: true)
                            ),
                            PluginSettingField(
                                id: SettingKey.volumeKeyHudTakeoverEnabled,
                                titleKey: "zhiwei.settings.volumeKeyHudTakeover",
                                control: .toggle(defaultValue: false)
                            ),
                        ]
                    ),
                ]
            )
        )
    )

    enum ObserverKind: Hashable {
        case power
        case audio
        case bluetooth
        case network
        case display
        case input
        case externalVolumes
        case agentHooks
        case screenShare
        case finderCopy
        case brightness
        case volumeKeyHud
        case camera
        case downloads
        case timer
    }

    let powerProvider: any ZhiweiPowerProviding
    let audioProvider: any ZhiweiAudioProviding
    let cameraProvider: any ZhiweiCameraProviding
    let downloadProvider: any ZhiweiDownloadProviding
    let peripheralBatteryProvider: any ZhiweiPeripheralBatteryProviding
    let headsetProvider: any ZhiweiBluetoothHeadsetProviding
    let networkProvider: any ZhiweiNetworkProviding
    let displayProvider: any ZhiweiDisplayProviding
    let inputProvider: any ZhiweiInputProviding
    let externalVolumeProvider: any ZhiweiExternalVolumeProviding
    let agentHookProvider: any ZhiweiAgentHookProviding
    let screenShareProvider: any ZhiweiScreenShareProviding
    let finderCopyProvider: any ZhiweiFinderCopyProviding
    let brightnessProvider: any ZhiweiBrightnessProviding
    let volumeKeyInterceptor: any ZhiweiHardwareVolumeKeyIntercepting
    let timerController: ZhiweiTimerController
    let hostActions: ZhiweiPluginHostActions

    let lock = NSLock()
    var isActivated = false
    var settingsBroker: (any PluginSettingsBroker)?
    var activeObservers: Set<ObserverKind> = []
    var activeBluetoothEnhancedMode = false
    var bluetoothEnhancedAwaitingAuth = false
    var activeAgentApprovalMode = false
    var agentObserverGeneration: UInt64 = 0
    var agentEngine = ZhiweiAgentSessionEngine()
    var config: ZhiweiConfiguration = .defaults
    var powerState = ZhiweiPowerSnapshot()
    var audioState = ZhiweiAudioSnapshot()
    var cameraState = ZhiweiCameraSnapshot()
    var downloadEntries: [ZhiweiDownloadEntry] = []
    var finderCopyEntries: [ZhiweiDownloadEntry] = []
    var brightnessState = ZhiweiBrightnessSnapshot()
    var peripheralBatteries: [ZhiweiPeripheralBatteryEntry] = []
    var connectedHeadsets: [ZhiweiBluetoothHeadsetTelemetry] = []
    var networkState = ZhiweiNetworkSnapshot()
    var hasReceivedInitialNetworkSnapshot = false
    var displayState = ZhiweiDisplaySnapshot()
    var inputState = ZhiweiInputSnapshot()
    var externalVolumes: [ZhiweiExternalVolumeEntry] = []
    var agentEntries: [ZhiweiAgentHookEntry] = []
    var screenShareState = ZhiweiScreenShareSnapshot()
    var ownsAutomaticMist = false
    var systemFocusFilter = ZhiweiSystemFocusFilterState()
    var recentDownloadURLsByID: [String: URL] = [:]
    var recentDownloadIDOrder: [String] = []
    var recentVolumeURLsByID: [String: URL] = [:]
    var pulseCoalescer = ZhiweiPulseCoalescer()
    var uptimeNow: @Sendable () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    var revision: UInt64 = 1
    var lowBatteryAlertedForDrainCycle = false
    var isScrubbingVolumeInDeck = false

    public init(
        powerProvider: any ZhiweiPowerProviding = LiveIOKitPowerProvider(),
        audioProvider: any ZhiweiAudioProviding = LiveCoreAudioProvider(),
        cameraProvider: any ZhiweiCameraProviding = LiveCoreMediaIOCameraProvider(),
        downloadProvider: any ZhiweiDownloadProviding = LiveDownloadsMonitorProvider(),
        peripheralBatteryProvider: any ZhiweiPeripheralBatteryProviding = LiveIOKitPeripheralBatteryProvider(),
        headsetProvider: any ZhiweiBluetoothHeadsetProviding = LiveBluetoothHeadsetProvider(),
        networkProvider: any ZhiweiNetworkProviding = LiveNetworkPathProvider(),
        displayProvider: any ZhiweiDisplayProviding = LiveDisplayConfigProvider(),
        inputProvider: any ZhiweiInputProviding = LiveInputAndCapsLockProvider(),
        externalVolumeProvider: any ZhiweiExternalVolumeProviding = LiveDiskArbitrationVolumeProvider(),
        agentHookProvider: any ZhiweiAgentHookProviding = LiveAgentHookProvider(),
        screenShareProvider: any ZhiweiScreenShareProviding = LiveScreenShareProvider(),
        finderCopyProvider: any ZhiweiFinderCopyProviding = LiveFinderCopyProgressProvider(),
        brightnessProvider: any ZhiweiBrightnessProviding = LiveDisplayBrightnessProvider(),
        volumeKeyInterceptor: any ZhiweiHardwareVolumeKeyIntercepting = LiveHardwareVolumeKeyInterceptor(),
        timerController: ZhiweiTimerController = ZhiweiTimerController(),
        hostActions: ZhiweiPluginHostActions = ZhiweiPluginHostActions(),
        uptimeNow: @escaping @Sendable () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    ) {
        self.powerProvider = powerProvider
        self.audioProvider = audioProvider
        self.cameraProvider = cameraProvider
        self.downloadProvider = downloadProvider
        self.peripheralBatteryProvider = peripheralBatteryProvider
        self.headsetProvider = headsetProvider
        self.networkProvider = networkProvider
        self.displayProvider = displayProvider
        self.inputProvider = inputProvider
        self.externalVolumeProvider = externalVolumeProvider
        self.agentHookProvider = agentHookProvider
        self.screenShareProvider = screenShareProvider
        self.finderCopyProvider = finderCopyProvider
        self.brightnessProvider = brightnessProvider
        self.volumeKeyInterceptor = volumeKeyInterceptor
        self.timerController = timerController
        self.hostActions = hostActions
        self.uptimeNow = uptimeNow
        self.manifest = PluginManifest(
            id: Self.pluginID,
            displayNameKey: "zhiwei.plugin.title",
            summaryKey: "zhiwei.plugin.summary",
            iconName: "zhiweiPulse",
            author: "Primordial Weave",
            category: .productivity,
            license: "Proprietary",
            version: "1.0.0",
            minKernelVersion: "0.1.0",
            minMacOSVersion: "26.0.0",
            tier: .builtInCore,
            trustLevel: .builtInCore,
            requiredCapabilities: [],
            optionalCapabilities: [.accessibilityEventPost],
            activationEvents: [.onLaunch],
            canDisable: true
        )
    }

    deinit {
        powerProvider.stopObserving()
        audioProvider.stopObserving()
        cameraProvider.stopObserving()
        downloadProvider.stopObserving()
        peripheralBatteryProvider.stopObserving()
        headsetProvider.stopObserving()
        networkProvider.stopObserving()
        displayProvider.stopObserving()
        inputProvider.stopObserving()
        externalVolumeProvider.stopObserving()
        agentHookProvider.stopObserving()
        screenShareProvider.stopObserving()
        finderCopyProvider.stopObserving()
        brightnessProvider.stopObserving()
        volumeKeyInterceptor.stopIntercepting()
        timerController.stop()
    }

    // MARK: - WeavePlugin Lifecycle

    public func activate(context: PluginContext) async throws {
        let loaded = await loadConfiguration(from: context.services)
        lock.withLock {
            settingsBroker = context.services?.settings
            config = loaded
            isActivated = true
            lowBatteryAlertedForDrainCycle = false
            revision &+= 1
        }
        timerController.updateDurations(
            workMinutes: loaded.pomodoroMinutes,
            breakMinutes: loaded.shortBreakMinutes
        )
        reconcileObservers()
        hostActions.onLiveStateChanged()
        Self.logger.debug("WeaveZhiweiPlugin activated")
    }

    public func deactivate() async {
        lock.withLock {
            isActivated = false
            settingsBroker = nil
            activeObservers.removeAll()
            activeBluetoothEnhancedMode = false
            bluetoothEnhancedAwaitingAuth = false
            activeAgentApprovalMode = false
            agentObserverGeneration &+= 1
            _ = agentEngine.clearAll()
            agentEntries = []
            hasReceivedInitialNetworkSnapshot = false
            revision &+= 1
        }
        powerProvider.stopObserving()
        audioProvider.stopObserving()
        cameraProvider.stopObserving()
        downloadProvider.stopObserving()
        peripheralBatteryProvider.stopObserving()
        headsetProvider.stopObserving()
        networkProvider.stopObserving()
        displayProvider.stopObserving()
        inputProvider.stopObserving()
        externalVolumeProvider.stopObserving()
        agentHookProvider.stopObserving()
        screenShareProvider.stopObserving()
        finderCopyProvider.stopObserving()
        brightnessProvider.stopObserving()
        volumeKeyInterceptor.stopIntercepting()
        reconcileAutomaticMist()
        timerController.setObserver(nil)
        timerController.stop()
        hostActions.onDismissTransientPulses()
        hostActions.onLiveStateChanged()
        Self.logger.debug("WeaveZhiweiPlugin deactivated")
    }

    /// Re-evaluates permission-gated observers (Accessibility `CGEventTap` HUD takeover and
    /// enhanced Bluetooth headset telemetry) after live OS permission state changes without
    /// restarting unrelated observers.
    public func refreshAfterPermissionChange() {
        let (active, cfg, needsBluetoothReattach) = lock.withLock {
            (isActivated, config, activeObservers.contains(.bluetooth) && bluetoothEnhancedAwaitingAuth)
        }
        guard active else { return }
        var didChange = false

        if needsBluetoothReattach && cfg.bluetoothEnabled && cfg.bluetoothEnhancedBridgeEnabled && headsetProvider.isEnhancedBridgeAuthorized {
            lock.withLock {
                bluetoothEnhancedAwaitingAuth = false
                revision &+= 1
            }
            headsetProvider.startObserving(
                enhancedMode: true,
                requestAuthorizationIfNeeded: false,
                onHeadsetsChanged: { [weak self] headsets, isInitialBaseline in
                    self?.handleHeadsetsChange(headsets, isInitialBaseline: isInitialBaseline)
                },
                onProximityCard: { [weak self] record in
                    self?.handleProximityHeadsetCard(record)
                }
            )
            didChange = true
        }

        let wantsTap = cfg.volumeKeyHudTakeoverEnabled && (cfg.volumeEnabled || cfg.brightnessEnabled)
        if wantsTap && !volumeKeyInterceptor.isTapActive {
            let started = volumeKeyInterceptor.startIntercepting(
                shouldConsume: { [weak self] cmd in
                    self?.shouldConsumeHardwareKey(cmd) ?? false
                },
                onCommand: { [weak self] cmd in
                    self?.handleHardwareVolumeKey(cmd)
                }
            )
            if started {
                lock.withLock {
                    activeObservers.insert(.volumeKeyHud)
                    revision &+= 1
                }
                didChange = true
            }
        }
        if didChange {
            hostActions.onLiveStateChanged()
        }
    }

    // MARK: - PluginSettingsObserving

    public func handleSettingChanged(key: String, value: PluginSettingValue?) async {
        let defaults = ZhiweiConfiguration.defaults
        let updated: ZhiweiConfiguration = lock.withLock {
            var next = config
            switch key {
            case SettingKey.powerEnabled:
                if case .bool(let flag) = value { next.powerEnabled = flag } else if value == nil { next.powerEnabled = defaults.powerEnabled }
            case SettingKey.mediaHardwareEnabled:
                if case .bool(let flag) = value { next.mediaHardwareEnabled = flag } else if value == nil { next.mediaHardwareEnabled = defaults.mediaHardwareEnabled }
            case SettingKey.volumeEnabled:
                if case .bool(let flag) = value { next.volumeEnabled = flag } else if value == nil { next.volumeEnabled = defaults.volumeEnabled }
            case SettingKey.brightnessEnabled:
                if case .bool(let flag) = value { next.brightnessEnabled = flag } else if value == nil { next.brightnessEnabled = defaults.brightnessEnabled }
            case SettingKey.downloadsEnabled:
                if case .bool(let flag) = value { next.downloadsEnabled = flag } else if value == nil { next.downloadsEnabled = defaults.downloadsEnabled }
            case SettingKey.timerEnabled:
                if case .bool(let flag) = value { next.timerEnabled = flag } else if value == nil { next.timerEnabled = defaults.timerEnabled }
            case SettingKey.bluetoothEnabled:
                if case .bool(let flag) = value { next.bluetoothEnabled = flag } else if value == nil { next.bluetoothEnabled = defaults.bluetoothEnabled }
            case SettingKey.bluetoothEnhancedBridgeEnabled:
                if case .bool(let flag) = value { next.bluetoothEnhancedBridgeEnabled = flag } else if value == nil { next.bluetoothEnhancedBridgeEnabled = defaults.bluetoothEnhancedBridgeEnabled }
            case SettingKey.networkEnabled:
                if case .bool(let flag) = value { next.networkEnabled = flag } else if value == nil { next.networkEnabled = defaults.networkEnabled }
            case SettingKey.displayEnabled:
                if case .bool(let flag) = value { next.displayEnabled = flag } else if value == nil { next.displayEnabled = defaults.displayEnabled }
            case SettingKey.inputSourceEnabled:
                if case .bool(let flag) = value { next.inputSourceEnabled = flag } else if value == nil { next.inputSourceEnabled = defaults.inputSourceEnabled }
            case SettingKey.externalVolumesEnabled:
                if case .bool(let flag) = value { next.externalVolumesEnabled = flag } else if value == nil { next.externalVolumesEnabled = defaults.externalVolumesEnabled }
            case SettingKey.agentHooksEnabled:
                if case .bool(let flag) = value { next.agentHooksEnabled = flag } else if value == nil { next.agentHooksEnabled = defaults.agentHooksEnabled }
            case SettingKey.agentInlineApprovalEnabled:
                if case .bool(let flag) = value { next.agentInlineApprovalEnabled = flag } else if value == nil { next.agentInlineApprovalEnabled = defaults.agentInlineApprovalEnabled }
            case SettingKey.agentSuppressWhenFrontmost:
                if case .bool(let flag) = value { next.agentSuppressWhenFrontmost = flag } else if value == nil { next.agentSuppressWhenFrontmost = defaults.agentSuppressWhenFrontmost }
            case SettingKey.autoMistOnScreenShareEnabled:
                if case .bool(let flag) = value { next.autoMistOnScreenShareEnabled = flag } else if value == nil { next.autoMistOnScreenShareEnabled = defaults.autoMistOnScreenShareEnabled }
            case SettingKey.focusQuietEnabled:
                if case .bool(let flag) = value { next.focusQuietEnabled = flag } else if value == nil { next.focusQuietEnabled = defaults.focusQuietEnabled }
            case SettingKey.completionChimeEnabled:
                if case .bool(let flag) = value { next.completionChimeEnabled = flag } else if value == nil { next.completionChimeEnabled = defaults.completionChimeEnabled }
            case SettingKey.finderCopyProgressEnabled:
                if case .bool(let flag) = value { next.finderCopyProgressEnabled = flag } else if value == nil { next.finderCopyProgressEnabled = defaults.finderCopyProgressEnabled }
            case SettingKey.volumeKeyHudTakeoverEnabled:
                if case .bool(let flag) = value { next.volumeKeyHudTakeoverEnabled = flag } else if value == nil { next.volumeKeyHudTakeoverEnabled = defaults.volumeKeyHudTakeoverEnabled }
            case SettingKey.transientPulsesEnabled:
                if case .bool(let flag) = value { next.transientPulsesEnabled = flag } else if value == nil { next.transientPulsesEnabled = defaults.transientPulsesEnabled }
            case SettingKey.lowBatteryThreshold:
                if case .string(let raw) = value, let num = Int(raw) {
                    next.lowBatteryThreshold = min(35, max(5, num))
                } else if value == nil {
                    next.lowBatteryThreshold = defaults.lowBatteryThreshold
                }
            case SettingKey.pomodoroMinutes:
                if case .string(let raw) = value, let num = Int(raw) {
                    next.pomodoroMinutes = min(90, max(5, num))
                } else if value == nil {
                    next.pomodoroMinutes = defaults.pomodoroMinutes
                }
            case SettingKey.shortBreakMinutes:
                if case .string(let raw) = value, let num = Int(raw) {
                    next.shortBreakMinutes = min(30, max(1, num))
                } else if value == nil {
                    next.shortBreakMinutes = defaults.shortBreakMinutes
                }
            default:
                break
            }
            config = next
            revision &+= 1
            return next
        }
        timerController.updateDurations(
            workMinutes: updated.pomodoroMinutes,
            breakMinutes: updated.shortBreakMinutes
        )
        let requestBluetoothAuth = key == SettingKey.bluetoothEnhancedBridgeEnabled && updated.bluetoothEnhancedBridgeEnabled
        reconcileObservers(requestBluetoothAuthorizationIfNeeded: requestBluetoothAuth)
        if !updated.transientPulsesEnabled {
            hostActions.onDismissTransientPulses()
        } else if !updated.agentHooksEnabled {
            hostActions.onDismissAgentPulses()
        }
        if key == SettingKey.agentInlineApprovalEnabled && updated.agentHooksEnabled {
            let status = agentHookProvider.hookInstallStatus()
            if status.claudeCodeInstalled {
                _ = try? agentHookProvider.installHook(
                    target: .claudeCode,
                    includeInlineApproval: updated.agentInlineApprovalEnabled
                )
            }
        }
        hostActions.onLiveStateChanged()
    }

    // MARK: - QuickCommandExecuting & ShortcutExecuting

    public func executeQuickCommand(commandID: String) async throws {
        await performNamedAction(commandID)
    }

    public func executeShortcut(actionID: String) async throws {
        await performNamedAction(actionID)
    }

    func performNamedAction(_ actionID: String) async {
        switch actionID {
        case ActionID.openCompartment:
            hostActions.onOpenCompartment()
        case ActionID.micToggleMute:
            let next = audioProvider.toggleMicrophoneMute()
            handleAudioChange(next, allowPulse: true)
        case ActionID.timerToggle:
            let next = timerController.toggleRun()
            bumpRevisionAndNotify()
            emitPulseIfEnabled(
                id: "zhiwei.timer.state",
                iconName: "stopwatch",
                label: hostActions.localize(next.isRunning ? "zhiwei.pulse.timerStarted" : "zhiwei.pulse.timerPaused"),
                value: next.displayText,
                progress: next.progress,
                tone: .amber,
                duration: 1.8,
                priority: 22,
                isSensitive: false,
                isUrgent: true
            )
        case ActionID.focusQuietToggle:
            await toggleFocusQuiet()
        case ActionID.copyAgentHook:
            let guide = ZhiweiAgentHookSetupSnippets.setupGuide(hooksDirectoryPath: agentHookProvider.hooksDirectoryPath)
            hostActions.copyTextToClipboard(guide)
        default:
            break
        }
    }

    func toggleFocusQuiet() async {
        let (enabled, broker): (Bool, (any PluginSettingsBroker)?) = lock.withLock {
            config.focusQuietEnabled.toggle()
            revision &+= 1
            return (config.focusQuietEnabled, settingsBroker)
        }
        if let broker {
            try? await broker.setValue(.bool(enabled), forKey: SettingKey.focusQuietEnabled)
            hostActions.onSettingsChanged()
        }
        hostActions.onLiveStateChanged()
        emitPulseIfEnabled(
            id: "zhiwei.focusQuiet",
            iconName: "focusQuiet",
            label: hostActions.localize(enabled ? "zhiwei.pulse.focusQuietOn" : "zhiwei.pulse.focusQuietOff"),
            value: hostActions.localize(enabled ? "zhiwei.wing.quietOn" : "zhiwei.wing.quietOff"),
            progress: nil,
            tone: enabled ? .amber : .muted,
            duration: 2.0,
            priority: 24,
            isSensitive: false,
            isUrgent: true
        )
    }

    // MARK: - IslandWidgetContributing

    public func renderIslandWidget(
        widgetID: String,
        size: IslandWidgetSize,
        isCompartment: Bool,
        fieldValues: [String: PluginSettingValue]
    ) async -> JadeDeclarativeViewSnapshot {
        await renderIslandWidget(
            widgetID: widgetID,
            size: size,
            mode: .live,
            isCompartment: isCompartment,
            fieldValues: fieldValues
        )
    }

    public func renderIslandWidget(
        widgetID: String,
        size: IslandWidgetSize,
        mode: IslandWidgetRenderMode,
        isCompartment: Bool,
        fieldValues: [String: PluginSettingValue]
    ) async -> JadeDeclarativeViewSnapshot {
        _ = fieldValues
        let layout = resolveLayout(size: size, isCompartment: isCompartment)
        if mode == .preview {
            return makePreviewSnapshot(layout: layout)
        }
        if lock.withLock({ config.downloadsEnabled }) {
            let latest = downloadProvider.currentEntries()
            lock.withLock {
                if latest != downloadEntries {
                    downloadEntries = latest
                    cacheDownloadURLsLocked(latest)
                }
            }
        }
        let isMist = hostActions.isMistEnabled()
        return makeLiveSnapshot(layout: layout, isMist: isMist)
    }

    public func handleIslandWidgetAction(
        _ event: JadeDeclarativeActionEvent,
        widgetID: String,
        size: IslandWidgetSize,
        isCompartment: Bool
    ) async -> JadeDeclarativeViewSnapshot? {
        let actionID = event.actionID
        switch actionID {
        case ActionID.refresh:
            refreshLiveSnapshotsFromProviders()
        case ActionID.timerToggle:
            _ = timerController.toggleRun()
            bumpRevisionAndNotify()
        case ActionID.timerReset:
            _ = timerController.reset()
            bumpRevisionAndNotify()
        case ActionID.micToggleMute:
            let next = audioProvider.toggleMicrophoneMute()
            handleAudioChange(next, allowPulse: true)
        case ActionID.volumeDown:
            let current = lock.withLock { audioState.outputVolume }
            let next = audioProvider.setOutputVolume(max(0, current - 0.08))
            handleAudioChange(next, allowPulse: true)
        case ActionID.volumeUp:
            let current = lock.withLock { audioState.outputVolume }
            let next = audioProvider.setOutputVolume(min(1, current + 0.08))
            handleAudioChange(next, allowPulse: true)
        case ActionID.volumeToggleMute:
            let next = audioProvider.toggleOutputMute()
            handleAudioChange(next, allowPulse: true)
        case ActionID.downloadClear:
            let remaining = downloadProvider.clearCompleted()
            lock.withLock {
                downloadEntries = remaining
                revision &+= 1
            }
            hostActions.onLiveStateChanged()
        case ActionID.focusQuietToggle:
            await toggleFocusQuiet()
        case ActionID.copyAgentHook:
            let guide = ZhiweiAgentHookSetupSnippets.setupGuide(hooksDirectoryPath: agentHookProvider.hooksDirectoryPath)
            hostActions.copyTextToClipboard(guide)
        case ActionID.agentClear:
            _ = agentHookProvider.clearAllEntries()
            let reaction = lock.withLock { () -> ZhiweiAgentSessionEngine.Reaction in
                let r = agentEngine.clearAll()
                agentEntries = r.entries
                revision &+= 1
                return r
            }
            if reaction.shouldDismissAgentPulses {
                hostActions.onDismissAgentPulses()
            }
            hostActions.onLiveStateChanged()
        case ActionID.agentDismiss:
            hostActions.onDismissAgentPulses()
            hostActions.onLiveStateChanged()
        default:
            if actionID.hasPrefix(ActionID.agentApprovePrefix) {
                // Never allow blind approval while Mist Shield hides the project, tool, and command context.
                if !hostActions.isMistEnabled() {
                    let requestID = String(actionID.dropFirst(ActionID.agentApprovePrefix.count))
                    handleAgentApprovalAction(requestID: requestID, decision: .allow)
                }
            } else if actionID.hasPrefix(ActionID.agentDenyPrefix) {
                let requestID = String(actionID.dropFirst(ActionID.agentDenyPrefix.count))
                handleAgentApprovalAction(requestID: requestID, decision: .deny)
            } else if actionID.hasPrefix(ActionID.agentFocusPrefix) {
                if !hostActions.isMistEnabled() {
                    let sessionID = String(actionID.dropFirst(ActionID.agentFocusPrefix.count))
                    handleAgentFocusAction(sessionID: sessionID)
                }
            } else if actionID.hasPrefix(ActionID.volumeOpenPrefix) {
                let volID = String(actionID.dropFirst(ActionID.volumeOpenPrefix.count))
                if let url = volumeURL(forID: volID) {
                    _ = hostActions.openFile(url)
                }
            } else if actionID.hasPrefix(ActionID.volumeEjectPrefix) {
                let volID = String(actionID.dropFirst(ActionID.volumeEjectPrefix.count))
                if let url = volumeURL(forID: volID) {
                    _ = await hostActions.ejectVolume(url)
                }
            } else if actionID.hasPrefix(ActionID.timerModePrefix) {
                let raw = String(actionID.dropFirst(ActionID.timerModePrefix.count))
                if let mode = JadeLivePulseTimerMode(rawValue: raw) {
                    _ = timerController.selectMode(mode)
                    bumpRevisionAndNotify()
                }
            } else if actionID.hasPrefix(ActionID.timerPresetPrefix) {
                let raw = String(actionID.dropFirst(ActionID.timerPresetPrefix.count))
                if let minutes = Int(raw) {
                    _ = timerController.selectPreset(minutes: minutes)
                    bumpRevisionAndNotify()
                }
            } else if actionID.hasPrefix(ActionID.volumeSetPrefix) {
                let raw = String(actionID.dropFirst(ActionID.volumeSetPrefix.count))
                if let level = Double(raw), level.isFinite {
                    let clamped = min(1.0, max(0.0, level))
                    lock.withLock { isScrubbingVolumeInDeck = true }
                    defer { lock.withLock { isScrubbingVolumeInDeck = false } }
                    if clamped > 0.01 && lock.withLock({ audioState.isOutputMuted }) {
                        _ = audioProvider.toggleOutputMute()
                    }
                    let next = audioProvider.setOutputVolume(clamped)
                    handleAudioChange(next, allowPulse: false)
                }
            } else if actionID.hasPrefix(ActionID.brightnessSetPrefix) {
                let raw = String(actionID.dropFirst(ActionID.brightnessSetPrefix.count))
                if let level = Double(raw), level.isFinite, brightnessProvider.canControlDisplay {
                    let clamped = min(1.0, max(0.0, level))
                    let updated = brightnessProvider.setDisplayBrightness(clamped)
                    handleBrightnessChange(updated, allowPulse: false)
                }
            } else if actionID.hasPrefix(ActionID.selectAudioOutputPrefix) {
                let deviceID = String(actionID.dropFirst(ActionID.selectAudioOutputPrefix.count))
                let next = audioProvider.selectOutputDevice(id: deviceID)
                handleAudioChange(next, allowPulse: true)
            } else if actionID.hasPrefix(ActionID.headsetListeningModePrefix) {
                let payload = String(actionID.dropFirst(ActionID.headsetListeningModePrefix.count))
                let parts = payload.split(separator: "|", maxSplits: 1).map(String.init)
                if parts.count == 2,
                   let rawMode = Int(parts[1]),
                   let mode = JadeHeadsetListeningMode(rawValue: rawMode) {
                    _ = headsetProvider.setListeningMode(mode, forAddress: parts[0])
                    if let updated = headsetProvider.currentHeadsets().first(where: { $0.address == parts[0] }) {
                        emitHeadsetCardPulse(for: updated, duration: 4.5)
                    }
                }
            } else if actionID.hasPrefix(ActionID.downloadBatchRevealPrefix) {
                let token = String(actionID.dropFirst(ActionID.downloadBatchRevealPrefix.count))
                let urls = lock.withLock { () -> [URL] in
                    let resolved = pulseCoalescer.batchURLs(forToken: token)
                    pulseCoalescer.resetCategory(.download)
                    pulseCoalescer.resetCategory(.finderCopy)
                    return resolved
                }
                Self.logger.notice("Zhiwei download action=batchReveal count=\(urls.count, privacy: .public)")
                if !urls.isEmpty {
                    hostActions.revealFilesInFinder(urls)
                }
            } else if actionID.hasPrefix(ActionID.downloadBatchCollectPrefix) {
                let token = String(actionID.dropFirst(ActionID.downloadBatchCollectPrefix.count))
                let urls = lock.withLock { () -> [URL] in
                    let resolved = pulseCoalescer.batchURLs(forToken: token)
                    pulseCoalescer.resetCategory(.download)
                    pulseCoalescer.resetCategory(.finderCopy)
                    return resolved
                }
                Self.logger.notice("Zhiwei download action=batchCollect count=\(urls.count, privacy: .public)")
                if !urls.isEmpty {
                    _ = await hostActions.collectFilesToDesk(urls)
                }
            } else if actionID.hasPrefix(ActionID.downloadOpenPrefix) {
                let entryID = String(actionID.dropFirst(ActionID.downloadOpenPrefix.count))
                let url = downloadURL(forEntryID: entryID)
                Self.logger.notice("Zhiwei download action=open urlFound=\(url != nil, privacy: .public)")
                if let url {
                    _ = hostActions.openFile(url)
                }
            } else if actionID.hasPrefix(ActionID.downloadRevealPrefix) {
                let entryID = String(actionID.dropFirst(ActionID.downloadRevealPrefix.count))
                let url = downloadURL(forEntryID: entryID)
                Self.logger.notice("Zhiwei download action=reveal urlFound=\(url != nil, privacy: .public)")
                if let url {
                    hostActions.revealInFinder(url)
                }
            } else if actionID.hasPrefix(ActionID.downloadCollectPrefix) {
                let entryID = String(actionID.dropFirst(ActionID.downloadCollectPrefix.count))
                let url = downloadURL(forEntryID: entryID)
                Self.logger.notice("Zhiwei download action=collect urlFound=\(url != nil, privacy: .public)")
                if let url {
                    _ = await hostActions.collectFileToDesk(url)
                }
            }
        }
        return await renderIslandWidget(
            widgetID: widgetID,
            size: size,
            mode: .live,
            isCompartment: isCompartment,
            fieldValues: [:]
        )
    }

    public func islandLiveWingSnapshot(widgetID: String) async -> IslandWidgetLiveWingSnapshot? {
        guard widgetID == Self.widgetID, !hostActions.isMistEnabled() else { return nil }
        let state = lock.withLock { (isActivated, config, powerState, audioState, cameraState) }
        guard state.0 else { return nil }
        let cfg = state.1
        let power = state.2
        let audio = state.3
        let camera = state.4
        let timer = timerController.snapshot()

        // 1. Highest live-wing priority: Camera or Microphone actively in use
        if cfg.mediaHardwareEnabled {
            if camera.isCameraInUse && audio.isMicrophoneInUse {
                return IslandWidgetLiveWingSnapshot(
                    widgetID: Self.widgetID,
                    iconName: audio.isMicrophoneMuted ? "microphoneMuted" : "cameraLens",
                    leftLabel: hostActions.localize("zhiwei.wing.camMic"),
                    rightLabel: audio.isMicrophoneMuted ? hostActions.localize("zhiwei.wing.mutedShort") : nil,
                    priority: 32
                )
            }
            if camera.isCameraInUse {
                return IslandWidgetLiveWingSnapshot(
                    widgetID: Self.widgetID,
                    iconName: "cameraLens",
                    leftLabel: hostActions.localize("zhiwei.wing.cam"),
                    priority: 31
                )
            }
            if audio.isMicrophoneInUse {
                return IslandWidgetLiveWingSnapshot(
                    widgetID: Self.widgetID,
                    iconName: audio.isMicrophoneMuted ? "microphoneMuted" : "microphone",
                    leftLabel: hostActions.localize("zhiwei.wing.mic"),
                    rightLabel: audio.isMicrophoneMuted ? hostActions.localize("zhiwei.wing.mutedShort") : nil,
                    priority: 30
                )
            }
        }

        // 1b. Active AI Coding Agent session (Waiting Approval or Working)
        let activeAgents = lock.withLock { agentEntries }
        if cfg.agentHooksEnabled, let agent = activeAgents.first(where: { $0.phase.isActiveWork }) {
            let isWaiting = agent.phase == .waitingApproval
            let activeCount = activeAgents.filter(\.phase.isActiveWork).count
            let rightText: String = if isWaiting {
                hostActions.localize("zhiwei.agent.waitingShort")
            } else {
                agent.toolName ?? agent.projectName ?? agent.agentName
            }
            return IslandWidgetLiveWingSnapshot(
                widgetID: Self.widgetID,
                iconName: "agentBot",
                leftLabel: agent.projectName ?? agent.agentName,
                rightLabel: rightText,
                progress: agent.progress,
                badgeCount: activeCount > 1 ? activeCount : nil,
                priority: isWaiting ? 31 : 29
            )
        }

        // 2. Running Timer / Stopwatch / Pomodoro
        if cfg.timerEnabled && timer.isRunning {
            return IslandWidgetLiveWingSnapshot(
                widgetID: Self.widgetID,
                iconName: "stopwatch",
                leftLabel: nil,
                rightLabel: timer.displayText,
                priority: 28
            )
        }

        // 3. Active Browser Downloads & Optional Finder Cross-Directory Copies
        let allTransferEntries: [ZhiweiDownloadEntry] = lock.withLock {
            let dl = cfg.downloadsEnabled ? downloadEntries : []
            let fc = cfg.finderCopyProgressEnabled ? finderCopyEntries : []
            return fc + dl
        }
        if let activeDownload = allTransferEntries.first(where: { !$0.isCompleted }) {
            let activeCount = allTransferEntries.filter { !$0.isCompleted }.count
            let valueText: String = if let pct = activeDownload.progress {
                "\(Int((pct * 100).rounded()))%"
            } else {
                ZhiweiFormatters.formatBytes(activeDownload.bytesCompleted)
            }
            return IslandWidgetLiveWingSnapshot(
                widgetID: Self.widgetID,
                iconName: "download",
                leftLabel: nil,
                rightLabel: valueText,
                progress: activeDownload.progress,
                badgeCount: activeCount > 1 ? activeCount : nil,
                priority: 26
            )
        }

        // 4. Low Battery Alert
        if cfg.powerEnabled && power.isLowBattery(threshold: cfg.lowBatteryThreshold), let pct = power.percentage {
            return IslandWidgetLiveWingSnapshot(
                widgetID: Self.widgetID,
                iconName: "batteryCharge",
                leftLabel: nil,
                rightLabel: "\(pct)%",
                progress: Double(pct) / 100.0,
                priority: 20
            )
        }

        // 5. Offline Network Alert (Phase 2)
        let (net, hasNet) = lock.withLock { (networkState, hasReceivedInitialNetworkSnapshot) }
        if cfg.networkEnabled && hasNet && !net.isOnline {
            return IslandWidgetLiveWingSnapshot(
                widgetID: Self.widgetID,
                iconName: "wifiOffline",
                leftLabel: nil,
                rightLabel: hostActions.localize("zhiwei.wing.offlineShort"),
                priority: 18
            )
        }

        return nil
    }

    // MARK: - DiagnosticContributing (Zero PII)

    public func diagnosticMetrics() async -> [String: String] {
        let state = lock.withLock {
            (isActivated, config, powerState, audioState, cameraState, downloadEntries, peripheralBatteries, networkState, displayState)
        }
        let phase2Extra = lock.withLock { (inputState, externalVolumes, agentEntries, screenShareState) }
        let timer = timerController.snapshot()
        let bluetoothAudioCount = state.3.outputDevices.filter(\.transport.isWirelessHeadsetOrAudio).count
        return [
            "active": state.0 ? "true" : "false",
            "powerHasBattery": state.2.hasBattery ? "true" : "false",
            "powerCharging": state.2.isCharging ? "true" : "false",
            "micInUse": state.3.isMicrophoneInUse ? "true" : "false",
            "micMuted": state.3.isMicrophoneMuted ? "true" : "false",
            "cameraInUse": state.4.isCameraInUse ? "true" : "false",
            "activeDownloads": String(state.5.filter { !$0.isCompleted }.count),
            "completedDownloads": String(state.5.filter(\.isCompleted).count),
            "bluetoothAudioCount": String(bluetoothAudioCount),
            "wirelessBatteryCount": String(state.6.count),
            "connectedHeadsets": String(lock.withLock { connectedHeadsets.count }),
            "bluetoothEnhancedBridgeAuthorized": headsetProvider.isEnhancedBridgeAuthorized ? "true" : "false",
            "networkOnline": state.7.isOnline ? "true" : "false",
            "networkKind": state.7.kind.rawValue,
            "vpnActive": state.7.isVPNActive ? "true" : "false",
            "externalDisplays": String(state.8.externalDisplays.count),
            "capsLockOn": phase2Extra.0.isCapsLockOn ? "true" : "false",
            "externalVolumes": String(phase2Extra.1.count),
            "activeAgents": String(phase2Extra.2.filter(\.phase.isActiveWork).count),
            "agentSocketListening": agentHookProvider.isSocketListening ? "true" : "false",
            "screenSharingActive": phase2Extra.3.isActive ? "true" : "false",
            "systemFocusFilterActive": lock.withLock({ systemFocusFilter.isActive }) ? "true" : "false",
            "finderCopyProgressEnabled": state.1.finderCopyProgressEnabled ? "true" : "false",
            "brightnessEnabled": state.1.brightnessEnabled ? "true" : "false",
            "displayBrightnessAvailable": brightnessProvider.canControlDisplay ? "true" : "false",
            "keyboardBacklightAvailable": brightnessProvider.canControlKeyboardBacklight ? "true" : "false",
            "volumeKeyHudTapActive": volumeKeyInterceptor.isTapActive ? "true" : "false",
            "focusQuietEnabled": state.1.focusQuietEnabled ? "true" : "false",
            "timerMode": timer.mode.rawValue,
            "timerRunning": timer.isRunning ? "true" : "false",
            "transientPulsesEnabled": state.1.transientPulsesEnabled ? "true" : "false",
        ]
    }

    // MARK: - Managed AI Agent Hook Integration Bridge (Host Settings, `ADR-038`)

    public func agentHookIntegrationSnapshot() -> (
        installStatus: ZhiweiAgentHookInstallStatus,
        isSocketListening: Bool,
        hooksEnabled: Bool,
        inlineApprovalEnabled: Bool
    ) {
        let cfg = lock.withLock { config }
        return (
            installStatus: agentHookProvider.hookInstallStatus(),
            isSocketListening: cfg.agentHooksEnabled && agentHookProvider.isSocketListening,
            hooksEnabled: cfg.agentHooksEnabled,
            inlineApprovalEnabled: cfg.agentInlineApprovalEnabled
        )
    }

    @discardableResult
    public func installManagedAgentHook(target: ZhiweiAgentHookTarget) throws -> ZhiweiAgentHookInstallStatus {
        let inlineApproval = lock.withLock { config.agentInlineApprovalEnabled }
        let updated = try agentHookProvider.installHook(
            target: target,
            includeInlineApproval: inlineApproval
        )
        hostActions.onSettingsChanged()
        return updated
    }

    @discardableResult
    public func uninstallManagedAgentHook(target: ZhiweiAgentHookTarget) throws -> ZhiweiAgentHookInstallStatus {
        let updated = try agentHookProvider.uninstallHook(target: target)
        hostActions.onSettingsChanged()
        return updated
    }
}
