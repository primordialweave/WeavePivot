import AppKit
import XCTest
@testable import WeaveDeskPlugin
import WeaveFlowEngine
import WeaveKernelCore
import WeavePluginKit

extension JadeDesignSystemAndIconsTests {
    func testEmptyWorksetAfterExternalRemovalClearsUnrelatedActiveSelection() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let mode = SQLiteAssetRepository.Mode.persistent(databaseURL: root.appendingPathComponent("desk.sqlite"))
        let blob = try ManagedBlobStore(mode: .memoryOnly)
        let first = try SQLiteAssetRepository(mode: mode, blobStore: blob)
        let other = try SQLiteAssetRepository(mode: mode, blobStore: blob)
        let store = DeskStore(repository: first, taskEngine: TaskEngine())
        let selected = try await first.upsert(WeaveAsset(kind: .text, scopes: [.deskResident], payloadLocation: .inlineText("B"), contentFingerprint: "selected"))
        let member = try await first.upsert(WeaveAsset(kind: .text, scopes: [.deskResident], payloadLocation: .inlineText("A"), contentFingerprint: "member"))
        let workset = try await first.createDeskWorkset(name: "Workset", assetIDs: [member.id])
        await store.reload()
        store.selection.selectSingle(selected.id)
        _ = try await other.remove(ids: [member.id], from: .deskResident)
        let canDismiss = try await store.useWorkset(workset.id, in: first)
        XCTAssertFalse(canDismiss)
        XCTAssertTrue(store.selection.selectedIDs.isEmpty)
        XCTAssertTrue(store.items.isEmpty)
        let untouched = try await first.asset(id: selected.id, in: .deskResident)
        XCTAssertNotNil(untouched)
        await other.close()
        await first.close()
    }

    func testDeskWorksetToolbarOpensSavedOrderAndMistDismissesDialog() async throws {
        let repository = SQLiteAssetRepository.makeMemoryFallback()
        let store = DeskStore(repository: repository, taskEngine: TaskEngine())
        let name = "Desk test materials"
        let fixtures = ["First fixture", "Second fixture"]
        var ids: [UUID] = []
        for fixture in fixtures {
            let asset = try await repository.upsert(WeaveAsset(
                kind: .text, scopes: [.deskResident], payloadLocation: .inlineText(fixture),
                contentFingerprint: fixture
            ))
            ids.append(asset.id)
        }
        let collection = try await repository.createDeskWorkset(name: name, assetIDs: ids)
        await store.reload()
        let window = makeHostWindow(content: DeskHubView(store: store, localize: { $0 }), size: .init(width: 1220, height: 820))
        defer { window.orderOut(nil) }
        let host = try XCTUnwrap(window.contentView)
        let entry = try XCTUnwrap(elements(in: host).first { $0.accessibilityIdentifier?() == "desk.worksets.open" })

        func control(_ id: String) -> AnyObject? {
            guard let view = window.attachedSheet?.contentView else { return nil }
            return elements(in: view).first { $0.accessibilityIdentifier?() == id }
        }

        func waitForControl(_ id: String) async throws -> AnyObject {
            for _ in 0..<100 {
                if let button = control(id) { return button }
                try await Task.sleep(for: .milliseconds(20))
            }
            return try XCTUnwrap(control(id), "Expected workset action \(id)")
        }

        XCTAssertEqual(entry.accessibilityPerformPress?(), true)
        _ = try await waitForControl("desk.worksets.create")
        let sheet = try XCTUnwrap(window.attachedSheet)
        let view = try XCTUnwrap(sheet.contentView)
        // VoiceOver exposes each row through the system AX server. In-process AppKit
        // exposes only the scroll area on some macOS versions, so click its first row.
        for _ in 0..<25 {
            if control("desk.worksets.use") != nil { break }
            if let row = control("desk.worksets.row.\(collection.id)") {
                _ = row.accessibilityPerformPress?()
            } else if let area = elements(in: view).first(where: { $0.accessibilityRole?() == .scrollArea }),
                      let frame = area.accessibilityFrame?(), !frame.isEmpty {
                let point = sheet.convertPoint(fromScreen: NSPoint(x: frame.midX, y: frame.maxY - 17))
                for type: NSEvent.EventType in [.leftMouseDown, .leftMouseUp] {
                    let event = try XCTUnwrap(NSEvent.mouseEvent(
                        with: type, location: point, modifierFlags: [],
                        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: sheet.windowNumber,
                        context: nil, eventNumber: 0, clickCount: 1, pressure: 1
                    ))
                    sheet.sendEvent(event)
                }
            }
            try await Task.sleep(for: .milliseconds(30))
        }
        let use = try await waitForControl("desk.worksets.use")
        XCTAssertEqual(use.accessibilityPerformPress?(), true)
        for _ in 0..<100 where window.attachedSheet != nil || store.items.map(\.id) != ids {
            try await Task.sleep(for: .milliseconds(15))
        }
        XCTAssertNil(window.attachedSheet)
        XCTAssertEqual(store.items.map(\.id), ids)
        XCTAssertEqual(store.selection.selectedIDs, Set(ids))

        _ = entry.accessibilityPerformPress?()
        _ = try await waitForControl("desk.worksets.create")
        store.setMistEnabled(true)
        for _ in 0..<100 where window.attachedSheet != nil {
            try await Task.sleep(for: .milliseconds(15))
        }
        XCTAssertNil(window.attachedSheet)
        await repository.close()
    }
}
