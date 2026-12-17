import Foundation
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

public struct GlobalShortcutRegistrationToken: Hashable, Sendable {
    public let id: UInt32

    public init(id: UInt32) {
        self.id = id
    }
}

public enum GlobalShortcutRegistrationResult: Equatable, Sendable {
    case registered(GlobalShortcutRegistrationToken)
    case failed(osStatus: Int32)
}

/// Platform registration abstraction so `GlobalShortcutManager` can be exhaustively verified
/// without relying on physical keyboard presses or external app collisions.
@MainActor
public protocol GlobalShortcutRegistrar: AnyObject {
    func register(
        combination: KeyCombination,
        handler: @escaping @MainActor () -> Void
    ) -> GlobalShortcutRegistrationResult
    func unregister(token: GlobalShortcutRegistrationToken)
    func unregisterAll()
    func setSuspended(_ suspended: Bool)
}

public extension GlobalShortcutRegistrar {
    func setSuspended(_ suspended: Bool) {}
}

/// Coordinates global shortcut registration, conflict detection, rebinding, dynamic plugin registration,
/// and zero-cost deactivation teardown (`CORE-02`, `ADR-022`).
@MainActor
public final class GlobalShortcutManager {
    private let registrar: any GlobalShortcutRegistrar
    private var activeTokens: [GlobalShortcutAction: GlobalShortcutRegistrationToken] = [:]
    private var bindGenerations: [GlobalShortcutAction: UInt64] = [:]
    private var dynamicTokens: [String: GlobalShortcutRegistrationToken] = [:]
    private var dynamicGenerations: [String: UInt64] = [:]
    private var dynamicOrder: [String] = []
    private var dynamicHandlers: [String: @MainActor () -> Void] = [:]

    public private(set) var statuses: [GlobalShortcutAction: ShortcutBindingStatus]
    public private(set) var dynamicDescriptors: [String: PluginShortcutDescriptor] = [:]
    public private(set) var dynamicStatuses: [String: ShortcutBindingStatus] = [:]
    public private(set) var disabledOwnerIDs: Set<String> = []
    public var onTrigger: (@MainActor (GlobalShortcutAction) -> Void)?
    public var onDynamicTrigger: (@MainActor (String) -> Void)?

    public init(registrar: any GlobalShortcutRegistrar) {
        self.registrar = registrar
        var initial: [GlobalShortcutAction: ShortcutBindingStatus] = [:]
        for action in GlobalShortcutAction.allCases {
            initial[action] = .unassigned
        }
        self.statuses = initial
    }

    /// Registers factory defaults for every enabled built-in action; any OS-level collision degrades
    /// only that action into a non-blocking `.conflicted` status while leaving sibling shortcuts intact.
    public func applyDefaults() {
        for action in GlobalShortcutAction.allCases where !disabledOwnerIDs.contains(action.ownerPluginID) {
            _ = bind(action.defaultCombination, to: action)
        }
        for id in dynamicOrder {
            guard let descriptor = dynamicDescriptors[id],
                  !disabledOwnerIDs.contains(descriptor.ownerPluginID) else { continue }
            if let combo = descriptor.defaultCombination {
                _ = bindDynamic(combo, to: id)
            } else {
                dynamicStatuses[id] = .unassigned
            }
        }
    }

    public func resetToDefaults() {
        unregisterAll()
        applyDefaults()
    }

    public func setRecordingSuspended(_ suspended: Bool) {
        registrar.setSuspended(suspended)
    }

