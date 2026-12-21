import AppKit
import SwiftUI
import XCTest
@testable import WeaveServices
@testable import WeaveDesignSystem
@testable import WeaveMediaUI

@MainActor
final class GalleryPresentationTests: XCTestCase {
    func testReceiptIgnoresDuplicateEventsAndOldTimers() {
        var receipt = JadeReceiptState()
        receipt.present(1, at: .inline)
        XCTAssertEqual(receipt.visible?.location, .inline)
        receipt.present(1, at: .toast)
        XCTAssertEqual(receipt.visible?.location, .inline)
        receipt.present(2, at: .toast)
        receipt.expire(1)
        XCTAssertEqual(receipt.visible?.location, .toast)
        receipt.expire(2)
        receipt.present(1, at: .inline)
        receipt.present(2, at: .inline)
        XCTAssertNil(receipt.visible)
    }

    func testRetryRequiresAnExecutableCapability() throws {
        let failure = TaskProgressDisplayModel(id: UUID(), title: "Export", state: .failed)
        var requests = 0
        let action: @MainActor () -> Void = { requests += 1 }
        for allowed in [false, true] {
            let window = host(TaskProgressRow(model: failure, statusText: "Failed", cancelTitle: "Cancel",
                                              retryTitle: "Retry", cancelAction: nil, retryAction: allowed ? action : nil))
            defer { window.orderOut(nil) }
            let button = actions(in: try XCTUnwrap(window.contentView)).first { label($0) == "Retry" }
            XCTAssertEqual(button != nil, allowed)
            _ = button?.accessibilityPerformPress?()
        }
        XCTAssertEqual(requests, 1)
    }

    func testTaskProgressRowShowsDismissOnlyForTerminalStatesWhenProvided() throws {
        var dismissed = 0
        let dismiss: @MainActor () -> Void = { dismissed += 1 }

        let running = TaskProgressDisplayModel(id: UUID(), title: "Export", state: .running, progress: 0.4)
        let runningWindow = host(TaskProgressRow(
            model: running, statusText: "Running", cancelTitle: "Cancel", retryTitle: "Retry",
            cancelAction: nil, retryAction: nil, dismissTitle: "Dismiss", dismissAction: dismiss
        ))
        defer { runningWindow.orderOut(nil) }
        XCTAssertNil(actions(in: try XCTUnwrap(runningWindow.contentView)).first { label($0) == "Dismiss" })

        let succeeded = TaskProgressDisplayModel(id: UUID(), title: "Export", state: .succeeded, progress: 1.0)
        let succeededWindow = host(TaskProgressRow(
            model: succeeded, statusText: "Completed", cancelTitle: "Cancel", retryTitle: "Retry",
            cancelAction: nil, retryAction: nil, dismissTitle: "Dismiss", dismissAction: dismiss
        ))
        defer { succeededWindow.orderOut(nil) }
        let dismissButton = try XCTUnwrap(actions(in: try XCTUnwrap(succeededWindow.contentView)).first { label($0) == "Dismiss" })
        _ = dismissButton.accessibilityPerformPress?()
        XCTAssertEqual(dismissed, 1)
    }

    func testConfirmationKeepsCancelAndCommitIndependent() throws {
        var commits = 0
        var cancellations = 0
        let view = ConfirmSheet(model: .init(title: "Clear", scopeSummary: "Three examples", externalFilesNotice: "External files remain",
                                             confirmTitle: "Clear samples", cancelTitle: "Cancel"),
                                safeCancelFocus: true, onCancel: { cancellations += 1 }, onConfirm: { commits += 1 })
        let window = host(view)
        defer { window.orderOut(nil) }
        let buttons = actions(in: try XCTUnwrap(window.contentView))
        _ = try XCTUnwrap(buttons.first { label($0) == "Cancel" }).accessibilityPerformPress?()
        XCTAssertEqual(cancellations, 1)
        XCTAssertEqual(commits, 0)
    }

    private func host(_ content: some View) -> NSWindow {
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 450, height: 280),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.contentViewController = NSHostingController(rootView: content.environment(\.accessibilityEnabled, true))
        window.orderBack(nil)
        window.contentView?.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        return window
    }

    private func label(_ node: AnyObject) -> String { node.accessibilityLabel?() ?? node.accessibilityTitle?() ?? "" }

    private func actions(in parent: AnyObject) -> [AnyObject] {
        let children = (parent.accessibilityChildren?() ?? []).map { $0 as AnyObject }
        return children.filter { $0.accessibilityRole?() == .button } + children.flatMap { actions(in: $0) }
    }
}
