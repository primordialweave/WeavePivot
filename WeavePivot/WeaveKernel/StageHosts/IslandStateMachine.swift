import Foundation

/// Orthogonal state model for Weave Island (WEAVE_ISLAND_SPEC sections 3-5, ADR-012, ADR-017, ADR-018, ADR-019).
public struct IslandContext: Sendable, Equatable {
    public var state: IslandDisplayState
    public var isDragMagnetActive: Bool
    public var isDropHovered: Bool
    /// Active expanded compartment (`hub` / `shelf` / `activity`). Preserved orthogonally across sessions.
    public var activeCompartment: IslandCompartment
    /// Highlighted drop zone during SIG-05 Dual-Zone Drop Dock (`desk` vs `weft`).
    public var hoveredDropZone: IslandDropZone?
    /// Background tasks remain strictly orthogonal to visual presentation state; Escape never cancels them.
    public var activeTasks: Int
    /// Monotonic token invalidating stale async hover/hold callbacks.
    public var generation: UInt64
    /// True ONLY when explicit click or hotkey opens the island; hover/drag NEVER takes key status (ADR-017).
    public var holdsKey: Bool
    public var pointerInside: Bool
    public var errorMessage: String?
    public var resultSummary: String?

    public init(
        state: IslandDisplayState = .dormant,
        isDragMagnetActive: Bool = false,
        isDropHovered: Bool = false,
        activeCompartment: IslandCompartment = .hub,
        hoveredDropZone: IslandDropZone? = nil,
        activeTasks: Int = 0,
        generation: UInt64 = 0,
        holdsKey: Bool = false,
        pointerInside: Bool = false,
        errorMessage: String? = nil,
        resultSummary: String? = nil
    ) {
        self.state = state
        self.isDragMagnetActive = isDragMagnetActive
        self.isDropHovered = isDropHovered
        self.activeCompartment = activeCompartment
        self.hoveredDropZone = hoveredDropZone
        self.activeTasks = max(0, activeTasks)
        self.generation = generation
        self.holdsKey = holdsKey
        self.pointerInside = pointerInside
        self.errorMessage = errorMessage
        self.resultSummary = resultSummary
    }
}

public enum IslandEvent: Sendable, Equatable {
    case pointerEntered
    case pointerLeft
    case hoverWakeExpired(generation: UInt64)
    case toggleInvoked
    case clickedIsland
    case expandRequested
    case compartmentSelected(IslandCompartment)
    case firstCharacterTyped
    case escapePressed
    case outsideClicked
    case keyFocusLost
    case dragApproached
    case dragRetreated
    case dragHoverChanged(Bool)
    case dropZoneChanged(IslandDropZone?)
    case dragDropped(fileCount: Int, summary: String)
    case dragEnded
    case deliberateCollect(summary: String)
    case taskStarted
    case taskCompleted(summary: String)
    case taskFailed(message: String)
    case completionHoldExpired(generation: UInt64)
    case dismissError
    case screenConfigurationChanged
}

public enum IslandEffect: Sendable, Equatable {
    case scheduleHoverWake(generation: UInt64)
    case scheduleCompletionHold(generation: UInt64)
    case cancelPendingTimers
    case triggerInkBloom
    case triggerJadeRipple(intensity: Double)
    case releaseKeyboard
    case focusSearchInput
}

