import AppKit
import SwiftUI
import XCTest
@testable import WeaveKernelCore
@testable import WeaveServices
@testable import WeaveFlowEngine
@testable import WeaveDesignSystem
@testable import WeaveDeskPlugin

final class UIPolishAndAnimationTests: XCTestCase {
    @MainActor
    func testDeskStoreTracksSummaryCountsAndPasteboardRoundTrip() async throws {
        let blobStore = try ManagedBlobStore(mode: .memoryOnly)
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobStore)
        let taskEngine = TaskEngine()
        let deskStore = DeskStore(repository: repo, taskEngine: taskEngine)

        let tempFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("weave-ui-polish-\(UUID().uuidString).swift")
        try Data("let x = 1\n".utf8).write(to: tempFile)
        defer { try? FileManager.default.removeItem(at: tempFile) }

        let ingested = await deskStore.ingestDroppedURLs([tempFile])
        XCTAssertEqual(ingested.count, 1)
        XCTAssertEqual(deskStore.totalDeskCount, 1)
        XCTAssertEqual(deskStore.allCountsByKind[.file], 1)

        let isolatedBoard = NSPasteboard(name: NSPasteboard.Name("com.willxue.pw.test.\(UUID().uuidString)"))
        isolatedBoard.prepareForNewContents(with: [.currentHostOnly])
        XCTAssertTrue(isolatedBoard.setString("#67D0B1", forType: .string))

        let pasted = await deskStore.pasteFromSystemPasteboard(board: isolatedBoard)
        XCTAssertEqual(pasted.count, 1)
        XCTAssertEqual(deskStore.totalDeskCount, 2)
        XCTAssertEqual(deskStore.allCountsByKind[.text], 1)

        if let textAsset = pasted.first {
            let writeBoard = NSPasteboard(name: NSPasteboard.Name("com.willxue.pw.write.\(UUID().uuidString)"))
            let copied = await deskStore.copyToPasteboard(textAsset, board: writeBoard)
            XCTAssertTrue(copied)
            XCTAssertEqual(writeBoard.string(forType: .string), "#67D0B1")
        }
    }

    @MainActor
    func testPolishedComponentsInstantiateCleanly() {
        _ = JadeKeycapBadge("⌘F")
        _ = JadeKeycapBadge("⎋ Esc", tone: .onDark)
        _ = JadeButton("Paste", jadeIcon: .clipboard, shortcutHint: "⌘V", variant: .primary) {}
        _ = JadeDivider()
        _ = JadeGlyph(.brand, size: 34, material: .cinnabarRed)
        _ = JadeWallpaper()
        _ = JadeInstrumentObsidianShell(
            palette: .obsidianGold(islandSurfaceStyle: .obsidianGlass, reduceTransparency: false),
            cornerRadius: 18
        )
        _ = JadeInstrumentCeladonShell(
            shape: RoundedRectangle(cornerRadius: 16, style: .continuous),
            palette: .celadon(colorScheme: .light, reduceTransparency: false)
        )
    }

    func testExpandedIslandLayoutAccommodatesShelfWithoutClipping() {
        let notch = IslandScreenTop(
            displayID: 1,
            screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            visibleFrame: CGRect(x: 0, y: 68, width: 1512, height: 882),
            safeAreaTop: 32,
            auxLeft: CGRect(x: 0, y: 950, width: 663, height: 32),
            auxRight: CGRect(x: 849, y: 950, width: 663, height: 32),
            backingScale: 2.0
        )
        let expanded = IslandLayoutEngine.layout(state: .expanded, on: notch)
        XCTAssertNotNil(expanded)
        XCTAssertEqual(expanded?.islandRect.height ?? 0, 288, accuracy: 0.1)
        XCTAssertLessThanOrEqual(expanded?.islandRect.maxY ?? 999, expanded?.panelFrame.height ?? 0)
        XCTAssertEqual(expanded?.bottomRadius, 32)
    }
}
