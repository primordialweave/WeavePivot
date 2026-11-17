import Foundation

public enum IslandPresentation: String, Equatable, Sendable {
    case dormant, awake, compact, expanded, result, error
}

public enum IslandTaskPhase: String, Equatable, Sendable {
    case running, succeeded, failed, cancelled
}

public enum IslandEvent: Sendable {
    case pointerEntered
    case hoverElapsed(generation: UInt64)
    case pointerExited
    case invoke
    case expand
    case escape
    case outsideClick
    case dragEntered(valid: Bool)
    case dragExited
    case dragEnded
    case keyboardFocus(Bool)
    case childPresented(Bool)
    case taskStarted(UUID)
    case taskCompleted(UUID)
    case taskFailed(UUID)
    case taskCancelled(UUID)
    case completionElapsed(generation: UInt64)
    case screenChanged(UInt32)
}

/// A deterministic presentation model. It owns no timers, windows or task executor.
/// The adapter schedules a timeout using `generation` after an accepted event.
public struct IslandStateMachine: Equatable, Sendable {
    public private(set) var presentation: IslandPresentation = .dormant
    public private(set) var generation: UInt64 = 0
    public private(set) var pointerInside = false
    public private(set) var dragActive = false
    public private(set) var hasKeyboardFocus = false
    public private(set) var childIsPresented = false
    public private(set) var displayID: UInt32?
    public private(set) var tasks: [UUID: IslandTaskPhase] = [:]

    public init() {}

    public var activeTaskCount: Int {
        tasks.values.filter { $0 == .running }.count
    }

    public mutating func send(_ event: IslandEvent) {
        let previous = self

        switch event {
        case .pointerEntered:
            pointerInside = true

        case let .hoverElapsed(expectedGeneration):
            guard expectedGeneration == generation, pointerInside,
                  !dragActive, !childIsPresented, presentation == .dormant else { return }
            presentation = .awake

        case .pointerExited:
            pointerInside = false
            if presentation == .awake, !dragActive {
                presentation = .dormant
            }

        case .invoke:
            guard !dragActive, !childIsPresented else { return }
            presentation = .compact

        case .expand:
            guard !childIsPresented, presentation == .compact else { return }
            presentation = .expanded

        case .escape:
            if childIsPresented {
                childIsPresented = false
            } else if !dragActive {
                dismissPresentation()
            }

        case .outsideClick:
            guard !dragActive, !childIsPresented else { return }
            dismissPresentation()

        case let .dragEntered(valid):
            guard valid, !childIsPresented else { return }
            dragActive = true
            presentation = .expanded

        case .dragExited, .dragEnded:
            dragActive = false

        case let .keyboardFocus(focused):
            hasKeyboardFocus = focused

        case let .childPresented(presented):
            childIsPresented = presented

        case let .taskStarted(id):
            guard tasks[id] == nil else { return }
            tasks[id] = .running

        case let .taskCompleted(id):
            guard tasks[id] == .running else { return }
            tasks[id] = .succeeded
            if !dragActive, !childIsPresented,
               presentation == .compact || presentation == .expanded {
                presentation = .result
            }

        case let .taskFailed(id):
            guard tasks[id] == .running else { return }
            tasks[id] = .failed
            if !dragActive, !childIsPresented,
               presentation != .dormant, presentation != .awake {
                presentation = .error
            }

        case let .taskCancelled(id):
            guard tasks[id] == .running else { return }
            tasks[id] = .cancelled

        case let .completionElapsed(expectedGeneration):
            guard expectedGeneration == generation, presentation == .result,
                  !pointerInside, !hasKeyboardFocus, !dragActive,
                  !childIsPresented else { return }
            dismissPresentation()

        case let .screenChanged(id):
            displayID = id
        }

        if self != previous {
            generation &+= 1
        }
    }

    private mutating func dismissPresentation() {
        presentation = .dormant
        hasKeyboardFocus = false
        childIsPresented = false
    }
}
