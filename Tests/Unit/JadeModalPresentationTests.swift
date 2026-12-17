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

    func testCachedJadePopoverSuspendsWarmTabActivityOnSwitchDismissAndEviction() async throws {
        let owner = makeOwner()
        owner.setFrame(CGRect(x: 120, y: 120, width: 520, height: 360), display: false)
        let anchorA = NSView(frame: CGRect(x: 40, y: 240, width: 80, height: 28))
        let anchorB = NSView(frame: CGRect(x: 180, y: 240, width: 80, height: 28))
        owner.contentView?.addSubview(anchorA)
        owner.contentView?.addSubview(anchorB)
        owner.orderFront(nil)

        let tokenA = UUID()
        let tokenB = UUID()
        let presenter = JadePopoverPresenter.shared
        defer {
            presenter.dismiss(animated: false)
            presenter.releaseCache(token: tokenA)
            presenter.releaseCache(token: tokenB)
            owner.orderOut(nil)
        }

        var transitionsA: [Bool] = []
        var transitionsB: [Bool] = []

        presenter.presentOrUpdate(
            token: tokenA,
            from: anchorA,
            preferredEdge: .bottom,
            accentMaterial: .celadonJade,
            content: Text("Popover A")
                .frame(width: 180, height: 90)
                .onJadeWarmTabActiveChange(initial: true) { active in
                    transitionsA.append(active)
                },
            onDismiss: {}
        )
        XCTAssertEqual(presenter.cachedActivityIsActive(for: tokenA), true)
        try await waitUntil { transitionsA.last == true }

        // Switching to Popover B must immediately deactivate cached Popover A so offscreen animations/tasks stop.
        presenter.presentOrUpdate(
            token: tokenB,
            from: anchorB,
            preferredEdge: .bottom,
            accentMaterial: .celadonJade,
            content: Text("Popover B")
                .frame(width: 180, height: 90)
                .onJadeWarmTabActiveChange(initial: true) { active in
                    transitionsB.append(active)
                },
            onDismiss: {}
        )
        XCTAssertEqual(presenter.cachedActivityIsActive(for: tokenA), false)
        XCTAssertEqual(presenter.cachedActivityIsActive(for: tokenB), true)
        try await waitUntil { transitionsA.last == false && transitionsB.last == true }

        // Dismissing the floating popover must deactivate all cached hosts.
        presenter.dismiss(animated: false)
        XCTAssertEqual(presenter.cachedActivityIsActive(for: tokenA), false)
        XCTAssertEqual(presenter.cachedActivityIsActive(for: tokenB), false)
        try await waitUntil { transitionsB.last == false }

        // Re-opening Popover A reuses the warm cache and resumes its activity.
        presenter.presentOrUpdate(
            token: tokenA,
            from: anchorA,
            preferredEdge: .bottom,
            accentMaterial: .celadonJade,
            content: Text("Popover A")
                .frame(width: 180, height: 90)
                .onJadeWarmTabActiveChange(initial: true) { active in
                    transitionsA.append(active)
                },
            onDismiss: {}
        )
        XCTAssertEqual(presenter.cachedActivityIsActive(for: tokenA), true)
        XCTAssertEqual(presenter.cachedActivityIsActive(for: tokenB), false)
        try await waitUntil { transitionsA.last == true }

        presenter.releaseCache(token: tokenA)
        XCTAssertNil(presenter.cachedActivityIsActive(for: tokenA))
        XCTAssertEqual(transitionsA.last, false)
    }

    func testOnJadeWarmTabActiveChangeAlwaysInvokesLatestClosureAfterRerender() {
        struct DynamicActivityProbeView: View {
            let label: String
            let onTransition: @MainActor (String, Bool) -> Void

            var body: some View {
                Text(label)
                    .onJadeWarmTabActiveChange { active in
                        onTransition(label, active)
                    }
            }
        }

        let activity = JadeWarmTabSlotActivity(isActive: true)
        var recorded: [(String, Bool)] = []
        let hosting = NSHostingView(
            rootView: DynamicActivityProbeView(label: "initial") { label, active in
                recorded.append((label, active))
            }
            .environment(\.jadeWarmTabActivity, activity)
        )
        let window = makeOwner()
        window.contentView = hosting
        hosting.frame = CGRect(x: 0, y: 0, width: 120, height: 40)
        hosting.layoutSubtreeIfNeeded()

        // Re-render with updated state while warm slot is hidden, then reactivate.
        activity.setActive(false)
        hosting.rootView = DynamicActivityProbeView(label: "updated") { label, active in
            recorded.append((label, active))
        }
        .environment(\.jadeWarmTabActivity, activity)
        hosting.layoutSubtreeIfNeeded()

        activity.setActive(true)
        XCTAssertEqual(recorded.last?.0, "updated", "Warm tab reactivation must invoke the latest closure, not the stale initial mount closure")
        XCTAssertEqual(recorded.last?.1, true)
        window.orderOut(nil)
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
