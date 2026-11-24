import Foundation

public enum IslandEvent: Sendable, Equatable {
    case hoverElapsed
    case pointerLeft
    case clicked
    case hotkey
    case firstCharacter
    case escape(hasQuery: Bool)
    case outsideClick
    /// Another window took key status away from the panel.
    case keyLost
    case assetArrived
    case holdExpired
    case failed
    case dismissError
}

public struct IslandContext: Sendable, Equatable {
    public var state: IslandState
    /// Search mode. True only after an explicit hotkey.
    public var keyboardActive: Bool
    /// The panel may be the key window. A click or the hotkey sets it; hover never does.
    /// Without key status no public API delivers Escape to the island.
    public var holdsKey: Bool

    public init(state: IslandState = .dormant, keyboardActive: Bool = false, holdsKey: Bool = false) {
        self.state = state
        self.keyboardActive = keyboardActive
        self.holdsKey = holdsKey
    }
}

public enum IslandReducer {
    public static func reduce(_ context: IslandContext, _ event: IslandEvent) -> IslandContext {
        var next = context
        switch event {
        case .hoverElapsed:
            if context.state == .dormant { next.state = .awake }
        case .pointerLeft:
            if context.keyboardActive { break }
            if [.awake, .compact, .expanded].contains(context.state) { next = IslandContext() }
        case .clicked:
            if context.state == .awake {
                next.state = .compact
                next.holdsKey = true
            } else if context.state == .compact {
                next.state = .expanded
                next.holdsKey = true
            }
        case .hotkey:
            if context.keyboardActive {
                next = IslandContext()
            } else if context.state != .error {
                if context.state != .expanded { next.state = .compact }
                next.keyboardActive = true
                next.holdsKey = true
            }
        case .firstCharacter:
            if context.keyboardActive && context.state == .compact { next.state = .expanded }
        case .escape(let hasQuery):
            if !hasQuery { next = IslandContext() }
        case .outsideClick:
            if context.state != .error { next = IslandContext() }
        case .keyLost:
            // An error stays until dismissed; it only loses its Escape route.
            if context.state == .error {
                next.holdsKey = false
            } else if context.holdsKey {
                next = IslandContext()
            }
        case .assetArrived:
            // Typing is never interrupted; the asset is still stored.
            if !context.keyboardActive && context.state != .error {
                next = IslandContext(state: .result)
            }
        case .holdExpired:
            if context.state == .result { next.state = .dormant }
        case .failed:
            if context.state != .dormant && context.state != .awake {
                next = IslandContext(state: .error, holdsKey: context.holdsKey)
            }
        case .dismissError:
            if context.state == .error { next = IslandContext() }
        }
        return next
    }
}
