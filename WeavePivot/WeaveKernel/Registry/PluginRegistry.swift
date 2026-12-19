import Foundation
import UniformTypeIdentifiers
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

public enum PluginLifecycleState: Equatable, Sendable {
    case registered
    case activating
    case active
    case disabled
    case failed(String)
    case quarantined(failures: Int, reason: String)

    public var isActive: Bool {
        if case .active = self { return true }
        return false
    }

    public var isQuarantined: Bool {
        if case .quarantined = self { return true }
        return false
    }
}

public enum PluginRegistryError: Error, Equatable, Sendable {
    case invalidManifest([ManifestValidationError])
    case duplicatePluginID(String)
    case pluginNotFound(String)
    case pluginCannotBeDisabled(String)
    case pluginQuarantined(pluginID: String, failures: Int, reason: String)
    case blockedBySafeMode(pluginID: String)
    case capabilitiesDenied(pluginID: String, denied: Set<PluginCapability>)
    case incompatibleKernelVersion(pluginID: String, required: SemanticVersion, current: SemanticVersion)
    case activationTimedOut(pluginID: String, seconds: TimeInterval)
    case activationFailed(pluginID: String, reason: String)
    case unsupportedContribution(pluginID: String, detail: String)
}

public struct PluginPermissionRequester: Equatable, Sendable, Identifiable {
    public let pluginID: String
    public let displayNameKey: String
    public let capability: PluginCapability
    public let isOptional: Bool
    public let isPluginActive: Bool

    public var id: String { "\(pluginID).\(capability.rawValue)" }

    public init(
        pluginID: String,
        displayNameKey: String,
        capability: PluginCapability,
        isOptional: Bool,
        isPluginActive: Bool
    ) {
        self.pluginID = pluginID
        self.displayNameKey = displayNameKey
        self.capability = capability
        self.isOptional = isOptional
        self.isPluginActive = isPluginActive
    }
}

public struct OSPermissionAuditEntry: Equatable, Sendable, Identifiable {
    public let permission: OSPermissionKind
    public let requesters: [PluginPermissionRequester]

    public var id: String { permission.id }

    public init(permission: OSPermissionKind, requesters: [PluginPermissionRequester]) {
        self.permission = permission
        self.requesters = requesters
    }
}

public struct PluginSnapshot: Equatable, Sendable, Identifiable {
    public let manifest: PluginManifest
    public let state: PluginLifecycleState
    public let contributionPoints: Set<PluginContributionPoint>
    public let grantedCapabilities: Set<PluginCapability>
    public let optionalGrantedCapabilities: Set<PluginCapability>
    public let shortcutDescriptors: [PluginShortcutDescriptor]
    public let settingsDescriptor: PluginSettingsDescriptor?
    public let supportsMenuBarPin: Bool
    public let lastActivationDurationMs: Double?
    public let consecutiveFailures: Int

    public var id: String { manifest.id }

    public init(
        manifest: PluginManifest,
        state: PluginLifecycleState,
        contributionPoints: Set<PluginContributionPoint>,
        grantedCapabilities: Set<PluginCapability>,
        optionalGrantedCapabilities: Set<PluginCapability> = [],
        shortcutDescriptors: [PluginShortcutDescriptor] = [],
        settingsDescriptor: PluginSettingsDescriptor? = nil,
        supportsMenuBarPin: Bool = false,
        lastActivationDurationMs: Double? = nil,
        consecutiveFailures: Int = 0
    ) {
        self.manifest = manifest
        self.state = state
        self.contributionPoints = contributionPoints
        self.grantedCapabilities = grantedCapabilities
        self.optionalGrantedCapabilities = optionalGrantedCapabilities
        self.shortcutDescriptors = shortcutDescriptors
        self.settingsDescriptor = settingsDescriptor
        self.supportsMenuBarPin = supportsMenuBarPin
        self.lastActivationDurationMs = lastActivationDurationMs
        self.consecutiveFailures = consecutiveFailures
    }
}

public struct PinnedPluginMenu: Equatable, Sendable {
    public let manifest: PluginManifest
    public let items: [PluginMenuBarItemDescriptor]
    public let registrationID: UUID
    public let iconTemplateData: Data?
}

public struct WorkspaceSearchRequest: Sendable, Equatable {
    public let generation: UInt64
    public let query: String

    public init(generation: UInt64, query: String) {
        self.generation = generation
        self.query = query
    }

    public func canPublish(
        currentGeneration: UInt64,
        currentQuery: String,
        mistEnabled: Bool
    ) -> Bool {
        !mistEnabled && generation == currentGeneration && query == currentQuery
    }
}

