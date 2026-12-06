import AppKit
import SwiftUI
import XCTest
@testable import WeaveDesignSystem

@MainActor
final class GalleryFoundationTests: XCTestCase {
    func testAllTwentyOneFamiliesAreReachableFromTheTwoGalleryTabs() {
        let groups = GalleryFoundationGroup.allCases
        XCTAssertEqual(groups.count, 21)
        XCTAssertEqual(Set(groups.map(\.rawValue)).count, groups.count)
        XCTAssertEqual(groups.filter(\.isNavigation).count, 9)
        XCTAssertEqual(groups.filter { !$0.isNavigation }.count, 12)
    }

    func testMixedSelectionTogglesOnlyVisibleAssets() {
        let visible: Set = ["a", "b"]
        let partial: Set = ["a", "hidden"]
        XCTAssertEqual(JadeSelectionScope.state(visible, selected: partial), .mixed)
        let all = JadeSelectionScope.toggled(visible, selected: partial)
        XCTAssertEqual(all, ["a", "b", "hidden"])
        XCTAssertEqual(JadeSelectionScope.state(visible, selected: all), .all)
        XCTAssertEqual(JadeSelectionScope.toggled(visible, selected: all), ["hidden"])
        XCTAssertEqual(JadeSelectionScope.state([], selected: all), .empty)
        XCTAssertEqual(JadeSelectionScope.toggled([], selected: all), all)
    }

    func testNumericCommitChecksBoundsAndStepRelativeToTheMinimum() {
        let quality = JadeIntegerScale(20...100, step: 5)
        XCTAssertEqual(quality.accepted(" 20 "), 20)
        XCTAssertEqual(quality.accepted("100"), 100)
        for draft in ["", "-5", "21", "65.5", "101", "２０％"] {
            XCTAssertNil(quality.accepted(draft), draft)
        }
        let offsetScale = JadeIntegerScale(3...12, step: 3)
        XCTAssertEqual(offsetScale.accepted("9"), 9)
        let offsetByOne = JadeIntegerScale(1...9, step: 2)
        XCTAssertEqual(offsetByOne.accepted("5"), 5)
        XCTAssertNil(offsetByOne.accepted("4"))
    }

    func testCollapsedBranchesKeepStablePathsAndDoNotExposeChildren() {
        let tree = JadeOutlineItem(id: "root", title: "Archive", children: [
            JadeOutlineItem(id: "a", title: "Folder", children: [JadeOutlineItem(id: "a1", title: "Notes")]),
            JadeOutlineItem(id: "b", title: "Notes")
        ])
        XCTAssertEqual(tree.visible(expanded: []).map(\.id), ["root"])
        XCTAssertEqual(tree.visible(expanded: ["root"]).map(\.id), ["root", "a", "b"])
        XCTAssertEqual(tree.visible(expanded: ["root", "a"]).map(\.id), ["root", "a", "a1", "b"])
        XCTAssertEqual(tree.path(to: "a1")?.map(\.id), ["root", "a", "a1"])
        XCTAssertNil(tree.path(to: "missing"))
    }

    func testThreeSceneControlsRenderAtCompactAndWideWidths() throws {
        let text: (String) -> String = { $0.components(separatedBy: ".").last ?? $0 }
        for kind in [GalleryFoundationSceneView.Kind.validatedInput, .searchablePicker, .numericInput] {
            for width: CGFloat in [310, 640] {
                let host = NSHostingView(rootView: GalleryFoundationSceneView(kind: kind, text: text)
                    .padding(12).frame(width: width).environment(\.jadeForceOpaqueFallback, true))
                XCTAssertEqual(host.fittingSize.width, width, accuracy: 1)
                XCTAssertGreaterThan(host.fittingSize.height, 30)
                XCTAssertLessThan(host.fittingSize.height, 540)
            }
        }
    }

    func testSearchEditorHandlesListCommandsAndLeavesMarkedTextToTheInputMethod() throws {
        var offsets: [Int] = []
        var submits = 0
        var cancels = 0
        let editor = JadeChoiceQueryEditor(query: .constant(""), focused: .constant(false), label: "Search",
                                           move: { offsets.append($0) }, submit: { submits += 1 }, cancel: { cancels += 1 })
        let controller = NSHostingController(rootView: editor.frame(width: 220, height: 35))
        let window = NSWindow(contentViewController: controller)
        defer { window.orderOut(nil) }
        controller.view.layoutSubtreeIfNeeded()
        let field = try XCTUnwrap(sequence(first: [controller.view], next: { views in
            let next = views.flatMap(\.subviews)
            return next.isEmpty ? nil : next
        }).joined().compactMap { $0 as? NSTextField }.first)
        let delegate = try XCTUnwrap(field.delegate)
        let textView = NSTextView()
        let down = #selector(NSResponder.moveDown(_:))
        let up = #selector(NSResponder.moveUp(_:))
        let enter = #selector(NSResponder.insertNewline(_:))
        let escape = #selector(NSResponder.cancelOperation(_:))
        textView.setMarkedText("shān", selectedRange: NSRange(location: 4, length: 0),
                               replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertTrue(textView.hasMarkedText())
        for command in [up, down, enter, escape] {
            XCTAssertEqual(delegate.control?(field, textView: textView, doCommandBy: command), false)
        }
        XCTAssertTrue(offsets.isEmpty)
        XCTAssertEqual(submits + cancels, 0)

        textView.unmarkText()
        for command in [down, up, enter, escape] {
            XCTAssertEqual(delegate.control?(field, textView: textView, doCommandBy: command), true)
        }
        XCTAssertEqual(offsets, [1, -1])
        XCTAssertEqual(submits, 1)
        XCTAssertEqual(cancels, 1)
    }
}
