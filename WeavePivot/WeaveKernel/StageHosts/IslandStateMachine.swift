import Foundation
import WeavePluginKit

/// Orthogonal state model for Weave Island (WEAVE_ISLAND_SPEC sections 3-5, ADR-012, ADR-017..019, ADR-024).
public struct IslandContext: Sendable, Equatable {
    public var state: IslandDisplayState
    public var isDragMagnetActive: Bool
    public var isDropHovered: Bool
    /// Active expanded compartment (`hub` / `shelf` / `activity`). Preserved orthogonally across sessions.
    public var activeCompartment: IslandCompartment
    /// Optional active dedicated plugin compartment widget ID (`ADR-025`); when non-nil, takes precedence over `activeCompartment`.
    public var activePluginCompartmentID: String?
    /// Last horizontal compartment transition direction (`+1` forward, `-1` backward) for directional slide animation.
    public var compartmentTransitionDirection: Int
    /// Presentation density when `state == .result` (starts as calm Sneak Peek tag, upgrades to full 3-action strip on hover).
    public var resultPresentation: IslandResultPresentation
    /// Highlighted drop zone during SIG-05 Dual-Zone Drop Dock (`desk` vs `weft` vs pinned `flow`).
    public var hoveredDropZone: IslandDropZone?
    /// Background tasks remain strictly orthogonal to visual presentation state; Escape never cancels them.
    public var activeTasks: Int
    /// Monotonic token invalidating stale async hover/hold callbacks.
    public var generation: UInt64
    /// True ONLY when explicit click, hotkey, or pull gesture opens the island; hover/drag NEVER takes key status (ADR-017).
    public var holdsKey: Bool
    public var pointerInside: Bool
    public var errorMessage: String?
    public var resultSummary: String?

    public init(
        state: IslandDisplayState = .dormant,
        isDragMagnetActive: Bool = false,
        isDropHovered: Bool = false,
        activeCompartment: IslandCompartment = .hub,
        activePluginCompartmentID: String? = nil,
        compartmentTransitionDirection: Int = 1,
        resultPresentation: IslandResultPresentation = .sneakPeekSlim,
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
        self.activePluginCompartmentID = activePluginCompartmentID
        self.compartmentTransitionDirection = compartmentTransitionDirection >= 0 ? 1 : -1
        self.resultPresentation = resultPresentation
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
    case pointerExitCollapseExpired(generation: UInt64)
    case toggleInvoked
    case clickedIsland
    case expandRequested
    case compartmentSelected(IslandCompartment)
    case pluginCompartmentSelected(widgetID: String, direction: Int)
    case verticalPullCommitted(expanded: Bool)
    case verticalPushDismissed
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
    case schedulePointerExitCollapse(generation: UInt64)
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
            // Clear stale pointerInside from the wider expanded/compact silhouette so collapse
            // always retracts directly to resting dormant in one unbroken spring (`ISL-MT-15`).
            context.pointerInside = false
            context.activePluginCompartmentID = nil
            context.isDragMagnetActive = false
            context.isDropHovered = false
            context.hoveredDropZone = nil
            context.resultPresentation = .sneakPeekSlim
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
                // Upgrade calm Sneak Peek tag into the full 3-action strip on hover and suspend auto-collapse.
                context.resultPresentation = .expandedActionStrip
                bumpGeneration()
            } else if context.state == .compact || context.state == .expanded {
                // Re-entering an open island cancels any pending pointer-exit auto-collapse.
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
            } else if context.state == .compact || context.state == .expanded {
                bumpGeneration()
                effects.append(.schedulePointerExitCollapse(generation: context.generation))
            } else if context.state == .result && !context.holdsKey {
                bumpGeneration()
                effects.append(.scheduleCompletionHold(generation: context.generation))
            } else if context.state == .dormant {
                bumpGeneration()
            }

        case .pointerExitCollapseExpired(let token):
            guard token == context.generation,
                  (context.state == .compact || context.state == .expanded),
                  !context.pointerInside,
                  !context.isDragMagnetActive,
                  !context.isDropHovered else { return [] }
            collapseToDormant()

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
                context.pointerInside = true
                context.state = .compact
                context.holdsKey = true
                context.isDragMagnetActive = false
                effects.append(.triggerInkBloom)
                effects.append(.focusSearchInput)
            case .compact:
                bumpGeneration()
                context.pointerInside = true
                context.state = .expanded
                context.holdsKey = true
                effects.append(.triggerInkBloom)
            case .result:
                bumpGeneration()
                context.pointerInside = true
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
            let all = IslandCompartment.allCases
            if context.activePluginCompartmentID != nil {
                context.compartmentTransitionDirection = -1
            } else if let oldIdx = all.firstIndex(of: context.activeCompartment),
               let newIdx = all.firstIndex(of: compartment),
               oldIdx != newIdx {
                context.compartmentTransitionDirection = newIdx > oldIdx ? 1 : -1
            }
            context.activePluginCompartmentID = nil
            context.activeCompartment = compartment
            if context.state != .expanded && context.state != .error {
                bumpGeneration()
                context.state = .expanded
                context.holdsKey = true
                effects.append(.triggerInkBloom)
            }

        case .pluginCompartmentSelected(let widgetID, let direction):
            context.compartmentTransitionDirection = direction >= 0 ? 1 : -1
            context.activePluginCompartmentID = widgetID
            if context.state != .expanded && context.state != .error {
                bumpGeneration()
                context.state = .expanded
                context.holdsKey = true
                effects.append(.triggerInkBloom)
            }

        case .verticalPullCommitted(let expanded):
            guard context.state != .error else { break }
            let target: IslandDisplayState = expanded ? .expanded : .compact
            if context.state != target {
                bumpGeneration()
                context.state = target
                context.holdsKey = true
                context.isDragMagnetActive = false
                context.errorMessage = nil
                effects.append(.triggerInkBloom)
                effects.append(.focusSearchInput)
            }

        case .verticalPushDismissed:
            if context.state != .dormant && context.state != .error && !context.isDragMagnetActive {
                collapseToDormant()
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
            guard context.state != .error else { break }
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
            context.resultPresentation = context.pointerInside ? .expandedActionStrip : .sneakPeekSlim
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
            guard context.state != .error else { break }
            bumpGeneration()
            context.isDragMagnetActive = false
            context.state = .result
            context.resultPresentation = context.pointerInside ? .expandedActionStrip : .sneakPeekSlim
            context.resultSummary = summary
            if context.holdsKey {
                context.holdsKey = false
                effects.append(.releaseKeyboard)
            }
            effects.append(.triggerJadeRipple(intensity: 0.9))
            effects.append(.scheduleCompletionHold(generation: context.generation))

        case .taskStarted:
            context.activeTasks += 1

        case .taskCompleted(let summary):
            context.activeTasks = max(0, context.activeTasks - 1)
            if (context.state == .compact || context.state == .expanded) && !context.isDragMagnetActive {
                bumpGeneration()
                context.state = .result
                context.resultPresentation = .expandedActionStrip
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
            break
        }

        return effects
    }
}