    /// Registers plugin-contributed shortcuts (`ADR-022`). Built-in shortcuts mapped to `GlobalShortcutAction`
    /// bind through the core table; extension shortcuts bind dynamically with optional default protection.
    public func registerPluginShortcuts(
        _ descriptors: [PluginShortcutDescriptor],
        persistedBindings: [String: KeyCombination] = [:],
        clearedActionIDs: Set<String> = [],
        allowDefaults: Bool = true,
        handler: (@MainActor (String) -> Void)? = nil
    ) {
        for descriptor in descriptors where descriptor.scope == .global {
            disabledOwnerIDs.remove(descriptor.ownerPluginID)
            if let builtIn = GlobalShortcutAction(namespacedID: descriptor.id) {
                if clearedActionIDs.contains(descriptor.id) || clearedActionIDs.contains(builtIn.namespacedID) {
                    _ = bind(nil, to: builtIn)
                    continue
                }
                let targetCombo = persistedBindings[descriptor.id]
                    ?? persistedBindings[builtIn.rawValue]
                    ?? (allowDefaults ? (descriptor.defaultCombination ?? builtIn.defaultCombination) : nil)
                _ = bind(targetCombo, to: builtIn)
                continue
            }

            if dynamicDescriptors[descriptor.id] == nil {
                dynamicOrder.append(descriptor.id)
            }
            dynamicDescriptors[descriptor.id] = descriptor
            if let handler {
                let actionID = descriptor.id
                dynamicHandlers[actionID] = { handler(actionID) }
            }
            if clearedActionIDs.contains(descriptor.id) {
                _ = bindDynamic(nil, to: descriptor.id)
            } else if let persisted = persistedBindings[descriptor.id] {
                _ = bindDynamic(persisted, to: descriptor.id)
            } else if allowDefaults, let fallback = descriptor.defaultCombination {
                // Third-party default combinations never silently hijack existing active bindings.
                if validateDynamic(fallback, for: descriptor.id) == nil {
                    _ = bindDynamic(fallback, to: descriptor.id)
                } else {
                    dynamicStatuses[descriptor.id] = .unassigned
                }
            } else {
                dynamicStatuses[descriptor.id] = .unassigned
            }
        }
    }

    /// Immediately unregisters all global hotkeys owned by `ownerID` when a plugin is disabled (`ADR-016`, `ADR-022`).
    public func unregisterPluginShortcuts(ownerID: String) {
        guard ownerID != GlobalShortcutAction.kernelOwnerID else { return }
        disabledOwnerIDs.insert(ownerID)

        for action in GlobalShortcutAction.allCases where action.ownerPluginID == ownerID {
            unregisterAction(action)
            statuses[action] = .unassigned
        }

        let ownedDynamicIDs = dynamicOrder.filter { dynamicDescriptors[$0]?.ownerPluginID == ownerID }
        for actionID in ownedDynamicIDs {
            unregisterDynamicAction(actionID)
            dynamicStatuses[actionID] = .unassigned
        }
    }

    /// Removes dynamically registered plugin descriptors permanently (e.g. plugin unload/uninstall).
    public func removeDynamicShortcuts(ownerID: String) {
        unregisterPluginShortcuts(ownerID: ownerID)
        let ownedIDs = Set(dynamicOrder.filter { dynamicDescriptors[$0]?.ownerPluginID == ownerID })
        dynamicOrder.removeAll { ownedIDs.contains($0) }
        for id in ownedIDs {
            dynamicDescriptors.removeValue(forKey: id)
            dynamicStatuses.removeValue(forKey: id)
            dynamicHandlers.removeValue(forKey: id)
            dynamicGenerations.removeValue(forKey: id)
        }
    }

    /// Prunes stale dynamic descriptors for `ownerID` that are no longer published (e.g. deleted custom workflows)
    /// without disturbing active registrations for surviving descriptors (`FLOW-P1-10`).
    public func pruneDynamicShortcuts(ownerID: String, keeping activeIDs: Set<String>) {
        let staleIDs = dynamicOrder.filter { id in
            dynamicDescriptors[id]?.ownerPluginID == ownerID && !activeIDs.contains(id)
        }
        guard !staleIDs.isEmpty else { return }
        let staleSet = Set(staleIDs)
        for id in staleIDs {
            unregisterDynamicAction(id)
            dynamicDescriptors.removeValue(forKey: id)
            dynamicStatuses.removeValue(forKey: id)
            dynamicHandlers.removeValue(forKey: id)
            dynamicGenerations.removeValue(forKey: id)
        }
        dynamicOrder.removeAll { staleSet.contains($0) }
    }

