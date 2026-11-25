import Foundation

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
}

/// Coordinates global shortcut registration, conflict detection, rebinding, and teardown (CORE-02).
@MainActor
public final class GlobalShortcutManager {
    private let registrar: any GlobalShortcutRegistrar
    private var activeTokens: [GlobalShortcutAction: GlobalShortcutRegistrationToken] = [:]
    private var bindGenerations: [GlobalShortcutAction: UInt64] = [:]
    public private(set) var statuses: [GlobalShortcutAction: ShortcutBindingStatus]
    public var onTrigger: (@MainActor (GlobalShortcutAction) -> Void)?

    public init(registrar: any GlobalShortcutRegistrar) {
        self.registrar = registrar
        var initial: [GlobalShortcutAction: ShortcutBindingStatus] = [:]
        for action in GlobalShortcutAction.allCases {
            initial[action] = .unassigned
        }
        self.statuses = initial
    }

    /// Registers factory defaults for every action; any OS-level collision degrades only that action
    /// into a non-blocking `.conflicted` status while leaving sibling shortcuts and menu bar routes intact.
    public func applyDefaults() {
        for action in GlobalShortcutAction.allCases {
            _ = bind(action.defaultCombination, to: action)
        }
    }

    public func resetToDefaults() {
        unregisterAll()
        applyDefaults()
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

    public func status(for action: GlobalShortcutAction) -> ShortcutBindingStatus {
        statuses[action] ?? .unassigned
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
        for action in GlobalShortcutAction.allCases {
            bindGenerations[action] = (bindGenerations[action] ?? 0) &+ 1
            statuses[action] = .unassigned
        }
    }

    private func unregisterAction(_ action: GlobalShortcutAction) {
        bindGenerations[action] = (bindGenerations[action] ?? 0) &+ 1
        if let existing = activeTokens.removeValue(forKey: action) {
            registrar.unregister(token: existing)
        }
    }
}
