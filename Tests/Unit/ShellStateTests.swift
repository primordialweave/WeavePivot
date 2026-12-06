import XCTest
@testable import WeavePluginKit
@testable import WeaveKernelCore

// ShellState.swift is compiled into this unhosted unit target as well as the app.
final class ShellStateTests: XCTestCase {
    func testClosingHubKeepsMenuShellRunningAndAllowsReopening() {
        var state = ShellState()
        XCTAssertEqual(state.apply(.openHub), [.showHub])
        XCTAssertEqual(state.apply(.closeHub), [.closeHub])
        XCTAssertTrue(state.isRunning)
        XCTAssertEqual(state.apply(.openHub), [.showHub])
        XCTAssertTrue(state.hubOpen)
    }

    func testRepeatedInvocationShowsExistingWindowWithoutChangingModelState() {
        var state = ShellState()
        _ = state.apply(.openHub)
        _ = state.apply(.openSettings)
        let opened = state
        XCTAssertEqual(state.apply(.openHub), [.showHub])
        XCTAssertEqual(state, opened)
        XCTAssertEqual(state.apply(.openSettings), [.showSettings])
        XCTAssertEqual(state, opened)
    }

    func testClosingSettingsDoesNotCloseHubOrTerminate() {
        var state = ShellState()
        _ = state.apply(.openHub)
        _ = state.apply(.openSettings)
        XCTAssertEqual(state.apply(.closeSettings), [.closeSettings])
        XCTAssertTrue(state.hubOpen)
        XCTAssertTrue(state.isRunning)
        XCTAssertEqual(state.apply(.closeHub), [.closeHub])
    }

    func testHubOSCloseNotificationDoesNotSendRecursiveClose() {
        var state = ShellState()
        _ = state.apply(.openHub)
        _ = state.apply(.openSettings)
        XCTAssertEqual(state.apply(.hubDidClose), [])
        XCTAssertEqual(state.apply(.hubDidClose), [])
        XCTAssertEqual(state.apply(.closeHub), [])
        XCTAssertTrue(state.settingsOpen)
        XCTAssertEqual(state.apply(.openHub), [.showHub])
    }

    func testSettingsOSCloseNotificationDoesNotSendRecursiveClose() {
        var state = ShellState()
        _ = state.apply(.openHub)
        _ = state.apply(.openSettings)
        XCTAssertEqual(state.apply(.settingsDidClose), [])
        XCTAssertEqual(state.apply(.settingsDidClose), [])
        XCTAssertEqual(state.apply(.closeSettings), [])
        XCTAssertTrue(state.hubOpen)
        XCTAssertEqual(state.apply(.openSettings), [.showSettings])
    }

    func testNotificationAfterUserCloseIsHarmless() {
        var state = ShellState()
        _ = state.apply(.openHub)
        _ = state.apply(.openSettings)
        XCTAssertEqual(state.apply(.closeHub), [.closeHub])
        XCTAssertEqual(state.apply(.closeSettings), [.closeSettings])
        let closed = state
        XCTAssertEqual(state.apply(.hubDidClose), [])
        XCTAssertEqual(state.apply(.settingsDidClose), [])
        XCTAssertEqual(state, closed)
        XCTAssertTrue(state.isRunning)
    }

    func testLanguageChangeRelabelsWithoutChangingWindowLifecycle() {
        var state = ShellState()
        _ = state.apply(.openHub)
        _ = state.apply(.openSettings)
        XCTAssertEqual(state.apply(.chooseLanguage(.en)), [.relabel])
        XCTAssertEqual(state.language, .en)
        XCTAssertTrue(state.hubOpen)
        XCTAssertTrue(state.settingsOpen)
        XCTAssertTrue(state.isRunning)
        XCTAssertEqual(state.apply(.chooseLanguage(.zhHans)), [.relabel])
        XCTAssertEqual(state.language, .zhHans)
        XCTAssertEqual(state.apply(.closeHub), [.closeHub])
        XCTAssertEqual(state.apply(.closeSettings), [.closeSettings])
    }

    func testChoosingSameLanguageDoesNotRepeatRelabelEffect() {
        var state = ShellState()
        XCTAssertEqual(state.apply(.chooseLanguage(.system)), [])
        XCTAssertEqual(state.apply(.chooseLanguage(.en)), [.relabel])
        let english = state
        XCTAssertEqual(state.apply(.chooseLanguage(.en)), [])
        XCTAssertEqual(state, english)
        XCTAssertEqual(state.apply(.chooseLanguage(.system)), [.relabel])
    }

    func testQuitWithoutWindowsTerminatesOnlyOnce() {
        var state = ShellState()
        XCTAssertEqual(state.apply(.quit), [.terminate])
        XCTAssertEqual(state.apply(.quit), [])
        XCTAssertFalse(state.isRunning)
    }

    func testQuitClosesOpenWindowsBeforeTerminating() {
        var state = ShellState()
        _ = state.apply(.openHub)
        _ = state.apply(.openSettings)
        XCTAssertEqual(state.apply(.quit), [.closeHub, .closeSettings, .terminate])
        XCTAssertFalse(state.hubOpen)
        XCTAssertFalse(state.settingsOpen)
        XCTAssertEqual(state.apply(.hubDidClose), [])
        XCTAssertEqual(state.apply(.settingsDidClose), [])
        XCTAssertEqual(state.apply(.quit), [])
    }

    func testQuitOnlyClosesTheWindowsThatWereOpen() {
        var hub = ShellState()
        _ = hub.apply(.openHub)
        XCTAssertEqual(hub.apply(.quit), [.closeHub, .terminate])
        var settings = ShellState()
        _ = settings.apply(.openSettings)
        XCTAssertEqual(settings.apply(.quit), [.closeSettings, .terminate])
    }

    func testQuitRejectsLateOpenCloseAndLanguageActions() {
        var state = ShellState()
        _ = state.apply(.openHub)
        _ = state.apply(.chooseLanguage(.en))
        _ = state.apply(.quit)
        let stopped = state
        let lateActions: [ShellAction] = [
            .openHub, .openSettings, .closeHub, .closeSettings,
            .hubDidClose, .settingsDidClose, .chooseLanguage(.zhHans), .quit
        ]
        for action in lateActions {
            XCTAssertEqual(state.apply(action), [])
            XCTAssertEqual(state, stopped)
        }
    }

    /// Swift 6 contract, enforced by the compiler rather than by the assertions: the pure
    /// shell state crosses isolation domains (`Sendable`) and runs off the main actor.
    /// Dropping `Sendable` from `ShellState`, or isolating `apply` to the main actor,
    /// stops this test from compiling.
    func testStateMachineIsSendableAndRunsOffTheMainActor() async {
        var seed = ShellState()
        _ = seed.apply(.openHub)
        let opened = seed
        let action = ShellAction.quit
        let (effects, stopped) = await Task.detached { () -> ([ShellEffect], ShellState) in
            var state = opened
            return (state.apply(action), state)
        }.value
        XCTAssertEqual(effects, [.closeHub, .terminate])
        XCTAssertFalse(stopped.isRunning)
    }
}
