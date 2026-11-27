import XCTest

final class GalleryDesktopFieldTests: XCTestCase {
    func testShortcutRecordingRejectsConflictsAndRetainsTheAcceptedBinding() {
        let initial = KeyCombination(keyCode: KeyCode.ansiD, modifiers: [.option, .command])
        let choice = KeyCombination(keyCode: KeyCode.ansiT, modifiers: [.control, .shift])
        var draft = JadeShortcutDraft(initial)
        draft.record(KeyCombination(keyCode: KeyCode.ansiT, modifiers: [])) { _ in nil }
        XCTAssertEqual(draft.conflict, .invalidNoPrimaryModifier)
        draft.record(KeyCombination(keyCode: KeyCode.ansi5, modifiers: [.shift, .command])) { _ in nil }
        XCTAssertEqual(draft.conflict, .knownSystemReserved(.macOSScreenshotPanel))
        draft.record(choice) { _ in .duplicateWithinApp(conflictingAction: .openHub) }
        XCTAssertEqual(draft.combination, initial)
        XCTAssertEqual(draft.rejected, choice)
        draft.record(choice) { _ in nil }
        XCTAssertEqual(draft.combination, choice)
        XCTAssertNil(draft.conflict)
        XCTAssertNil(draft.rejected)
    }
}
