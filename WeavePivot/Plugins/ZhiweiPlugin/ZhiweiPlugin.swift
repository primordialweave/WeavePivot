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
    private static let logger = Logger(subsystem: "com.willxue.pw.weavepivot", category: "ZhiweiPlugin")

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
        public static let selectAudioOutputPrefix = "zhiwei.audio.select:"
        public static let downloadOpenPrefix = "zhiwei.download.open:"
        public static let downloadRevealPrefix = "zhiwei.download.reveal:"
        public static let downloadCollectPrefix = "zhiwei.download.collect:"
        public static let downloadClear = "zhiwei.download.clear"
        public static let volumeOpenPrefix = "zhiwei.disk.open:"
        public static let volumeEjectPrefix = "zhiwei.disk.eject:"
        public static let copyAgentHook = "zhiwei.agent.copyHook"
        public static let agentClear = "zhiwei.agent.clear"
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
            preferredCompartmentWidth: 492,
            preferredCompartmentHeight: 236,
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
                        id: "zhiwei.sensors",
                        titleKey: "zhiwei.settings.sensorsSection",
                        fields: [
                            PluginSettingField(
                                id: SettingKey.transientPulsesEnabled,
                                titleKey: "zhiwei.settings.transientPulses",
                                control: .toggle(defaultValue: true)
                            ),
                            PluginSettingField(
                                id: SettingKey.powerEnabled,
                                titleKey: "zhiwei.settings.power",
                                control: .toggle(defaultValue: true)
                            ),
                            PluginSettingField(
                                id: SettingKey.mediaHardwareEnabled,
                                titleKey: "zhiwei.settings.mediaHardware",
                                control: .toggle(defaultValue: true)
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
                                id: SettingKey.downloadsEnabled,
                                titleKey: "zhiwei.settings.downloads",
                                control: .toggle(defaultValue: true)
                            ),
                            PluginSettingField(
                                id: SettingKey.timerEnabled,
                                titleKey: "zhiwei.settings.timer",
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
                            PluginSettingField(
                                id: SettingKey.agentHooksEnabled,
                                titleKey: "zhiwei.settings.agentHooks",
                                control: .toggle(defaultValue: true)
                            ),
                            PluginSettingField(
                                id: SettingKey.autoMistOnScreenShareEnabled,
                                titleKey: "zhiwei.settings.autoMistOnScreenShare",
                                control: .toggle(defaultValue: true)
                            ),
                            PluginSettingField(
                                id: SettingKey.focusQuietEnabled,
                                titleKey: "zhiwei.settings.focusQuiet",
                                control: .toggle(defaultValue: false)
                            ),
                            PluginSettingField(
                                id: SettingKey.completionChimeEnabled,
                                titleKey: "zhiwei.settings.completionChime",
                                control: .toggle(defaultValue: true)
                            ),
                            PluginSettingField(
                                id: SettingKey.finderCopyProgressEnabled,
                                titleKey: "zhiwei.settings.finderCopyProgress",
                                control: .toggle(defaultValue: false)
                            ),
                            PluginSettingField(
                                id: SettingKey.volumeKeyHudTakeoverEnabled,
                                titleKey: "zhiwei.settings.volumeKeyHudTakeover",
                                control: .toggle(defaultValue: false)
                            ),
                        ]
                    ),
                    PluginSettingSection(
                        id: "zhiwei.preferences",
                        titleKey: "zhiwei.settings.preferencesSection",
                        fields: [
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
                                )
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
                                )
                            ),
                        ]
                    ),
                ]
            )
        )
    )

    private let powerProvider: any ZhiweiPowerProviding
    private let audioProvider: any ZhiweiAudioProviding
    private let cameraProvider: any ZhiweiCameraProviding
    private let downloadProvider: any ZhiweiDownloadProviding
    private let peripheralBatteryProvider: any ZhiweiPeripheralBatteryProviding
    private let headsetProvider: any ZhiweiBluetoothHeadsetProviding
    private let networkProvider: any ZhiweiNetworkProviding
    private let displayProvider: any ZhiweiDisplayProviding
    private let inputProvider: any ZhiweiInputProviding
    private let externalVolumeProvider: any ZhiweiExternalVolumeProviding
    private let agentHookProvider: any ZhiweiAgentHookProviding
    private let screenShareProvider: any ZhiweiScreenShareProviding
    private let finderCopyProvider: any ZhiweiFinderCopyProviding
    private let brightnessProvider: any ZhiweiBrightnessProviding
    private let volumeKeyInterceptor: any ZhiweiHardwareVolumeKeyIntercepting
    private let timerController: ZhiweiTimerController
    private let hostActions: ZhiweiPluginHostActions

    private let lock = NSLock()
    private var isActivated = false
    private var config: ZhiweiConfiguration = .defaults
    private var powerState = ZhiweiPowerSnapshot()
    private var audioState = ZhiweiAudioSnapshot()
    private var cameraState = ZhiweiCameraSnapshot()
    private var downloadEntries: [ZhiweiDownloadEntry] = []
    private var finderCopyEntries: [ZhiweiDownloadEntry] = []
    private var brightnessState = ZhiweiBrightnessSnapshot()
    private var peripheralBatteries: [ZhiweiPeripheralBatteryEntry] = []
    private var connectedHeadsets: [ZhiweiBluetoothHeadsetTelemetry] = []
    private var networkState = ZhiweiNetworkSnapshot()
    private var hasReceivedInitialNetworkSnapshot = false
    private var displayState = ZhiweiDisplaySnapshot()
    private var inputState = ZhiweiInputSnapshot()
    private var externalVolumes: [ZhiweiExternalVolumeEntry] = []
    private var agentEntries: [ZhiweiAgentHookEntry] = []
    private var screenShareState = ZhiweiScreenShareSnapshot()
    private var didAutoEnableMistForScreenShare = false
    private var systemFocusFilter = ZhiweiSystemFocusFilterState()
    private var didAutoEnableMistForFocusFilter = false
    private var recentDownloadURLsByID: [String: URL] = [:]
    private var recentDownloadIDOrder: [String] = []
    private var recentVolumeURLsByID: [String: URL] = [:]
    private var revision: UInt64 = 1
    private var lowBatteryAlertedForDrainCycle = false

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
        hostActions: ZhiweiPluginHostActions = ZhiweiPluginHostActions()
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
            optionalCapabilities: [],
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
        let shouldRestoreMist: Bool = lock.withLock {
            let restore = didAutoEnableMistForScreenShare || didAutoEnableMistForFocusFilter
            didAutoEnableMistForScreenShare = false
            didAutoEnableMistForFocusFilter = false
            return restore
        }
        if shouldRestoreMist {
            hostActions.setAutoMistEnabled(false)
        }
        timerController.setObserver(nil)
        timerController.stop()
        hostActions.onDismissTransientPulses()
        hostActions.onLiveStateChanged()
        Self.logger.debug("WeaveZhiweiPlugin deactivated")
    }

    // MARK: - PluginSettingsObserving

    public func handleSettingChanged(key: String, value: PluginSettingValue?) async {
        guard let value else { return }
        let updated: ZhiweiConfiguration = lock.withLock {
            var next = config
            switch key {
            case SettingKey.powerEnabled:
                if case .bool(let flag) = value { next.powerEnabled = flag }
            case SettingKey.mediaHardwareEnabled:
                if case .bool(let flag) = value { next.mediaHardwareEnabled = flag }
            case SettingKey.volumeEnabled:
                if case .bool(let flag) = value { next.volumeEnabled = flag }
            case SettingKey.brightnessEnabled:
                if case .bool(let flag) = value { next.brightnessEnabled = flag }
            case SettingKey.downloadsEnabled:
                if case .bool(let flag) = value { next.downloadsEnabled = flag }
            case SettingKey.timerEnabled:
                if case .bool(let flag) = value { next.timerEnabled = flag }
            case SettingKey.bluetoothEnabled:
                if case .bool(let flag) = value { next.bluetoothEnabled = flag }
            case SettingKey.bluetoothEnhancedBridgeEnabled:
                if case .bool(let flag) = value { next.bluetoothEnhancedBridgeEnabled = flag }
            case SettingKey.networkEnabled:
                if case .bool(let flag) = value { next.networkEnabled = flag }
            case SettingKey.displayEnabled:
                if case .bool(let flag) = value { next.displayEnabled = flag }
            case SettingKey.inputSourceEnabled:
                if case .bool(let flag) = value { next.inputSourceEnabled = flag }
            case SettingKey.externalVolumesEnabled:
                if case .bool(let flag) = value { next.externalVolumesEnabled = flag }
            case SettingKey.agentHooksEnabled:
                if case .bool(let flag) = value { next.agentHooksEnabled = flag }
            case SettingKey.autoMistOnScreenShareEnabled:
                if case .bool(let flag) = value { next.autoMistOnScreenShareEnabled = flag }
            case SettingKey.focusQuietEnabled:
                if case .bool(let flag) = value { next.focusQuietEnabled = flag }
            case SettingKey.completionChimeEnabled:
                if case .bool(let flag) = value { next.completionChimeEnabled = flag }
            case SettingKey.finderCopyProgressEnabled:
                if case .bool(let flag) = value { next.finderCopyProgressEnabled = flag }
            case SettingKey.volumeKeyHudTakeoverEnabled:
                if case .bool(let flag) = value { next.volumeKeyHudTakeoverEnabled = flag }
            case SettingKey.transientPulsesEnabled:
                if case .bool(let flag) = value { next.transientPulsesEnabled = flag }
            case SettingKey.lowBatteryThreshold:
                if case .string(let raw) = value, let num = Int(raw) {
                    next.lowBatteryThreshold = min(35, max(5, num))
                }
            case SettingKey.pomodoroMinutes:
                if case .string(let raw) = value, let num = Int(raw) {
                    next.pomodoroMinutes = min(90, max(5, num))
                }
            case SettingKey.shortBreakMinutes:
                if case .string(let raw) = value, let num = Int(raw) {
                    next.shortBreakMinutes = min(30, max(1, num))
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
        reconcileObservers()
        if !updated.transientPulsesEnabled {
            hostActions.onDismissTransientPulses()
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

    private func performNamedAction(_ actionID: String) async {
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
            let enabled: Bool = lock.withLock {
                config.focusQuietEnabled.toggle()
                revision &+= 1
                return config.focusQuietEnabled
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
        case ActionID.copyAgentHook:
            let guide = ZhiweiAgentHookSetupSnippets.setupGuide(hooksDirectoryPath: agentHookProvider.hooksDirectoryPath)
            hostActions.copyTextToClipboard(guide)
        default:
            break
        }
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
            let enabled: Bool = lock.withLock {
                config.focusQuietEnabled.toggle()
                revision &+= 1
                return config.focusQuietEnabled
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
        case ActionID.copyAgentHook:
            let guide = ZhiweiAgentHookSetupSnippets.setupGuide(hooksDirectoryPath: agentHookProvider.hooksDirectoryPath)
            hostActions.copyTextToClipboard(guide)
        case ActionID.agentClear:
            let remaining = agentHookProvider.clearAllEntries()
            lock.withLock {
                agentEntries = remaining
                revision &+= 1
            }
            hostActions.onLiveStateChanged()
        default:
            if actionID.hasPrefix(ActionID.volumeOpenPrefix) {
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
            let rightText: String = if isWaiting {
                hostActions.localize("zhiwei.agent.waitingShort")
            } else {
                agent.toolName ?? agent.agentName
            }
            return IslandWidgetLiveWingSnapshot(
                widgetID: Self.widgetID,
                iconName: "agentBot",
                leftLabel: agent.agentName,
                rightLabel: rightText,
                progress: agent.progress,
                badgeCount: activeAgents.filter(\.phase.isActiveWork).count > 1 ? activeAgents.filter(\.phase.isActiveWork).count : nil,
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

    // MARK: - Observer Wiring & Diff-Based Transient Pulses

    private func reconcileObservers() {
        let (active, cfg) = lock.withLock { (isActivated, config) }
        guard active else { return }

        if cfg.powerEnabled {
            let initial = powerProvider.currentSnapshot()
            lock.withLock { powerState = initial }
            powerProvider.startObserving { [weak self] next in
                self?.handlePowerChange(next)
            }
        } else {
            powerProvider.stopObserving()
        }

        if cfg.volumeEnabled || cfg.mediaHardwareEnabled || cfg.bluetoothEnabled {
            let initial = audioProvider.currentSnapshot()
            lock.withLock { audioState = initial }
            audioProvider.startObserving { [weak self] next in
                self?.handleAudioChange(next, allowPulse: true)
            }
        } else {
            audioProvider.stopObserving()
        }

        if cfg.bluetoothEnabled {
            let initial = peripheralBatteryProvider.currentEntries()
            let initialHeadsets = headsetProvider.currentHeadsets()
            lock.withLock {
                peripheralBatteries = initial
                connectedHeadsets = initialHeadsets
            }
            peripheralBatteryProvider.startObserving { [weak self] entries in
                self?.handlePeripheralBatteriesChange(entries)
            }
            headsetProvider.startObserving(
                enhancedMode: cfg.bluetoothEnhancedBridgeEnabled,
                onHeadsetsChanged: { [weak self] headsets in
                    self?.handleHeadsetsChange(headsets)
                },
                onProximityCard: { [weak self] record in
                    self?.handleProximityHeadsetCard(record)
                }
            )
        } else {
            peripheralBatteryProvider.stopObserving()
            headsetProvider.stopObserving()
        }

        if cfg.networkEnabled {
            let initial = networkProvider.currentSnapshot()
            lock.withLock {
                networkState = initial
                hasReceivedInitialNetworkSnapshot = false
            }
            networkProvider.startObserving { [weak self] next in
                self?.handleNetworkChange(next)
            }
        } else {
            networkProvider.stopObserving()
        }

        if cfg.displayEnabled {
            let initial = displayProvider.currentSnapshot()
            lock.withLock { displayState = initial }
            displayProvider.startObserving { [weak self] next in
                self?.handleDisplayChange(next)
            }
        } else {
            displayProvider.stopObserving()
        }

        if cfg.inputSourceEnabled {
            let initial = inputProvider.currentSnapshot()
            lock.withLock { inputState = initial }
            inputProvider.startObserving { [weak self] next in
                self?.handleInputChange(next)
            }
        } else {
            inputProvider.stopObserving()
        }

        if cfg.externalVolumesEnabled {
            let initial = externalVolumeProvider.currentVolumes()
            lock.withLock {
                externalVolumes = initial
                cacheVolumeURLsLocked(initial)
            }
            externalVolumeProvider.startObserving { [weak self] next in
                self?.handleExternalVolumesChange(next)
            }
        } else {
            externalVolumeProvider.stopObserving()
        }

        if cfg.agentHooksEnabled {
            let initial = agentHookProvider.currentEntries()
            lock.withLock { agentEntries = initial }
            agentHookProvider.startObserving { [weak self] next in
                self?.handleAgentHooksChange(next)
            }
        } else {
            agentHookProvider.stopObserving()
        }

        if cfg.autoMistOnScreenShareEnabled {
            let initial = screenShareProvider.currentSnapshot()
            lock.withLock { screenShareState = initial }
            screenShareProvider.startObserving { [weak self] next in
                self?.handleScreenShareChange(next)
            }
        } else {
            screenShareProvider.stopObserving()
            let shouldRestoreMist: Bool = lock.withLock {
                let restore = didAutoEnableMistForScreenShare
                didAutoEnableMistForScreenShare = false
                return restore
            }
            if shouldRestoreMist {
                hostActions.setAutoMistEnabled(false)
            }
        }

        if cfg.finderCopyProgressEnabled {
            let initial = finderCopyProvider.currentEntries()
            lock.withLock {
                finderCopyEntries = initial
                cacheDownloadURLsLocked(initial)
            }
            finderCopyProvider.startObserving { [weak self] entries, completed in
                self?.handleFinderCopyChange(entries, newlyCompleted: completed)
            }
        } else {
            finderCopyProvider.stopObserving()
            lock.withLock { finderCopyEntries = [] }
        }

        if cfg.brightnessEnabled {
            let initial = brightnessProvider.currentSnapshot()
            lock.withLock { brightnessState = initial }
            brightnessProvider.startObserving { [weak self] next in
                self?.handleBrightnessChange(next, allowPulse: true)
            }
        } else {
            brightnessProvider.stopObserving()
        }

        if cfg.volumeKeyHudTakeoverEnabled && (cfg.volumeEnabled || cfg.brightnessEnabled) {
            _ = volumeKeyInterceptor.startIntercepting(
                shouldConsume: { [weak self] cmd in
                    self?.shouldConsumeHardwareKey(cmd) ?? false
                },
                onCommand: { [weak self] cmd in
                    self?.handleHardwareVolumeKey(cmd)
                }
            )
        } else {
            volumeKeyInterceptor.stopIntercepting()
        }

        if cfg.mediaHardwareEnabled {
            let initial = cameraProvider.currentSnapshot()
            lock.withLock { cameraState = initial }
            cameraProvider.startObserving { [weak self] next in
                self?.handleCameraChange(next)
            }
        } else {
            cameraProvider.stopObserving()
        }

        if cfg.downloadsEnabled {
            let initial = downloadProvider.currentEntries()
            lock.withLock { downloadEntries = initial }
            downloadProvider.startObserving { [weak self] entries, completed in
                self?.handleDownloadsChange(entries, newlyCompleted: completed)
            }
        } else {
            downloadProvider.stopObserving()
        }

        if cfg.timerEnabled {
            timerController.setObserver { [weak self] state, didFinish in
                self?.handleTimerUpdate(state, didFinish: didFinish)
            }
        } else {
            timerController.setObserver(nil)
            timerController.stop()
        }
    }

    private func refreshLiveSnapshotsFromProviders() {
        let cfg = lock.withLock { config }
        let p = cfg.powerEnabled ? powerProvider.currentSnapshot() : powerState
        let a = (cfg.volumeEnabled || cfg.mediaHardwareEnabled || cfg.bluetoothEnabled) ? audioProvider.currentSnapshot() : audioState
        let c = cfg.mediaHardwareEnabled ? cameraProvider.currentSnapshot() : cameraState
        let d = cfg.downloadsEnabled ? downloadProvider.currentEntries() : downloadEntries
        let bt = cfg.bluetoothEnabled ? peripheralBatteryProvider.currentEntries() : peripheralBatteries
        if cfg.bluetoothEnabled {
            headsetProvider.requestRefresh(allowEnhancedBridge: cfg.bluetoothEnhancedBridgeEnabled)
        }
        let hs = cfg.bluetoothEnabled ? headsetProvider.currentHeadsets() : connectedHeadsets
        let net = cfg.networkEnabled ? networkProvider.currentSnapshot() : networkState
        let disp = cfg.displayEnabled ? displayProvider.currentSnapshot() : displayState
        let inp = cfg.inputSourceEnabled ? inputProvider.currentSnapshot() : inputState
        let vols = cfg.externalVolumesEnabled ? externalVolumeProvider.currentVolumes() : externalVolumes
        let agents = cfg.agentHooksEnabled ? agentHookProvider.currentEntries() : agentEntries
        let share = cfg.autoMistOnScreenShareEnabled ? screenShareProvider.currentSnapshot() : screenShareState
        let bright = cfg.brightnessEnabled ? brightnessProvider.currentSnapshot() : brightnessState
        lock.withLock {
            powerState = p
            audioState = a
            cameraState = c
            downloadEntries = d
            peripheralBatteries = bt
            connectedHeadsets = hs
            networkState = net
            displayState = disp
            inputState = inp
            externalVolumes = vols
            cacheVolumeURLsLocked(vols)
            agentEntries = agents
            screenShareState = share
            brightnessState = bright
            revision &+= 1
        }
        hostActions.onLiveStateChanged()
    }

    private func handlePowerChange(_ next: ZhiweiPowerSnapshot) {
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

    private func handleAudioChange(_ next: ZhiweiAudioSnapshot, allowPulse: Bool) {
        let (prev, cfg): (ZhiweiAudioSnapshot, ZhiweiConfiguration) = lock.withLock {
            let old = audioState
            audioState = next
            revision &+= 1
            return (old, config)
        }
        let prevWirelessIDs = Set(prev.outputDevices.filter(\.transport.isWirelessHeadsetOrAudio).map(\.id))
        let newlyConnectedWireless = next.outputDevices.first {
            $0.transport.isWirelessHeadsetOrAudio && !prevWirelessIDs.contains($0.id)
        }
        if cfg.bluetoothEnabled && newlyConnectedWireless != nil {
            let latestBatteries = peripheralBatteryProvider.currentEntries()
            lock.withLock { peripheralBatteries = latestBatteries }
        }

        if allowPulse {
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
                    duration: 2.0,
                    priority: 28,
                    isSensitive: false
                )
            }
        }
        hostActions.onLiveStateChanged()
    }

    private func handlePeripheralBatteriesChange(_ entries: [ZhiweiPeripheralBatteryEntry]) {
        let cfg = lock.withLock { () -> ZhiweiConfiguration in
            peripheralBatteries = entries
            revision &+= 1
            return config
        }
        guard cfg.bluetoothEnabled else { return }
        hostActions.onLiveStateChanged()
    }

    private func handleHeadsetsChange(_ next: [ZhiweiBluetoothHeadsetTelemetry]) {
        let (prev, cfg): ([ZhiweiBluetoothHeadsetTelemetry], ZhiweiConfiguration) = lock.withLock {
            let old = connectedHeadsets
            connectedHeadsets = next
            revision &+= 1
            return (old, config)
        }
        guard cfg.bluetoothEnabled else { return }
        let prevIDs = Set(prev.map(\.id))
        if let newlyConnected = next.first(where: { !prevIDs.contains($0.id) && $0.isConnected }) {
            emitHeadsetCardPulse(for: newlyConnected, duration: 5.5)
        }
        hostActions.onLiveStateChanged()
    }

    private func handleProximityHeadsetCard(_ record: ZhiweiBluetoothHeadsetTelemetry) {
        let cfg = lock.withLock { config }
        guard cfg.bluetoothEnabled && cfg.bluetoothEnhancedBridgeEnabled else { return }
        emitHeadsetCardPulse(for: record, duration: 6.0)
    }

    private func emitHeadsetCardPulse(for headset: ZhiweiBluetoothHeadsetTelemetry, duration: Double) {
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

    private func handleNetworkChange(_ next: ZhiweiNetworkSnapshot) {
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

    private func handleDisplayChange(_ next: ZhiweiDisplaySnapshot) {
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

    private func handleInputChange(_ next: ZhiweiInputSnapshot) {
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

    private func handleExternalVolumesChange(_ next: [ZhiweiExternalVolumeEntry]) {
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

    private func handleAgentHooksChange(_ next: [ZhiweiAgentHookEntry]) {
        let (prev, cfg): ([ZhiweiAgentHookEntry], ZhiweiConfiguration) = lock.withLock {
            let old = agentEntries
            agentEntries = next
            revision &+= 1
            return (old, config)
        }
        guard cfg.agentHooksEnabled else { return }
        let prevPhaseByID = Dictionary(uniqueKeysWithValues: prev.map { ($0.id, $0.phase) })
        if let waiting = next.first(where: { $0.phase == .waitingApproval && prevPhaseByID[$0.id] != .waitingApproval }) {
            emitPulseIfEnabled(
                id: "zhiwei.agent.waiting",
                iconName: "agentBot",
                label: waiting.summary ?? waiting.agentName,
                value: hostActions.localize("zhiwei.agent.waitingShort"),
                progress: waiting.progress,
                tone: .amber,
                duration: 4.5,
                priority: 31,
                isSensitive: true,
                isUrgent: true
            )
            if cfg.completionChimeEnabled {
                hostActions.playCompletionFeedback()
            }
        } else if let done = next.first(where: { $0.phase == .done && prevPhaseByID[$0.id] != .done }) {
            emitPulseIfEnabled(
                id: "zhiwei.agent.done",
                iconName: "agentBot",
                label: done.summary ?? done.agentName,
                value: hostActions.localize("zhiwei.agent.doneShort"),
                progress: 1.0,
                tone: .emerald,
                duration: 3.6,
                priority: 30,
                isSensitive: true,
                isUrgent: true
            )
            if cfg.completionChimeEnabled {
                hostActions.playCompletionFeedback()
            }
        } else if let failed = next.first(where: { $0.phase == .error && prevPhaseByID[$0.id] != .error }) {
            emitPulseIfEnabled(
                id: "zhiwei.agent.error",
                iconName: "agentBot",
                label: failed.summary ?? failed.agentName,
                value: hostActions.localize("zhiwei.agent.errorShort"),
                progress: nil,
                tone: .destructive,
                duration: 3.6,
                priority: 30,
                isSensitive: true,
                isUrgent: true
            )
        }
        hostActions.onLiveStateChanged()
    }

    private func handleScreenShareChange(_ next: ZhiweiScreenShareSnapshot) {
        let (prev, cfg): (ZhiweiScreenShareSnapshot, ZhiweiConfiguration) = lock.withLock {
            let old = screenShareState
            screenShareState = next
            revision &+= 1
            return (old, config)
        }
        guard cfg.autoMistOnScreenShareEnabled else { return }
        if !prev.isActive && next.isActive {
            if !hostActions.isMistEnabled() {
                lock.withLock { didAutoEnableMistForScreenShare = true }
                hostActions.setAutoMistEnabled(true)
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
        } else if prev.isActive && !next.isActive {
            let shouldRestore: Bool = lock.withLock {
                let restore = didAutoEnableMistForScreenShare
                didAutoEnableMistForScreenShare = false
                return restore
            }
            if shouldRestore {
                hostActions.setAutoMistEnabled(false)
            }
        }
        hostActions.onLiveStateChanged()
    }

    // MARK: - Phase 3 System Focus Filter, Finder Copy & Hardware Volume Key HUD Takeover

    /// Applies macOS System Focus Mode filter state pushed via `AppIntents.SetFocusFilterIntent`.
    public func applySystemFocusFilter(_ filter: ZhiweiSystemFocusFilterState) {
        let prev: ZhiweiSystemFocusFilterState = lock.withLock {
            let old = systemFocusFilter
            systemFocusFilter = filter
            revision &+= 1
            return old
        }

        if filter.enableMistShield && !prev.enableMistShield {
            if !hostActions.isMistEnabled() {
                lock.withLock { didAutoEnableMistForFocusFilter = true }
                hostActions.setAutoMistEnabled(true)
            }
        } else if !filter.enableMistShield && prev.enableMistShield {
            let shouldRestore: Bool = lock.withLock {
                let r = didAutoEnableMistForFocusFilter && !didAutoEnableMistForScreenShare
                didAutoEnableMistForFocusFilter = false
                return r
            }
            if shouldRestore {
                hostActions.setAutoMistEnabled(false)
            }
        }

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

    private func handleFinderCopyChange(_ entries: [ZhiweiDownloadEntry], newlyCompleted: ZhiweiDownloadEntry?) {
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
                id: "zhiwei.finderCopy.done",
                iconName: "download",
                label: completed.fileName,
                value: hostActions.localize("zhiwei.pulse.finderCopyDone"),
                progress: 1.0,
                tone: .emerald,
                duration: 5.5,
                priority: 29,
                isSensitive: true,
                isUrgent: true,
                actions: pulseActions
            )
        }
        hostActions.onLiveStateChanged()
    }

    private func shouldConsumeHardwareKey(_ command: ZhiweiHardwareVolumeKeyCommand) -> Bool {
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

    private func handleBrightnessChange(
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
            let displayChanged: Bool = if let n = next.displayBrightness {
                if forceDisplayPulse {
                    true
                } else if let p = prev.displayBrightness {
                    abs(p - n) >= 0.008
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
                    abs(p - n) >= 0.008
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
                    duration: 2.0,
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
                    duration: 2.0,
                    priority: 28,
                    isSensitive: false
                )
            }
        }
        hostActions.onLiveStateChanged()
    }

    private func handleHardwareVolumeKey(_ command: ZhiweiHardwareVolumeKeyCommand) {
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

    private func networkMediumLabel(_ kind: JadeLivePulseNetworkKind) -> String {
        switch kind {
        case .wifi: hostActions.localize("zhiwei.network.wifi")
        case .wired: hostActions.localize("zhiwei.network.wired")
        case .hotspot: hostActions.localize("zhiwei.network.hotspot")
        case .offline: hostActions.localize("zhiwei.network.offline")
        case .other: hostActions.localize("zhiwei.network.other")
        }
    }

    private func networkShortLabel(_ state: ZhiweiNetworkSnapshot) -> String {
        let base = networkMediumLabel(state.kind)
        return state.isVPNActive ? "\(base) · VPN" : base
    }

    private func handleCameraChange(_ next: ZhiweiCameraSnapshot) {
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

    private func handleDownloadsChange(_ entries: [ZhiweiDownloadEntry], newlyCompleted: ZhiweiDownloadEntry?) {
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
                id: "zhiwei.download.done",
                iconName: "download",
                label: completed.fileName,
                value: hostActions.localize("zhiwei.pulse.downloadDone"),
                progress: 1.0,
                tone: .emerald,
                duration: 6.0,
                priority: 29,
                isSensitive: true,
                isUrgent: true,
                actions: pulseActions
            )
        }
        hostActions.onLiveStateChanged()
    }

    private func handleTimerUpdate(_ state: JadeLivePulseTimerState, didFinish: Bool) {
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

    private func emitPulseIfEnabled(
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
        headsetCard: IslandTransientPulseHeadsetCard? = nil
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
                headsetCard: headsetCard
            )
        )
    }

    private func bumpRevisionAndNotify() {
        lock.withLock { revision &+= 1 }
        hostActions.onLiveStateChanged()
    }

    private func cacheDownloadURLsLocked(_ entries: [ZhiweiDownloadEntry]) {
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

    private func downloadURL(forEntryID id: String) -> URL? {
        lock.withLock {
            if let live = downloadEntries.first(where: { $0.id == id })?.targetURL {
                return live
            }
            return recentDownloadURLsByID[id]
        }
    }

    private func cacheVolumeURLsLocked(_ volumes: [ZhiweiExternalVolumeEntry]) {
        for vol in volumes {
            recentVolumeURLsByID[vol.id] = vol.mountURL
        }
    }

    private func volumeURL(forID id: String) -> URL? {
        lock.withLock {
            if let live = externalVolumes.first(where: { $0.id == id })?.mountURL {
                return live
            }
            return recentVolumeURLsByID[id]
        }
    }

    // MARK: - Snapshot Projection

    private func resolveLayout(size: IslandWidgetSize, isCompartment: Bool) -> JadeLivePulseDeckLayout {
        if isCompartment { return .compartment }
        switch size {
        case .small1x1: return .compact1x1
        case .wide2x1: return .wide2x1
        case .tall1x2: return .tall1x2
        case .canvas2x2: return .canvas2x2
        }
    }

    private func makeLiveSnapshot(layout: JadeLivePulseDeckLayout, isMist: Bool) -> JadeDeclarativeViewSnapshot {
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
            return fc + downloads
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
            Array(extraState.2.prefix(2).map {
                JadeLivePulseAgentSession(
                    id: $0.id,
                    agentName: hostActions.localize("zhiwei.mist.agent"),
                    phase: $0.phase,
                    toolName: nil,
                    summary: nil,
                    progress: $0.progress
                )
            })
        } else {
            Array(extraState.2.prefix(2).map(\.declarativeSession))
        }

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
            downloadsEnabled: cfg.downloadsEnabled,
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
                || lock.withLock({ systemFocusFilter.quietPulses })
        )

        return JadeDeclarativeViewSnapshot(
            title: "zhiwei.widget.title",
            iconName: "zhiweiPulse",
            nodes: [.livePulseDeck(id: "zhiwei.deck.\(layout.rawValue)", model: model)],
            revision: rev
        )
    }

    private func makePreviewSnapshot(layout: JadeLivePulseDeckLayout) -> JadeDeclarativeViewSnapshot {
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
                JadeLivePulseAgentSession(id: "preview.agent.1", agentName: "Claude", phase: .tool, toolName: "SwiftTest", summary: "Running unit tests", progress: 0.72)
            ],
            focusQuietEnabled: true,
            isFocusQuietActive: true
        )
        return JadeDeclarativeViewSnapshot(
            title: "zhiwei.widget.title",
            iconName: "zhiweiPulse",
            nodes: [.livePulseDeck(id: "zhiwei.preview.\(layout.rawValue)", model: model)],
            revision: 1
        )
    }

    // MARK: - Settings Persistence Loading

    private func loadConfiguration(from services: PluginContextServices?) async -> ZhiweiConfiguration {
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
