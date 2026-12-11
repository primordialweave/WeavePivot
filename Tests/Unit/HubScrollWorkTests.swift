import AppKit
import Observation
import SwiftUI
import XCTest
@testable import WeaveClipboardPlugin
@testable import WeaveDesignSystem
@testable import WeaveKernelCore
@testable import WeavePluginKit
@testable import WeaveServices

@MainActor
final class HubScrollWorkTests: XCTestCase {
    @MainActor
    @Observable
    fileprivate final class OpenWindows {
        var ids: Set<UUID> = []
    }

    func testClipboardViewportKeepsPortalProbesAndMetadataScopedToTheirConsumers() async throws {
        _ = NSApplication.shared
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let repository = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let store = ClipboardStore(repository: repository, broker: PasteboardBroker(board: board))
        let bitmap = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 16, pixelsHigh: 16, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ))
        bitmap.bitmapData?.initialize(repeating: 0, count: bitmap.bytesPerPlane)
        let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        let drafts = (1...3).map { index in
            SQLiteAssetRepository.ManagedAssetDraft(
                asset: WeaveAsset(
                    kind: .image,
                    scopes: [.clipboardHistory],
                    payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "png"),
                    contentFingerprint: "hub-scroll-probe-\(index)",
                    byteCount: Int64(png.count)
                ),
                title: "Sample \(index)",
                searchText: "Sample \(index)",
                blobData: png
            )
        }
        let assets = try await repository.publishManagedAssets(drafts)
        store.items = assets

        let openWindows = OpenWindows()
        let content = ClipboardHubView(store: store, onOpenAssetWindow: { _ in }, openAssetWindowIDs: { openWindows.ids }) {
            $0
        }
        .environment(\.jadeForceOpaqueFallback, true)
        let window = NSWindow(
            contentRect: NSRect(x: -1500, y: 100, width: 1100, height: 650),
            styleMask: [.borderless], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: content)
        window.orderFront(nil)
        defer { window.orderOut(nil) }

        let inspectedID = assets[0].id
        let openedID = assets[1].id
        let idleID = assets[2].id
        func hasAnchor(_ id: UUID) -> Bool {
            JadeWindowPortalAnchorRegistry.shared.resolveAnchor(id: "clipboard.asset.\(id.uuidString)") != nil
        }

        let mounted = await waitForLayout(of: window) {
            hasAnchor(inspectedID) && store.imageMetadata[inspectedID] != nil
        }
        XCTAssertTrue(mounted)
        XCTAssertFalse(hasAnchor(openedID))
        XCTAssertFalse(hasAnchor(idleID))

        openWindows.ids = [openedID]
        let openAnchorMounted = await waitForLayout(of: window) { hasAnchor(openedID) }
        XCTAssertTrue(openAnchorMounted)
        XCTAssertTrue(hasAnchor(inspectedID))
        XCTAssertFalse(hasAnchor(idleID))
        XCTAssertEqual(Set(store.imageMetadata.keys), [inspectedID])
        XCTAssertFalse(store.metadataLoadsInFlight.contains { $0.assetID == openedID || $0.assetID == idleID })

        openWindows.ids = []
        let openAnchorRemoved = await waitForLayout(of: window) { !hasAnchor(openedID) }
        XCTAssertTrue(openAnchorRemoved)
        XCTAssertTrue(hasAnchor(inspectedID))
        await repository.close()
    }

    func testShelfThumbnailCompletionPublishesOnlyChangesToItemsOnTheShelf() {
        let controller = ApplicationController(automated: true)
        defer { controller.cleanUp() }
        let shelfID = UUID()
        let offShelfID = UUID()
        let tile = IslandShelfItem(id: shelfID.uuidString, kind: .image, title: "Fixture", subtitle: "")
        let host = controller.islandHost
        host.updateShelf(items: [tile], thumbnails: [:], clipboardCount: 0, deskCount: 1)
        let initialRevision = host.shelfThumbnailRevision

        let image = NSImage(size: NSSize(width: 24, height: 24))
        controller.deskStore.seedThumbnail(for: offShelfID, image: image)
        controller.syncIslandShelfThumbnail(for: offShelfID)
        XCTAssertEqual(host.shelfThumbnailRevision, initialRevision)

        controller.deskStore.seedThumbnail(for: shelfID, image: image)
        controller.syncIslandShelfThumbnail(for: shelfID)
        XCTAssertTrue(host.shelfThumbnails[tile.id] === image)
        XCTAssertEqual(host.recentShelfItems, [tile])
        XCTAssertEqual(host.shelfThumbnailRevision, initialRevision + 1)

        controller.syncIslandShelfThumbnail(for: shelfID)
        XCTAssertEqual(host.shelfThumbnailRevision, initialRevision + 1)
    }

    private func waitForLayout(of window: NSWindow, until predicate: () -> Bool) async -> Bool {
        for _ in 0..<80 {
            window.contentView?.layoutSubtreeIfNeeded()
            if predicate() { return true }
            try? await Task.sleep(for: .milliseconds(15))
        }
        return false
    }
}
