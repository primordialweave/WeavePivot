import Foundation
import XCTest
@testable import NotchDomain

final class IslandStateMachineTests: XCTestCase {
    func testHoverRequiresCurrentDebounceAndLeavesReversibly() {
        var island = IslandStateMachine()
        island.send(.pointerEntered)
        XCTAssertEqual(island.presentation, .dormant)
        island.send(.hoverElapsed(generation: island.generation))
        XCTAssertEqual(island.presentation, .awake)
        XCTAssertFalse(island.hasKeyboardFocus)
        island.send(.pointerExited)
        XCTAssertEqual(island.presentation, .dormant)
    }

    func testStaleHoverAfterLeaveAndReenterCannotWake() {
        var island = IslandStateMachine()
        island.send(.pointerEntered)
        let stale = island.generation
        island.send(.pointerExited)
        island.send(.pointerEntered)
        let current = island.generation
        island.send(.hoverElapsed(generation: stale))
        XCTAssertEqual(island.presentation, .dormant)
        XCTAssertEqual(island.generation, current)
        island.send(.hoverElapsed(generation: current))
        XCTAssertEqual(island.presentation, .awake)
    }

    func testExplicitInvokeSupersedesPendingHover() {
        var island = IslandStateMachine()
        island.send(.pointerEntered)
        let hoverGeneration = island.generation
        island.send(.invoke)
        island.send(.hoverElapsed(generation: hoverGeneration))
        XCTAssertEqual(island.presentation, .compact)
        island.send(.expand)
        XCTAssertEqual(island.presentation, .expanded)
        island.send(.pointerExited)
        XCTAssertEqual(island.presentation, .expanded)
    }

    func testEscapeClosesChildBeforeIslandAndPreservesTask() {
        var island = IslandStateMachine()
        let task = UUID()
        island.send(.invoke)
        island.send(.expand)
        island.send(.taskStarted(task))
        island.send(.keyboardFocus(true))
        island.send(.childPresented(true))
        island.send(.escape)
        XCTAssertFalse(island.childIsPresented)
        XCTAssertEqual(island.presentation, .expanded)
        XCTAssertEqual(island.tasks[task], .running)
        island.send(.escape)
        XCTAssertEqual(island.presentation, .dormant)
        XCTAssertFalse(island.hasKeyboardFocus)
        XCTAssertEqual(island.activeTaskCount, 1)
        XCTAssertEqual(island.tasks[task], .running)
    }

    func testHiddenTaskCompletionDoesNotExpandOrTakeFocus() {
        var island = IslandStateMachine()
        let task = UUID()
        island.send(.taskStarted(task))
        XCTAssertEqual(island.presentation, .dormant)
        island.send(.taskCompleted(task))
        XCTAssertEqual(island.presentation, .dormant)
        XCTAssertFalse(island.hasKeyboardFocus)
        XCTAssertEqual(island.tasks[task], .succeeded)
        XCTAssertEqual(island.activeTaskCount, 0)
    }

    func testAwakeTaskCompletionStaysPassive() {
        var island = IslandStateMachine()
        island.send(.pointerEntered)
        island.send(.hoverElapsed(generation: island.generation))
        let task = UUID()
        island.send(.taskStarted(task))
        island.send(.taskCompleted(task))
        XCTAssertEqual(island.presentation, .awake)
        XCTAssertFalse(island.hasKeyboardFocus)
    }

    func testVisibleTaskCompletionRetractsAfterCurrentTimeout() {
        var island = resultIsland()
        let generation = island.generation
        island.send(.completionElapsed(generation: generation))
        XCTAssertEqual(island.presentation, .dormant)
        XCTAssertEqual(island.activeTaskCount, 0)
    }

    func testStaleCompletionCannotDismissNewExplicitInteraction() {
        var island = resultIsland()
        let stale = island.generation
        island.send(.invoke)
        island.send(.expand)
        let current = island.generation
        island.send(.completionElapsed(generation: stale))
        XCTAssertEqual(island.presentation, .expanded)
        XCTAssertEqual(island.generation, current)
    }

    func testPointerSuppressesResultTimeoutUntilLeave() {
        var island = resultIsland()
        island.send(.pointerEntered)
        island.send(.completionElapsed(generation: island.generation))
        XCTAssertEqual(island.presentation, .result)
        island.send(.pointerExited)
        island.send(.completionElapsed(generation: island.generation))
        XCTAssertEqual(island.presentation, .dormant)
    }

    func testKeyboardFocusSuppressesResultTimeoutUntilBlur() {
        var island = resultIsland()
        island.send(.keyboardFocus(true))
        island.send(.completionElapsed(generation: island.generation))
        XCTAssertEqual(island.presentation, .result)
        island.send(.keyboardFocus(false))
        island.send(.completionElapsed(generation: island.generation))
        XCTAssertEqual(island.presentation, .dormant)
    }

