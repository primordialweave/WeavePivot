import AppKit
import SwiftUI
import XCTest
@testable import WeavePluginKit
@testable import WeaveDesignSystem
@testable import WeaveMediaUI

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

    @MainActor
    func testCompactBatchBarKeepsItsPrimaryActionAvailableOutsideTheMenu() throws {
        var copies = 0
        let sample = BatchActionBar(selectedCount: 2, selectedLabel: "2 selected", actions: [
            BatchActionItem(id: "copy", title: "Copy selection", systemIcon: .clipboardCopy) { copies += 1 },
            BatchActionItem(id: "pin", title: "Pin selected examples", systemIcon: .clipboardPin) { XCTFail("Unexpected action") }
        ], overflowTitle: "More", showsWhenEmpty: true)
        let host = NSHostingView(rootView: sample.frame(width: 220)
            .environment(\.accessibilityEnabled, true).environment(\.jadeForceOpaqueFallback, true))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 220, height: 60),
                              styleMask: .titled, backing: .buffered, defer: false)
        window.contentView = host
        window.orderBack(nil)
        defer { window.orderOut(nil) }
        host.layoutSubtreeIfNeeded()

        func element(_ id: String, in parent: AnyObject) -> AnyObject? {
            for child in (parent.accessibilityChildren?() ?? []).map({ $0 as AnyObject }) {
                if child.accessibilityIdentifier?() == id { return child }
                if let found = element(id, in: child) { return found }
            }
            return nil
        }

        let primary = try XCTUnwrap(element("batchAction.primary.copy", in: host))
        XCTAssertNotNil(element("batchAction.overflow", in: host))
        XCTAssertEqual(primary.accessibilityPerformPress?(), true)
        XCTAssertEqual(copies, 1)
    }
}