    /// Pure pre-check for UI live validation before committing a user-recorded key combination.
    public func validate(_ combination: KeyCombination, for action: GlobalShortcutAction) -> ShortcutConflict? {
        if !combination.modifiers.hasPrimaryModifier {
            return .invalidNoPrimaryModifier
        }
        if let reserved = SystemShortcutConflictCatalog.conflict(for: combination) {
            return .knownSystemReserved(reserved)
        }
        for other in GlobalShortcutAction.allCases where other != action {
            if statuses[other]?.registeredCombination == combination {
                return .duplicateWithinApp(conflictingAction: other)
            }
        }
        for otherID in dynamicOrder where otherID != action.namespacedID {
            if dynamicStatuses[otherID]?.registeredCombination == combination {
                return .duplicateWithinPluginAction(conflictingActionID: otherID)
            }
        }
        return nil
    }

    public func validateDynamic(_ combination: KeyCombination, for actionID: String) -> ShortcutConflict? {
        if let builtIn = GlobalShortcutAction(namespacedID: actionID) {
            return validate(combination, for: builtIn)
        }
        if !combination.modifiers.hasPrimaryModifier {
            return .invalidNoPrimaryModifier
        }
        if let reserved = SystemShortcutConflictCatalog.conflict(for: combination) {
            return .knownSystemReserved(reserved)
        }
        for other in GlobalShortcutAction.allCases {
            if statuses[other]?.registeredCombination == combination {
                return .duplicateWithinApp(conflictingAction: other)
            }
        }
        for otherID in dynamicOrder where otherID != actionID {
            if dynamicStatuses[otherID]?.registeredCombination == combination {
                return .duplicateWithinPluginAction(conflictingActionID: otherID)
            }
        }
        return nil
    }

    /// Binds `combination` to `action`, or clears the binding when `combination` is `nil`.
    @discardableResult
    public func bind(_ combination: KeyCombination?, to action: GlobalShortcutAction) -> ShortcutBindingStatus {
        guard let combination else {
            unregisterAction(action)
            statuses[action] = .unassigned
            return .unassigned
        }

        // Idempotent when re-applying the exact combination already registered for this action.
        if statuses[action] == .registered(combination), activeTokens[action] != nil {
            return .registered(combination)
        }

        if let conflict = validate(combination, for: action) {
            unregisterAction(action)
            let status = ShortcutBindingStatus.conflicted(combination: combination, conflict: conflict)
            statuses[action] = status
            return status
        }

        unregisterAction(action)

        let expectedGeneration = (bindGenerations[action] ?? 0) &+ 1
        bindGenerations[action] = expectedGeneration

        let result = registrar.register(combination: combination) { [weak self] in
            guard let self,
                  self.bindGenerations[action] == expectedGeneration,
                  self.activeTokens[action] != nil else { return }
            self.onTrigger?(action)
        }

        switch result {
        case .registered(let token):
            activeTokens[action] = token
            let status = ShortcutBindingStatus.registered(combination)
            statuses[action] = status
            return status
        case .failed(let osStatus):
            let status = ShortcutBindingStatus.conflicted(
                combination: combination,
                conflict: .systemRegistrationRejected(osStatus: osStatus)
            )
            statuses[action] = status
            return status
        }
    }

