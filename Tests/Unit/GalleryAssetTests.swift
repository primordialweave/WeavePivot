import AppKit
import SwiftUI
import XCTest
@testable import WeavePluginKit
@testable import WeaveKernelCore
@testable import WeaveDesignSystem

@MainActor
final class GalleryAssetTests: XCTestCase {
    func testTagsNormalizeBeforeCheckingDuplicatesAndBackspaceIsTwoStep() {
        var model = JadeAssetTagDraft()
        var tags = ["Jade"]
        model.changeInput("  JADE ")
        model.commit(model.canonicalInput, tags: &tags)
        XCTAssertEqual(tags, ["Jade"])
        XCTAssertEqual(model.selectedTag, "Jade")
        model.changeInput("  青玉 ")
        model.commit(model.canonicalInput, tags: &tags)
        XCTAssertEqual(tags, ["Jade", "青玉"])
        XCTAssertTrue(model.backspace(tags: &tags))
        XCTAssertEqual(tags, ["Jade", "青玉"])
        XCTAssertEqual(model.selectedTag, "青玉")
        XCTAssertTrue(model.backspace(tags: &tags))
        XCTAssertEqual(tags, ["Jade"])
        model.changeInput("bl")
        XCTAssertFalse(model.backspace(tags: &tags))
        XCTAssertTrue(model.moveSuggestion(by: 1, choices: ["Blue", "Black"]))
        XCTAssertEqual(model.highlightedSuggestion, "Blue")
        XCTAssertTrue(model.moveSuggestion(by: 1, choices: ["Blue", "Black"]))
        XCTAssertEqual(model.highlightedSuggestion, "Black")
    }

    func testNativeTagEditorLeavesMarkedTextToTheInputMethod() async throws {
        _ = NSApplication.shared
        var tags = ["Jade"]
        let tagEditor = JadeAssetTagEditor(tags: Binding(get: { tags }, set: { tags = $0 }), suggestions: ["青玉"], text: { $0 })
        let host = NSHostingController(rootView: tagEditor.padding(10))
        host.sizingOptions = []
        let window = NSWindow(contentViewController: host)
        window.isReleasedWhenClosed = false
        window.setContentSize(NSSize(width: 350, height: 110))
        window.orderBack(nil)
        defer { window.orderOut(nil) }
        host.view.layoutSubtreeIfNeeded()
        let levels = sequence(first: [host.view as NSView], next: { views in
            let children = views.flatMap(\.subviews)
            return children.isEmpty ? nil : children
        })
        let field = try XCTUnwrap(levels.joined().compactMap { $0 as? NSTextField }.first { $0.isEditable })
        XCTAssertTrue(window.makeFirstResponder(field))
        let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
        let enter = #selector(NSResponder.insertNewline(_:))
        editor.setMarkedText("青", selectedRange: NSRange(location: 1, length: 0),
                             replacementRange: NSRange(location: 0, length: 0))
        XCTAssertTrue(editor.hasMarkedText())
        XCTAssertEqual(field.delegate?.control?(field, textView: editor, doCommandBy: enter), false)
        XCTAssertEqual(tags, ["Jade"])
        editor.insertText("青玉", replacementRange: NSRange(location: 0, length: editor.string.utf16.count))
        try await Task.sleep(for: .milliseconds(40))
        XCTAssertEqual(field.delegate?.control?(field, textView: editor, doCommandBy: enter), true)
        XCTAssertEqual(tags, ["Jade", "青玉"])
    }

    func testDropRejectsMixedAndEmptyPayloadsWithoutReadingProviders() {
        XCTAssertEqual(JadeAssetDropState.inspecting(offered: 0, supported: 0), .rejected)
        XCTAssertEqual(JadeAssetDropState.inspecting(offered: 2, supported: 1), .rejected)
        XCTAssertEqual(JadeAssetDropState.inspecting(offered: 2, supported: 2), .accepting(2))
    }

    func testMaskHidesEveryKindAndStateFromAccessibility() {
        let fixtureTitle = "Fixture name"
        let fixtureDetail = "Fixture detail"
        for kind in AssetKind.allCases {
            for state in JadeAssetPreviewState.allCases {
                let sample = JadeAssetPreviewItem(id: "sample", kind: kind, title: fixtureTitle, detail: fixtureDetail,
                                                  image: nil, state: state)
                let masked = sample.accessibilityName(masked: true, text: { $0 })
                XCTAssertEqual(masked, "gallery.asset.preview.masked")
                XCTAssertTrue(sample.accessibilityName(masked: false, text: { $0 }).contains(fixtureTitle))
            }
        }
    }

    func testFilmstripNavigationUsesStableIDsAtBothBoundaries() {
        let ids = ["first", "middle", "last"]
        XCTAssertNil(JadeAssetThumbnailStrip.adjacent(to: "first", offset: -1, ids: ids))
        XCTAssertEqual(JadeAssetThumbnailStrip.adjacent(to: "first", offset: 1, ids: ids), "middle")
        XCTAssertEqual(JadeAssetThumbnailStrip.adjacent(to: "last", offset: -1, ids: ids), "middle")
        XCTAssertNil(JadeAssetThumbnailStrip.adjacent(to: "last", offset: 1, ids: ids))
        XCTAssertNil(JadeAssetThumbnailStrip.adjacent(to: "first", offset: 1, ids: []))
    }
}