/// Microkernel plugin lifecycle manager enforcing zero-cost deactivation, lazy `activationEvents`,
/// 3-strike quarantine, activation timeouts, Option-key Safe Mode, and unified contribution dispatch
/// (`ADR-016`, `ADR-022`). Depends strictly on `WeavePluginKit` — never imports concrete plugins.
public actor PluginRegistry {
    public typealias ServicesFactory = @Sendable (
        PluginManifest,
        Set<PluginCapability>,
        Set<PluginCapability>
    ) -> PluginContextServices

    struct Entry {
        let plugin: any WeavePlugin
        let contributionPoints: Set<PluginContributionPoint>
        let menuBarIconTemplateData: Data?
        var menuBarRegistrationID = UUID()
        var isRetiring = false
        var state: PluginLifecycleState
        var grantedCapabilities: Set<PluginCapability>
        var optionalGrantedCapabilities: Set<PluginCapability>
        var lastActivationDurationMs: Double?
        var lastUsedAt: Date?
    }

    private enum LifecycleRequest: Sendable {
        case activate(onlyIfEnabled: Bool, bypassQuarantine: Bool)
        case activateForPinnedMenu(registrationID: UUID, itemID: String, canExecute: @Sendable () -> Bool)
        case deactivate(markDisabled: Bool, onlyIfActive: Bool)
    }

    private struct LifecycleOperation {
        let token: UUID
        let task: Task<Void, Error>
    }

    public static let defaultMaxConsecutiveFailures = 3
    public static let defaultActivationTimeoutSeconds: TimeInterval = 5.0
    public static let activationBudgetWarningMs: Double = 50.0

    public nonisolated let kernelVersion: SemanticVersion
    private let capabilityGate: CapabilityGate
    private let maxConsecutiveFailures: Int
    private let activationTimeoutSeconds: TimeInterval
    var order: [String] = []
    var entries: [String: Entry] = [:]
    private var lifecycleOperations: [String: LifecycleOperation] = [:]
    var failureRecords: [String: PluginFailureRecord] = [:]
    private var servicesFactory: ServicesFactory?
    private var eventBus: KernelEventBus?
    private var localizer: PluginLocalizer?
    private var onFailureRecordsChanged: (@Sendable ([String: PluginFailureRecord]) -> Void)?

    public private(set) var isSafeModeActive: Bool

    public init(
        kernelVersion: SemanticVersion = SemanticVersion(major: 0, minor: 1, patch: 0),
        capabilityGate: CapabilityGate = CapabilityGate(),
        safeMode: Bool = false,
        maxConsecutiveFailures: Int = PluginRegistry.defaultMaxConsecutiveFailures,
        activationTimeoutSeconds: TimeInterval = PluginRegistry.defaultActivationTimeoutSeconds,
        eventBus: KernelEventBus? = nil,
        localizer: PluginLocalizer? = nil
    ) {
        self.kernelVersion = kernelVersion
        self.capabilityGate = capabilityGate
        self.isSafeModeActive = safeMode
        self.maxConsecutiveFailures = max(1, maxConsecutiveFailures)
        self.activationTimeoutSeconds = max(0.05, activationTimeoutSeconds)
        self.eventBus = eventBus
        self.localizer = localizer
    }

    public var allowedCapabilitiesByTier: [PluginTier: Set<PluginCapability>] {
        capabilityGate.policy.allowedByTier
    }

    public func setServicesFactory(_ factory: ServicesFactory?) {
        self.servicesFactory = factory
    }

    public func setEventBus(_ bus: KernelEventBus?) {
        self.eventBus = bus
    }

    public func setLocalizer(_ localizer: PluginLocalizer?) {
        self.localizer = localizer
        guard let localizer else { return }
        for id in order {
            if let entry = entries[id], let localized = entry.plugin as? any PluginLocalizing {
                localizer.register(pluginID: id) { key, lang in
                    localized.localizedString(forKey: key, languageCode: lang)
                }
            }
        }
    }

    public func setFailureRecordsObserver(_ observer: (@Sendable ([String: PluginFailureRecord]) -> Void)?) {
        self.onFailureRecordsChanged = observer
    }

    public func loadFailureRecords(_ records: [String: PluginFailureRecord]) {
        self.failureRecords = records
        for (id, record) in records where record.isQuarantined {
            if var entry = entries[id], !entry.state.isActive {
                entry.state = .quarantined(failures: record.consecutiveFailures, reason: record.lastErrorReason)
                entries[id] = entry
            }
        }
    }

    public func currentFailureRecords() -> [String: PluginFailureRecord] {
        failureRecords
    }

    public func quarantinedPluginIDs() -> [String] {
        order.filter { id in
            entries[id]?.state.isQuarantined == true || failureRecords[id]?.isQuarantined == true
        }
    }

    public func setSafeMode(_ enabled: Bool) async {
        isSafeModeActive = enabled
        if enabled {
            await eventBus?.publish(.safeModeActivated)
        }
    }

    public func register(
        _ plugin: any WeavePlugin,
        initiallyDisabled: Bool = false,
        menuBarIconTemplateData: Data? = nil
    ) throws {
        let manifest = plugin.manifest
        let validationErrors = manifest.validate()
        if !validationErrors.isEmpty {
            throw PluginRegistryError.invalidManifest(validationErrors)
        }
        guard entries[manifest.id] == nil else {
            throw PluginRegistryError.duplicatePluginID(manifest.id)
        }
        if let required = SemanticVersion(parsing: manifest.minKernelVersion), required > kernelVersion {
            throw PluginRegistryError.incompatibleKernelVersion(
                pluginID: manifest.id,
                required: required,
                current: kernelVersion
            )
        }

        let initialState: PluginLifecycleState
        if let record = failureRecords[manifest.id], record.isQuarantined {
            initialState = .quarantined(failures: record.consecutiveFailures, reason: record.lastErrorReason)
        } else if initiallyDisabled && manifest.canDisable {
            initialState = .disabled
        } else {
            initialState = .registered
        }

        entries[manifest.id] = Entry(
            plugin: plugin,
            contributionPoints: Self.detectContributionPoints(for: plugin),
            menuBarIconTemplateData: menuBarIconTemplateData,
            state: initialState,
            grantedCapabilities: [],
            optionalGrantedCapabilities: [],
            lastActivationDurationMs: nil,
            lastUsedAt: nil
        )
        order.append(manifest.id)

        if let localizer, let localized = plugin as? any PluginLocalizing {
            localizer.register(pluginID: manifest.id) { key, lang in
                localized.localizedString(forKey: key, languageCode: lang)
            }
        }
    }

    /// Unregisters and tears down a dynamically loaded plugin (e.g. external `.weaveplugin` uninstall).
    public func unregister(id: String) async throws {
        guard var entry = entries[id], !entry.isRetiring else {
            throw PluginRegistryError.pluginNotFound(id)
        }
        guard entry.plugin.manifest.canDisable else {
            throw PluginRegistryError.pluginCannotBeDisabled(id)
        }
        entry.isRetiring = true
        entries[id] = entry
        try? await deactivate(id: id, markDisabled: false)
        entries.removeValue(forKey: id)
        order.removeAll { $0 == id }
        failureRecords.removeValue(forKey: id)
        localizer?.unregister(pluginID: id)
        onFailureRecordsChanged?(failureRecords)
    }

    public func activate(id: String) async throws {
        try await performLifecycle(.activate(onlyIfEnabled: false, bypassQuarantine: false), for: id)
    }

    public func deactivate(id: String, markDisabled: Bool = false) async throws {
        try await performLifecycle(.deactivate(markDisabled: markDisabled, onlyIfActive: false), for: id)
    }

    /// Explicitly lifts 3-strike quarantine after user review and re-activates the plugin (`ADR-016 §10`).
    public func clearQuarantineAndActivate(id: String) async throws {
        guard entries[id] != nil else {
            throw PluginRegistryError.pluginNotFound(id)
        }
        failureRecords.removeValue(forKey: id)
        onFailureRecordsChanged?(failureRecords)
        try await performLifecycle(.activate(onlyIfEnabled: false, bypassQuarantine: true), for: id)
    }

    /// Lifecycle requests for one plugin run in order even when its methods suspend.
    /// Different plugins can still start or stop independently.
    private func performLifecycle(_ request: LifecycleRequest, for id: String) async throws {
        guard var entry = entries[id] else {
            throw PluginRegistryError.pluginNotFound(id)
        }
        if case .deactivate(markDisabled: true, onlyIfActive: _) = request {
            guard entry.plugin.manifest.canDisable else {
                throw PluginRegistryError.pluginCannotBeDisabled(id)
            }
            // Invalidate commands already in a tracking AppKit menu before the stop reaches the queue.
            entry.menuBarRegistrationID = UUID()
            entries[id] = entry
        }
        let preceding = lifecycleOperations[id]?.task
        let token = UUID()
        let task = Task { [weak self] in
            _ = try? await preceding?.value
            guard let self else { return }
            switch request {
            case .activate(let onlyIfEnabled, let bypassQuarantine):
                try await self.activateNow(id: id, onlyIfEnabled: onlyIfEnabled, bypassQuarantine: bypassQuarantine)
            case .activateForPinnedMenu(let registrationID, let itemID, let canExecute):
                try await self.activateForPinnedMenu(
                    pluginID: id,
                    itemID: itemID,
                    registrationID: registrationID,
                    canExecute: canExecute
                )
            case .deactivate(let markDisabled, let onlyIfActive):
                await self.deactivateNow(id: id, markDisabled: markDisabled, onlyIfActive: onlyIfActive)
            }
        }
        lifecycleOperations[id] = LifecycleOperation(token: token, task: task)
        defer {
            if lifecycleOperations[id]?.token == token {
                lifecycleOperations.removeValue(forKey: id)
            }
        }
        try await task.value
    }

    private func activateNow(id: String, onlyIfEnabled: Bool, bypassQuarantine: Bool) async throws {
        guard var entry = entries[id], !entry.isRetiring else { return }
        if entry.state.isActive {
            return
        }
        if onlyIfEnabled && entry.state == .disabled {
            return
        }
        if isSafeModeActive && entry.plugin.manifest.canDisable {
            throw PluginRegistryError.blockedBySafeMode(pluginID: id)
        }
        if !bypassQuarantine, let record = failureRecords[id], record.isQuarantined {
            entry.state = .quarantined(failures: record.consecutiveFailures, reason: record.lastErrorReason)
            entries[id] = entry
            throw PluginRegistryError.pluginQuarantined(
                pluginID: id,
                failures: record.consecutiveFailures,
                reason: record.lastErrorReason
            )
        }

        let detailed = capabilityGate.evaluateDetailed(manifest: entry.plugin.manifest)
        guard detailed.isAllowedToActivate else {
            entry.state = .failed("capabilities_denied")
            entry.grantedCapabilities = []
            entry.optionalGrantedCapabilities = []
            entries[id] = entry
            throw PluginRegistryError.capabilitiesDenied(pluginID: id, denied: detailed.deniedRequired)
        }

        entry.state = .activating
        entry.grantedCapabilities = detailed.grantedRequired
        entry.optionalGrantedCapabilities = detailed.grantedOptional
        entries[id] = entry

        let services = servicesFactory?(
            entry.plugin.manifest,
            detailed.grantedRequired,
            detailed.grantedOptional
        )
        let context = PluginContext(
            pluginID: id,
            grantedCapabilities: detailed.grantedRequired,
            optionalGrantedCapabilities: detailed.grantedOptional,
            kernelVersion: kernelVersion,
            services: services
        )

        let pluginRef = entry.plugin
        let timeoutSec = activationTimeoutSeconds
        let startUptime = ProcessInfo.processInfo.systemUptime

        do {
            try await Self.runActivationWithTimeout(plugin: pluginRef, context: context, timeoutSeconds: timeoutSec)
        } catch let error as PluginRegistryError {
            let reason = String(describing: error)
            recordActivationFailure(id: id, reason: reason)
            throw error
        } catch {
            let reason = String(describing: error)
            recordActivationFailure(id: id, reason: reason)
            throw PluginRegistryError.activationFailed(pluginID: id, reason: reason)
        }

        let elapsedMs = max(0, (ProcessInfo.processInfo.systemUptime - startUptime) * 1000.0)
        if var refreshed = entries[id] {
            refreshed.state = .active
            refreshed.lastActivationDurationMs = elapsedMs
            refreshed.lastUsedAt = Date()
            entries[id] = refreshed
        }
        if failureRecords.removeValue(forKey: id) != nil {
            onFailureRecordsChanged?(failureRecords)
        }
        await eventBus?.publish(.pluginStateChanged(pluginID: id, isActive: true))
    }

    private func recordActivationFailure(id: String, reason: String) {
        var record = failureRecords[id] ?? PluginFailureRecord()
        record.consecutiveFailures += 1
        record.lastErrorReason = reason
        record.lastFailedAt = Date()
        if entries[id]?.plugin.manifest.canDisable == true,
           record.consecutiveFailures >= maxConsecutiveFailures {
            record.isQuarantined = true
        }
        failureRecords[id] = record

        if var entry = entries[id] {
            entry.grantedCapabilities = []
            entry.optionalGrantedCapabilities = []
            if record.isQuarantined {
                entry.state = .quarantined(failures: record.consecutiveFailures, reason: reason)
            } else {
                entry.state = .failed(reason)
            }
            entries[id] = entry
        }
        onFailureRecordsChanged?(failureRecords)
    }

    /// Lock-protected single-shot continuation gate so timeouts resume immediately even when
    /// an uncooperative plugin ignores structured cancellation (`P2-10`).
    private final class SingleShotThrowingGate<Value: Sendable>: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<Value, any Error>?

        init(_ continuation: CheckedContinuation<Value, any Error>) {
            self.continuation = continuation
        }

        func resume(with result: Result<Value, any Error>) {
            let cont: CheckedContinuation<Value, any Error>? = lock.withLock {
                defer { continuation = nil }
                return continuation
            }
            cont?.resume(with: result)
        }
    }

    private final class SingleShotValueGate<Value: Sendable>: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<Value, Never>?

        init(_ continuation: CheckedContinuation<Value, Never>) {
            self.continuation = continuation
        }

        func resume(returning value: Value) {
            let cont: CheckedContinuation<Value, Never>? = lock.withLock {
                defer { continuation = nil }
                return continuation
            }
            cont?.resume(returning: value)
        }
    }

    private static func runActivationWithTimeout(
        plugin: any WeavePlugin,
        context: PluginContext,
        timeoutSeconds: TimeInterval
    ) async throws {
        let timeoutNanos = UInt64(max(0.05, timeoutSeconds) * 1_000_000_000)
        let pluginID = plugin.manifest.id

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            let gate = SingleShotThrowingGate(continuation)
            let activationTask = Task.detached(priority: .userInitiated) {
                do {
                    try await plugin.activate(context: context)
                    gate.resume(with: .success(()))
                } catch {
                    gate.resume(with: .failure(error))
                }
            }
            let timeoutTask = Task.detached(priority: .userInitiated) {
                do {
                    try await Task.sleep(nanoseconds: timeoutNanos)
                    activationTask.cancel()
                    gate.resume(
                        with: .failure(
                            PluginRegistryError.activationTimedOut(pluginID: pluginID, seconds: timeoutSeconds)
                        )
                    )
                } catch {
                    // Timeout task cancelled because activation finished first.
                }
            }
            Task.detached(priority: .utility) {
                _ = await activationTask.result
                timeoutTask.cancel()
            }
        }
    }

    private static func runLiveWingWithTimeout(
        contributor: any IslandWidgetContributing,
        widgetID: String,
        timeoutSeconds: TimeInterval
    ) async -> IslandWidgetLiveWingSnapshot? {
        let timeoutNanos = UInt64(max(0.05, timeoutSeconds) * 1_000_000_000)
        return await withCheckedContinuation { (continuation: CheckedContinuation<IslandWidgetLiveWingSnapshot?, Never>) in
            let gate = SingleShotValueGate(continuation)
            let workTask = Task.detached(priority: .utility) {
                let snapshot = await contributor.islandLiveWingSnapshot(widgetID: widgetID)
                gate.resume(returning: snapshot)
            }
            let timeoutTask = Task.detached(priority: .utility) {
                do {
                    try await Task.sleep(nanoseconds: timeoutNanos)
                    gate.resume(returning: nil)
                    workTask.cancel()
                } catch {
                    // Timeout task cancelled because widget responded first.
                }
            }
            Task.detached(priority: .utility) {
                _ = await workTask.value
                timeoutTask.cancel()
            }
        }
    }

    private func deactivateNow(id: String, markDisabled: Bool, onlyIfActive: Bool) async {
        guard var entry = entries[id], !onlyIfActive || entry.state.isActive else { return }
        let wasActive = entry.state.isActive
        entry.state = markDisabled ? .disabled : .registered
        entry.grantedCapabilities = []
        entry.optionalGrantedCapabilities = []
        entries[id] = entry
        if wasActive {
            await entry.plugin.deactivate()
            await eventBus?.publish(.pluginStateChanged(pluginID: id, isActive: false))
        }
    }

    public func setEnabled(_ enabled: Bool, id: String) async throws {
        if enabled {
            try await clearQuarantineAndActivate(id: id)
        } else {
            try await deactivate(id: id, markDisabled: true)
        }
    }

    /// Activates all registered non-disabled, non-quarantined plugins independently so a single plugin
    /// failure never prevents other plugins from starting. Returns failed plugin IDs and reasons.
    @discardableResult
    public func activateAllEnabled() async -> [String: String] {
        var failures: [String: String] = [:]
        for id in order {
            guard let entry = entries[id] else { continue }
            if entry.state == .disabled || entry.state.isQuarantined { continue }
            if isSafeModeActive && entry.plugin.manifest.canDisable { continue }
            do {
                try await performLifecycle(.activate(onlyIfEnabled: true, bypassQuarantine: false), for: id)
            } catch {
                failures[id] = String(describing: error)
            }
        }
        return failures
    }

    /// Cold-start lazy activation (`PLUGIN_ARCHITECTURE.md §7`): activates ONLY plugins declaring `.onLaunch`.
    /// Non-launch plugins remain `.registered` at 0% CPU until `activateForEvent(_:)` triggers them on demand.
    @discardableResult
    public func activateLaunchPlugins() async -> [String: String] {
        var failures: [String: String] = [:]
        for id in order {
            guard let entry = entries[id] else { continue }
            if entry.state == .disabled || entry.state.isQuarantined { continue }
            if isSafeModeActive && entry.plugin.manifest.canDisable { continue }
            guard entry.plugin.manifest.activationEvents.contains(.onLaunch) else { continue }
            do {
                try await performLifecycle(.activate(onlyIfEnabled: true, bypassQuarantine: false), for: id)
            } catch {
                failures[id] = String(describing: error)
            }
        }
        return failures
    }

    /// Demand-driven activation matching declared `manifest.activationEvents` (`onCommand`, `onStageVisible`, `onAssetType`).
    @discardableResult
    public func activateForEvent(_ event: PluginActivationEvent) async -> [String] {
        var activatedIDs: [String] = []
        for id in order {
            guard let entry = entries[id] else { continue }
            if entry.state == .disabled || entry.state.isQuarantined { continue }
            if isSafeModeActive && entry.plugin.manifest.canDisable { continue }
            guard matchesActivationEvent(entry.plugin.manifest.activationEvents, target: event) else { continue }
            if entry.state.isActive {
                recordUsage(pluginID: id)
                continue
            }
            if (try? await performLifecycle(.activate(onlyIfEnabled: true, bypassQuarantine: false), for: id)) != nil {
                activatedIDs.append(id)
            }
        }
        return activatedIDs
    }

    public func recordUsage(pluginID: String, at date: Date = Date()) {
        guard var entry = entries[pluginID] else { return }
        entry.lastUsedAt = date
        entries[pluginID] = entry
    }

    /// Tears down non-`.onLaunch` active plugins that have been idle longer than `idleThreshold` (`PLUGIN_ARCHITECTURE.md §7`).
    @discardableResult
    public func deactivateIdlePlugins(idleThreshold: TimeInterval, now: Date = Date()) async -> [String] {
        var deactivated: [String] = []
        for id in order {
            guard let entry = entries[id],
                  entry.state.isActive,
                  entry.plugin.manifest.canDisable,
                  !entry.plugin.manifest.activationEvents.contains(.onLaunch),
                  let lastUsed = entry.lastUsedAt,
                  now.timeIntervalSince(lastUsed) >= idleThreshold else { continue }
            try? await performLifecycle(.deactivate(markDisabled: false, onlyIfActive: true), for: id)
            deactivated.append(id)
        }
        return deactivated
    }

    /// Clean shutdown: deactivates all active/activating plugins concurrently so slow teardowns do not serialize.
    public func deactivateAll() async {
        let ids = Array(order.reversed())
        await withTaskGroup(of: Void.self) { group in
            for id in ids {
                group.addTask {
                    try? await self.performLifecycle(.deactivate(markDisabled: false, onlyIfActive: true), for: id)
                }
            }
        }
    }

    // MARK: - Snapshots & Contribution Queries

    public func snapshots() -> [PluginSnapshot] {
        order.compactMap { snapshot(id: $0) }
    }

    public func snapshot(id: String) -> PluginSnapshot? {
        guard let entry = entries[id] else { return nil }
        let shortcuts = entry.contributionPoints.contains(.shortcuts)
            ? ((entry.plugin as? any ShortcutContributing)?.shortcutDescriptors ?? [])
            : []
        let settings = entry.contributionPoints.contains(.settings)
            ? (entry.plugin as? any SettingsContributing)?.settingsDescriptor
            : nil
        let failures = failureRecords[id]?.consecutiveFailures ?? 0
        return PluginSnapshot(
            manifest: entry.plugin.manifest,
            state: entry.state,
            contributionPoints: entry.contributionPoints,
            grantedCapabilities: entry.grantedCapabilities,
            optionalGrantedCapabilities: entry.optionalGrantedCapabilities,
            shortcutDescriptors: shortcuts,
            settingsDescriptor: settings,
            supportsMenuBarPin: (entry.plugin as? any MenuBarContributing)?.supportsMenuBarPin == true,
            lastActivationDurationMs: entry.lastActivationDurationMs,
            consecutiveFailures: failures
        )
    }

    public func activeSidebarItems() -> [HubSidebarDescriptor] {
        order.compactMap { id -> HubSidebarDescriptor? in
            guard let entry = entries[id], entry.state.isActive,
                  entry.contributionPoints.contains(.hubSidebar),
                  let contributor = entry.plugin as? any HubSidebarContributing else { return nil }
            return contributor.sidebarItem
        }.sorted { lhs, rhs in
            if lhs.order != rhs.order { return lhs.order < rhs.order }
            return lhs.id < rhs.id
        }
    }

    public func activeDeclarativeHubTabs() -> [(pluginID: String, descriptor: HubSidebarDescriptor)] {
        order.compactMap { id -> (String, HubSidebarDescriptor)? in
            guard let entry = entries[id], entry.state.isActive,
                  entry.contributionPoints.contains(.hubSidebar),
                  let contributor = entry.plugin as? any HubDeclarativeViewProviding else { return nil }
            return (id, contributor.sidebarItem)
        }.sorted { lhs, rhs in
            if lhs.1.order != rhs.1.order { return lhs.1.order < rhs.1.order }
            return lhs.0 < rhs.0
        }
    }

    public func renderDeclarativeHubView(
        pluginID: String,
        searchQuery: String,
        fieldValues: [String: PluginSettingValue]
    ) async -> JadeDeclarativeViewSnapshot? {
        guard let entry = entries[pluginID], entry.state.isActive,
              let provider = entry.plugin as? any HubDeclarativeViewProviding else { return nil }
        recordUsage(pluginID: pluginID)
        return await provider.renderHubView(searchQuery: searchQuery, fieldValues: fieldValues)
    }

    public func handleDeclarativeHubAction(_ event: JadeDeclarativeActionEvent) async -> JadeDeclarativeViewSnapshot? {
        guard let entry = entries[event.pluginID], entry.state.isActive,
              let provider = entry.plugin as? any HubDeclarativeViewProviding else { return nil }
        recordUsage(pluginID: event.pluginID)
        return await provider.handleHubAction(event)
    }

    // MARK: - Weave Island Modular Plugin Widgets (`ADR-025`)

    public func activeIslandWidgetDescriptors() -> [IslandWidgetDescriptor] {
        order.flatMap { id -> [IslandWidgetDescriptor] in
            guard let entry = entries[id], entry.state.isActive,
                  let contributor = entry.plugin as? any IslandWidgetContributing else { return [] }
            return contributor.islandWidgets
        }.sorted { lhs, rhs in
            if lhs.order != rhs.order { return lhs.order < rhs.order }
            return lhs.id < rhs.id
        }
    }

    public func renderIslandWidget(
        pluginID: String,
        widgetID: String,
        size: IslandWidgetSize,
        mode: IslandWidgetRenderMode = .live,
        isCompartment: Bool,
        fieldValues: [String: PluginSettingValue] = [:]
    ) async -> JadeDeclarativeViewSnapshot? {
        guard let entry = entries[pluginID], entry.state.isActive,
              let contributor = entry.plugin as? any IslandWidgetContributing else { return nil }
        recordUsage(pluginID: pluginID)
        return await contributor.renderIslandWidget(
            widgetID: widgetID,
            size: size,
            mode: mode,
            isCompartment: isCompartment,
            fieldValues: fieldValues
        )
    }

    public func handleIslandWidgetAction(
        _ event: JadeDeclarativeActionEvent,
        widgetID: String,
        size: IslandWidgetSize,
        isCompartment: Bool
    ) async -> JadeDeclarativeViewSnapshot? {
        guard let entry = entries[event.pluginID], entry.state.isActive,
              let contributor = entry.plugin as? any IslandWidgetContributing else { return nil }
        recordUsage(pluginID: event.pluginID)
        return await contributor.handleIslandWidgetAction(
            event,
            widgetID: widgetID,
            size: size,
            isCompartment: isCompartment
        )
    }

    /// Collects event-driven dormant live-wing / satellite status snapshots from active Island widget plugins (`ADR-025` Step 3).
    /// Queries widgets concurrently with a bounded per-widget timeout (`P2-10`) so a slow or hung widget
    /// never blocks other live wings or stalls the registry actor.
    public func activeIslandLiveWingSnapshots(
        perWidgetTimeoutSeconds: TimeInterval = 1.5
    ) async -> [(pluginID: String, snapshot: IslandWidgetLiveWingSnapshot)] {
        var targets: [(pluginID: String, widgetID: String, contributor: any IslandWidgetContributing)] = []
        for id in order {
            guard let entry = entries[id], entry.state.isActive,
                  let contributor = entry.plugin as? any IslandWidgetContributing else { continue }
            for desc in contributor.islandWidgets where desc.supportsDormantLiveWing {
                targets.append((id, desc.id, contributor))
            }
        }
        guard !targets.isEmpty else { return [] }

        let collected = await withTaskGroup(
            of: (String, IslandWidgetLiveWingSnapshot)?.self,
            returning: [(pluginID: String, snapshot: IslandWidgetLiveWingSnapshot)].self
        ) { group in
            for target in targets {
                group.addTask {
                    guard let snap = await Self.runLiveWingWithTimeout(
                        contributor: target.contributor,
                        widgetID: target.widgetID,
                        timeoutSeconds: perWidgetTimeoutSeconds
                    ) else {
                        return nil
                    }
                    return (target.pluginID, snap)
                }
            }
            var items: [(pluginID: String, snapshot: IslandWidgetLiveWingSnapshot)] = []
            items.reserveCapacity(targets.count)
            for await result in group {
                if let result {
                    items.append(result)
                }
            }
            return items
        }

        return collected.sorted { lhs, rhs in
            if lhs.snapshot.priority != rhs.snapshot.priority {
                return lhs.snapshot.priority > rhs.snapshot.priority
            }
            return lhs.snapshot.widgetID < rhs.snapshot.widgetID
        }
    }

    public func activeQuickCommands() -> [QuickCommandDescriptor] {
        order.flatMap { id -> [QuickCommandDescriptor] in
            guard let entry = entries[id], entry.state.isActive,
                  let contributor = entry.plugin as? any QuickCommandContributing else { return [] }
            return contributor.quickCommands
        }
    }

    public func activeQuickCommandsWithOwner() -> [(pluginID: String, descriptor: QuickCommandDescriptor)] {
        order.flatMap { id -> [(String, QuickCommandDescriptor)] in
            guard let entry = entries[id], entry.state.isActive,
                  let contributor = entry.plugin as? any QuickCommandContributing else { return [] }
            return contributor.quickCommands.map { (id, $0) }
        }
    }

    public func executeQuickCommand(pluginID: String, commandID: String) async throws {
        guard let entry = entries[pluginID] else {
            throw PluginRegistryError.pluginNotFound(pluginID)
        }
        if !entry.state.isActive {
            try await activate(id: pluginID)
        }
        guard let activeEntry = entries[pluginID], activeEntry.state.isActive,
              let executor = activeEntry.plugin as? any QuickCommandExecuting else {
            throw PluginRegistryError.unsupportedContribution(pluginID: pluginID, detail: "quickCommand:\(commandID)")
        }
        recordUsage(pluginID: pluginID)
        try await executor.executeQuickCommand(commandID: commandID)
    }

    public func activeDeskContextActions(for type: UTType) -> [DeskContextActionDescriptor] {
        order.flatMap { id -> [DeskContextActionDescriptor] in
            guard let entry = entries[id], entry.state.isActive,
                  let contributor = entry.plugin as? any DeskContextContributing else { return [] }
            return contributor.deskContextActions.filter { $0.supports(type) }
        }
    }

    public func activeDeskContextActionsWithOwner(for type: UTType) -> [(pluginID: String, descriptor: DeskContextActionDescriptor)] {
        order.flatMap { id -> [(String, DeskContextActionDescriptor)] in
            guard let entry = entries[id], entry.state.isActive,
                  let contributor = entry.plugin as? any DeskContextContributing else { return [] }
            return contributor.deskContextActions
                .filter { $0.supports(type) }
                .map { (id, $0) }
        }
    }

    public func executeDeskContextAction(pluginID: String, actionID: String, assets: [WeaveAsset]) async throws {
        guard let entry = entries[pluginID], entry.state.isActive,
              let executor = entry.plugin as? any DeskContextExecuting else {
            throw PluginRegistryError.unsupportedContribution(pluginID: pluginID, detail: "deskContext:\(actionID)")
        }
        recordUsage(pluginID: pluginID)
        try await executor.executeDeskContextAction(actionID: actionID, assets: assets)
    }

    public func activeFlowSteps() -> [(pluginID: String, descriptor: FlowStepDescriptor)] {
        order.flatMap { id -> [(String, FlowStepDescriptor)] in
            guard let entry = entries[id], entry.state.isActive,
                  let contributor = entry.plugin as? any FlowStepContributing else { return [] }
            return contributor.flowSteps.map { (id, $0) }
        }
    }

    public func activeExecutableFlowSteps() -> [(pluginID: String, descriptor: FlowStepDescriptor)] {
        order.flatMap { id -> [(String, FlowStepDescriptor)] in
            guard let entry = entries[id], entry.state.isActive,
                  let executor = entry.plugin as? any FlowStepExecuting else { return [] }
            return executor.flowSteps.map { (id, $0) }
        }
    }

    public func executeFlowStep(
        pluginID: String,
        stepID: String,
        inputs: [PluginFlowItem],
        parameters: [String: PluginSettingValue]
    ) async throws -> [PluginFlowItem] {
        guard let entry = entries[pluginID], entry.state.isActive,
              let executor = entry.plugin as? any FlowStepExecuting else {
            throw PluginRegistryError.unsupportedContribution(pluginID: pluginID, detail: "flowStep:\(stepID)")
        }
        recordUsage(pluginID: pluginID)
        return try await executor.executeFlowStep(stepID: stepID, inputs: inputs, parameters: parameters)
    }

    public func activeShortcutDescriptors() -> [PluginShortcutDescriptor] {
        order.flatMap { id -> [PluginShortcutDescriptor] in
            guard let entry = entries[id], entry.state.isActive,
                  let contributor = entry.plugin as? any ShortcutContributing else { return [] }
            return contributor.shortcutDescriptors
        }
    }

    @discardableResult
    public func executeShortcut(actionID: String) async throws -> Bool {
        for id in order {
            guard let entry = entries[id], entry.state.isActive,
                  let contributor = entry.plugin as? any ShortcutContributing,
                  contributor.shortcutDescriptors.contains(where: { $0.id == actionID }) else { continue }
            guard let executor = entry.plugin as? any ShortcutExecuting else {
                return false
            }
            recordUsage(pluginID: id)
            try await executor.executeShortcut(actionID: actionID)
            return true
        }
        return false
    }

    public func activeSettingsDescriptors() -> [PluginSettingsDescriptor] {
        order.compactMap { id -> PluginSettingsDescriptor? in
            guard let entry = entries[id], entry.state.isActive,
                  entry.contributionPoints.contains(.settings),
                  let contributor = entry.plugin as? any SettingsContributing else { return nil }
            return contributor.settingsDescriptor
        }.sorted { lhs, rhs in
            if lhs.order != rhs.order { return lhs.order < rhs.order }
            return lhs.pluginID < rhs.pluginID
        }
    }

    public func notifySettingChanged(pluginID: String, key: String, value: PluginSettingValue?) async {
        await eventBus?.publish(.pluginSettingChanged(pluginID: pluginID, key: key, value: value))
        if let entry = entries[pluginID], entry.state.isActive,
           let observer = entry.plugin as? any PluginSettingsObserving {
            await observer.handleSettingChanged(key: key, value: value)
        }
    }

    @discardableResult
    public func performScheduledRefresh(pluginID: String) async -> Bool {
        guard let entry = entries[pluginID], entry.state.isActive,
              let provider = entry.plugin as? any ScheduledRefreshProviding else { return false }
        recordUsage(pluginID: pluginID)
        return await provider.performScheduledRefresh()
    }

    public func searchWorkspace(query: String, mistEnabled: Bool) async -> [PluginSearchResult] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let activeSearchers: [(String, any WorkspaceSearchContributing)] = order.compactMap { id in
            guard let entry = entries[id], entry.state.isActive,
                  let searcher = entry.plugin as? any WorkspaceSearchContributing else { return nil }
            return (id, searcher)
        }
        var results: [PluginSearchResult] = []
        for (id, searcher) in activeSearchers {
            let hits = await searcher.searchWorkspace(query: trimmed, mistEnabled: mistEnabled)
            if !hits.isEmpty {
                recordUsage(pluginID: id)
                results.append(contentsOf: hits)
            }
        }
        return results.sorted { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            return lhs.title < rhs.title
        }
    }

    public func openSearchResult(_ result: PluginSearchResult) async {
        guard let entry = entries[result.pluginID], entry.state.isActive,
              let searcher = entry.plugin as? any WorkspaceSearchContributing else { return }
        recordUsage(pluginID: result.pluginID)
        await searcher.openSearchResult(result)
    }

    public func activeToolboxTools() -> [PluginToolboxToolDescriptor] {
        order.flatMap { id -> [PluginToolboxToolDescriptor] in
            guard let entry = entries[id], entry.state.isActive,
                  let contributor = entry.plugin as? any ToolboxToolContributing else { return [] }
            return contributor.toolboxTools
        }
    }

    public func renderToolboxTool(
        pluginID: String,
        toolID: String,
        fieldValues: [String: PluginSettingValue]
    ) async -> JadeDeclarativeViewSnapshot? {
        guard let entry = entries[pluginID], entry.state.isActive,
              let contributor = entry.plugin as? any ToolboxToolContributing else { return nil }
        recordUsage(pluginID: pluginID)
        return await contributor.renderToolboxTool(toolID: toolID, fieldValues: fieldValues)
    }

    public func handleToolboxAction(_ event: JadeDeclarativeActionEvent) async -> JadeDeclarativeViewSnapshot? {
        guard let entry = entries[event.pluginID], entry.state.isActive,
              let contributor = entry.plugin as? any ToolboxToolContributing else { return nil }
        recordUsage(pluginID: event.pluginID)
        return await contributor.handleToolboxAction(event)
    }

    public func activeAssetTransforms(for kind: AssetKind, type: UTType? = nil) -> [PluginAssetTransformDescriptor] {
        order.flatMap { id -> [PluginAssetTransformDescriptor] in
            guard let entry = entries[id], entry.state.isActive,
                  let contributor = entry.plugin as? any AssetTransformContributing else { return [] }
            return contributor.assetTransforms.filter { $0.matches(kind: kind, type: type) }
        }
    }

    public func applyAssetTransform(
        pluginID: String,
        transformID: String,
        asset: WeaveAsset
    ) async throws -> PluginAssetTransformOutput {
        guard let entry = entries[pluginID], entry.state.isActive,
              let contributor = entry.plugin as? any AssetTransformContributing else {
            throw PluginRegistryError.unsupportedContribution(pluginID: pluginID, detail: "assetTransform:\(transformID)")
        }
        recordUsage(pluginID: pluginID)
        return try await contributor.applyAssetTransform(transformID: transformID, asset: asset)
    }

    public func evaluateContextSuggestions(for context: PluginSuggestionContext) -> [PluginContextSuggestion] {
        guard !context.mistEnabled else { return [] }
        let all = order.flatMap { id -> [PluginContextSuggestion] in
            guard let entry = entries[id], entry.state.isActive,
                  let contributor = entry.plugin as? any ContextSuggestionContributing else { return [] }
            return contributor.evaluateContextSuggestions(for: context)
        }
        return all.sorted { lhs, rhs in
            if lhs.confidence != rhs.confidence { return lhs.confidence > rhs.confidence }
            return lhs.id < rhs.id
        }
    }

    public func executeContextSuggestion(_ suggestion: PluginContextSuggestion) async throws {
        guard let entry = entries[suggestion.pluginID], entry.state.isActive,
              let contributor = entry.plugin as? any ContextSuggestionContributing else {
            throw PluginRegistryError.unsupportedContribution(pluginID: suggestion.pluginID, detail: "suggestion:\(suggestion.id)")
        }
        recordUsage(pluginID: suggestion.pluginID)
        try await contributor.executeContextSuggestion(suggestion)
    }

    public func activeMenuBarItems() -> [PluginMenuBarItemDescriptor] {
        let items = order.flatMap { id -> [PluginMenuBarItemDescriptor] in
            guard let entry = entries[id], entry.state.isActive,
                  let contributor = menuBarContributor(for: entry) else { return [] }
            return contributor.menuBarItems.filter { $0.pluginID == id }
        }
        return Self.sortedMenuBarItems(items)
    }

    public func executeMenuBarItem(
        pluginID: String,
        itemID: String,
        canExecute: @Sendable () -> Bool = { true }
    ) async throws {
        guard canExecute(), let entry = entries[pluginID], entry.state.isActive,
              let contributor = menuBarContributor(for: entry),
              contributor.menuBarItems.contains(where: { $0.pluginID == pluginID && $0.id == itemID && $0.isEnabled }) else {
            throw PluginRegistryError.unsupportedContribution(pluginID: pluginID, detail: "menuBar:\(itemID)")
        }
        recordUsage(pluginID: pluginID)
        try await contributor.executeMenuBarItem(itemID: itemID)
    }

    /// Reads the host's pinned menus without activating any plugins.
    public func pinnedMenuBarMenus(pluginIDs: Set<String>) -> [PinnedPluginMenu] {
        order.compactMap { id in
            guard pluginIDs.contains(id), !isSafeModeActive, let entry = entries[id],
                  let contributor = menuBarContributor(for: entry), contributor.supportsMenuBarPin else { return nil }
            return PinnedPluginMenu(
                manifest: entry.plugin.manifest,
                items: pinnedMenuBarItems(for: entry, contributor: contributor),
                registrationID: entry.menuBarRegistrationID,
                iconTemplateData: entry.menuBarIconTemplateData
            )
        }
    }

    public func executePinnedMenuBarItem(
        pluginID: String,
        itemID: String,
        registrationID: UUID,
        canExecute: @escaping @Sendable () -> Bool = { true }
    ) async throws {
        _ = try pinnedMenuBarCommand(pluginID: pluginID, itemID: itemID, registrationID: registrationID, canExecute: canExecute)
        if entries[pluginID]?.state.isActive != true {
            try await performLifecycle(
                .activateForPinnedMenu(registrationID: registrationID, itemID: itemID, canExecute: canExecute),
                for: pluginID
            )
        }
        let contributor = try pinnedMenuBarCommand(
            pluginID: pluginID, itemID: itemID, registrationID: registrationID, canExecute: canExecute
        )
        guard entries[pluginID]?.state.isActive == true else {
            throw PluginRegistryError.unsupportedContribution(pluginID: pluginID, detail: "pinnedMenuBar:\(itemID)")
        }
        recordUsage(pluginID: pluginID)
        try await contributor.executeMenuBarItem(itemID: itemID)
    }

    private func pinnedMenuBarCommand(
        pluginID: String,
        itemID: String,
        registrationID: UUID,
        canExecute: @Sendable () -> Bool
    ) throws -> any MenuBarContributing {
        guard canExecute(), !isSafeModeActive, let entry = entries[pluginID],
              entry.menuBarRegistrationID == registrationID,
              let contributor = menuBarContributor(for: entry), contributor.supportsMenuBarPin,
              pinnedMenuBarItems(for: entry, contributor: contributor).contains(where: { $0.id == itemID && $0.isEnabled }) else {
            throw PluginRegistryError.unsupportedContribution(pluginID: pluginID, detail: "pinnedMenuBar:\(itemID)")
        }
        return contributor
    }

    private func activateForPinnedMenu(
        pluginID: String,
        itemID: String,
        registrationID: UUID,
        canExecute: @Sendable () -> Bool
    ) async throws {
        _ = try pinnedMenuBarCommand(pluginID: pluginID, itemID: itemID, registrationID: registrationID, canExecute: canExecute)
        try await activateNow(id: pluginID, onlyIfEnabled: true, bypassQuarantine: false)
    }

    func menuBarContributor(for entry: Entry) -> (any MenuBarContributing)? {
        let manifest = entry.plugin.manifest
        guard !entry.isRetiring, entry.state != .disabled, !entry.state.isQuarantined,
              failureRecords[manifest.id]?.isQuarantined != true,
              !isSafeModeActive || !manifest.canDisable else { return nil }
        return entry.plugin as? any MenuBarContributing
    }

    func pinnedMenuBarItems(for entry: Entry, contributor: any MenuBarContributing) -> [PluginMenuBarItemDescriptor] {
        let activeItems = entry.state.isActive ? contributor.menuBarItems : []
        var seen = Set<String>()
        let items = (activeItems + contributor.pinnedMenuBarItems).filter { item in
            item.pluginID == entry.plugin.manifest.id && seen.insert(item.id).inserted
        }
        return Self.sortedMenuBarItems(items)
    }

    private static func sortedMenuBarItems(_ items: [PluginMenuBarItemDescriptor]) -> [PluginMenuBarItemDescriptor] {
        items.sorted { lhs, rhs in
            if lhs.order != rhs.order { return lhs.order < rhs.order }
            return lhs.id < rhs.id
        }
    }

    public func activeClipboardPolicyContributions() -> [PluginClipboardPolicyContribution] {
        order.compactMap { id -> PluginClipboardPolicyContribution? in
            guard let entry = entries[id], entry.state.isActive,
                  entry.contributionPoints.contains(.clipboardPolicy),
                  let contributor = entry.plugin as? any ClipboardPolicyContributing else { return nil }
            return contributor.clipboardPolicyContribution
        }
    }

    public func activeIslandPanelActions() -> [(pluginID: String, descriptor: QuickCommandDescriptor)] {
        order.flatMap { id -> [(String, QuickCommandDescriptor)] in
            guard let entry = entries[id], entry.state.isActive,
                  let contributor = entry.plugin as? any IslandDropHandling else { return [] }
            return contributor.islandPanelActions.map { (id, $0) }
        }
    }

    public func activeIslandDropHandlers(for typeIdentifiers: [String]) -> [String] {
        let candidateTypes = typeIdentifiers.compactMap { UTType($0) }
        return order.compactMap { id -> String? in
            guard let entry = entries[id], entry.state.isActive,
                  let handler = entry.plugin as? any IslandDropHandling else { return nil }
            let accepted = handler.acceptedDropTypeIdentifiers.compactMap { UTType($0) }
            guard !accepted.isEmpty else { return nil }
            let matches = candidateTypes.contains { candidate in
                accepted.contains { candidate.conforms(to: $0) }
            }
            return matches ? id : nil
        }
    }

    public func handleIslandDrop(pluginID: String, urls: [URL], typeIdentifiers: [String]) async throws -> String? {
        guard let entry = entries[pluginID], entry.state.isActive,
              let handler = entry.plugin as? any IslandDropHandling else {
            throw PluginRegistryError.unsupportedContribution(pluginID: pluginID, detail: "islandDrop")
        }
        recordUsage(pluginID: pluginID)
        return try await handler.handleIslandDrop(urls: urls, typeIdentifiers: typeIdentifiers)
    }

    /// Validates deep-link action support and Mist Shield allowlist BEFORE activating a dormant plugin (`P1-8`).
    public func prevalidateDeepLink(pluginID: String, action: String, mistEnabled: Bool) throws {
        guard let entry = entries[pluginID] else {
            throw PluginDeepLinkError.pluginNotFound(pluginID)
        }
        guard let handler = entry.plugin as? any DeepLinkContributing,
              handler.supportedDeepLinkActions.contains(action) else {
            throw PluginDeepLinkError.unsupportedAction(pluginID: pluginID, action: action)
        }
        if mistEnabled && !handler.mistSafeDeepLinkActions.contains(action) {
            throw PluginDeepLinkError.blockedByMistShield(pluginID: pluginID, action: action)
        }
    }

    public func executeDeepLink(_ request: PluginDeepLinkRequest) async throws -> PluginDeepLinkResponse {
        guard let entry = entries[request.pluginID], entry.state.isActive,
              let handler = entry.plugin as? any DeepLinkContributing else {
            throw PluginDeepLinkError.unsupportedAction(pluginID: request.pluginID, action: request.action)
        }
        guard handler.supportedDeepLinkActions.contains(request.action) else {
            throw PluginDeepLinkError.unsupportedAction(pluginID: request.pluginID, action: request.action)
        }
        if request.mistEnabled && !handler.mistSafeDeepLinkActions.contains(request.action) {
            throw PluginDeepLinkError.blockedByMistShield(pluginID: request.pluginID, action: request.action)
        }
        recordUsage(pluginID: request.pluginID)
        do {
            return try await handler.handleDeepLink(request)
        } catch let deepLinkError as PluginDeepLinkError {
            throw deepLinkError
        } catch {
            throw PluginDeepLinkError.executionFailed(String(describing: error))
        }
    }

    public func collectDiagnosticMetrics() async -> [String: [String: String]] {
        var collected: [String: [String: String]] = [:]
        for id in order {
            guard let entry = entries[id], entry.state.isActive,
                  let contributor = entry.plugin as? any DiagnosticContributing else { continue }
            let raw = await contributor.diagnosticMetrics()
            if !raw.isEmpty {
                collected[id] = raw
            }
        }
        return collected
    }

    /// Aggregates macOS OS-level permissions requested by active plugins (`ADR-022`).
    public func permissionAuditEntries(includeInactive: Bool = false) -> [OSPermissionAuditEntry] {
        var grouped: [OSPermissionKind: [PluginPermissionRequester]] = [:]
        for id in order {
            guard let entry = entries[id] else { continue }
            guard includeInactive || entry.state.isActive else { continue }
            let manifest = entry.plugin.manifest
            let requiredSource = entry.state.isActive ? entry.grantedCapabilities : manifest.requiredCapabilities
            let optionalSource = entry.state.isActive ? entry.optionalGrantedCapabilities : manifest.optionalCapabilities
            let requiredSorted = requiredSource.sorted { $0.rawValue < $1.rawValue }
            let optionalSorted = optionalSource.sorted { $0.rawValue < $1.rawValue }

            for cap in requiredSorted {
                guard let osPerm = cap.requiredOSPermission else { continue }
                grouped[osPerm, default: []].append(PluginPermissionRequester(
                    pluginID: manifest.id,
                    displayNameKey: manifest.displayNameKey,
                    capability: cap,
                    isOptional: false,
                    isPluginActive: entry.state.isActive
                ))
            }
            for cap in optionalSorted {
                guard let osPerm = cap.requiredOSPermission else { continue }
                grouped[osPerm, default: []].append(PluginPermissionRequester(
                    pluginID: manifest.id,
                    displayNameKey: manifest.displayNameKey,
                    capability: cap,
                    isOptional: true,
                    isPluginActive: entry.state.isActive
                ))
            }
        }
        return OSPermissionKind.allCases.compactMap { permission in
            guard let requesters = grouped[permission], !requesters.isEmpty else { return nil }
            return OSPermissionAuditEntry(permission: permission, requesters: requesters)
        }
    }

    private func matchesActivationEvent(_ declared: [PluginActivationEvent], target: PluginActivationEvent) -> Bool {
        for event in declared {
            if event == target { return true }
            if case .onAssetType(let declaredUTI) = event,
               case .onAssetType(let incomingUTI) = target,
               let declaredType = UTType(declaredUTI),
               let incomingType = UTType(incomingUTI),
               incomingType.conforms(to: declaredType) {
                return true
            }
        }
        return false
    }

    private static func detectContributionPoints(for plugin: any WeavePlugin) -> Set<PluginContributionPoint> {
        if let dynamic = plugin as? any DynamicContributionDeclaring {
            return dynamic.declaredContributionPoints
        }
        var points: Set<PluginContributionPoint> = []
        if plugin is any IslandWingContributing { points.insert(.islandWing) }
        if plugin is any IslandPanelContributing || plugin is any IslandWidgetContributing { points.insert(.islandPanel) }
        if plugin is any HubSidebarContributing { points.insert(.hubSidebar) }
        if plugin is any DeskContextContributing { points.insert(.deskContext) }
        if plugin is any FlowStepContributing { points.insert(.flowStep) }
        if plugin is any QuickCommandContributing { points.insert(.quickCommand) }
        if plugin is any ShortcutContributing { points.insert(.shortcuts) }
        if plugin is any SettingsContributing { points.insert(.settings) }
        if plugin is any WorkspaceSearchContributing { points.insert(.workspaceSearch) }
        if plugin is any ToolboxToolContributing { points.insert(.toolboxTool) }
        if plugin is any AssetTransformContributing { points.insert(.assetTransform) }
        if plugin is any ContextSuggestionContributing { points.insert(.contextSuggestion) }
        if plugin is any MenuBarContributing { points.insert(.menuBar) }
        if plugin is any ControlCenterContributing { points.insert(.controlCenter) }
        if plugin is any ClipboardPolicyContributing { points.insert(.clipboardPolicy) }
        if plugin is any DiagnosticContributing { points.insert(.diagnostic) }
        if plugin is any DeepLinkContributing { points.insert(.deepLink) }
        return points
    }
}