    /// Binds `combination` to any namespaced `actionID` (built-in or dynamic plugin).
    @discardableResult
    public func bindDynamic(_ combination: KeyCombination?, to actionID: String) -> ShortcutBindingStatus {
        if let builtIn = GlobalShortcutAction(namespacedID: actionID) {
            return bind(combination, to: builtIn)
        }
        guard dynamicDescriptors[actionID] != nil else { return .unassigned }
        guard let combination else {
            unregisterDynamicAction(actionID)
            dynamicStatuses[actionID] = .unassigned
            return .unassigned
        }

        if dynamicStatuses[actionID] == .registered(combination), dynamicTokens[actionID] != nil {
            return .registered(combination)
        }

        if let conflict = validateDynamic(combination, for: actionID) {
            unregisterDynamicAction(actionID)
            let status = ShortcutBindingStatus.conflicted(combination: combination, conflict: conflict)
            dynamicStatuses[actionID] = status
            return status
        }

        unregisterDynamicAction(actionID)

        let expectedGeneration = (dynamicGenerations[actionID] ?? 0) &+ 1
        dynamicGenerations[actionID] = expectedGeneration

        let result = registrar.register(combination: combination) { [weak self] in
            guard let self,
                  self.dynamicGenerations[actionID] == expectedGeneration,
                  self.dynamicTokens[actionID] != nil else { return }
            if let handler = self.dynamicHandlers[actionID] {
                handler()
            } else {
                self.onDynamicTrigger?(actionID)
            }
        }

        switch result {
        case .registered(let token):
            dynamicTokens[actionID] = token
            let status = ShortcutBindingStatus.registered(combination)
            dynamicStatuses[actionID] = status
            return status
        case .failed(let osStatus):
            let status = ShortcutBindingStatus.conflicted(
                combination: combination,
                conflict: .systemRegistrationRejected(osStatus: osStatus)
            )
            dynamicStatuses[actionID] = status
            return status
        }
    }

    public func status(for action: GlobalShortcutAction) -> ShortcutBindingStatus {
        statuses[action] ?? .unassigned
    }

    public func status(forActionID actionID: String) -> ShortcutBindingStatus {
        if let builtIn = GlobalShortcutAction(namespacedID: actionID) {
            return status(for: builtIn)
        }
        return dynamicStatuses[actionID] ?? .unassigned
    }

    /// Unified snapshot of all active (built-in + dynamic plugin) shortcut statuses keyed by namespaced ID.
    public var allStatusesByActionID: [String: ShortcutBindingStatus] {
        var combined: [String: ShortcutBindingStatus] = [:]
        for action in GlobalShortcutAction.allCases {
            combined[action.namespacedID] = statuses[action] ?? .unassigned
        }
        for (id, status) in dynamicStatuses {
            combined[id] = status
        }
        return combined
    }

    /// Active descriptors in deterministic display order (kernel first, then active plugin actions).
    public func activeDescriptors() -> [PluginShortcutDescriptor] {
        var result: [PluginShortcutDescriptor] = []
        for action in GlobalShortcutAction.allCases where !disabledOwnerIDs.contains(action.ownerPluginID) {
            result.append(action.descriptor)
        }
        for id in dynamicOrder {
            guard let descriptor = dynamicDescriptors[id],
                  !disabledOwnerIDs.contains(descriptor.ownerPluginID) else { continue }
            result.append(descriptor)
        }
        return result
    }

    public var conflictedActions: [(action: GlobalShortcutAction, conflict: ShortcutConflict)] {
        GlobalShortcutAction.allCases.compactMap { action in
            guard let conflict = statuses[action]?.conflict else { return nil }
            return (action, conflict)
        }
    }

    public func unregisterAll() {
        registrar.unregisterAll()
        activeTokens.removeAll()
        dynamicTokens.removeAll()
        for action in GlobalShortcutAction.allCases {
            bindGenerations[action] = (bindGenerations[action] ?? 0) &+ 1
            statuses[action] = .unassigned
        }
        for id in dynamicOrder {
            dynamicGenerations[id] = (dynamicGenerations[id] ?? 0) &+ 1
            dynamicStatuses[id] = .unassigned
        }
    }

    private func unregisterAction(_ action: GlobalShortcutAction) {
        bindGenerations[action] = (bindGenerations[action] ?? 0) &+ 1
        if let existing = activeTokens.removeValue(forKey: action) {
            registrar.unregister(token: existing)
        }
    }

    private func unregisterDynamicAction(_ actionID: String) {
        dynamicGenerations[actionID] = (dynamicGenerations[actionID] ?? 0) &+ 1
        if let existing = dynamicTokens.removeValue(forKey: actionID) {
            registrar.unregister(token: existing)
        }
    }
}