    func testChildSuppressesResultTimeoutAndOutsideClick() {
        var island = resultIsland()
        island.send(.childPresented(true))
        island.send(.completionElapsed(generation: island.generation))
        island.send(.outsideClick)
        XCTAssertEqual(island.presentation, .result)
        XCTAssertTrue(island.childIsPresented)
        island.send(.escape)
        XCTAssertEqual(island.presentation, .result)
        island.send(.completionElapsed(generation: island.generation))
        XCTAssertEqual(island.presentation, .dormant)
    }

    func testValidDragExpandsAndBlocksDismissalUntilEnded() {
        var island = IslandStateMachine()
        island.send(.dragEntered(valid: true))
        XCTAssertEqual(island.presentation, .expanded)
        XCTAssertTrue(island.dragActive)
        island.send(.outsideClick)
        island.send(.escape)
        island.send(.invoke)
        island.send(.completionElapsed(generation: island.generation))
        XCTAssertEqual(island.presentation, .expanded)
        XCTAssertTrue(island.dragActive)
        island.send(.dragEnded)
        island.send(.escape)
        XCTAssertEqual(island.presentation, .dormant)
    }

    func testInvalidDragIsRefusedWithoutGenerationOrPresentationChange() {
        var island = IslandStateMachine()
        let initial = island
        island.send(.dragEntered(valid: false))
        XCTAssertEqual(island, initial)
        XCTAssertFalse(island.dragActive)
    }

    func testDragExitRetainsExpandedTargetAndTaskCompletionCannotDisruptDrag() {
        var island = IslandStateMachine()
        let task = UUID()
        island.send(.taskStarted(task))
        island.send(.dragEntered(valid: true))
        island.send(.taskCompleted(task))
        XCTAssertEqual(island.presentation, .expanded)
        XCTAssertTrue(island.dragActive)
        XCTAssertEqual(island.tasks[task], .succeeded)
        island.send(.dragExited)
        XCTAssertEqual(island.presentation, .expanded)
        XCTAssertFalse(island.dragActive)
    }

    func testFailuresPersistWithoutOpeningHiddenIsland() {
        var island = IslandStateMachine()
        let hidden = UUID()
        island.send(.taskStarted(hidden))
        island.send(.taskFailed(hidden))
        XCTAssertEqual(island.presentation, .dormant)
        XCTAssertEqual(island.tasks[hidden], .failed)
        island.send(.invoke)
        let visible = UUID()
        island.send(.taskStarted(visible))
        island.send(.taskFailed(visible))
        XCTAssertEqual(island.presentation, .error)
        island.send(.completionElapsed(generation: island.generation))
        XCTAssertEqual(island.presentation, .error)
        island.send(.escape)
        XCTAssertEqual(island.presentation, .dormant)
        XCTAssertEqual(island.tasks[visible], .failed)
    }

    func testTerminalTasksCannotBeResurrectedByLateCallbacks() {
        var island = IslandStateMachine()
        let task = UUID()
        island.send(.taskStarted(task))
        island.send(.taskCancelled(task))
        let terminal = island
        island.send(.taskStarted(task))
        island.send(.taskCompleted(task))
        island.send(.taskFailed(task))
        XCTAssertEqual(island, terminal)
        XCTAssertEqual(island.tasks[task], .cancelled)
    }

    func testUnknownTaskCompletionIsIgnored() {
        var island = IslandStateMachine()
        island.send(.invoke)
        let initial = island
        island.send(.taskCompleted(UUID()))
        island.send(.taskFailed(UUID()))
        island.send(.taskCancelled(UUID()))
        XCTAssertEqual(island, initial)
    }

    func testScreenChangeKeepsLogicalStateAndInvalidatesPendingTimeout() {
        var island = resultIsland()
        let stale = island.generation
        island.send(.screenChanged(7))
        XCTAssertEqual(island.displayID, 7)
        XCTAssertEqual(island.presentation, .result)
        island.send(.completionElapsed(generation: stale))
        XCTAssertEqual(island.presentation, .result)
        island.send(.completionElapsed(generation: island.generation))
        XCTAssertEqual(island.presentation, .dormant)
    }

    func testMultipleTasksRemainIndependentFromPresentationDismissal() {
        var island = IslandStateMachine()
        let first = UUID()
        let second = UUID()
        island.send(.invoke)
        island.send(.taskStarted(first))
        island.send(.taskStarted(second))
        island.send(.outsideClick)
        XCTAssertEqual(island.activeTaskCount, 2)
        island.send(.taskCompleted(first))
        XCTAssertEqual(island.activeTaskCount, 1)
        island.send(.taskCancelled(second))
        XCTAssertEqual(island.activeTaskCount, 0)
        XCTAssertEqual(island.tasks[first], .succeeded)
        XCTAssertEqual(island.tasks[second], .cancelled)
        XCTAssertEqual(island.presentation, .dormant)
    }

    private func resultIsland() -> IslandStateMachine {
        var island = IslandStateMachine()
        let task = UUID()
        island.send(.invoke)
        island.send(.taskStarted(task))
        island.send(.taskCompleted(task))
        XCTAssertEqual(island.presentation, .result)
        return island
    }
}
