import AppKit
import SwiftUI
import XCTest
@testable import JadeWorkspace

@MainActor
final class WorkspaceSidebarTests: XCTestCase {
    func testOneFixedSidebarNavigatesAllPagesAtMinimumAndDefaultWidth() async throws {
        let window = makeWindow()
        let host = try XCTUnwrap(window.contentView)
        defer { window.orderOut(nil) }

        let pages: [JadePage] = [.desk, .flow, .clipboard, .editor, .files, .toolbox, .settings]
        let expectedIDs = pages.map { "page-\($0.rawValue)" }
        for size in [NSSize(width: 1020, height: 620), NSSize(width: 1380, height: 840)] {
            window.setContentSize(size)
            host.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            for desiredID in expectedIDs {
                let groups = elements(in: host).filter { $0.accessibilityIdentifier?() == "workspace-sidebar" }
                XCTAssertEqual(groups.count, 1)
                let sidebar = try XCTUnwrap(groups.first)
                let buttons = elements(in: sidebar).filter { $0.accessibilityRole?() == .button }
                XCTAssertEqual(buttons.compactMap { $0.accessibilityIdentifier?() }, expectedIDs)
                let settingsFrame = try XCTUnwrap(buttons.last?.accessibilityFrame?())
                XCTAssertEqual(settingsFrame.minX - window.frame.minX, JadeWorkspaceView.windowInset + 7, accuracy: 1)
                XCTAssertEqual(settingsFrame.width, JadeWorkspaceView.sidebarWidth - 14, accuracy: 1)
                XCTAssertEqual(settingsFrame.minY - window.frame.minY, JadeWorkspaceView.windowInset + 4, accuracy: 1)
                let target = try XCTUnwrap(buttons.first { $0.accessibilityIdentifier?() == desiredID })
                XCTAssertEqual(target.accessibilityPerformPress?(), true)
                let deadline = ContinuousClock.now.advanced(by: .seconds(2))
                while selectedPages(in: host) != [desiredID], ContinuousClock.now < deadline {
                    try await Task.sleep(for: .milliseconds(16))
                }
                XCTAssertEqual(selectedPages(in: host), [desiredID])
            }
        }
    }

    func testToolbarGroupsThreeActionsAndSearchAfterOneFlexibleSpace() async throws {
        let window = makeWindow()
        defer { window.orderOut(nil) }
        window.displayIfNeeded()
        let deadline = ContinuousClock.now.advanced(by: .seconds(2))
        while window.toolbar?.items.isEmpty != false, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(16))
        }
        let items = try XCTUnwrap(window.toolbar?.items)
        let flexible = try XCTUnwrap(items.firstIndex { $0.itemIdentifier == .flexibleSpace })
        let fixed = try XCTUnwrap(items.firstIndex { $0.itemIdentifier == .space })
        XCTAssertEqual(fixed - flexible - 1, 3)
        XCTAssertEqual(items.count - fixed - 1, 1)
        XCTAssertEqual(items.filter { $0.itemIdentifier == .flexibleSpace }.count, 1)
    }

    func testSystemWindowButtonsFitInsideTheFullHeightSidebar() throws {
        let window = makeWindow()
        defer { window.orderOut(nil) }
        for size in [NSSize(width: 1020, height: 620), NSSize(width: 1380, height: 840)] {
            window.setContentSize(size)
            window.displayIfNeeded()
            let inset = JadeWorkspaceView.windowInset
            let rail = CGRect(x: inset, y: inset, width: JadeWorkspaceView.sidebarWidth, height: window.frame.height - 2 * inset)
            for kind: NSWindow.ButtonType in [.closeButton, .miniaturizeButton, .zoomButton] {
                let button = try XCTUnwrap(window.standardWindowButton(kind))
                let frame = button.convert(button.bounds, to: nil)
                XCTAssertFalse(frame.isEmpty)
                XCTAssertTrue(rail.contains(frame), "\(kind) \(frame) outside \(rail)")
            }
        }
    }

    private func makeWindow() -> NSWindow {
        _ = NSApplication.shared
        let host = NSHostingController(rootView: JadeWorkspaceView(page: .desk)
            .environment(\.accessibilityEnabled, true))
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1020, height: 620),
            styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false
        )
        window.contentViewController = host
        window.titleVisibility = .hidden
        window.toolbarStyle = .unified
        window.orderBack(nil)
        return window
    }

    private func selectedPages(in host: NSView) -> [String] {
        elements(in: host)
            .filter { $0.isAccessibilitySelected?() == true }
            .compactMap { $0.accessibilityIdentifier?() }
            .filter { $0.hasPrefix("page-") }
    }

    private func elements(in parent: AnyObject) -> [AnyObject] {
        let children = (parent.accessibilityChildren?() ?? []).map { $0 as AnyObject }
        return children + children.flatMap { elements(in: $0) }
    }
}
