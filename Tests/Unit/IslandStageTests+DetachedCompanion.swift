import CoreGraphics
import XCTest
@testable import WeavePluginKit

extension IslandStageTests {
    func testVisibleCompanionFitsBothCollarsThroughSearchDropResultAndError() throws {
        for screen in [externalScreen(), notchedScreen(midXHalfPoint: true)] {
            for mode in IslandCompanionMode.allCases {
                for state in [IslandDisplayState.awake, .compact, .expanded, .result, .error] {
                    let layout = try XCTUnwrap(IslandLayoutEngine.layout(
                        state: state, on: screen,
                        isDragMagnetActive: state == .awake, hasResidentCompanion: mode.showsWukongCharacter,
                        expandedContent: .search(hitCount: 3)
                    ))
                    let avatar = try XCTUnwrap(layout.wukongCollarPillRect(hasDormantCollar: false))
                    XCTAssertEqual(avatar.size, IslandLayout.wukongCollarPillSize)
                    XCTAssertTrue(layout.islandRect.contains(avatar), "\(screen.mode): \(state), \(mode)")
                    XCTAssertLessThan(avatar.maxX, layout.islandRect.midX)
                    if let camera = layout.cameraExclusionRect { XCTAssertFalse(avatar.intersects(camera)) }
                }
            }
        }
    }

    func testDetachedDormantPerchRespectsCompanionModeAndAutoHideBeforeMovingInside() throws {
        for style in DetachedIslandStyle.allCases {
            for mode in IslandCompanionMode.allCases {
                let dormant = try XCTUnwrap(IslandLayoutEngine.layout(
                    state: .dormant, on: externalScreen(),
                    hasResidentCompanion: mode.showsWukongCharacter, detachedStyle: style
                ))
                let external = dormant.wukongCollarPillRect(hasDormantCollar: false)
                XCTAssertEqual(external != nil, mode == .wukong && style != .autoHideThread)
                if let external {
                    XCTAssertLessThan(external.maxX, dormant.islandRect.minX)
                    let point = try XCTUnwrap(dormant.externalCompanionScreenRect)
                    XCTAssertTrue(dormant.containsDormantClickPoint(CGPoint(x: point.midX, y: point.midY)))
                }
                for isHover in [true, false] {
                    let visible = try XCTUnwrap(IslandLayoutEngine.layout(
                        state: .dormant, on: externalScreen(),
                        hasLiveDormantWings: !isHover, hasResidentCompanion: mode.showsWukongCharacter,
                        isPointerHoveringDormant: isHover, detachedStyle: style
                    ))
                    let inside = try XCTUnwrap(visible.wukongCollarPillRect(hasDormantCollar: true))
                    XCTAssertNil(visible.externalCompanionRect)
                    XCTAssertTrue(visible.islandRect.contains(inside))
                }
            }
        }
    }

    func testDetachedCompanionReservesSpaceAboveSearchAndDropDockAndKeepsResultsInline() throws {
        let screen = externalScreen()
        for state in [IslandDisplayState.compact, .expanded] {
            let search = try XCTUnwrap(IslandLayoutEngine.layout(
                state: state, on: screen, expandedContent: .search(hitCount: 1)
            ))
            let avatar = try XCTUnwrap(search.wukongCollarPillRect(hasDormantCollar: false))
            let searchTop = search.detachedCollarHeight + IslandExpandedContentMetrics.searchSpacingBefore
            XCTAssertLessThan(avatar.maxY, searchTop)
            XCTAssertGreaterThanOrEqual(search.islandRect.height - searchTop, 35)
        }
        let dock = try XCTUnwrap(IslandLayoutEngine.layout(state: .awake, on: screen, isDragMagnetActive: true, hasFlowDropSlots: true))
        XCTAssertGreaterThanOrEqual(dock.islandRect.height - dock.detachedCollarHeight, 122 + 48)
        let poolY = dock.panelFrame.height - (dock.islandRect.minY + dock.detachedCollarHeight + 30)
        let slot = UUID()
        XCTAssertEqual(dock.dropZone(atWindowPoint: CGPoint(x: dock.islandRect.minX + 50, y: poolY), flowSlotIDs: [slot]), .desk)
        XCTAssertEqual(dock.dropZone(atWindowPoint: CGPoint(x: dock.islandRect.maxX - 50, y: poolY), flowSlotIDs: [slot]), .weft)
        XCTAssertEqual(dock.dropZone(atWindowPoint: CGPoint(x: dock.islandRect.midX, y: dock.panelFrame.height - dock.islandRect.maxY + 20), flowSlotIDs: [slot]), .flow(slot))
        let result = try XCTUnwrap(IslandLayoutEngine.layout(state: .result, on: screen, resultPresentation: .inlineWings))
        let avatar = try XCTUnwrap(result.wukongCollarPillRect(hasDormantCollar: false))
        XCTAssertEqual(result.islandRect.height, 42)
        XCTAssertEqual(avatar.midY, result.islandRect.midY)
    }
}
