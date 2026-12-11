import AppKit
import SwiftUI
import XCTest
@testable import WeaveKernelCore
@testable import WeavePluginKit

extension IslandStageTests {
    @MainActor
    func testOpenCollarKeepsCompanionAndMistOnOppositeSidesOfCameraAfterPointerExit() async throws {
        let board = NSPasteboard.withUniqueName()
        let host = IslandStageHost(localize: { $0 }, onOpenHub: {}, onOpenSettings: {}, dragPasteboard: board)
        defer { host.shutDown(); board.releaseGlobally() }
        host.reduceMotion = true
        host.reduceTransparency = true
        host.mistEnabled = true
        let view = NSHostingView(rootView: IslandStageView(host: host).environment(\.accessibilityEnabled, true))
        let window = NSWindow(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        defer { window.orderOut(nil) }

        func element(_ id: String, in object: AnyObject) -> AnyObject? {
            if object.accessibilityIdentifier?() == id { return object }
            for child in object.accessibilityChildren?() ?? [] {
                if let found = element(id, in: child as AnyObject) { return found }
            }
            return nil
        }

        for mode in IslandCompanionMode.allCases {
            host.islandPreferences.companionMode = mode
            for state: IslandDisplayState in [.compact, .expanded] {
                let geometry = try XCTUnwrap(IslandLayoutEngine.layout(state: state, on: notchedScreen()))
                host.context = IslandContext(state: state, pointerInside: true)
                host.layout = geometry
                window.setFrame(CGRect(origin: CGPoint(x: 80, y: 80), size: geometry.panelFrame.size), display: true)
                window.orderBack(nil)
                host.debugDispatchForProof(.pointerLeft)
                XCTAssertEqual(host.context.state, state)
                XCTAssertFalse(host.context.pointerInside)
                let camera = try XCTUnwrap(geometry.cameraExclusionRect)
                let left = window.frame.minX + camera.minX
                let right = window.frame.minX + camera.maxX
                for _ in 0..<50 {
                    view.layoutSubtreeIfNeeded()
                    if let face = element("island.collar.wukong", in: view)?.accessibilityFrame?(),
                       let status = element("island.collar.status", in: view)?.accessibilityFrame?(),
                       face.width > 0, face.maxX <= left, status.minX >= right { break }
                    try await Task.sleep(for: .milliseconds(10))
                }
                let face = try XCTUnwrap(element("island.collar.wukong", in: view)?.accessibilityFrame?(), "\(mode) \(state)")
                let status = try XCTUnwrap(element("island.collar.status", in: view)?.accessibilityFrame?(), "\(mode) \(state)")
                XCTAssertGreaterThan(face.width, 0)
                XCTAssertGreaterThan(status.width, 0)
                XCTAssertLessThanOrEqual(face.maxX, left)
                XCTAssertGreaterThanOrEqual(status.minX, right)
            }
        }
    }

    @MainActor
    func testWingStatusCountsClaimsAndPrivateWidgetLabels() {
        let board = NSPasteboard.withUniqueName()
        let host = IslandStageHost(localize: { $0 }, onOpenHub: {}, onOpenSettings: {}, dragPasteboard: board)
        defer { host.shutDown(); board.releaseGlobally() }
        host.islandPreferences.companionMode = .wukong
        host.context = IslandContext(state: .awake, activeTasks: 7)
        host.updatePasteQueue(active: true, count: 4, mode: .fifo)
        host.mistEnabled = true
        let claim = IslandWingClaim(id: "fixture", pluginID: "fixture", side: .left, priority: .ambient,
                                    label: "fixture claim", symbolName: "calendar", submittedAt: 0)
        host.wingResult = IslandWingArbitrationResult(activeLeft: claim)
        host.activeWidgetLiveWing = IslandWidgetLiveWingSnapshot(widgetID: "widget", iconName: "calendar",
                                                                  leftLabel: "fixture event", rightLabel: "12:30")
        let masked = IslandWingStatusView.indicators(for: host)
        XCTAssertEqual(masked.map(\.id), ["mist", "tasks", "queue"])
        XCTAssertEqual(masked.compactMap(\.value), ["7", "4"])
        XCTAssertEqual(masked.first(where: { $0.id == "tasks" })?.sparks, 3)

        host.mistEnabled = false
        host.context.activeTasks = 0
        host.updatePasteQueue(active: false, count: 0, mode: .fifo)
        let visible = IslandWingStatusView.indicators(for: host)
        XCTAssertEqual(visible.map(\.id), ["widget", "claim.fixture"])
        XCTAssertEqual(visible.map(\.detail), ["fixture event", "fixture claim"])
    }
}