/// Pure, zero-UI deterministic state reducer for Weave Island.
public enum IslandStateMachine {
    public static func reduce(_ context: inout IslandContext, event: IslandEvent) -> [IslandEffect] {
        var effects: [IslandEffect] = []

        func bumpGeneration() {
            context.generation &+= 1
            effects.append(.cancelPendingTimers)
        }

        func collapseToDormant(releaseKey: Bool = true) {
            let hadKey = context.holdsKey
            bumpGeneration()
            context.state = .dormant
            context.isDragMagnetActive = false
            context.isDropHovered = false
            context.hoveredDropZone = nil
            context.holdsKey = false
            context.errorMessage = nil
            context.resultSummary = nil
            if releaseKey && hadKey {
                effects.append(.releaseKeyboard)
            }
        }

        switch event {
        case .pointerEntered:
            context.pointerInside = true
            if context.state == .dormant && !context.isDragMagnetActive {
                bumpGeneration()
                effects.append(.scheduleHoverWake(generation: context.generation))
            } else if context.state == .result {
                // Keep visible while pointer stays inside by invalidating the scheduled collapse timer.
                bumpGeneration()
            }

        case .hoverWakeExpired(let token):
            guard token == context.generation,
                  context.state == .dormant,
                  context.pointerInside else { return [] }
            context.state = .awake
            context.holdsKey = false
            effects.append(.triggerInkBloom)

        case .pointerLeft:
            context.pointerInside = false
            guard !context.isDragMagnetActive, !context.isDropHovered else { break }
            if context.state == .awake && !context.holdsKey {
                collapseToDormant(releaseKey: false)
            } else if context.state == .result && !context.holdsKey {
                bumpGeneration()
                effects.append(.scheduleCompletionHold(generation: context.generation))
            } else if context.state == .dormant {
                // Cancel pending hover-wake debounce if the pointer left before hoverWake elapsed.
                bumpGeneration()
            }

        case .toggleInvoked:
            if context.state == .error {
                break
            } else if context.state == .compact || context.state == .expanded {
                collapseToDormant()
            } else {
                bumpGeneration()
                context.state = .compact
                context.holdsKey = true
                context.isDragMagnetActive = false
                context.errorMessage = nil
                effects.append(.triggerInkBloom)
                effects.append(.focusSearchInput)
            }

        case .clickedIsland:
            switch context.state {
            case .dormant, .awake:
                bumpGeneration()
                context.state = .compact
                context.holdsKey = true
                context.isDragMagnetActive = false
                effects.append(.triggerInkBloom)
                effects.append(.focusSearchInput)
            case .compact:
                bumpGeneration()
                context.state = .expanded
                context.holdsKey = true
                effects.append(.triggerInkBloom)
            case .result:
                bumpGeneration()
                context.state = .expanded
                context.holdsKey = true
                effects.append(.triggerInkBloom)
            case .expanded, .error:
                break
            }

        case .expandRequested:
            guard context.state != .error else { break }
            if context.state != .expanded {
                bumpGeneration()
                context.state = .expanded
                context.holdsKey = true
                effects.append(.triggerInkBloom)
            }

        case .compartmentSelected(let compartment):
            context.activeCompartment = compartment
            if context.state != .expanded && context.state != .error {
                bumpGeneration()
                context.state = .expanded
                context.holdsKey = true
                effects.append(.triggerInkBloom)
            }

        case .firstCharacterTyped:
            // SIG-03: typing the first visible character from keyboard-active compact view expands to show results.
            if context.state == .compact && context.holdsKey {
                bumpGeneration()
                context.state = .expanded
                effects.append(.triggerInkBloom)
            }

        case .escapePressed:
            switch context.state {
            case .compact, .expanded, .result, .awake:
                collapseToDormant()
            case .error:
                collapseToDormant()
            case .dormant:
                break
            }

        case .outsideClicked:
            if context.state != .dormant && context.state != .error && !context.isDragMagnetActive {
                collapseToDormant()
            }

        case .keyFocusLost:
            if context.state == .error {
                context.holdsKey = false
            } else if context.holdsKey && !context.isDragMagnetActive {
                collapseToDormant()
            }

        case .dragApproached:
            // SIG-05: do not override an active error surface with the Drop Dock.
            guard context.state != .error else { break }
            // Suspend any collapse timer and transition into the non-key `.awake` Dual-Zone Drop Dock
            // (releasing key focus if `.compact`/`.expanded` was open so the Drop Dock renders consistently).
            // Clear stale `pointerInside` (hover polling is suspended during drags) so `.dragRetreated`
            // / `.dragEnded` always collapses cleanly once the cursor retreats (`ISL-MT-14`).
            bumpGeneration()
            context.pointerInside = false
            context.isDragMagnetActive = true
            let hadKey = context.holdsKey
            context.state = .awake
            context.holdsKey = false
            if hadKey {
                effects.append(.releaseKeyboard)
            }
            effects.append(.triggerInkBloom)

        case .dragHoverChanged(let hovered):
            context.isDropHovered = hovered
            if hovered {
                bumpGeneration()
            } else {
                context.hoveredDropZone = nil
            }

        case .dropZoneChanged(let zone):
            context.hoveredDropZone = zone
            context.isDropHovered = (zone != nil)

        case .dragRetreated:
            let wasMagnet = context.isDragMagnetActive
            context.isDragMagnetActive = false
            context.isDropHovered = false
            context.hoveredDropZone = nil
            if context.state == .awake && (wasMagnet || !context.pointerInside) {
                collapseToDormant(releaseKey: false)
            }

        case .dragDropped(let fileCount, let summary):
            guard fileCount > 0 else { break }
            bumpGeneration()
            context.isDragMagnetActive = false
            context.isDropHovered = false
            context.hoveredDropZone = nil
            context.holdsKey = false
            context.state = .result
            context.resultSummary = summary
            effects.append(.releaseKeyboard)
            effects.append(.triggerJadeRipple(intensity: 1.0))
            effects.append(.scheduleCompletionHold(generation: context.generation))

        case .dragEnded:
            let wasMagnet = context.isDragMagnetActive
            context.isDragMagnetActive = false
            context.isDropHovered = false
            context.hoveredDropZone = nil
            if wasMagnet && context.state == .awake && !context.pointerInside {
                collapseToDormant(releaseKey: false)
            }

        case .deliberateCollect(let summary):
            // SIG-02 + WEAVE_ISLAND_SPEC section 5: user-initiated collect/capture moves dormant/awake into result.
            guard context.state != .error else { break }
            bumpGeneration()
            context.isDragMagnetActive = false
            context.state = .result
            context.resultSummary = summary
            if context.holdsKey {
                context.holdsKey = false
                effects.append(.releaseKeyboard)
            }
            effects.append(.triggerJadeRipple(intensity: 0.9))
            effects.append(.scheduleCompletionHold(generation: context.generation))

        case .taskStarted:
            // Strictly orthogonal: never auto-expand from dormant/awake.
            context.activeTasks += 1

        case .taskCompleted(let summary):
            context.activeTasks = max(0, context.activeTasks - 1)
            // Passive completion only surfaces in-place when island is already visible in compact/expanded.
            if (context.state == .compact || context.state == .expanded) && !context.isDragMagnetActive {
                bumpGeneration()
                context.state = .result
                context.resultSummary = summary
                if context.holdsKey {
                    context.holdsKey = false
                    effects.append(.releaseKeyboard)
                }
                effects.append(.triggerJadeRipple(intensity: 0.85))
                effects.append(.scheduleCompletionHold(generation: context.generation))
            }

        case .taskFailed(let message):
            context.activeTasks = max(0, context.activeTasks - 1)
            // Only enters error surface if currently visible (WEAVE_ISLAND_SPEC section 5).
            if context.state == .compact || context.state == .expanded || context.state == .result {
                bumpGeneration()
                context.state = .error
                context.errorMessage = message
            }

        case .completionHoldExpired(let token):
            guard token == context.generation, context.state == .result else { return [] }
            guard !context.pointerInside,
                  !context.isDragMagnetActive,
                  !context.isDropHovered,
                  !context.holdsKey else {
                return []
            }
            collapseToDormant(releaseKey: false)

        case .dismissError:
            if context.state == .error {
                collapseToDormant()
            }

        case .screenConfigurationChanged:
            // Preserve logical state; layout recalculation handles notch -> capsule fallback cleanly.
            break
        }

        return effects
    }
}
