import AppKit
import SwiftUI
import XCTest
@testable import WeaveDesignSystem

@MainActor
final class JadeModalPresentationTests: XCTestCase {
    func testBorderlessPanelIsScopedToOwnerAndEscapeClearsBinding() async throws {
        let owner = makeOwner()
        let otherWindow = makeOwner()
        let presenter = JadeModalPresenter()
        defer {
            presenter.discard()
            owner.orderOut(nil)
            otherWindow.orderOut(nil)
        }
        var isPresented = true
        var dismissals = 0
        presenter.setOwner(owner)
        presenter.setRequest(request(clearItem: { isPresented = false }, onDismiss: { dismissals += 1 }))

        let panel = try await attachedPanel(to: owner)
        XCTAssertTrue(panel.sheetParent === owner)
        XCTAssertNil(otherWindow.attachedSheet)
        XCTAssertFalse(panel.styleMask.contains(.titled))
        XCTAssertFalse(panel.isOpaque)
        XCTAssertTrue(panel.canBecomeKey)
        XCTAssertFalse(panel.canBecomeMain)
        XCTAssertTrue(isPresented)

        panel.cancelOperation(nil)
        try await waitUntil { owner.attachedSheet == nil && dismissals == 1 }
        XCTAssertFalse(isPresented)
        XCTAssertEqual(dismissals, 1)
    }

    func testBusyDialogRejectsInteractiveCloseAndTeardownStillDismisses() async throws {
        let owner = makeOwner()
        let presenter = JadeModalPresenter()
        defer {
            presenter.discard()
            owner.orderOut(nil)
        }
        var interactiveDismissals = 0
        var dismissals = 0
        presenter.setOwner(owner)
        presenter.setRequest(request(
            isDismissDisabled: true,
            clearItem: { interactiveDismissals += 1 },
            onDismiss: { dismissals += 1 }
        ))

        let panel = try await attachedPanel(to: owner)
        panel.cancelOperation(nil)
        panel.performClose(nil)
        XCTAssertTrue(owner.attachedSheet === panel)
        XCTAssertEqual(interactiveDismissals, 0)

        presenter.discard()
        try await waitUntil { owner.attachedSheet == nil && dismissals == 1 }
        XCTAssertEqual(interactiveDismissals, 0)
        XCTAssertEqual(dismissals, 1)
    }

    func testLeavingWarmTabClearsItsDialogEvenWhileBusy() async throws {
        let owner = makeOwner()
        let presenter = JadeModalPresenter()
        let activity = JadeWarmTabSlotActivity(isActive: true)
        defer {
            presenter.discard()
            owner.orderOut(nil)
        }
        var isPresented = true
        presenter.setOwner(owner)
        presenter.setRequest(request(activity: activity, isDismissDisabled: true, clearItem: { isPresented = false }))

        _ = try await attachedPanel(to: owner)
        activity.setActive(false)
        try await waitUntil { owner.attachedSheet == nil }
        XCTAssertFalse(isPresented)
    }

    private func makeOwner() -> NSWindow {
        _ = NSApplication.shared
        let window = NSWindow(
            contentRect: CGRect(x: -2000, y: -2000, width: 520, height: 360),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        return window
    }

    private func request(
        activity: JadeWarmTabSlotActivity? = nil,
        isDismissDisabled: Bool = false,
        clearItem: @escaping @MainActor () -> Void,
        onDismiss: (@MainActor () -> Void)? = nil
    ) -> JadeModalRequest {
        JadeModalRequest(
            makeSurface: { _ in AnyView(Text("Modal fixture").frame(width: 320, height: 160)) },
            activity: activity,
            isDismissDisabled: isDismissDisabled,
            clearItem: clearItem,
            onDismiss: onDismiss
        )
    }

    private func attachedPanel(to owner: NSWindow) async throws -> JadeModalPanel {
        try await waitUntil { owner.attachedSheet is JadeModalPanel }
        return try XCTUnwrap(owner.attachedSheet as? JadeModalPanel)
    }

    private func waitUntil(_ predicate: @MainActor () -> Bool) async throws {
        for _ in 0..<50 {
            if predicate() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertTrue(predicate())
    }
}
