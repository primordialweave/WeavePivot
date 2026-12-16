import AppKit
import Foundation
import os
import WeaveKernelCore
import WeavePluginKit

/// 敛星 (`WeaveMenuBarPlugin`) — Dual-engine built-in menu-bar icon organizer (`ADR-033`).
///
/// - **Public Core (macOS 26+)**: 100% public `AXUIElement` discovery (`AXExtrasMenuBar` + `MenuBarAgent` slot tree,
///   zero Screen Recording permission) powering an interactive Weave Island Bento / compartment drawer with one-click
///   `AXPress` invocation, plus public `NSStatusItem` spacer folding.
/// - **Isolated Direct-Distribution Backend (macOS 27+, Opt-In)**: Strictly isolated Objective-C
///   `WeaveMenuBarAssessmentBridge` (`MenuBarClientCore.framework`), default OFF, gated on `/Applications` install
///   eligibility + ABI verification, with fail-open cleanup and automatic Clock / Notification Center suspension.
public final class WeaveMenuBarPlugin: @unchecked Sendable,
    WeavePlugin,
    IslandWidgetContributing,
    MenuBarContributing,
    SettingsContributing,
    PluginSettingsObserving,
    QuickCommandContributing,
    QuickCommandExecuting,
    ShortcutContributing,
    ShortcutExecuting,
    DiagnosticContributing
{
    public static let pluginID = BuiltInPluginID.menuBar
    public static let widgetID = "builtin.menubar.drawer"
    /// Public macOS System Settings deep link for Control Center (`MB-P4-02`).
    public static let controlCenterSettingsURL = URL(
        string: "x-apple.systempreferences:com.apple.ControlCenter-Settings.extension"
    )!
    static let storageFilename = "menubar-state-v1.json"
    static let nativeSwitchBookmarkFilename = "controlcenter-container.bookmark"
    static let logger = Logger(subsystem: "com.primordialweave.weavepivot", category: "MenuBarPlugin")
    static let syntheticItemIDPrefix = "bundle:"

    public enum SettingKey {
        public static let systemBarHidingEnabled = "systemBarHidingEnabled"
        public static let autoHideNewApps = "autoHideNewApps"
        public static let autoHidePolicy = "autoHidePolicy"
        public static let enginePreference = "enginePreference"
        public static let autoRehidePolicy = "autoRehidePolicy"
        public static let wideDisplayPolicy = "wideDisplayPolicy"
        public static let scenarioLinkageEnabled = "scenarioLinkageEnabled"
        public static let mistShieldPolicy = "mistShieldPolicy"
        public static let batteryRevealEnabled = "batteryRevealEnabled"
        public static let hoverRevealPopoverEnabled = "hoverRevealPopoverEnabled"
        public static let menuBarScrollRevealEnabled = "menuBarScrollRevealEnabled"
        public static let showSystemIndicatorsGuide = "showSystemIndicatorsGuide"
    }

    public enum ActionID {
        public static let openCompartment = "menubar.openCompartment"
        public static let quickSearch = "menubar.quickSearch"
        public static let scan = "menubar.scan"
        public static let requestAccessibility = "menubar.requestAccessibility"
        public static let toggleReveal = "menubar.toggleReveal"
        public static let toggleHiding = "menubar.toggleHiding"
        public static let clearHidden = "menubar.clearHidden"
        public static let cleanupUninstalled = "menubar.cleanupUninstalled"
        public static let pressPrefix = "menubar.press:"
        public static let toggleHideAppPrefix = "menubar.hideApp:"
        public static let setTierPrefix = "menubar.setTier:"
        public static let togglePinPrefix = "menubar.togglePin:"
        public static let movePinUpPrefix = "menubar.movePinUp:"
        public static let movePinDownPrefix = "menubar.movePinDown:"
        public static let setDisplayModePrefix = "menubar.setDisplayMode:"
    }

    public let manifest: PluginManifest

    public let islandWidgets: [IslandWidgetDescriptor] = [
        IslandWidgetDescriptor(
            id: WeaveMenuBarPlugin.widgetID,
            pluginID: WeaveMenuBarPlugin.pluginID,
            displayNameKey: "plugin.menubar.widget.title",
            iconName: "menuBarStars",
            supportedSizes: [.canvas2x2],
            defaultSize: .canvas2x2,
            placement: .dedicatedCompartment,
            supportsDormantLiveWing: false,
            preferredCompartmentWidth: 540,
            preferredCompartmentHeight: 252,
            order: 16
        )
    ]

    public let quickCommands: [QuickCommandDescriptor] = [
        QuickCommandDescriptor(
            id: ActionID.quickSearch,
            titleKey: "plugin.menubar.cmd.quickSearch",
            iconSystemName: "search"
        ),
        QuickCommandDescriptor(
            id: ActionID.toggleReveal,
            titleKey: "plugin.menubar.cmd.toggleReveal",
            iconSystemName: "eye"
        ),
        QuickCommandDescriptor(
            id: ActionID.scan,
            titleKey: "plugin.menubar.cmd.scan",
            iconSystemName: "refresh"
        ),
        QuickCommandDescriptor(
            id: ActionID.toggleHiding,
            titleKey: "plugin.menubar.cmd.toggleHiding",
            iconSystemName: "menuBarStars"
        ),
    ]

    public let shortcutDescriptors: [PluginShortcutDescriptor] = [
        PluginShortcutDescriptor(
            id: ActionID.quickSearch,
            ownerPluginID: WeaveMenuBarPlugin.pluginID,
            titleKey: "plugin.menubar.shortcut.quickSearch",
            scope: .global
        ),
        PluginShortcutDescriptor(
            id: ActionID.toggleReveal,
            ownerPluginID: WeaveMenuBarPlugin.pluginID,
            titleKey: "plugin.menubar.shortcut.toggleReveal",
            scope: .global
        ),
    ]

    public let settingsDescriptor = PluginSettingsDescriptor(
        pluginID: WeaveMenuBarPlugin.pluginID,
        titleKey: "plugin.menubar.title",
        iconName: "menuBarStars",
        order: 38,
        presentation: .declarative(
            PluginSettingsSchema(
                schemaVersion: 1,
                sections: [
                    PluginSettingSection(
                        id: "menubar.hiding",
                        titleKey: "plugin.menubar.settings.hidingSection",
                        fields: [
                            PluginSettingField(
                                id: SettingKey.systemBarHidingEnabled,
                                titleKey: "plugin.menubar.settings.enableHiding",
                                control: .toggle(defaultValue: false)
                            ),
                            PluginSettingField(
                                id: SettingKey.autoHidePolicy,
                                titleKey: "plugin.menubar.settings.autoHidePolicy",
                                control: .dropdown(
                                    options: [
                                        PluginSettingOption(
                                            id: MenuBarAutoHidePolicy.off.rawValue,
                                            titleKey: "plugin.menubar.autohide.off"
                                        ),
                                        PluginSettingOption(
                                            id: MenuBarAutoHidePolicy.always.rawValue,
                                            titleKey: "plugin.menubar.autohide.always"
                                        ),
                                        PluginSettingOption(
                                            id: MenuBarAutoHidePolicy.onNotchOverflow.rawValue,
                                            titleKey: "plugin.menubar.autohide.onNotchOverflow"
                                        ),
                                    ],
                                    defaultOptionID: MenuBarAutoHidePolicy.off.rawValue
                                )
                            ),
                            PluginSettingField(
                                id: SettingKey.autoRehidePolicy,
                                titleKey: "plugin.menubar.settings.autoRehidePolicy",
                                control: .dropdown(
                                    options: [
                                        PluginSettingOption(
                                            id: MenuBarAutoRehidePolicy.immediate.rawValue,
                                            titleKey: "plugin.menubar.rehide.immediate"
                                        ),
                                        PluginSettingOption(
                                            id: MenuBarAutoRehidePolicy.after3Seconds.rawValue,
                                            titleKey: "plugin.menubar.rehide.after3Seconds"
                                        ),
                                        PluginSettingOption(
                                            id: MenuBarAutoRehidePolicy.after5Seconds.rawValue,
                                            titleKey: "plugin.menubar.rehide.after5Seconds"
                                        ),
                                        PluginSettingOption(
                                            id: MenuBarAutoRehidePolicy.after10Seconds.rawValue,
                                            titleKey: "plugin.menubar.rehide.after10Seconds"
                                        ),
                                        PluginSettingOption(
                                            id: MenuBarAutoRehidePolicy.onAppSwitch.rawValue,
                                            titleKey: "plugin.menubar.rehide.onAppSwitch"
                                        ),
                                        PluginSettingOption(
                                            id: MenuBarAutoRehidePolicy.manual.rawValue,
                                            titleKey: "plugin.menubar.rehide.manual"
                                        ),
                                    ],
                                    defaultOptionID: MenuBarAutoRehidePolicy.after3Seconds.rawValue
                                ),
                                visibleWhen: PluginSettingVisibilityCondition(
                                    fieldID: SettingKey.systemBarHidingEnabled,
                                    matchingValues: ["true"]
                                )
                            ),
                            PluginSettingField(
                                id: SettingKey.enginePreference,
                                titleKey: "plugin.menubar.settings.engineMode",
                                control: .dropdown(
                                    options: [
                                        PluginSettingOption(
                                            id: MenuBarEnginePreference.automatic.rawValue,
                                            titleKey: "plugin.menubar.engine.automatic"
                                        ),
                                        PluginSettingOption(
                                            id: MenuBarEnginePreference.nativeSwitchesPreferred.rawValue,
                                            titleKey: "plugin.menubar.engine.nativeSwitches"
                                        ),
                                        PluginSettingOption(
                                            id: MenuBarEnginePreference.publicSpacerOnly.rawValue,
                                            titleKey: "plugin.menubar.engine.publicSpacer"
                                        ),
                                        PluginSettingOption(
                                            id: MenuBarEnginePreference.assessmentPreferred.rawValue,
                                            titleKey: "plugin.menubar.engine.assessmentMode"
                                        ),
                                    ],
                                    defaultOptionID: MenuBarEnginePreference.automatic.rawValue
                                ),
                                visibleWhen: PluginSettingVisibilityCondition(
                                    fieldID: SettingKey.systemBarHidingEnabled,
                                    matchingValues: ["true"]
                                )
                            ),
                        ]
                    ),
                    PluginSettingSection(
                        id: "menubar.automation",
                        titleKey: "plugin.menubar.settings.automationSection",
                        fields: [
                            PluginSettingField(
                                id: SettingKey.wideDisplayPolicy,
                                titleKey: "plugin.menubar.settings.wideDisplayPolicy",
                                control: .dropdown(
                                    options: [
                                        PluginSettingOption(
                                            id: MenuBarWideDisplayPolicy.followDefault.rawValue,
                                            titleKey: "plugin.menubar.wideDisplay.followDefault"
                                        ),
                                        PluginSettingOption(
                                            id: MenuBarWideDisplayPolicy.onlyAlwaysHidden.rawValue,
                                            titleKey: "plugin.menubar.wideDisplay.onlyAlwaysHidden"
                                        ),
                                    ],
                                    defaultOptionID: MenuBarWideDisplayPolicy.followDefault.rawValue
                                )
                            ),
                            PluginSettingField(
                                id: SettingKey.scenarioLinkageEnabled,
                                titleKey: "plugin.menubar.settings.scenarioLinkage",
                                control: .toggle(defaultValue: true)
                            ),
                            PluginSettingField(
                                id: SettingKey.mistShieldPolicy,
                                titleKey: "plugin.menubar.settings.mistShieldPolicy",
                                control: .dropdown(
                                    options: [
                                        PluginSettingOption(
                                            id: MenuBarMistShieldPolicy.off.rawValue,
                                            titleKey: "plugin.menubar.mistPolicy.off"
                                        ),
                                        PluginSettingOption(
                                            id: MenuBarMistShieldPolicy.hideAllThirdParty.rawValue,
                                            titleKey: "plugin.menubar.mistPolicy.hideAllThirdParty"
                                        ),
                                    ],
                                    defaultOptionID: MenuBarMistShieldPolicy.hideAllThirdParty.rawValue
                                )
                            ),
                            PluginSettingField(
                                id: SettingKey.batteryRevealEnabled,
                                titleKey: "plugin.menubar.settings.batteryReveal",
                                control: .toggle(defaultValue: false)
                            ),
                            PluginSettingField(
                                id: SettingKey.hoverRevealPopoverEnabled,
                                titleKey: "plugin.menubar.settings.hoverRevealPopover",
                                control: .toggle(defaultValue: false)
                            ),
                            PluginSettingField(
                                id: SettingKey.menuBarScrollRevealEnabled,
                                titleKey: "plugin.menubar.settings.menuBarScrollReveal",
                                control: .toggle(defaultValue: false)
                            ),
                            PluginSettingField(
                                id: SettingKey.showSystemIndicatorsGuide,
                                titleKey: "plugin.menubar.settings.showSystemIndicatorsGuide",
                                control: .toggle(defaultValue: false)
                            ),
                        ]
                    ),
                ]
            )
        )
    )

    // MARK: - Injected Collaborators & Runtime State

    let hostActions: MenuBarPluginHostActions
    let scanner: any MenuBarScanning
    let nativeSwitchController: any MenuBarNativeSwitchControlling
    let assessmentController: any MenuBarAssessmentControlling
    let spacerController: any MenuBarSpacerControlling
    let eligibilityProvider: @Sendable () -> MenuBarInstallEligibility
    let macOSMajorVersionProvider: @Sendable () -> Int
    let displayEnvironmentProvider: (@MainActor @Sendable () -> MenuBarDisplayEnvironment)?
    let powerStateProvider: (@MainActor @Sendable () -> MenuBarPowerSourceState)?
    let isAppInstalledProvider: @Sendable (String) -> Bool
    let ownBundleID: String
    let observeWorkspaceNotifications: Bool
    let triggerSettleDelayNanoseconds: UInt64
    let triggerRehideDelayNanoseconds: UInt64?

    @MainActor var activeContext: PluginContext?
    @MainActor var dataDirectory: (any PluginDataDirectoryBroker)?
    @MainActor var persistedState = MenuBarPersistedState()
    @MainActor var discoveredItems: [MenuBarItemEntry] = []
    @MainActor var readOnlySystemIndicators: [MenuBarSystemIndicatorEntry] = []
    final class ObserverTokensBox: @unchecked Sendable {
        private let lock = NSLock()
        private var workspaceObservers: [NSObjectProtocol] = []
        private var accessibilityObserver: NSObjectProtocol?
        private var appSwitchRehideObserver: NSObjectProtocol?

        var hasWorkspaceObservers: Bool {
            lock.withLock { !workspaceObservers.isEmpty }
        }

        var hasAccessibilityObserver: Bool {
            lock.withLock { accessibilityObserver != nil }
        }

        var hasAppSwitchRehideObserver: Bool {
            lock.withLock { appSwitchRehideObserver != nil }
        }

        func setWorkspaceObservers(_ tokens: [NSObjectProtocol]) {
            lock.withLock { workspaceObservers = tokens }
        }

        func setAccessibilityObserver(_ token: NSObjectProtocol?) {
            lock.withLock { accessibilityObserver = token }
        }

        func setAppSwitchRehideObserver(_ token: NSObjectProtocol?) {
            lock.withLock { appSwitchRehideObserver = token }
        }

        func removeAppSwitchRehideObserver() {
            let token: NSObjectProtocol? = lock.withLock {
                let existing = appSwitchRehideObserver
                appSwitchRehideObserver = nil
                return existing
            }
            if let token {
                NSWorkspace.shared.notificationCenter.removeObserver(token)
            }
        }

        func removeWorkspaceAndAccessibilityObservers() {
            let (workspace, accessibility): ([NSObjectProtocol], NSObjectProtocol?) = lock.withLock {
                let ws = workspaceObservers
                let ax = accessibilityObserver
                workspaceObservers.removeAll()
                accessibilityObserver = nil
                return (ws, ax)
            }
            let center = NSWorkspace.shared.notificationCenter
            for token in workspace {
                center.removeObserver(token)
            }
            if let accessibility {
                DistributedNotificationCenter.default().removeObserver(accessibility)
            }
        }

        func removeAll() {
            removeAppSwitchRehideObserver()
            removeWorkspaceAndAccessibilityObservers()
        }
    }

    let observerTokens = ObserverTokensBox()

    @MainActor var cachedEntriesByBundleID: [String: [MenuBarItemEntry]] = [:]
    @MainActor var isTemporarilyRevealed: Bool = false
    @MainActor var temporarilyAllowedBundleIDs: Set<String> = []
    @MainActor var temporaryAllowRehideTasks: [String: Task<Void, Never>] = [:]
    @MainActor var displayEnvironment: MenuBarDisplayEnvironment = .notchCompact
    @MainActor var powerState: MenuBarPowerSourceState = .acPower
    @MainActor var activeWorkspaceProfileID: String?
    @MainActor var isMistShieldEnabled: Bool = false
    @MainActor var triggerMonitor: MenuBarTriggerMonitor?
    @MainActor var eventBusTask: Task<Void, Never>?
    @MainActor var lastFailureReason: String?
    @MainActor var revision: UInt64 = 0
    @MainActor var autoFocusSearchToken: UInt64 = 0
    @MainActor var engineSnapshot = MenuBarEngineSnapshot()
    @MainActor var clockBridge: MenuBarClockClickBridge?
    @MainActor var accessibilityRefreshTask: Task<Void, Never>?
    @MainActor var hasCompletedTrustedScan: Bool = false
    @MainActor var lastKnownTrustedState: Bool = false

    public init(
        hostActions: MenuBarPluginHostActions = MenuBarPluginHostActions(),
        scanner: any MenuBarScanning = LiveAXMenuBarScanner(),
        nativeSwitchController: (any MenuBarNativeSwitchControlling)? = nil,
        assessmentController: (any MenuBarAssessmentControlling)? = nil,
        spacerController: (any MenuBarSpacerControlling)? = nil,
        eligibilityProvider: @escaping @Sendable () -> MenuBarInstallEligibility = {
            MenuBarInstallLocation.currentProcessEligibility()
        },
        macOSMajorVersionProvider: @escaping @Sendable () -> Int = {
            ProcessInfo.processInfo.operatingSystemVersion.majorVersion
        },
        displayEnvironmentProvider: (@MainActor @Sendable () -> MenuBarDisplayEnvironment)? = nil,
        powerStateProvider: (@MainActor @Sendable () -> MenuBarPowerSourceState)? = nil,
        isAppInstalledProvider: @escaping @Sendable (String) -> Bool = { bundleID in
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) != nil
        },
        ownBundleID: String = Bundle.main.bundleIdentifier ?? "com.primordialweave.WeavePivot",
        observeWorkspaceNotifications: Bool = true,
        triggerSettleDelayNanoseconds: UInt64 = 120_000_000,
        triggerRehideDelayNanoseconds: UInt64? = nil
    ) {
        self.hostActions = hostActions
        self.scanner = scanner
        self.nativeSwitchController = nativeSwitchController ?? MainActor.assumeIsolated {
            LiveMenuBarNativeSwitchController()
        }
        self.assessmentController = assessmentController ?? MainActor.assumeIsolated {
            LiveMenuBarAssessmentController()
        }
        self.spacerController = spacerController ?? MainActor.assumeIsolated {
            LiveStatusItemSpacerController()
        }
        self.eligibilityProvider = eligibilityProvider
        self.macOSMajorVersionProvider = macOSMajorVersionProvider
        self.displayEnvironmentProvider = displayEnvironmentProvider
        self.powerStateProvider = powerStateProvider
        self.isAppInstalledProvider = isAppInstalledProvider
        self.ownBundleID = ownBundleID
        self.observeWorkspaceNotifications = observeWorkspaceNotifications
        self.triggerSettleDelayNanoseconds = triggerSettleDelayNanoseconds
        self.triggerRehideDelayNanoseconds = triggerRehideDelayNanoseconds

        self.manifest = PluginManifest(
            id: Self.pluginID,
            displayNameKey: "plugin.menubar.title",
            summaryKey: "plugin.menubar.summary",
            iconName: "menuBarStars",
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
        // NotificationCenter.removeObserver(_:) is thread-safe, so detach every workspace and
        // distributed observer unconditionally regardless of which thread releases the plugin.
        observerTokens.removeAll()
        // Safety net if deallocated without deactivate(); normal lifecycle cleans up on MainActor in deactivate().
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                accessibilityRefreshTask?.cancel()
                accessibilityRefreshTask = nil
                eventBusTask?.cancel()
                eventBusTask = nil
                triggerMonitor?.stop()
                triggerMonitor = nil
                for task in temporaryAllowRehideTasks.values {
                    task.cancel()
                }
                temporaryAllowRehideTasks.removeAll()
                temporarilyAllowedBundleIDs.removeAll()
                clockBridge?.disarm()
                assessmentController.clear()
                spacerController.clear()
                nativeSwitchController.clearAuthorization()
            }
        }
    }

    // MARK: - Lifecycle (`WeavePlugin`)

    public func activate(context: PluginContext) async throws {
        await MainActor.run {
            self.activeContext = context
            self.dataDirectory = context.services?.dataDirectory
            self.hasCompletedTrustedScan = false
            self.lastKnownTrustedState = self.scanner.isAccessibilityTrusted()
            self.isMistShieldEnabled = self.hostActions.isMistEnabled()
            self.activeWorkspaceProfileID = self.hostActions.currentWorkspaceProfileID()
            if let displayReader = self.displayEnvironmentProvider {
                self.displayEnvironment = displayReader()
            } else if self.observeWorkspaceNotifications {
                self.displayEnvironment = MenuBarTriggerMonitor.readLiveDisplayEnvironment()
            }
            if let powerReader = self.powerStateProvider {
                self.powerState = powerReader()
            } else if self.observeWorkspaceNotifications {
                self.powerState = MenuBarTriggerMonitor.readLivePowerState()
            }
        }
        await loadPersistedState()
        try await nativeSwitchController.loadRecovery(from: context.services?.dataDirectory)
        await loadNativeSwitchBookmark()
        await syncSettingsFromStore(context: context)
        await MainActor.run {
            self.installClockBridgeIfNeeded()
            if self.observeWorkspaceNotifications {
                self.registerWorkspaceObservers()
                self.startTriggerMonitorIfNeeded()
            }
            self.startKernelEventBusListener(context: context)
            self.hostActions.onGestureRevealConfigChanged(
                self.persistedState.hoverRevealPopoverEnabled,
                self.persistedState.menuBarScrollRevealEnabled
            )
        }
        if scanner.isAccessibilityTrusted() {
            await performScan(refreshHost: false)
        }
        await reconcileHidingEngine()
    }

    public func deactivate() async {
        var nativeRestoreSucceeded = true
        let shouldRestoreNative = await MainActor.run {
            self.nativeSwitchController.isAuthorized && self.nativeSwitchController.isActive
        }
        if shouldRestoreNative {
            let restoreResult = await nativeSwitchController.restoreAllManagedApps(ownBundleID: ownBundleID)
            if case .success(let report) = restoreResult {
                await MainActor.run {
                    self.persistedState.nativeSwitchOriginalAllowedByBundleID = report.updatedBaseline
                }
                await savePersistedState()
            } else if case .failure(let error) = restoreResult {
                nativeRestoreSucceeded = false
                let detail = LogRedactor.redact(error.localizedDescription)
                Self.logger.error("Native switch restore during deactivation failed: \(detail, privacy: .public)")
                await MainActor.run {
                    self.hostActions.showToast(self.localizedNativeSwitchFailureMessage(for: error), true)
                    self.engineSnapshot = MenuBarEngineSnapshot(
                        activeEngine: .nativeSwitches,
                        installEligibility: self.engineSnapshot.installEligibility,
                        assessmentFrameworkAvailable: self.engineSnapshot.assessmentFrameworkAvailable,
                        assessmentDetail: self.engineSnapshot.assessmentDetail,
                        nativeSwitchesAuthorized: self.nativeSwitchController.isAuthorized,
                        isTemporarilyRevealed: false,
                        activeHiddenCount: self.nativeSwitchController.managedBaseline.count,
                        lastFailureReason: detail,
                        displayEnvironment: self.displayEnvironment,
                        powerState: self.powerState
                    )
                }
            }
        }
        await MainActor.run {
            self.hostActions.onGestureRevealConfigChanged(false, false)
            self.accessibilityRefreshTask?.cancel()
            self.accessibilityRefreshTask = nil
            self.eventBusTask?.cancel()
            self.eventBusTask = nil
            self.triggerMonitor?.stop()
            self.triggerMonitor = nil
            self.cancelAllTemporaryAllows()
            self.removeWorkspaceObservers()
            self.clockBridge?.disarm()
            self.assessmentController.clear()
            self.spacerController.clear()
            if nativeRestoreSucceeded {
                self.nativeSwitchController.clearAuthorization()
            }
            self.isTemporarilyRevealed = false
            self.readOnlySystemIndicators = []
            self.hasCompletedTrustedScan = false
            self.lastKnownTrustedState = false
            self.activeContext = nil
            if nativeRestoreSucceeded {
                self.dataDirectory = nil
                self.engineSnapshot = MenuBarEngineSnapshot(
                    activeEngine: .publicDrawerOnly,
                    installEligibility: self.eligibilityProvider(),
                    assessmentFrameworkAvailable: false,
                    assessmentDetail: "inactive",
                    nativeSwitchesAuthorized: false,
                    displayEnvironment: self.displayEnvironment,
                    powerState: self.powerState
                )
            }
        }
    }

    // MARK: - Settings (`PluginSettingsObserving`)

    public func handleSettingChanged(key: String, value: PluginSettingValue?) async {
        await MainActor.run {
            switch key {
            case SettingKey.systemBarHidingEnabled:
                let enabled = value?.boolValue ?? false
                self.persistedState.systemBarHidingEnabled = enabled
                if !enabled {
                    self.isTemporarilyRevealed = false
                    self.cancelAllTemporaryAllows()
                }
            case SettingKey.autoHideNewApps:
                let enabled = value?.boolValue ?? false
                self.persistedState.autoHideNewApps = enabled
                if enabled {
                    if self.persistedState.autoHidePolicy == .off {
                        self.persistedState.autoHidePolicy = .always
                    }
                } else {
                    self.persistedState.autoHidePolicy = .off
                }
            case SettingKey.autoHidePolicy:
                if value == nil {
                    self.persistedState.autoHidePolicy = .off
                    self.persistedState.autoHideNewApps = false
                } else if let raw = value?.stringValue, let policy = MenuBarAutoHidePolicy(rawValue: raw) {
                    self.persistedState.autoHidePolicy = policy
                    self.persistedState.autoHideNewApps = (policy != .off)
                }
            case SettingKey.enginePreference:
                if value == nil {
                    self.persistedState.enginePreference = .automatic
                } else if let raw = value?.stringValue, let pref = MenuBarEnginePreference(rawValue: raw) {
                    self.persistedState.enginePreference = pref
                }
            case SettingKey.autoRehidePolicy:
                let resolvedPolicy: MenuBarAutoRehidePolicy? = if value == nil {
                    .after3Seconds
                } else if let raw = value?.stringValue {
                    MenuBarAutoRehidePolicy(rawValue: raw)
                } else {
                    nil
                }
                if let policy = resolvedPolicy {
                    self.persistedState.autoRehidePolicy = policy
                    if policy != .onAppSwitch {
                        self.removeAppSwitchRehideObserver()
                    }
                }
            case SettingKey.wideDisplayPolicy:
                if value == nil {
                    self.persistedState.wideDisplayPolicy = .followDefault
                } else if let raw = value?.stringValue, let policy = MenuBarWideDisplayPolicy(rawValue: raw) {
                    self.persistedState.wideDisplayPolicy = policy
                }
            case SettingKey.scenarioLinkageEnabled:
                self.persistedState.scenarioLinkageEnabled = value?.boolValue ?? true
            case SettingKey.mistShieldPolicy:
                if value == nil {
                    self.persistedState.mistShieldPolicy = .hideAllThirdParty
                } else if let raw = value?.stringValue, let policy = MenuBarMistShieldPolicy(rawValue: raw) {
                    self.persistedState.mistShieldPolicy = policy
                }
            case SettingKey.batteryRevealEnabled:
                self.persistedState.batteryRevealEnabled = value?.boolValue ?? false
            case SettingKey.hoverRevealPopoverEnabled:
                self.persistedState.hoverRevealPopoverEnabled = value?.boolValue ?? false
            case SettingKey.menuBarScrollRevealEnabled:
                self.persistedState.menuBarScrollRevealEnabled = value?.boolValue ?? false
            case SettingKey.showSystemIndicatorsGuide:
                let enabled = value?.boolValue ?? false
                self.persistedState.showSystemIndicatorsGuide = enabled
                if !enabled {
                    self.readOnlySystemIndicators = []
                }
            default:
                return
            }
            self.revision += 1
        }
        await savePersistedState()
        if key == SettingKey.showSystemIndicatorsGuide {
            let isGuideEnabled = await MainActor.run { self.persistedState.showSystemIndicatorsGuide }
            if isGuideEnabled {
                _ = await scanReadOnlySystemIndicators()
            }
        }
        await reconcileHidingEngine()
        await MainActor.run {
            self.hostActions.onGestureRevealConfigChanged(
                self.persistedState.hoverRevealPopoverEnabled,
                self.persistedState.menuBarScrollRevealEnabled
            )
            self.hostActions.refreshIslandWidgets()
        }
    }

    // MARK: - Menu Bar Contribution (`MenuBarContributing`)

    public var supportsMenuBarPin: Bool { true }

    public var pinnedMenuBarItems: [PluginMenuBarItemDescriptor] {
        [
            PluginMenuBarItemDescriptor(
                id: ActionID.openCompartment,
                pluginID: Self.pluginID,
                titleKey: "plugin.menubar.menu.openCompartment",
                order: 0
            ),
            PluginMenuBarItemDescriptor(
                id: ActionID.toggleReveal,
                pluginID: Self.pluginID,
                titleKey: "plugin.menubar.cmd.toggleReveal",
                order: 10
            ),
            PluginMenuBarItemDescriptor(
                id: ActionID.scan,
                pluginID: Self.pluginID,
                titleKey: "plugin.menubar.cmd.scan",
                order: 20
            ),
        ]
    }

    public var menuBarItems: [PluginMenuBarItemDescriptor] {
        pinnedMenuBarItems
    }

    public func executeMenuBarItem(itemID: String) async throws {
        switch itemID {
        case ActionID.openCompartment:
            await MainActor.run {
                self.hostActions.openCompartment()
            }
        default:
            try await executeQuickCommand(commandID: itemID)
        }
    }

    // MARK: - Quick Commands & Shortcuts

    public func executeQuickCommand(commandID: String) async throws {
        switch commandID {
        case ActionID.quickSearch:
            await MainActor.run {
                self.autoFocusSearchToken &+= 1
                self.revision += 1
                self.hostActions.openQuickSearch()
            }
        case ActionID.toggleReveal:
            await toggleTemporaryReveal()
        case ActionID.scan:
            await performScan(refreshHost: true)
        case ActionID.toggleHiding:
            let next = await MainActor.run { !self.persistedState.systemBarHidingEnabled }
            await setSystemBarHidingEnabled(next)
        default:
            break
        }
    }

    public func executeShortcut(actionID: String) async throws {
        try await executeQuickCommand(commandID: actionID)
    }

    // MARK: - Public State & Testing Accessors

    @MainActor
    public func currentSnapshot() -> MenuBarEngineSnapshot {
        engineSnapshot
    }

    @MainActor
    public func currentPersistedState() -> MenuBarPersistedState {
        persistedState
    }

    @MainActor
    public func currentDiscoveredItems() -> [MenuBarItemEntry] {
        discoveredItems
    }

    @MainActor
    public func currentReadOnlySystemIndicators() -> [MenuBarSystemIndicatorEntry] {
        readOnlySystemIndicators
    }

    // MARK: - Core Operations

    /// Re-checks live Accessibility trust and immediately re-scans / refreshes Island widgets
    /// whenever permission transitions (including while WeavePivot stays in the background).
    @discardableResult
    public func refreshAfterPermissionChange(forceScan: Bool = false) async -> Bool {
        let trusted = scanner.isAccessibilityTrusted()
        let shouldUpdate = await MainActor.run { () -> Bool in
            let changed = trusted != self.lastKnownTrustedState
            let needsInitial = trusted && !self.hasCompletedTrustedScan
            self.lastKnownTrustedState = trusted
            return changed || needsInitial || forceScan
        }
        guard shouldUpdate else { return trusted }
        await performScan(refreshHost: true)
        return trusted
    }

    public func performScan(refreshHost: Bool) async {
        guard scanner.isAccessibilityTrusted() else {
            await MainActor.run {
                self.discoveredItems = []
                self.hasCompletedTrustedScan = false
                self.lastKnownTrustedState = false
                self.revision += 1
                if refreshHost {
                    self.hostActions.refreshIslandWidgets()
                }
            }
            return
        }

        let scanned = await scanner.scanMenuBarItems()
        let items = scanned.filter { isManageableBundleID($0.bundleID) }
        var stateChanged = false
        await MainActor.run {
            self.discoveredItems = items
            self.hasCompletedTrustedScan = true
            self.lastKnownTrustedState = true
            if self.pruneNonManageablePersistedEntries() {
                stateChanged = true
            }
            let hasOverflowedItems = items.contains(where: \.isOverflowed)
            var groupedDiscovered: [String: [MenuBarItemEntry]] = [:]
            for item in items {
                groupedDiscovered[item.bundleID, default: []].append(item)
                let shouldAutoHide = MenuBarProfileEngine.shouldAutoHideNewApp(
                    bundleID: item.bundleID,
                    policy: self.persistedState.autoHidePolicy,
                    knownBundleIDs: self.persistedState.knownBundleIDs,
                    ownBundleID: self.ownBundleID,
                    pinnedVisibleBundleIDs: self.persistedState.pinnedVisibleBundleIDs,
                    displayEnvironment: self.displayEnvironment,
                    hasOverflowedItems: hasOverflowedItems
                )
                if self.persistedState.knownBundleIDs.insert(item.bundleID).inserted {
                    stateChanged = true
                }
                if shouldAutoHide,
                   !self.persistedState.hiddenBundleIDs.contains(item.bundleID),
                   !self.persistedState.alwaysHiddenBundleIDs.contains(item.bundleID)
                {
                    self.persistedState.setTier(.collected, for: item.bundleID)
                    stateChanged = true
                }
                if self.persistedState.knownAppNames[item.bundleID] != item.appName {
                    self.persistedState.knownAppNames[item.bundleID] = item.appName
                    stateChanged = true
                }
            }
            for (bundleID, entries) in groupedDiscovered {
                self.cachedEntriesByBundleID[bundleID] = entries.sorted { $0.itemIndex < $1.itemIndex }
            }
            self.cachedEntriesByBundleID = self.cachedEntriesByBundleID.filter {
                self.isManageableBundleID($0.key)
            }
            self.revision += 1
        }
        if stateChanged {
            await savePersistedState()
        }
        await reconcileHidingEngine()
        if refreshHost {
            await MainActor.run {
                self.hostActions.refreshIslandWidgets()
            }
        }
    }

    /// Assigns an application to one of the three visibility tiers (`MB-P1-01`).
    public func setAppTier(_ tier: MenuBarAppTier, for bundleID: String, refreshHost: Bool = true) async {
        guard isManageableBundleID(bundleID) else { return }
        let autoEnabledHiding: Bool = await MainActor.run {
            var enabledNow = false
            self.temporaryAllowRehideTasks.removeValue(forKey: bundleID)?.cancel()
            self.temporarilyAllowedBundleIDs.remove(bundleID)
            if self.temporarilyAllowedBundleIDs.isEmpty {
                self.removeAppSwitchRehideObserver()
            }
            self.persistedState.setTier(tier, for: bundleID)
            if tier != .pinnedVisible {
                if tier == .collected {
                    self.isTemporarilyRevealed = false
                }
                if !self.persistedState.systemBarHidingEnabled {
                    self.persistedState.systemBarHidingEnabled = true
                    enabledNow = true
                }
            }
            self.revision += 1
            return enabledNow
        }
        if autoEnabledHiding,
           let settings = await MainActor.run(body: { self.activeContext?.services?.settings }) {
            try? await settings.setValue(.bool(true), forKey: SettingKey.systemBarHidingEnabled)
        }
        await savePersistedState()
        await reconcileHidingEngine()
        await MainActor.run {
            if autoEnabledHiding {
                self.hostActions.onSettingsChanged()
            }
            if refreshHost {
                self.hostActions.refreshIslandWidgets()
            }
        }
    }

    public func toggleHideApp(bundleID: String, refreshHost: Bool = true) async {
        guard isManageableBundleID(bundleID) else { return }
        let currentTier = await MainActor.run { self.persistedState.tier(for: bundleID) }
        let nextTier: MenuBarAppTier = currentTier == .pinnedVisible ? .collected : .pinnedVisible
        await setAppTier(nextTier, for: bundleID, refreshHost: refreshHost)
    }

    /// Toggles starred favorite pinning for an application (`MB-P1-03`).
    public func toggleFavoritePin(bundleID: String, refreshHost: Bool = true) async {
        guard isManageableBundleID(bundleID) else { return }
        await MainActor.run {
            self.persistedState.toggleFavoritePin(bundleID)
            self.revision += 1
        }
        await savePersistedState()
        if refreshHost {
            await MainActor.run {
                self.hostActions.refreshIslandWidgets()
            }
        }
    }

    /// Reorders a starred favorite app up (`delta < 0`) or down (`delta > 0`) (`MB-P1-03`).
    @discardableResult
    public func moveFavoritePin(bundleID: String, delta: Int, refreshHost: Bool = true) async -> Bool {
        guard isManageableBundleID(bundleID) else { return false }
        let moved = await MainActor.run { () -> Bool in
            let changed = self.persistedState.moveFavoritePin(bundleID, by: delta)
            if changed {
                self.revision += 1
            }
            return changed
        }
        guard moved else { return false }
        await savePersistedState()
        if refreshHost {
            await MainActor.run {
                self.hostActions.refreshIslandWidgets()
            }
        }
        return true
    }

    /// Updates the auto-rehide policy (`MB-P1-05`).
    public func setAutoRehidePolicy(_ policy: MenuBarAutoRehidePolicy, refreshHost: Bool = true) async {
        await MainActor.run {
            self.persistedState.autoRehidePolicy = policy
            if policy != .onAppSwitch {
                self.removeAppSwitchRehideObserver()
            }
            self.revision += 1
        }
        if let settings = await MainActor.run(body: { self.activeContext?.services?.settings }) {
            try? await settings.setValue(.string(policy.rawValue), forKey: SettingKey.autoRehidePolicy)
        }
        await savePersistedState()
        await MainActor.run {
            self.hostActions.onSettingsChanged()
            if refreshHost {
                self.hostActions.refreshIslandWidgets()
            }
        }
    }

    public func setSystemBarHidingEnabled(_ enabled: Bool, refreshHost: Bool = true) async {
        await MainActor.run {
            self.persistedState.systemBarHidingEnabled = enabled
            if !enabled {
                self.isTemporarilyRevealed = false
                self.cancelAllTemporaryAllows()
            }
            self.revision += 1
        }
        if let settings = await MainActor.run(body: { self.activeContext?.services?.settings }) {
            try? await settings.setValue(.bool(enabled), forKey: SettingKey.systemBarHidingEnabled)
        }
        await savePersistedState()
        await reconcileHidingEngine()
        await MainActor.run {
            self.hostActions.onSettingsChanged()
            if refreshHost {
                self.hostActions.refreshIslandWidgets()
            }
        }
    }

    public func toggleTemporaryReveal(refreshHost: Bool = true) async {
        await MainActor.run {
            self.isTemporarilyRevealed.toggle()
            if !self.isTemporarilyRevealed {
                self.cancelAllTemporaryAllows()
            }
            self.revision += 1
        }
        await reconcileHidingEngine()
        if refreshHost {
            await MainActor.run {
                self.hostActions.refreshIslandWidgets()
            }
        }
    }

    public func triggerItem(id: String) async -> Bool {
        let runningBundleIDs = scanner.runningApplicationBundleIDs()
        let resolved: (entry: MenuBarItemEntry, fromLiveDiscovery: Bool)? = await MainActor.run {
            if let live = self.discoveredItems.first(where: { $0.id == id }) {
                return (live, true)
            }
            if let cached = self.cachedEntriesByBundleID.values
                .flatMap({ $0 })
                .first(where: { $0.id == id }),
               self.isManageableBundleID(cached.bundleID),
               runningBundleIDs.contains(cached.bundleID) {
                return (cached, false)
            }
            if id.hasPrefix(Self.syntheticItemIDPrefix) {
                let bundleID = String(id.dropFirst(Self.syntheticItemIDPrefix.count))
                guard self.isManageableBundleID(bundleID), runningBundleIDs.contains(bundleID) else {
                    return nil
                }
                let cached = self.cachedEntriesByBundleID[bundleID]?.first
                let appName = self.persistedState.knownAppNames[bundleID] ?? cached?.appName ?? bundleID
                let entry = MenuBarItemEntry(
                    id: cached?.id ?? id,
                    bundleID: bundleID,
                    appName: appName,
                    appBundlePath: cached?.appBundlePath ?? self.resolveAppBundlePath(for: bundleID),
                    itemTitle: cached?.itemTitle ?? appName,
                    pid: cached?.pid ?? 0,
                    isOverflowed: false,
                    isSystemApp: false,
                    itemIndex: cached?.itemIndex ?? 0
                )
                return (entry, false)
            }
            return nil
        }
        guard let resolved else { return false }
        var target = resolved.entry

        // If Native Switches or Assessment Mode is currently hiding this app (whether via base tiers,
        // display profile, WorkspaceProfile scenario, or Mist Shield overlay), temporarily allow ONLY
        // this single bundle ID so macOS exposes its status item/menu cleanly, then apply auto-rehide.
        let (needsTemporaryAllow, newlyAllowed, usesNativeSwitchSettle) = await MainActor.run { () -> (Bool, Bool, Bool) in
            let resolution = self.currentEffectiveResolution()
            let hiddenRightNow = resolution.effectiveHiddenBundleIDs.contains(target.bundleID)
                && !resolution.effectiveTemporarilyRevealedBundleIDs.contains(target.bundleID)
            let nativeActive = self.nativeSwitchController.isActive
            let engineManaged = self.persistedState.systemBarHidingEnabled
                && (hiddenRightNow || self.temporarilyAllowedBundleIDs.contains(target.bundleID))
                && (self.assessmentController.isActive || nativeActive || self.temporarilyAllowedBundleIDs.contains(target.bundleID))
            guard engineManaged else { return (false, false, false) }
            self.temporaryAllowRehideTasks.removeValue(forKey: target.bundleID)?.cancel()
            let inserted = self.temporarilyAllowedBundleIDs.insert(target.bundleID).inserted
            return (true, inserted, nativeActive)
        }

        if newlyAllowed {
            await reconcileHidingEngine()
            if triggerSettleDelayNanoseconds > 0 {
                let effectiveDelay = usesNativeSwitchSettle
                    ? max(triggerSettleDelayNanoseconds, 220_000_000)
                    : triggerSettleDelayNanoseconds
                try? await Task.sleep(nanoseconds: effectiveDelay)
            }
        }

        // Hidden apps disappear from AX discovery while Assessment Mode hides them.
        // Once temporarily allowed above, probe once for a fresh live AX entry matching `itemIndex`.
        if !resolved.fromLiveDiscovery && scanner.isAccessibilityTrusted() {
            let refreshed = await scanner.scanMenuBarItems()
            let sameBundle = refreshed.filter { $0.bundleID == target.bundleID }.sorted { $0.itemIndex < $1.itemIndex }
            if let liveMatch = sameBundle.first(where: { $0.itemIndex == target.itemIndex }) ?? sameBundle.first {
                target = liveMatch
                await MainActor.run {
                    self.cachedEntriesByBundleID[liveMatch.bundleID] = sameBundle
                }
            }
        }

        let pressed = await scanner.triggerItem(target)
        await MainActor.run {
            let key = pressed ? "plugin.menubar.toast.triggered" : "plugin.menubar.toast.triggerFailed"
            let fallback = pressed ? "Opened menu bar item" : "Could not trigger menu bar item"
            let msg = self.hostActions.localize(key, fallback)
            self.hostActions.showToast(msg, !pressed)
        }

        if needsTemporaryAllow {
            if !pressed {
                let removed = await MainActor.run { () -> Bool in
                    let wasPresent = self.temporarilyAllowedBundleIDs.remove(target.bundleID) != nil
                    if self.temporarilyAllowedBundleIDs.isEmpty {
                        self.removeAppSwitchRehideObserver()
                    }
                    return wasPresent
                }
                if removed {
                    await reconcileHidingEngine()
                }
            } else {
                await MainActor.run {
                    self.scheduleTemporaryAllowRehide(for: target.bundleID)
                }
            }
        }
        return pressed
    }

    public func handleApplicationLaunched(bundleID: String, appName: String) async {
        guard isManageableBundleID(bundleID) else { return }
        var stateChanged = false
        await MainActor.run {
            let hasOverflowedItems = self.discoveredItems.contains(where: \.isOverflowed)
            let shouldHide = MenuBarProfileEngine.shouldAutoHideNewApp(
                bundleID: bundleID,
                policy: self.persistedState.autoHidePolicy,
                knownBundleIDs: self.persistedState.knownBundleIDs,
                ownBundleID: self.ownBundleID,
                pinnedVisibleBundleIDs: self.persistedState.pinnedVisibleBundleIDs,
                displayEnvironment: self.displayEnvironment,
                hasOverflowedItems: hasOverflowedItems
            )
            if self.persistedState.knownBundleIDs.insert(bundleID).inserted {
                stateChanged = true
            }
            if self.persistedState.knownAppNames[bundleID] != appName {
                self.persistedState.knownAppNames[bundleID] = appName
                stateChanged = true
            }
            if shouldHide {
                self.persistedState.setTier(.collected, for: bundleID)
                stateChanged = true
            }
        }
        if stateChanged {
            await savePersistedState()
        }
        await reconcileHidingEngine()
    }

    /// Returns current Native Switches authorization & runtime summary for Settings UI (`ADR-037`).
    @MainActor
    public func nativeSwitchesStatus() -> (
        isSupportedMacOS: Bool,
        isAuthorized: Bool,
        isActiveEngine: Bool,
        managedCount: Int
    ) {
        (
            isSupportedMacOS: macOSMajorVersionProvider() >= 27,
            isAuthorized: nativeSwitchController.isAuthorized,
            isActiveEngine: engineSnapshot.activeEngine == .nativeSwitches,
            managedCount: nativeSwitchController.managedBaseline.count
        )
    }

    /// Persists a validated `group.com.apple.controlcenter` security-scoped bookmark and reconciles hiding (`ADR-037`).
    @discardableResult
    public func installNativeSwitchBookmark(_ bookmarkData: Data) async -> Result<Void, Error> {
        let installResult = await MainActor.run {
            self.nativeSwitchController.installBookmark(bookmarkData)
        }
        switch installResult {
        case .failure(let error):
            return .failure(error)
        case .success(let refreshedBookmark):
            let dataToPersist = refreshedBookmark ?? bookmarkData
            if let dir = await MainActor.run(body: { self.dataDirectory }) {
                do {
                    try await dir.writeFile(dataToPersist, relativePath: Self.nativeSwitchBookmarkFilename)
                } catch {
                    await nativeSwitchController.clearAuthorization()
                    return .failure(error)
                }
            }
            await reconcileHidingEngine()
            await MainActor.run {
                self.hostActions.onSettingsChanged()
                self.hostActions.refreshIslandWidgets()
            }
            return .success(())
        }
    }

    /// Restores every app suppressed via Native Switches back to its original pre-WeavePivot `isAllowed` value (`ADR-037`).
    /// Also pauses `systemBarHidingEnabled` so subsequent reconciles don't immediately re-hide them.
    @discardableResult
    public func restoreNativeSwitchesToBaseline() async -> Result<Int, Error> {
        let restoreResult = await nativeSwitchController.restoreAllManagedApps(ownBundleID: ownBundleID)
        switch restoreResult {
        case .failure(let error):
            return .failure(error)
        case .success(let report):
            let settings = await MainActor.run { () -> (any PluginSettingsBroker)? in
                self.persistedState.systemBarHidingEnabled = false
                self.persistedState.nativeSwitchOriginalAllowedByBundleID = report.updatedBaseline
                self.isTemporarilyRevealed = false
                self.cancelAllTemporaryAllows()
                self.revision += 1
                return self.activeContext?.services?.settings
            }
            if let settings {
                try? await settings.setValue(.bool(false), forKey: SettingKey.systemBarHidingEnabled)
            }
            await savePersistedState()
            await reconcileHidingEngine()
            await MainActor.run {
                self.hostActions.onSettingsChanged()
                self.hostActions.refreshIslandWidgets()
            }
            return .success(report.changedBundleIDs.count)
        }
    }

    /// Cleanly restores all Native-Switch-managed apps, removes the stored bookmark, and releases security scope (`ADR-037`).
    @discardableResult
    public func revokeNativeSwitchAuthorization() async -> Result<Void, Error> {
        var failure: Error?
        if await MainActor.run(body: { self.nativeSwitchController.isAuthorized }) {
            let result = await nativeSwitchController.restoreAllManagedApps(ownBundleID: ownBundleID)
            switch result {
            case .success(let report):
                await MainActor.run { self.persistedState.nativeSwitchOriginalAllowedByBundleID = report.updatedBaseline }
                await savePersistedState()
            case .failure(let error):
                failure = error
            }
        }

        let dir = await MainActor.run { () -> (any PluginDataDirectoryBroker)? in
            self.nativeSwitchController.clearAuthorization()
            self.revision += 1
            return self.dataDirectory
        }
        if let dir {
            do {
                try await dir.deleteFile(relativePath: Self.nativeSwitchBookmarkFilename)
            } catch {
                // Invalidate any retained bookmark even if removing the file failed.
                try? await dir.writeFile(Data(), relativePath: Self.nativeSwitchBookmarkFilename)
                failure = error
            }
        }
        await reconcileHidingEngine()
        await MainActor.run {
            self.hostActions.onSettingsChanged()
            self.hostActions.refreshIslandWidgets()
        }
        if let failure { return .failure(failure) }
        return .success(())
    }

    /// Reconciles the hiding engine (Native Switches / Assessment Mode / Public Spacer / Public Drawer Only)
    /// against persisted config, display/scenario/Mist/power overlays, running apps, `/Applications`
    /// eligibility, native-switch authorization, and fail-open rules (`ADR-033` / `ADR-037`).
    public func reconcileHidingEngine() async {
        let running = scanner.runningApplicationBundleIDs()
        let majorVersion = macOSMajorVersionProvider()
        let eligibility = eligibilityProvider()

        let (state, revealed, tempAllowed, displayEnv, profileID, mistActive, currentPower, probe, nativeAuthorized) = await MainActor.run {
            let p = self.assessmentController.probeAvailability()
            return (
                self.persistedState,
                self.isTemporarilyRevealed,
                self.temporarilyAllowedBundleIDs,
                self.displayEnvironment,
                self.activeWorkspaceProfileID,
                self.isMistShieldEnabled,
                self.powerState,
                p,
                self.nativeSwitchController.isAuthorized
            )
        }

        let resolution = MenuBarProfileEngine.resolveEffectiveSets(
            state: state,
            runningBundleIDs: running,
            isTemporarilyRevealed: revealed,
            temporarilyAllowedBundleIDs: tempAllowed,
            displayEnvironment: displayEnv,
            activeWorkspaceProfileID: profileID,
            isMistShieldEnabled: mistActive,
            powerState: currentPower,
            ownBundleID: ownBundleID
        )

        let hasActiveHidden = MenuBarAllowlist.needsRestriction(
            runningBundleIDs: running,
            hiddenBundleIDs: resolution.effectiveHiddenBundleIDs,
            temporarilyRevealedBundleIDs: resolution.effectiveTemporarilyRevealedBundleIDs,
            ownBundleID: ownBundleID
        )
        let hasStrictHiddenRunning = MenuBarAllowlist.needsRestriction(
            runningBundleIDs: running,
            hiddenBundleIDs: resolution.strictHiddenBundleIDs,
            temporarilyRevealedBundleIDs: tempAllowed,
            ownBundleID: ownBundleID
        )

        let targetEngine = MenuBarAllowlist.resolveEngine(
            macOSMajorVersion: majorVersion,
            systemBarHidingEnabled: state.systemBarHidingEnabled,
            preference: state.enginePreference,
            installEligibility: eligibility,
            assessmentAvailable: probe.compatible,
            hasActiveHiddenRunningApps: hasActiveHidden,
            isTemporarilyRevealed: revealed,
            isAssessmentSuspended: await MainActor.run { self.assessmentController.isSuspended },
            hasAlwaysHiddenRunningApps: hasStrictHiddenRunning,
            nativeSwitchesAuthorized: nativeAuthorized
        )

        var restoreFailure: Error?
        // Whenever leaving `.nativeSwitches` (e.g. hiding turned off, Temporary Reveal, or engine switched),
        // restore all managed native switches back to their pre-WeavePivot baseline so nothing is orphaned.
        if targetEngine != .nativeSwitches {
            let shouldRestoreNative = await MainActor.run {
                self.nativeSwitchController.isAuthorized && self.nativeSwitchController.isActive
            }
            if shouldRestoreNative {
                let restoreResult = await nativeSwitchController.restoreAllManagedApps(ownBundleID: ownBundleID)
                if case .success(let report) = restoreResult {
                    let baselineChanged = await MainActor.run { () -> Bool in
                        guard self.persistedState.nativeSwitchOriginalAllowedByBundleID != report.updatedBaseline else {
                            return false
                        }
                        self.persistedState.nativeSwitchOriginalAllowedByBundleID = report.updatedBaseline
                        return true
                    }
                    if baselineChanged {
                        await savePersistedState()
                    }
                } else if case .failure(let error) = restoreResult {
                    if error is CancellationError { return }
                    restoreFailure = error
                    Self.logger.error(
                        "Native switch restore before engine switch failed: \(LogRedactor.redact(error.localizedDescription), privacy: .public)"
                    )
                }
            }
        }

        if let restoreFailure {
            let message = await MainActor.run { () -> String in
                let detail = LogRedactor.redact(restoreFailure.localizedDescription)
                self.lastFailureReason = detail
                self.revision += 1
                let localized = self.localizedNativeSwitchFailureMessage(for: restoreFailure)
                self.hostActions.showToast(localized, true)
                return localized
            }
            _ = message
            return
        }

        var resolvedEngine = targetEngine
        var failureNote: String? = nil

        switch targetEngine {
        case .publicDrawerOnly:
            await MainActor.run {
                self.clockBridge?.setArmed(false)
                self.assessmentController.clear()
                self.spacerController.clear()
            }
        case .publicSpacer:
            await MainActor.run {
                self.clockBridge?.setArmed(false)
                self.assessmentController.clear()
                self.spacerController.setCollapsed(true, macOSMajorVersion: majorVersion)
            }
        case .nativeSwitches:
            await MainActor.run {
                self.clockBridge?.setArmed(false)
                self.assessmentController.clear()
                self.spacerController.clear()
            }
            let effectiveHiddenNow = resolution.effectiveHiddenBundleIDs
                .subtracting(resolution.effectiveTemporarilyRevealedBundleIDs)
                .subtracting([ownBundleID])
            let result = await nativeSwitchController.applyHiddenBundleIDs(
                effectiveHiddenNow,
                ownBundleID: ownBundleID
            )
            switch result {
            case .success(let report):
                let baselineChanged = await MainActor.run { () -> Bool in
                    guard self.persistedState.nativeSwitchOriginalAllowedByBundleID != report.updatedBaseline else {
                        return false
                    }
                    self.persistedState.nativeSwitchOriginalAllowedByBundleID = report.updatedBaseline
                    return true
                }
                if baselineChanged {
                    await savePersistedState()
                }
            case .failure(let error):
                if error is CancellationError {
                    return
                }
                resolvedEngine = .publicDrawerOnly
                Self.logger.error("MenuBar Native Switches failed: \(LogRedactor.redact(error.localizedDescription), privacy: .public)")
                let localizedFailure = await MainActor.run { () -> String in
                    let message = self.localizedNativeSwitchFailureMessage(for: error)
                    self.hostActions.showToast(message, true)
                    return message
                }
                failureNote = localizedFailure
            }
        case .assessmentSuspended:
            await MainActor.run {
                self.spacerController.clear()
                self.clockBridge?.setArmed(true)
            }
        case .assessmentMode:
            await MainActor.run {
                self.spacerController.clear()
            }
            let allowlist = MenuBarAllowlist.allowedBundleIdentifiers(
                runningBundleIDs: running,
                knownBundleIDs: state.knownBundleIDs,
                hiddenBundleIDs: resolution.effectiveHiddenBundleIDs,
                temporarilyRevealedBundleIDs: resolution.effectiveTemporarilyRevealedBundleIDs,
                ownBundleID: ownBundleID
            )
            let result = await assessmentController.applyAllowlist(
                bundleIDs: allowlist,
                systemItems: MenuBarAllowlist.systemItemsAllowAll
            )
            switch result {
            case .success:
                await MainActor.run {
                    self.clockBridge?.setArmed(true)
                }
            case .failure(let error):
                if error is CancellationError {
                    return
                }
                resolvedEngine = .publicDrawerOnly
                Self.logger.error("MenuBar Assessment Mode failed: \(LogRedactor.redact(error.localizedDescription), privacy: .public)")
                let localizedFailure = await MainActor.run { () -> String in
                    self.clockBridge?.setArmed(false)
                    let message = self.localizedAssessmentFailureMessage(for: error)
                    self.hostActions.showToast(message, true)
                    return message
                }
                failureNote = localizedFailure
            }
        }

        await MainActor.run {
            self.lastFailureReason = failureNote
            self.engineSnapshot = MenuBarEngineSnapshot(
                activeEngine: resolvedEngine,
                installEligibility: eligibility,
                assessmentFrameworkAvailable: probe.compatible,
                assessmentDetail: probe.detail,
                nativeSwitchesAuthorized: self.nativeSwitchController.isAuthorized,
                isTemporarilyRevealed: revealed,
                activeHiddenCount: resolution.activeHiddenRunningCount,
                lastFailureReason: failureNote,
                displayEnvironment: displayEnv,
                powerState: currentPower
            )
            self.revision += 1
        }
    }
}
