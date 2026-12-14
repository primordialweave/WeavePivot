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
    private static let storageFilename = "menubar-state-v1.json"
    private static let logger = Logger(subsystem: "com.primordialweave.weavepivot", category: "MenuBarPlugin")
    private static let syntheticItemIDPrefix = "bundle:"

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
                                            id: MenuBarEnginePreference.publicSpacerOnly.rawValue,
                                            titleKey: "plugin.menubar.engine.publicSpacer"
                                        ),
                                        PluginSettingOption(
                                            id: MenuBarEnginePreference.assessmentPreferred.rawValue,
                                            titleKey: "plugin.menubar.engine.assessmentMode"
                                        ),
                                    ],
                                    defaultOptionID: MenuBarEnginePreference.automatic.rawValue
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
                                        PluginSettingOption(
                                            id: MenuBarWideDisplayPolicy.customProfile.rawValue,
                                            titleKey: "plugin.menubar.wideDisplay.customProfile"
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
                                            id: MenuBarMistShieldPolicy.hideAdditionalApps.rawValue,
                                            titleKey: "plugin.menubar.mistPolicy.hideAdditional"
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
                    PluginSettingSection(
                        id: "menubar.permissions",
                        titleKey: "plugin.menubar.settings.permissionSection",
                        fields: [
                            PluginSettingField(
                                id: "accessibilityPermission",
                                titleKey: "plugin.menubar.settings.accessibility",
                                control: .permissionLink(permission: .accessibility),
                                requiresCapability: .accessibilityEventPost
                            )
                        ]
                    ),
                ]
            )
        )
    )

    // MARK: - Injected Collaborators & Runtime State

    private let hostActions: MenuBarPluginHostActions
    private let scanner: any MenuBarScanning
    private let assessmentController: any MenuBarAssessmentControlling
    private let spacerController: any MenuBarSpacerControlling
    private let eligibilityProvider: @Sendable () -> MenuBarInstallEligibility
    private let macOSMajorVersionProvider: @Sendable () -> Int
    private let displayEnvironmentProvider: (@MainActor @Sendable () -> MenuBarDisplayEnvironment)?
    private let powerStateProvider: (@MainActor @Sendable () -> MenuBarPowerSourceState)?
    private let isAppInstalledProvider: @Sendable (String) -> Bool
    private let ownBundleID: String
    private let observeWorkspaceNotifications: Bool
    private let triggerSettleDelayNanoseconds: UInt64
    private let triggerRehideDelayNanoseconds: UInt64?

    @MainActor private var activeContext: PluginContext?
    @MainActor private var dataDirectory: (any PluginDataDirectoryBroker)?
    @MainActor private var persistedState = MenuBarPersistedState()
    @MainActor private var discoveredItems: [MenuBarItemEntry] = []
    @MainActor private var readOnlySystemIndicators: [MenuBarSystemIndicatorEntry] = []
    @MainActor private var cachedEntriesByBundleID: [String: [MenuBarItemEntry]] = [:]
    @MainActor private var isTemporarilyRevealed: Bool = false
    @MainActor private var temporarilyAllowedBundleIDs: Set<String> = []
    @MainActor private var temporaryAllowRehideTasks: [String: Task<Void, Never>] = [:]
    @MainActor private var appSwitchRehideObserver: NSObjectProtocol?
    @MainActor private var displayEnvironment: MenuBarDisplayEnvironment = .notchCompact
    @MainActor private var powerState: MenuBarPowerSourceState = .acPower
    @MainActor private var activeWorkspaceProfileID: String?
    @MainActor private var isMistShieldEnabled: Bool = false
    @MainActor private var triggerMonitor: MenuBarTriggerMonitor?
    @MainActor private var eventBusTask: Task<Void, Never>?
    @MainActor private var lastFailureReason: String?
    @MainActor private var revision: UInt64 = 0
    @MainActor private var autoFocusSearchToken: UInt64 = 0
    @MainActor private var engineSnapshot = MenuBarEngineSnapshot()
    @MainActor private var clockBridge: MenuBarClockClickBridge?
    @MainActor private var workspaceObservers: [NSObjectProtocol] = []
    @MainActor private var accessibilityObserver: NSObjectProtocol?
    @MainActor private var accessibilityRefreshTask: Task<Void, Never>?
    @MainActor private var hasCompletedTrustedScan: Bool = false
    @MainActor private var lastKnownTrustedState: Bool = false

    public init(
        hostActions: MenuBarPluginHostActions = MenuBarPluginHostActions(),
        scanner: any MenuBarScanning = LiveAXMenuBarScanner(),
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
                if let token = accessibilityObserver {
                    DistributedNotificationCenter.default().removeObserver(token)
                    accessibilityObserver = nil
                }
                let center = NSWorkspace.shared.notificationCenter
                if let switchToken = appSwitchRehideObserver {
                    center.removeObserver(switchToken)
                    appSwitchRehideObserver = nil
                }
                for token in workspaceObservers {
                    center.removeObserver(token)
                }
                workspaceObservers.removeAll()
                clockBridge?.disarm()
                assessmentController.clear()
                spacerController.clear()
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
            self.isTemporarilyRevealed = false
            self.readOnlySystemIndicators = []
            self.hasCompletedTrustedScan = false
            self.lastKnownTrustedState = false
            self.activeContext = nil
            self.dataDirectory = nil
            self.engineSnapshot = MenuBarEngineSnapshot(
                activeEngine: .publicDrawerOnly,
                installEligibility: self.eligibilityProvider(),
                assessmentFrameworkAvailable: false,
                assessmentDetail: "inactive",
                displayEnvironment: self.displayEnvironment,
                powerState: self.powerState
            )
        }
    }

    // MARK: - Settings (`PluginSettingsObserving`)

    public func handleSettingChanged(key: String, value: PluginSettingValue?) async {
        await MainActor.run {
            switch key {
            case SettingKey.systemBarHidingEnabled:
                self.persistedState.systemBarHidingEnabled = value?.boolValue ?? false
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
                if let raw = value?.stringValue, let policy = MenuBarAutoHidePolicy(rawValue: raw) {
                    self.persistedState.autoHidePolicy = policy
                    self.persistedState.autoHideNewApps = (policy != .off)
                }
            case SettingKey.enginePreference:
                if let raw = value?.stringValue, let pref = MenuBarEnginePreference(rawValue: raw) {
                    self.persistedState.enginePreference = pref
                }
            case SettingKey.autoRehidePolicy:
                if let raw = value?.stringValue, let policy = MenuBarAutoRehidePolicy(rawValue: raw) {
                    self.persistedState.autoRehidePolicy = policy
                }
            case SettingKey.wideDisplayPolicy:
                if let raw = value?.stringValue, let policy = MenuBarWideDisplayPolicy(rawValue: raw) {
                    self.persistedState.wideDisplayPolicy = policy
                }
            case SettingKey.scenarioLinkageEnabled:
                self.persistedState.scenarioLinkageEnabled = value?.boolValue ?? true
            case SettingKey.mistShieldPolicy:
                if let raw = value?.stringValue, let policy = MenuBarMistShieldPolicy(rawValue: raw) {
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

    // MARK: - Phase 4 Local JSON Transfer & Read-Only System Indicator Guide

    /// Exports 敛星's portable configuration as versioned JSON (`MB-P4-01`).
    /// Never exports `com.apple.*`, own bundle ID, or sensitive engine / permission escalation flags.
    public func exportConfigurationJSONData() async throws -> Data {
        let state = await MainActor.run { self.persistedState }
        return try MenuBarConfigTransfer.exportJSONData(from: state, ownBundleID: ownBundleID)
    }

    /// Atomically validates and imports a versioned JSON snapshot (`MB-P4-01`).
    /// Strips `com.apple.*` & own bundle ID, preserves local sensitive switches without escalation,
    /// and leaves existing state completely untouched if validation fails.
    @discardableResult
    public func importConfigurationJSONData(
        _ data: Data,
        refreshHost: Bool = true
    ) async throws -> MenuBarConfigImportReport {
        let currentState = await MainActor.run { self.persistedState }
        let (mergedState, report) = try MenuBarConfigTransfer.importJSONData(
            data,
            into: currentState,
            ownBundleID: ownBundleID
        )

        let settings = await MainActor.run { () -> (any PluginSettingsBroker)? in
            self.cancelAllTemporaryAllows()
            self.persistedState = mergedState
            _ = self.pruneNonManageablePersistedEntries()
            self.revision += 1
            return self.activeContext?.services?.settings
        }

        // Sync non-sensitive policy fields back to PluginSettingsStore so Settings controls stay aligned.
        if let settings {
            try? await settings.setValue(.string(mergedState.autoHidePolicy.rawValue), forKey: SettingKey.autoHidePolicy)
            try? await settings.setValue(.bool(mergedState.autoHideNewApps), forKey: SettingKey.autoHideNewApps)
            try? await settings.setValue(.string(mergedState.autoRehidePolicy.rawValue), forKey: SettingKey.autoRehidePolicy)
            try? await settings.setValue(.string(mergedState.wideDisplayPolicy.rawValue), forKey: SettingKey.wideDisplayPolicy)
            try? await settings.setValue(.bool(mergedState.scenarioLinkageEnabled), forKey: SettingKey.scenarioLinkageEnabled)
            try? await settings.setValue(.string(mergedState.mistShieldPolicy.rawValue), forKey: SettingKey.mistShieldPolicy)
            try? await settings.setValue(.bool(mergedState.batteryRevealEnabled), forKey: SettingKey.batteryRevealEnabled)
        }

        await savePersistedState()
        await reconcileHidingEngine()
        if refreshHost {
            await MainActor.run {
                self.hostActions.refreshIslandWidgets()
            }
        }
        return report
    }

    /// Toggles the opt-in read-only Control Center indicator guide (`MB-P4-02`, default OFF).
    public func setShowSystemIndicatorsGuide(_ enabled: Bool, refreshHost: Bool = true) async {
        await MainActor.run {
            self.persistedState.showSystemIndicatorsGuide = enabled
            if !enabled {
                self.readOnlySystemIndicators = []
            }
            self.revision += 1
        }
        if let settings = await MainActor.run(body: { self.activeContext?.services?.settings }) {
            try? await settings.setValue(.bool(enabled), forKey: SettingKey.showSystemIndicatorsGuide)
        }
        await savePersistedState()
        if enabled {
            _ = await scanReadOnlySystemIndicators()
        }
        if refreshHost {
            await MainActor.run {
                self.hostActions.refreshIslandWidgets()
            }
        }
    }

    /// Scans running `com.apple.*` menu-bar indicators strictly read-only for Settings guidance (`MB-P4-02`).
    /// Never writes any `com.apple.*` entry into `persistedState`, `discoveredItems`, or hiding allowlists.
    @discardableResult
    public func scanReadOnlySystemIndicators() async -> [MenuBarSystemIndicatorEntry] {
        let enabled = await MainActor.run { self.persistedState.showSystemIndicatorsGuide }
        guard enabled else {
            await MainActor.run {
                self.readOnlySystemIndicators = []
            }
            return []
        }
        let scanned = await scanner.scanSystemIndicatorsReadOnly()
        let filtered = scanned.filter { MenuBarAllowlist.isAppleProcess($0.bundleID) }
        await MainActor.run {
            self.readOnlySystemIndicators = filtered
        }
        return filtered
    }

    /// Computes the live effective hiding resolution from current runtime display, scenario, Mist Shield, and power states.
    @MainActor
    public func currentEffectiveResolution() -> MenuBarEffectiveResolution {
        MenuBarProfileEngine.resolveEffectiveSets(
            state: persistedState,
            runningBundleIDs: scanner.runningApplicationBundleIDs(),
            isTemporarilyRevealed: isTemporarilyRevealed,
            temporarilyAllowedBundleIDs: temporarilyAllowedBundleIDs,
            displayEnvironment: displayEnvironment,
            activeWorkspaceProfileID: activeWorkspaceProfileID,
            isMistShieldEnabled: isMistShieldEnabled,
            powerState: powerState,
            ownBundleID: ownBundleID
        )
    }

    // MARK: - Phase 2 Display, Scenario, Mist Shield & Smart Triggers

    /// Handles a deduplicated display topology flip (`MB-P2-01`).
    public func handleDisplayEnvironmentChanged(
        _ environment: MenuBarDisplayEnvironment,
        refreshHost: Bool = true
    ) async {
        let changed = await MainActor.run { () -> Bool in
            guard self.displayEnvironment != environment else { return false }
            self.displayEnvironment = environment
            self.revision += 1
            return true
        }
        guard changed else { return }
        await reconcileHidingEngine()
        if refreshHost {
            await MainActor.run {
                self.hostActions.refreshIslandWidgets()
            }
        }
    }

    /// Handles a deduplicated AC / Battery / Low-Power transition (`MB-P2-03`).
    public func handlePowerStateChanged(
        _ nextPowerState: MenuBarPowerSourceState,
        refreshHost: Bool = true
    ) async {
        let changed = await MainActor.run { () -> Bool in
            guard self.powerState != nextPowerState else { return false }
            self.powerState = nextPowerState
            self.revision += 1
            return true
        }
        guard changed else { return }
        await reconcileHidingEngine()
        if refreshHost {
            await MainActor.run {
                self.hostActions.refreshIslandWidgets()
            }
        }
    }

    /// Handles a WeavePivot `WorkspaceProfile` switch from the kernel event bus (`MB-P2-02`).
    public func handleWorkspaceProfileChanged(
        _ profileID: String?,
        refreshHost: Bool = true
    ) async {
        let changed = await MainActor.run { () -> Bool in
            guard self.activeWorkspaceProfileID != profileID else { return false }
            self.activeWorkspaceProfileID = profileID
            self.revision += 1
            return true
        }
        guard changed else { return }
        await reconcileHidingEngine()
        if refreshHost {
            await MainActor.run {
                self.hostActions.refreshIslandWidgets()
            }
        }
    }

    /// Handles a Mist Shield (`雾隐盾`) toggle from the kernel event bus (`MB-P2-02`).
    public func handleMistShieldChanged(
        _ enabled: Bool,
        refreshHost: Bool = true
    ) async {
        let changed = await MainActor.run { () -> Bool in
            guard self.isMistShieldEnabled != enabled else { return false }
            self.isMistShieldEnabled = enabled
            self.revision += 1
            return true
        }
        guard changed else { return }
        await reconcileHidingEngine()
        if refreshHost {
            await MainActor.run {
                self.hostActions.refreshIslandWidgets()
            }
        }
    }

    /// Configures the Display-Aware policy for wide external displays (`MB-P2-01`).
    public func setWideDisplayPolicy(
        _ policy: MenuBarWideDisplayPolicy,
        customHiddenBundleIDs: Set<String>? = nil,
        refreshHost: Bool = true
    ) async {
        await MainActor.run {
            self.persistedState.wideDisplayPolicy = policy
            if let customHiddenBundleIDs {
                self.persistedState.wideDisplayHiddenBundleIDs = customHiddenBundleIDs.filter {
                    self.isManageableBundleID($0)
                }
            }
            self.revision += 1
        }
        if let settings = await MainActor.run(body: { self.activeContext?.services?.settings }) {
            try? await settings.setValue(.string(policy.rawValue), forKey: SettingKey.wideDisplayPolicy)
        }
        await savePersistedState()
        await reconcileHidingEngine()
        if refreshHost {
            await MainActor.run {
                self.hostActions.refreshIslandWidgets()
            }
        }
    }

    /// Configures the Mist Shield (`雾隐盾`) menu bar overlay policy (`MB-P2-02`).
    public func setMistShieldPolicy(
        _ policy: MenuBarMistShieldPolicy,
        additionalHiddenBundleIDs: Set<String>? = nil,
        refreshHost: Bool = true
    ) async {
        await MainActor.run {
            self.persistedState.mistShieldPolicy = policy
            if let additionalHiddenBundleIDs {
                self.persistedState.mistShieldHiddenBundleIDs = additionalHiddenBundleIDs.filter {
                    self.isManageableBundleID($0)
                }
            }
            self.revision += 1
        }
        if let settings = await MainActor.run(body: { self.activeContext?.services?.settings }) {
            try? await settings.setValue(.string(policy.rawValue), forKey: SettingKey.mistShieldPolicy)
        }
        await savePersistedState()
        await reconcileHidingEngine()
        if refreshHost {
            await MainActor.run {
                self.hostActions.refreshIslandWidgets()
            }
        }
    }

    /// Toggles automatic linkage with WeavePivot's `WorkspaceProfile` switcher (`MB-P2-02`).
    public func setScenarioLinkageEnabled(_ enabled: Bool, refreshHost: Bool = true) async {
        await MainActor.run {
            self.persistedState.scenarioLinkageEnabled = enabled
            self.revision += 1
        }
        if let settings = await MainActor.run(body: { self.activeContext?.services?.settings }) {
            try? await settings.setValue(.bool(enabled), forKey: SettingKey.scenarioLinkageEnabled)
        }
        await savePersistedState()
        await reconcileHidingEngine()
        if refreshHost {
            await MainActor.run {
                self.hostActions.refreshIslandWidgets()
            }
        }
    }

    /// Sets or removes an explicit menu bar rule binding for a specific `WorkspaceProfile` ID (`MB-P2-02`).
    public func setScenarioBinding(
        _ binding: MenuBarScenarioProfileBinding?,
        forProfileID profileID: String,
        refreshHost: Bool = true
    ) async {
        guard !profileID.isEmpty else { return }
        await MainActor.run {
            if let binding {
                let sanitized = MenuBarScenarioProfileBinding(
                    mode: binding.mode,
                    customHiddenBundleIDs: binding.customHiddenBundleIDs.filter { self.isManageableBundleID($0) }
                )
                self.persistedState.scenarioBindings[profileID] = sanitized
            } else {
                self.persistedState.scenarioBindings.removeValue(forKey: profileID)
            }
            self.revision += 1
        }
        await savePersistedState()
        await reconcileHidingEngine()
        if refreshHost {
            await MainActor.run {
                self.hostActions.refreshIslandWidgets()
            }
        }
    }

    /// Configures the smart auto-collection policy for newly launched apps (`MB-P2-03`).
    public func setAutoHidePolicy(_ policy: MenuBarAutoHidePolicy, refreshHost: Bool = true) async {
        await MainActor.run {
            self.persistedState.autoHidePolicy = policy
            self.persistedState.autoHideNewApps = (policy != .off)
            self.revision += 1
        }
        if let settings = await MainActor.run(body: { self.activeContext?.services?.settings }) {
            try? await settings.setValue(.string(policy.rawValue), forKey: SettingKey.autoHidePolicy)
            try? await settings.setValue(.bool(policy != .off), forKey: SettingKey.autoHideNewApps)
        }
        await savePersistedState()
        if refreshHost {
            await MainActor.run {
                self.hostActions.refreshIslandWidgets()
            }
        }
    }

    /// Configures automatic battery-mode release for power-monitoring apps (`MB-P2-03`).
    public func setBatteryRevealEnabled(
        _ enabled: Bool,
        visibleBundleIDs: Set<String>? = nil,
        refreshHost: Bool = true
    ) async {
        await MainActor.run {
            self.persistedState.batteryRevealEnabled = enabled
            if let visibleBundleIDs {
                self.persistedState.batteryVisibleBundleIDs = visibleBundleIDs.filter {
                    self.isManageableBundleID($0)
                }
            }
            self.revision += 1
        }
        if let settings = await MainActor.run(body: { self.activeContext?.services?.settings }) {
            try? await settings.setValue(.bool(enabled), forKey: SettingKey.batteryRevealEnabled)
        }
        await savePersistedState()
        await reconcileHidingEngine()
        if refreshHost {
            await MainActor.run {
                self.hostActions.refreshIslandWidgets()
            }
        }
    }

    // MARK: - Phase 3 Dual View, Gesture Reveal & History Purification (`MB-P3-01` ～ `MB-P3-03`)

    /// Switches and persists 敛星's deck presentation mode (`.detailedList` ↔ `.compactStarGrid`, `MB-P3-01`).
    public func setDeckDisplayMode(_ mode: MenuBarDeckDisplayMode, refreshHost: Bool = true) async {
        let changed = await MainActor.run { () -> Bool in
            guard self.persistedState.deckDisplayMode != mode else { return false }
            self.persistedState.deckDisplayMode = mode
            self.revision += 1
            return true
        }
        guard changed else { return }
        await savePersistedState()
        if refreshHost {
            await MainActor.run {
                self.hostActions.refreshIslandWidgets()
            }
        }
    }

    /// Toggles opt-in hover-to-open popover on 敛星's pinned standalone menu bar icon (`MB-P3-02`, default OFF).
    public func setHoverRevealPopoverEnabled(_ enabled: Bool, refreshHost: Bool = true) async {
        await MainActor.run {
            self.persistedState.hoverRevealPopoverEnabled = enabled
            self.revision += 1
        }
        if let settings = await MainActor.run(body: { self.activeContext?.services?.settings }) {
            try? await settings.setValue(.bool(enabled), forKey: SettingKey.hoverRevealPopoverEnabled)
        }
        await savePersistedState()
        await MainActor.run {
            self.hostActions.onGestureRevealConfigChanged(
                self.persistedState.hoverRevealPopoverEnabled,
                self.persistedState.menuBarScrollRevealEnabled
            )
            if refreshHost {
                self.hostActions.refreshIslandWidgets()
            }
        }
    }

    /// Toggles opt-in top menu bar blank-zone scroll wheel to toggle Temporary Reveal (`MB-P3-02`, default OFF).
    public func setMenuBarScrollRevealEnabled(_ enabled: Bool, refreshHost: Bool = true) async {
        await MainActor.run {
            self.persistedState.menuBarScrollRevealEnabled = enabled
            self.revision += 1
        }
        if let settings = await MainActor.run(body: { self.activeContext?.services?.settings }) {
            try? await settings.setValue(.bool(enabled), forKey: SettingKey.menuBarScrollRevealEnabled)
        }
        await savePersistedState()
        await MainActor.run {
            self.hostActions.onGestureRevealConfigChanged(
                self.persistedState.hoverRevealPopoverEnabled,
                self.persistedState.menuBarScrollRevealEnabled
            )
            if refreshHost {
                self.hostActions.refreshIslandWidgets()
            }
        }
    }

    /// Returns persisted third-party bundle IDs that are neither currently running nor installed on disk (`MB-P3-03`).
    @MainActor
    public func uninstalledPersistedBundleIDs() -> Set<String> {
        let running = scanner.runningApplicationBundleIDs()
        var candidates: Set<String> = persistedState.knownBundleIDs
        candidates.formUnion(persistedState.hiddenBundleIDs)
        candidates.formUnion(persistedState.alwaysHiddenBundleIDs)
        candidates.formUnion(persistedState.pinnedVisibleBundleIDs)
        candidates.formUnion(persistedState.pinnedBundleIDs)
        candidates.formUnion(persistedState.wideDisplayHiddenBundleIDs)
        candidates.formUnion(persistedState.mistShieldHiddenBundleIDs)
        candidates.formUnion(persistedState.batteryVisibleBundleIDs)
        candidates.formUnion(persistedState.knownAppNames.keys)
        for binding in persistedState.scenarioBindings.values {
            candidates.formUnion(binding.customHiddenBundleIDs)
        }
        let checkInstalled = isAppInstalledProvider
        return Set(candidates.filter { bundleID in
            isManageableBundleID(bundleID) && !running.contains(bundleID) && !checkInstalled(bundleID)
        })
    }

    /// Removes only uninstalled apps from persisted state while preserving installed-but-not-running items (`MB-P3-03`).
    @discardableResult
    public func cleanupUninstalledApps(refreshHost: Bool = true) async -> Set<String> {
        let removed: Set<String> = await MainActor.run {
            let uninstalled = self.uninstalledPersistedBundleIDs()
            guard !uninstalled.isEmpty else { return [] }
            self.persistedState.hiddenBundleIDs.subtract(uninstalled)
            self.persistedState.alwaysHiddenBundleIDs.subtract(uninstalled)
            self.persistedState.pinnedVisibleBundleIDs.subtract(uninstalled)
            self.persistedState.knownBundleIDs.subtract(uninstalled)
            self.persistedState.pinnedBundleIDs.subtract(uninstalled)
            self.persistedState.pinnedOrder = MenuBarPersistedState.normalizedPinnedOrder(
                self.persistedState.pinnedOrder,
                pinnedSet: self.persistedState.pinnedBundleIDs
            )
            self.persistedState.wideDisplayHiddenBundleIDs.subtract(uninstalled)
            self.persistedState.mistShieldHiddenBundleIDs.subtract(uninstalled)
            self.persistedState.batteryVisibleBundleIDs.subtract(uninstalled)
            for id in uninstalled {
                self.persistedState.knownAppNames.removeValue(forKey: id)
                self.cachedEntriesByBundleID.removeValue(forKey: id)
            }
            self.persistedState.scenarioBindings = self.persistedState.scenarioBindings.mapValues { binding in
                MenuBarScenarioProfileBinding(
                    mode: binding.mode,
                    customHiddenBundleIDs: binding.customHiddenBundleIDs.subtracting(uninstalled)
                )
            }
            self.revision += 1
            return uninstalled
        }
        guard !removed.isEmpty else { return [] }
        await savePersistedState()
        await reconcileHidingEngine()
        await MainActor.run {
            let template = self.hostActions.localize("plugin.menubar.toast.cleanedUninstalled", "Cleaned %lld uninstalled app(s)")
            let message = String(format: template, Int64(removed.count))
            self.hostActions.showToast(message, false)
            if refreshHost {
                self.hostActions.refreshIslandWidgets()
            }
        }
        return removed
    }

    /// Aggregates discovered third-party items + remembered persisted apps into per-app rows for UI and tests.
    /// Apple system processes (`com.apple.*`) and WeavePivot itself are always excluded.
    /// `filterMode` changes view presentation only and never mutates hiding engine state (`MB-P3-03`).
    @MainActor
    public func managedApps(
        filterQuery: String = "",
        filterMode: MenuBarDeckFilterMode = .all
    ) -> [MenuBarManagedApp] {
        let running = scanner.runningApplicationBundleIDs()

        var grouped: [String: [MenuBarItemEntry]] = [:]
        for item in discoveredItems where isManageableBundleID(item.bundleID) {
            grouped[item.bundleID, default: []].append(item)
        }

        let rememberedIDs = persistedState.allHiddenBundleIDs.union(persistedState.knownBundleIDs)
        let favoriteOrderIndex: [String: Int] = Dictionary(
            uniqueKeysWithValues: MenuBarPersistedState
                .normalizedPinnedOrder(persistedState.pinnedOrder, pinnedSet: persistedState.pinnedBundleIDs)
                .enumerated()
                .map { ($0.element, $0.offset) }
        )

        var apps: [MenuBarManagedApp] = []
        apps.reserveCapacity(grouped.count + rememberedIDs.count)

        for (bundleID, rawEntries) in grouped {
            let entries = rawEntries.sorted { $0.itemIndex < $1.itemIndex }
            let first = entries[0]
            let overflowed = entries.contains(where: \.isOverflowed)
            apps.append(
                MenuBarManagedApp(
                    bundleID: bundleID,
                    appName: first.appName,
                    appBundlePath: first.appBundlePath,
                    isSystemApp: false,
                    isRunning: running.contains(bundleID),
                    isOverflowed: overflowed,
                    itemCount: entries.count,
                    primaryItemID: first.id,
                    tier: persistedState.tier(for: bundleID),
                    isFavoritePinned: persistedState.pinnedBundleIDs.contains(bundleID),
                    subItems: entries
                )
            )
        }

        for rememberedID in rememberedIDs where grouped[rememberedID] == nil && isManageableBundleID(rememberedID) {
            let isRunning = running.contains(rememberedID)
            let tier = persistedState.tier(for: rememberedID)
            // Running `.pinnedVisible` apps without a live status item are not menu-bar apps right now;
            // running hidden apps stay clickable, and non-running persisted apps fold into "Not Running (N)".
            if isRunning && tier == .pinnedVisible {
                continue
            }
            let cachedEntries = (cachedEntriesByBundleID[rememberedID] ?? []).sorted { $0.itemIndex < $1.itemIndex }
            let primaryCached = cachedEntries.first
            let name = persistedState.knownAppNames[rememberedID] ?? primaryCached?.appName ?? rememberedID
            let resolvedBundlePath = primaryCached?.appBundlePath ?? resolveAppBundlePath(for: rememberedID)
            let resolvedPrimaryItemID: String? = isRunning
                ? (primaryCached?.id ?? (Self.syntheticItemIDPrefix + rememberedID))
                : nil
            apps.append(
                MenuBarManagedApp(
                    bundleID: rememberedID,
                    appName: name,
                    appBundlePath: resolvedBundlePath,
                    isSystemApp: false,
                    isRunning: isRunning,
                    isOverflowed: false,
                    itemCount: isRunning ? cachedEntries.count : 0,
                    primaryItemID: resolvedPrimaryItemID,
                    tier: tier,
                    isFavoritePinned: persistedState.pinnedBundleIDs.contains(rememberedID),
                    subItems: isRunning ? cachedEntries : []
                )
            )
        }

        let filtered = apps.filter { app in
            switch filterMode {
            case .all:
                break
            case .running:
                guard app.isRunning else { return false }
            case .collected:
                guard app.tier != .pinnedVisible else { return false }
            }
            return MenuBarSearchMatcher.matches(
                query: filterQuery,
                appName: app.appName,
                bundleID: app.bundleID
            )
        }

        return filtered.sorted { lhs, rhs in
            if lhs.isFavoritePinned != rhs.isFavoritePinned {
                return lhs.isFavoritePinned && !rhs.isFavoritePinned
            }
            if lhs.isFavoritePinned && rhs.isFavoritePinned {
                let lhsRank = favoriteOrderIndex[lhs.bundleID] ?? Int.max
                let rhsRank = favoriteOrderIndex[rhs.bundleID] ?? Int.max
                if lhsRank != rhsRank { return lhsRank < rhsRank }
            }
            let lhsHidden = lhs.tier != .pinnedVisible
            let rhsHidden = rhs.tier != .pinnedVisible
            if lhsHidden != rhsHidden { return lhsHidden && !rhsHidden }
            if lhs.tier != rhs.tier {
                // Keep `.alwaysHidden` cleanly grouped after `.collected` or deterministically ordered.
                return lhs.tier == .alwaysHidden && rhs.tier == .collected
            }
            if lhs.isOverflowed != rhs.isOverflowed { return lhs.isOverflowed && !rhs.isOverflowed }
            return lhs.appName.localizedCaseInsensitiveCompare(rhs.appName) == .orderedAscending
        }
    }

    private func isManageableBundleID(_ bundleID: String) -> Bool {
        !bundleID.isEmpty && bundleID != ownBundleID && !MenuBarAllowlist.isAppleProcess(bundleID)
    }

    @MainActor
    private func resolveAppBundlePath(for bundleID: String) -> String? {
        if let runningPath = NSRunningApplication
            .runningApplications(withBundleIdentifier: bundleID)
            .first(where: { !$0.isTerminated })?
            .bundleURL?.path {
            return runningPath
        }
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)?.path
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
            var groupedDiscovered: [String: [MenuBarItemEntry]] = [:]
            for item in items {
                groupedDiscovered[item.bundleID, default: []].append(item)
                if self.persistedState.knownBundleIDs.insert(item.bundleID).inserted {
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
        if refreshHost {
            await MainActor.run {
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
        if refreshHost {
            await MainActor.run {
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
        if refreshHost {
            await MainActor.run {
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

        // If Assessment Mode is currently hiding this app (whether via base tiers, display profile,
        // WorkspaceProfile scenario, or Mist Shield overlay), temporarily allow ONLY this single bundle ID
        // so macOS exposes its status item/menu cleanly, then apply the configured auto-rehide policy.
        let (needsTemporaryAllow, newlyAllowed) = await MainActor.run { () -> (Bool, Bool) in
            let resolution = self.currentEffectiveResolution()
            let hiddenRightNow = resolution.effectiveHiddenBundleIDs.contains(target.bundleID)
                && !resolution.effectiveTemporarilyRevealedBundleIDs.contains(target.bundleID)
            let assessmentManaged = self.persistedState.systemBarHidingEnabled
                && (hiddenRightNow || self.temporarilyAllowedBundleIDs.contains(target.bundleID))
                && (self.assessmentController.isActive || self.temporarilyAllowedBundleIDs.contains(target.bundleID))
            guard assessmentManaged else { return (false, false) }
            self.temporaryAllowRehideTasks.removeValue(forKey: target.bundleID)?.cancel()
            let inserted = self.temporarilyAllowedBundleIDs.insert(target.bundleID).inserted
            return (true, inserted)
        }

        if newlyAllowed {
            await reconcileHidingEngine()
            if triggerSettleDelayNanoseconds > 0 {
                try? await Task.sleep(nanoseconds: triggerSettleDelayNanoseconds)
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

    /// Reconciles the dual hiding engine (Assessment Mode / Public Spacer / Public Drawer Only)
    /// against persisted config, display/scenario/Mist/power overlays, running apps, `/Applications`
    /// eligibility, and fail-open rules.
    public func reconcileHidingEngine() async {
        let running = scanner.runningApplicationBundleIDs()
        let majorVersion = macOSMajorVersionProvider()
        let eligibility = eligibilityProvider()

        let (state, revealed, tempAllowed, displayEnv, profileID, mistActive, currentPower, probe) = await MainActor.run {
            let p = self.assessmentController.probeAvailability()
            return (
                self.persistedState,
                self.isTemporarilyRevealed,
                self.temporarilyAllowedBundleIDs,
                self.displayEnvironment,
                self.activeWorkspaceProfileID,
                self.isMistShieldEnabled,
                self.powerState,
                p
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
            hasAlwaysHiddenRunningApps: hasStrictHiddenRunning
        )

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
                failureNote = error.localizedDescription
                resolvedEngine = .publicDrawerOnly
                Self.logger.error("MenuBar Assessment Mode failed: \(LogRedactor.redact(error.localizedDescription), privacy: .public)")
                await MainActor.run {
                    self.clockBridge?.setArmed(false)
                    let msg = self.hostActions.localize("plugin.menubar.status.drawerOnly", error.localizedDescription)
                    self.hostActions.showToast("\(msg): \(error.localizedDescription)", true)
                }
            }
        }

        await MainActor.run {
            self.lastFailureReason = failureNote
            self.engineSnapshot = MenuBarEngineSnapshot(
                activeEngine: resolvedEngine,
                installEligibility: eligibility,
                assessmentFrameworkAvailable: probe.compatible,
                assessmentDetail: probe.detail,
                isTemporarilyRevealed: revealed,
                activeHiddenCount: resolution.activeHiddenRunningCount,
                lastFailureReason: failureNote,
                displayEnvironment: displayEnv,
                powerState: currentPower
            )
            self.revision += 1
        }
    }

    // MARK: - Island Bento & Compartment Widget (`IslandWidgetContributing`)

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
        let trusted = mode == .preview ? true : scanner.isAccessibilityTrusted()
        if mode == .live && trusted {
            let needsInitialScan = await MainActor.run { !self.hasCompletedTrustedScan }
            if needsInitialScan {
                await performScan(refreshHost: false)
            }
        }
        let mistOn = await MainActor.run { mode == .live && self.hostActions.isMistEnabled() }
        let (state, snapshot, rev, focusToken, liveApps, uninstalledCount) = await MainActor.run {
            let query = fieldValues["search"]?.stringValue ?? ""
            return (
                self.persistedState,
                self.engineSnapshot,
                self.revision,
                self.autoFocusSearchToken,
                self.managedApps(filterQuery: query),
                mode == .live ? self.uninstalledPersistedBundleIDs().count : 0
            )
        }

        let effectiveApps: [MenuBarManagedApp] = {
            if mode == .preview && liveApps.isEmpty {
                return MockMenuBarScanner.sampleItems()
                    .filter { isManageableBundleID($0.bundleID) }
                    .map {
                        MenuBarManagedApp(
                            bundleID: $0.bundleID,
                            appName: $0.appName,
                            appBundlePath: $0.appBundlePath,
                            isSystemApp: false,
                            isRunning: true,
                            isOverflowed: $0.isOverflowed,
                            itemCount: 1,
                            primaryItemID: $0.id,
                            tier: .pinnedVisible,
                            isFavoritePinned: false,
                            subItems: [$0]
                        )
                    }
            }
            return liveApps
        }()

        let hiddenCount = state.allHiddenBundleIDs.filter { isManageableBundleID($0) }.count
        let subtitle: String? = hiddenCount > 0 ? "\(hiddenCount)" : nil
        let searchQuery = fieldValues["search"]?.stringValue ?? ""

        let engineStatusKey: String = switch snapshot.activeEngine {
        case .assessmentMode: "plugin.menubar.status.assessmentActive"
        case .assessmentSuspended: "plugin.menubar.status.assessmentSuspended"
        case .publicSpacer: "plugin.menubar.status.spacerActive"
        case .publicDrawerOnly: "plugin.menubar.status.drawerOnly"
        }
        let engineTone: JadeMenuBarDeckEngineTone = switch snapshot.activeEngine {
        case .assessmentMode, .publicSpacer: .jade
        case .assessmentSuspended: .amber
        case .publicDrawerOnly: .muted
        }
        let installWarningKey: String? = (state.systemBarHidingEnabled
            && !snapshot.installEligibility.isEligible
            && macOSMajorVersionProvider() >= 27)
            ? snapshot.installEligibility.localizationKey
            : nil

        let deckStatus: JadeMenuBarDeckStatus = if mistOn {
            .mistRedacted
        } else if !trusted {
            .needsAccessibility
        } else {
            .active
        }

        let deckItems: [JadeMenuBarDeckAppItem] = if deckStatus == .active {
            effectiveApps.map { app in
                let subItems = app.subItems.map { entry in
                    JadeMenuBarDeckSubItem(
                        id: entry.id,
                        title: entry.itemTitle,
                        itemIndex: entry.itemIndex,
                        isOverflowed: entry.isOverflowed
                    )
                }
                return JadeMenuBarDeckAppItem(
                    bundleID: app.bundleID,
                    appName: app.appName,
                    appBundlePath: app.appBundlePath,
                    isHidden: app.tier != .pinnedVisible,
                    tier: app.tier.declarativeTier,
                    isFavoritePinned: app.isFavoritePinned,
                    isRunning: app.isRunning,
                    isOverflowed: app.isOverflowed,
                    itemCount: app.itemCount,
                    primaryItemID: app.primaryItemID,
                    subItems: subItems,
                    searchTokens: MenuBarSearchMatcher.searchTokens(for: app.appName)
                )
            }
        } else {
            []
        }

        let deckModel = JadeMenuBarDeckModel(
            status: deckStatus,
            titleKey: "plugin.menubar.widget.title",
            engineStatusKey: engineStatusKey,
            engineTone: engineTone,
            installWarningKey: installWarningKey,
            searchQuery: searchQuery,
            isTemporarilyRevealed: snapshot.isTemporarilyRevealed,
            hiddenCount: hiddenCount,
            totalCount: effectiveApps.count,
            items: deckItems,
            scanActionID: ActionID.scan,
            toggleRevealActionID: ActionID.toggleReveal,
            requestAccessibilityActionID: ActionID.requestAccessibility,
            pressActionPrefix: ActionID.pressPrefix,
            toggleHideActionPrefix: ActionID.toggleHideAppPrefix,
            setTierActionPrefix: ActionID.setTierPrefix,
            togglePinFavoriteActionPrefix: ActionID.togglePinPrefix,
            moveFavoriteUpActionPrefix: ActionID.movePinUpPrefix,
            moveFavoriteDownActionPrefix: ActionID.movePinDownPrefix,
            autoFocusSearchToken: focusToken,
            displayMode: state.deckDisplayMode.declarativeMode,
            uninstalledCount: uninstalledCount,
            setDisplayModeActionPrefix: ActionID.setDisplayModePrefix,
            cleanupUninstalledActionID: ActionID.cleanupUninstalled
        )

        return JadeDeclarativeViewSnapshot(
            title: "plugin.menubar.widget.title",
            subtitle: subtitle,
            iconName: "menuBarStars",
            nodes: [.menuBarDeck(id: "menubar.deck", model: deckModel)],
            revision: rev
        )
    }

    public func handleIslandWidgetAction(
        _ event: JadeDeclarativeActionEvent,
        widgetID: String,
        size: IslandWidgetSize,
        isCompartment: Bool
    ) async -> JadeDeclarativeViewSnapshot? {
        let actionID = event.actionID
        let feedback = await MainActor.run { self.activeContext?.services?.feedback }
        if actionID == ActionID.scan {
            await performScan(refreshHost: false)
            await feedback?.performHaptic(.alignment)
        } else if actionID == ActionID.requestAccessibility {
            let trusted = scanner.isAccessibilityTrusted()
            if !trusted {
                await MainActor.run {
                    self.hostActions.openAccessibilitySettings()
                }
            } else {
                await performScan(refreshHost: false)
            }
        } else if actionID == ActionID.toggleReveal {
            await toggleTemporaryReveal(refreshHost: false)
            await feedback?.performHaptic(.confirmation)
        } else if actionID == ActionID.toggleHiding {
            let next = await MainActor.run { !self.persistedState.systemBarHidingEnabled }
            await setSystemBarHidingEnabled(next, refreshHost: false)
            await feedback?.performHaptic(.confirmation)
        } else if actionID == ActionID.clearHidden {
            await MainActor.run {
                self.cancelAllTemporaryAllows()
                self.persistedState.hiddenBundleIDs.removeAll()
                self.persistedState.alwaysHiddenBundleIDs.removeAll()
                self.revision += 1
            }
            await savePersistedState()
            await reconcileHidingEngine()
            await feedback?.performHaptic(.confirmation)
        } else if actionID.hasPrefix(ActionID.pressPrefix) {
            let itemID = String(actionID.dropFirst(ActionID.pressPrefix.count))
            _ = await triggerItem(id: itemID)
        } else if actionID.hasPrefix(ActionID.toggleHideAppPrefix) {
            let bundleID = String(actionID.dropFirst(ActionID.toggleHideAppPrefix.count))
            await toggleHideApp(bundleID: bundleID, refreshHost: false)
            await feedback?.performHaptic(.confirmation)
        } else if actionID.hasPrefix(ActionID.setTierPrefix) {
            let payload = String(actionID.dropFirst(ActionID.setTierPrefix.count))
            if let colon = payload.firstIndex(of: ":") {
                let tierRaw = String(payload[..<colon])
                let bundleID = String(payload[payload.index(after: colon)...])
                if let tier = MenuBarAppTier(rawValue: tierRaw) {
                    await setAppTier(tier, for: bundleID, refreshHost: false)
                    await feedback?.performHaptic(.confirmation)
                }
            }
        } else if actionID.hasPrefix(ActionID.togglePinPrefix) {
            let bundleID = String(actionID.dropFirst(ActionID.togglePinPrefix.count))
            await toggleFavoritePin(bundleID: bundleID, refreshHost: false)
            await feedback?.performHaptic(.alignment)
        } else if actionID.hasPrefix(ActionID.movePinUpPrefix) {
            let bundleID = String(actionID.dropFirst(ActionID.movePinUpPrefix.count))
            _ = await moveFavoritePin(bundleID: bundleID, delta: -1, refreshHost: false)
            await feedback?.performHaptic(.alignment)
        } else if actionID == ActionID.cleanupUninstalled {
            _ = await cleanupUninstalledApps(refreshHost: false)
            await feedback?.performHaptic(.confirmation)
        } else if actionID.hasPrefix(ActionID.setDisplayModePrefix) {
            let modeRaw = String(actionID.dropFirst(ActionID.setDisplayModePrefix.count))
            if let mode = MenuBarDeckDisplayMode(rawValue: modeRaw) {
                await setDeckDisplayMode(mode, refreshHost: false)
                await feedback?.performHaptic(.alignment)
            }
        } else if actionID.hasPrefix(ActionID.movePinDownPrefix) {
            let bundleID = String(actionID.dropFirst(ActionID.movePinDownPrefix.count))
            _ = await moveFavoritePin(bundleID: bundleID, delta: 1, refreshHost: false)
            await feedback?.performHaptic(.alignment)
        }

        return await renderIslandWidget(
            widgetID: widgetID,
            size: size,
            mode: .live,
            isCompartment: isCompartment,
            fieldValues: event.fieldValues
        )
    }

    // MARK: - Diagnostics (`DiagnosticContributing`)

    public func diagnosticMetrics() async -> [String: String] {
        let trusted = scanner.isAccessibilityTrusted()
        let majorVersion = macOSMajorVersionProvider()
        return await MainActor.run {
            [
                "macOSMajor": "\(majorVersion)",
                "accessibilityTrusted": trusted ? "true" : "false",
                "activeEngine": self.engineSnapshot.activeEngine.rawValue,
                "installEligibility": self.engineSnapshot.installEligibility.localizationKey,
                "assessmentAvailable": self.engineSnapshot.assessmentFrameworkAvailable ? "true" : "false",
                "systemBarHidingEnabled": self.persistedState.systemBarHidingEnabled ? "true" : "false",
                "autoHideNewApps": self.persistedState.autoHideNewApps ? "true" : "false",
                "autoHidePolicy": self.persistedState.autoHidePolicy.rawValue,
                "discoveredCount": "\(self.discoveredItems.count)",
                "hiddenCount": "\(self.persistedState.hiddenBundleIDs.count)",
                "alwaysHiddenCount": "\(self.persistedState.alwaysHiddenBundleIDs.count)",
                "pinnedFavoritesCount": "\(self.persistedState.pinnedBundleIDs.count)",
                "autoRehidePolicy": self.persistedState.autoRehidePolicy.rawValue,
                "temporarilyRevealed": self.isTemporarilyRevealed ? "true" : "false",
                "displayEnvironment": self.displayEnvironment.rawValue,
                "wideDisplayPolicy": self.persistedState.wideDisplayPolicy.rawValue,
                "powerState": self.powerState.rawValue,
                "batteryRevealEnabled": self.persistedState.batteryRevealEnabled ? "true" : "false",
                "scenarioLinkageEnabled": self.persistedState.scenarioLinkageEnabled ? "true" : "false",
                "activeWorkspaceProfileID": self.activeWorkspaceProfileID ?? "none",
                "mistShieldPolicy": self.persistedState.mistShieldPolicy.rawValue,
                "mistShieldActive": self.isMistShieldEnabled ? "true" : "false",
                "deckDisplayMode": self.persistedState.deckDisplayMode.rawValue,
                "hoverRevealPopoverEnabled": self.persistedState.hoverRevealPopoverEnabled ? "true" : "false",
                "menuBarScrollRevealEnabled": self.persistedState.menuBarScrollRevealEnabled ? "true" : "false",
                "showSystemIndicatorsGuide": self.persistedState.showSystemIndicatorsGuide ? "true" : "false",
                "readOnlySystemIndicatorCount": "\(self.readOnlySystemIndicators.count)",
                "uninstalledPersistedCount": "\(self.uninstalledPersistedBundleIDs().count)",
            ]
        }
    }

    // MARK: - On-Demand App-Switch Auto-Rehide (`MB-P1-05`)

    /// Invoked by the on-demand `NSWorkspace.didActivateApplicationNotification` observer (or unit tests)
    /// when the user switches to another frontmost application while `autoRehidePolicy == .onAppSwitch`.
    public func handleFrontmostApplicationActivated(bundleID: String) async {
        guard !bundleID.isEmpty, bundleID != ownBundleID else { return }
        let shouldRehide = await MainActor.run { () -> Bool in
            guard self.persistedState.autoRehidePolicy == .onAppSwitch,
                  !self.temporarilyAllowedBundleIDs.isEmpty else {
                return false
            }
            // Do not re-hide immediately if the activated app is the one we just allowed.
            guard !self.temporarilyAllowedBundleIDs.contains(bundleID) else {
                return false
            }
            self.cancelAllTemporaryAllows()
            return true
        }
        guard shouldRehide else { return }
        await reconcileHidingEngine()
        await MainActor.run {
            self.hostActions.refreshIslandWidgets()
        }
    }

    // MARK: - Private Helpers

    @MainActor
    private func cancelAllTemporaryAllows() {
        for task in temporaryAllowRehideTasks.values {
            task.cancel()
        }
        temporaryAllowRehideTasks.removeAll()
        temporarilyAllowedBundleIDs.removeAll()
        removeAppSwitchRehideObserver()
    }

    @MainActor
    private func ensureAppSwitchRehideObserver() {
        guard observeWorkspaceNotifications, appSwitchRehideObserver == nil else { return }
        appSwitchRehideObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  let bundleID = app.bundleIdentifier,
                  !bundleID.isEmpty else {
                return
            }
            Task { [weak self] in
                await self?.handleFrontmostApplicationActivated(bundleID: bundleID)
            }
        }
    }

    @MainActor
    private func removeAppSwitchRehideObserver() {
        if let token = appSwitchRehideObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(token)
            appSwitchRehideObserver = nil
        }
    }

    @MainActor
    private func scheduleTemporaryAllowRehide(for bundleID: String) {
        temporaryAllowRehideTasks.removeValue(forKey: bundleID)?.cancel()
        let policy = persistedState.autoRehidePolicy
        switch policy {
        case .manual:
            removeAppSwitchRehideObserver()
            return
        case .onAppSwitch:
            ensureAppSwitchRehideObserver()
        case .immediate, .after3Seconds, .after5Seconds, .after10Seconds:
            removeAppSwitchRehideObserver()
        }

        let effectiveDelay = triggerRehideDelayNanoseconds ?? policy.delayNanoseconds
        guard let delay = effectiveDelay else { return }
        temporaryAllowRehideTasks[bundleID] = Task { [weak self] in
            if delay > 0 {
                try? await Task.sleep(nanoseconds: delay)
            }
            guard !Task.isCancelled, let self else { return }
            let removed = await MainActor.run { () -> Bool in
                self.temporaryAllowRehideTasks[bundleID] = nil
                let wasRemoved = self.temporarilyAllowedBundleIDs.remove(bundleID) != nil
                if self.temporarilyAllowedBundleIDs.isEmpty {
                    self.removeAppSwitchRehideObserver()
                }
                return wasRemoved
            }
            guard removed else { return }
            await self.reconcileHidingEngine()
            await MainActor.run {
                self.hostActions.refreshIslandWidgets()
            }
        }
    }

    @MainActor
    private func installClockBridgeIfNeeded() {
        guard clockBridge == nil else { return }
        clockBridge = MenuBarClockClickBridge(
            onSuspendRequested: { [weak self] in
                guard let self else { return }
                self.assessmentController.suspendForSystemControl()
                self.engineSnapshot = MenuBarEngineSnapshot(
                    activeEngine: .assessmentSuspended,
                    installEligibility: self.engineSnapshot.installEligibility,
                    assessmentFrameworkAvailable: self.engineSnapshot.assessmentFrameworkAvailable,
                    assessmentDetail: self.engineSnapshot.assessmentDetail,
                    isTemporarilyRevealed: self.isTemporarilyRevealed,
                    activeHiddenCount: self.engineSnapshot.activeHiddenCount,
                    lastFailureReason: self.lastFailureReason,
                    displayEnvironment: self.displayEnvironment,
                    powerState: self.powerState
                )
            },
            onResumeRequested: { [weak self] in
                guard let self else { return }
                let resumeResult = await self.assessmentController.resumeAfterSystemControl()
                if case .success = resumeResult {
                    self.engineSnapshot = MenuBarEngineSnapshot(
                        activeEngine: .assessmentMode,
                        installEligibility: self.engineSnapshot.installEligibility,
                        assessmentFrameworkAvailable: self.engineSnapshot.assessmentFrameworkAvailable,
                        assessmentDetail: self.engineSnapshot.assessmentDetail,
                        isTemporarilyRevealed: self.isTemporarilyRevealed,
                        activeHiddenCount: self.engineSnapshot.activeHiddenCount,
                        lastFailureReason: nil,
                        displayEnvironment: self.displayEnvironment,
                        powerState: self.powerState
                    )
                } else {
                    await self.reconcileHidingEngine()
                }
            }
        )
    }

    @MainActor
    private func startTriggerMonitorIfNeeded() {
        guard triggerMonitor == nil else { return }
        let displayReader: @MainActor () -> MenuBarDisplayEnvironment = displayEnvironmentProvider
            ?? { MenuBarTriggerMonitor.readLiveDisplayEnvironment() }
        let powerReader: @MainActor () -> MenuBarPowerSourceState = powerStateProvider
            ?? { MenuBarTriggerMonitor.readLivePowerState() }
        let monitor = MenuBarTriggerMonitor(
            displayReader: displayReader,
            powerReader: powerReader,
            onDisplayEnvironmentChanged: { [weak self] environment in
                Task { [weak self] in
                    await self?.handleDisplayEnvironmentChanged(environment)
                }
            },
            onPowerStateChanged: { [weak self] nextPower in
                Task { [weak self] in
                    await self?.handlePowerStateChanged(nextPower)
                }
            }
        )
        monitor.start()
        displayEnvironment = monitor.currentDisplayEnvironment
        powerState = monitor.currentPowerState
        triggerMonitor = monitor
    }

    @MainActor
    private func startKernelEventBusListener(context: PluginContext) {
        eventBusTask?.cancel()
        eventBusTask = nil
        guard let bus = context.services?.eventBus else { return }
        eventBusTask = Task { [weak self] in
            for await event in bus.events() {
                guard !Task.isCancelled, let self else { break }
                switch event {
                case .mistShieldChanged(let enabled):
                    await self.handleMistShieldChanged(enabled)
                case .workspaceProfileChanged(let profileID):
                    await self.handleWorkspaceProfileChanged(profileID)
                default:
                    break
                }
            }
        }
    }

    @MainActor
    private func registerWorkspaceObservers() {
        guard workspaceObservers.isEmpty else { return }
        let center = NSWorkspace.shared.notificationCenter
        let launchObserver = center.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  let bundleID = app.bundleIdentifier,
                  !bundleID.isEmpty else {
                return
            }
            let appName = app.localizedName ?? bundleID
            Task { [weak self] in
                await self?.handleApplicationLaunched(bundleID: bundleID, appName: appName)
            }
        }
        let terminateObserver = center.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { [weak self] in
                await self?.reconcileHidingEngine()
            }
        }
        workspaceObservers = [launchObserver, terminateObserver]

        if accessibilityObserver == nil {
            accessibilityObserver = DistributedNotificationCenter.default().addObserver(
                forName: Notification.Name("com.apple.accessibility.api"),
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.accessibilityRefreshTask?.cancel()
                    self.accessibilityRefreshTask = Task { [weak self] in
                        try? await Task.sleep(for: .milliseconds(250))
                        guard !Task.isCancelled else { return }
                        await self?.refreshAfterPermissionChange()
                    }
                }
            }
        }
    }

    @MainActor
    private func removeWorkspaceObservers() {
        let center = NSWorkspace.shared.notificationCenter
        for token in workspaceObservers {
            center.removeObserver(token)
        }
        workspaceObservers.removeAll()
        if let token = accessibilityObserver {
            DistributedNotificationCenter.default().removeObserver(token)
            accessibilityObserver = nil
        }
    }

    @MainActor
    @discardableResult
    private func pruneNonManageablePersistedEntries() -> Bool {
        let beforeHidden = persistedState.hiddenBundleIDs.count
        let beforeAlwaysHidden = persistedState.alwaysHiddenBundleIDs.count
        let beforePinnedVisible = persistedState.pinnedVisibleBundleIDs.count
        let beforeKnown = persistedState.knownBundleIDs.count
        let beforeNames = persistedState.knownAppNames.count
        let beforePinned = persistedState.pinnedBundleIDs.count
        let beforeOrder = persistedState.pinnedOrder
        let beforeWideHidden = persistedState.wideDisplayHiddenBundleIDs.count
        let beforeMistHidden = persistedState.mistShieldHiddenBundleIDs.count
        let beforeBatteryVisible = persistedState.batteryVisibleBundleIDs.count
        let beforeScenarioBindings = persistedState.scenarioBindings

        persistedState.hiddenBundleIDs = persistedState.hiddenBundleIDs.filter { isManageableBundleID($0) }
        persistedState.alwaysHiddenBundleIDs = persistedState.alwaysHiddenBundleIDs.filter { isManageableBundleID($0) }
        persistedState.pinnedVisibleBundleIDs = persistedState.pinnedVisibleBundleIDs.filter { isManageableBundleID($0) }
        persistedState.knownBundleIDs = persistedState.knownBundleIDs.filter { isManageableBundleID($0) }
        persistedState.knownAppNames = persistedState.knownAppNames.filter { isManageableBundleID($0.key) }
        persistedState.pinnedBundleIDs = persistedState.pinnedBundleIDs.filter { isManageableBundleID($0) }
        persistedState.pinnedOrder = MenuBarPersistedState.normalizedPinnedOrder(
            persistedState.pinnedOrder,
            pinnedSet: persistedState.pinnedBundleIDs
        )
        persistedState.wideDisplayHiddenBundleIDs = persistedState.wideDisplayHiddenBundleIDs.filter {
            isManageableBundleID($0)
        }
        persistedState.mistShieldHiddenBundleIDs = persistedState.mistShieldHiddenBundleIDs.filter {
            isManageableBundleID($0)
        }
        persistedState.batteryVisibleBundleIDs = persistedState.batteryVisibleBundleIDs.filter {
            isManageableBundleID($0)
        }
        persistedState.scenarioBindings = persistedState.scenarioBindings.mapValues { binding in
            MenuBarScenarioProfileBinding(
                mode: binding.mode,
                customHiddenBundleIDs: binding.customHiddenBundleIDs.filter { isManageableBundleID($0) }
            )
        }

        return persistedState.hiddenBundleIDs.count != beforeHidden
            || persistedState.alwaysHiddenBundleIDs.count != beforeAlwaysHidden
            || persistedState.pinnedVisibleBundleIDs.count != beforePinnedVisible
            || persistedState.knownBundleIDs.count != beforeKnown
            || persistedState.knownAppNames.count != beforeNames
            || persistedState.pinnedBundleIDs.count != beforePinned
            || persistedState.pinnedOrder != beforeOrder
            || persistedState.wideDisplayHiddenBundleIDs.count != beforeWideHidden
            || persistedState.mistShieldHiddenBundleIDs.count != beforeMistHidden
            || persistedState.batteryVisibleBundleIDs.count != beforeBatteryVisible
            || persistedState.scenarioBindings != beforeScenarioBindings
    }

    private func loadPersistedState() async {
        guard let dir = await MainActor.run(body: { self.dataDirectory }),
              let raw = try? await dir.readFile(relativePath: Self.storageFilename),
              let decoded = try? JSONDecoder().decode(MenuBarPersistedState.self, from: raw) else {
            return
        }
        let pruned = await MainActor.run { () -> Bool in
            self.persistedState = decoded
            return self.pruneNonManageablePersistedEntries()
        }
        if pruned {
            await savePersistedState()
        }
    }

    private func savePersistedState() async {
        let (dir, snapshot) = await MainActor.run { (self.dataDirectory, self.persistedState) }
        guard let dir, let data = try? JSONEncoder().encode(snapshot) else { return }
        do {
            try await dir.writeFile(data, relativePath: Self.storageFilename)
        } catch {
            Self.logger.error("Failed to persist menu bar state: \(LogRedactor.redact(error.localizedDescription), privacy: .public)")
        }
    }

    private func syncSettingsFromStore(context: PluginContext) async {
        guard let settings = context.services?.settings else { return }
        let hideEnabled = await settings.value(forKey: SettingKey.systemBarHidingEnabled)?.boolValue
        let autoHide = await settings.value(forKey: SettingKey.autoHideNewApps)?.boolValue
        let autoHidePolicyRaw = await settings.value(forKey: SettingKey.autoHidePolicy)?.stringValue
        let prefRaw = await settings.value(forKey: SettingKey.enginePreference)?.stringValue
        let rehideRaw = await settings.value(forKey: SettingKey.autoRehidePolicy)?.stringValue
        let wideRaw = await settings.value(forKey: SettingKey.wideDisplayPolicy)?.stringValue
        let scenarioLinkage = await settings.value(forKey: SettingKey.scenarioLinkageEnabled)?.boolValue
        let mistRaw = await settings.value(forKey: SettingKey.mistShieldPolicy)?.stringValue
        let batteryReveal = await settings.value(forKey: SettingKey.batteryRevealEnabled)?.boolValue
        let hoverReveal = await settings.value(forKey: SettingKey.hoverRevealPopoverEnabled)?.boolValue
        let scrollReveal = await settings.value(forKey: SettingKey.menuBarScrollRevealEnabled)?.boolValue
        let showSystemGuide = await settings.value(forKey: SettingKey.showSystemIndicatorsGuide)?.boolValue
        await MainActor.run {
            if let hideEnabled { self.persistedState.systemBarHidingEnabled = hideEnabled }
            if let autoHidePolicyRaw, let policy = MenuBarAutoHidePolicy(rawValue: autoHidePolicyRaw) {
                self.persistedState.autoHidePolicy = policy
                self.persistedState.autoHideNewApps = (policy != .off)
            } else if let autoHide {
                self.persistedState.autoHideNewApps = autoHide
                self.persistedState.autoHidePolicy = autoHide ? .always : .off
            }
            if let prefRaw, let pref = MenuBarEnginePreference(rawValue: prefRaw) {
                self.persistedState.enginePreference = pref
            }
            if let rehideRaw, let policy = MenuBarAutoRehidePolicy(rawValue: rehideRaw) {
                self.persistedState.autoRehidePolicy = policy
            }
            if let wideRaw, let policy = MenuBarWideDisplayPolicy(rawValue: wideRaw) {
                self.persistedState.wideDisplayPolicy = policy
            }
            if let scenarioLinkage {
                self.persistedState.scenarioLinkageEnabled = scenarioLinkage
            }
            if let mistRaw, let policy = MenuBarMistShieldPolicy(rawValue: mistRaw) {
                self.persistedState.mistShieldPolicy = policy
            }
            if let batteryReveal {
                self.persistedState.batteryRevealEnabled = batteryReveal
            }
            if let hoverReveal {
                self.persistedState.hoverRevealPopoverEnabled = hoverReveal
            }
            if let scrollReveal {
                self.persistedState.menuBarScrollRevealEnabled = scrollReveal
            }
            if let showSystemGuide {
                self.persistedState.showSystemIndicatorsGuide = showSystemGuide
            }
        }
    }
}
