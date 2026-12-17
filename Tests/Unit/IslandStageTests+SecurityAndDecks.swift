import AppKit
import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
import XCTest
@testable import WeavePluginKit
@testable import WeaveKernelCore
@testable import WeaveServices
@testable import WeaveFlowEngine
@testable import WeaveDesignSystem
@testable import WeaveMediaUI
@testable import WeaveCalendarPlugin
@testable import WeaveCapturePlugin
@testable import WeaveClipboardPlugin
@testable import WeaveFlowPlugin
@testable import WeaveMediaControlPlugin
@testable import WeaveQuickNotePlugin


extension IslandStageTests {
    @MainActor
    func testPointerSamplingPolicyStaysIdleOnPlainMouseDownAndDormantScrollMonitorsDetach() async throws {
        // 1. Plain mouse down without drag pasteboard change stays at 8Hz idle; drag change elevates to 60Hz.
        XCTAssertEqual(
            PointerSamplingPolicy.interval(
                nearTopEdge: false,
                islandVisible: false,
                primaryButtonDown: true,
                dragChangedDuringPress: false
            ),
            PointerSamplingPolicy.idleInterval
        )
        XCTAssertEqual(
            PointerSamplingPolicy.interval(
                nearTopEdge: false,
                islandVisible: false,
                primaryButtonDown: true,
                dragChangedDuringPress: true
            ),
            PointerSamplingPolicy.activeInterval
        )

        // 2. Dormant scroll monitors do not stay attached away from top edge, and stale .drag pasteboard
        //    never activates floating pouch on a plain left-mouse press + shake.
        let dragBoard = NSPasteboard.withUniqueName()
        defer { dragBoard.releaseGlobally() }
        dragBoard.clearContents()
        dragBoard.setString("file:///tmp/stale-file.txt", forType: .fileURL)

        let host = IslandStageHost(
            haptics: SilentTestHaptics(),
            localize: { $0 },
            onOpenHub: {},
            onOpenSettings: {},
            dragPasteboard: dragBoard
        )
        var prefs = IslandPreferences.defaults
        prefs.cursorShakePouchEnabled = true
        host.applyIslandPreferences(prefs)
        host.liveMonitoringEnabled = true
        host.installDormantClickMonitorIfNeeded()
        defer { host.shutDown() }

        let screenFrame = host.layout.screenFrame
        let midX = screenFrame.midX
        let awayY = max(screenFrame.minY + 10, screenFrame.maxY - 240)
        let topY = screenFrame.maxY - 20

        // Away from top edge: dormant scroll monitors stay detached.
        host.handlePointerSnapshot(PointerSnapshot(
            time: 1.0,
            location: CGPoint(x: midX - 200, y: awayY),
            primaryButtonDown: false,
            dragPasteboardChangeCount: dragBoard.changeCount
        ))
        XCTAssertFalse(host.hasActiveDormantScrollMonitors)

        // Plain mouse down + shake with pre-existing (stale) drag pasteboard count must NOT open pouch.
        let staleCount = dragBoard.changeCount
        for step in 0..<8 {
            let x = step % 2 == 0 ? midX - 90 : midX + 90
            host.handlePointerSnapshot(PointerSnapshot(
                time: 2.0 + Double(step) * 0.04,
                location: CGPoint(x: x, y: awayY),
                primaryButtonDown: true,
                dragPasteboardChangeCount: staleCount
            ))
        }
        XCTAssertFalse(host.isFloatingPouchVisible, "Stale .drag pasteboard without changeCount bump must not trigger pouch")
        XCTAssertFalse(host.isActiveExternalFileDrag)

        // Moving near top edge attaches dormant scroll monitors; retreating detaches them cleanly.
        host.handlePointerSnapshot(PointerSnapshot(
            time: 3.0,
            location: CGPoint(x: midX, y: topY),
            primaryButtonDown: false,
            dragPasteboardChangeCount: staleCount
        ))
        XCTAssertTrue(host.hasActiveDormantScrollMonitors)

        host.handlePointerSnapshot(PointerSnapshot(
            time: 3.2,
            location: CGPoint(x: midX - 200, y: awayY),
            primaryButtonDown: false,
            dragPasteboardChangeCount: staleCount
        ))
        XCTAssertFalse(host.hasActiveDormantScrollMonitors)
    }

    @MainActor
    func testWeftShareDismissRestoresOwnershipStagesManagedMediaAndMistMenuAndMultiDrag() async throws {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("weavepivot-weftshare-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        // 1. makeSharingItems stages full file URL in persistent mode and stays memory-safe in memoryOnly mode.
        let persistentRepo = try SQLiteAssetRepository(
            mode: .persistent(databaseURL: directory.appendingPathComponent("clip.sqlite")),
            blobStore: ManagedBlobStore(mode: .persistent(rootURL: directory.appendingPathComponent("blobs", isDirectory: true)))
        )
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let store = ClipboardStore(
            repository: persistentRepo,
            broker: PasteboardBroker(board: board)
        )
        let persistentStagingDir = store.dragStagingDirectory
        defer { try? FileManager.default.removeItem(at: persistentStagingDir) }
        let mp4Bytes = Data([0x00, 0x00, 0x00, 0x18, 0x66, 0x74, 0x79, 0x70, 0x6D, 0x70, 0x34, 0x32])
        let mp4Published = try await persistentRepo.publishManagedAssets([
            .init(
                asset: WeaveAsset(
                    kind: .file,
                    scopes: [.clipboardHistory],
                    payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "mp4"),
                    contentFingerprint: "share-mp4",
                    byteCount: Int64(mp4Bytes.count)
                ),
                title: "recording.mp4",
                searchText: "recording.mp4",
                blobData: mp4Bytes
            )
        ])
        let mp4Asset = try XCTUnwrap(mp4Published.first)

        let sharedPersistent = await store.makeSharingItems(for: mp4Asset)
        let sharedURL = try XCTUnwrap(sharedPersistent.first as? URL)
        XCTAssertEqual(try Data(contentsOf: sharedURL), mp4Bytes)

        store.setMistEnabled(true)
        let maskedShare = await store.makeSharingItems(for: mp4Asset)
        XCTAssertTrue(maskedShare.isEmpty)
        store.setMistEnabled(false)
        await persistentRepo.close()

        // Memory-only mode must NOT stage files onto disk for managed image or mp4.
        let memRepo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let memStore = ClipboardStore(repository: memRepo, broker: PasteboardBroker(board: board))
        let memStagingDir = memStore.dragStagingDirectory
        defer { try? FileManager.default.removeItem(at: memStagingDir) }
        let ctx = try XCTUnwrap(CGContext(
            data: nil, width: 20, height: 16, bitsPerComponent: 8, bytesPerRow: 20 * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        let cgImg = try XCTUnwrap(ctx.makeImage())
        let pngOut = NSMutableData()
        let dest = try XCTUnwrap(CGImageDestinationCreateWithData(pngOut, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(dest, cgImg, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        let memPublished = try await memRepo.publishManagedAssets([
            .init(
                asset: WeaveAsset(
                    kind: .image,
                    scopes: [.clipboardHistory],
                    payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "png"),
                    contentFingerprint: "mem-share-png",
                    byteCount: Int64(pngOut.length)
                ),
                title: "mem.png",
                searchText: "mem.png",
                blobData: pngOut as Data
            )
        ])
        let memImgAsset = try XCTUnwrap(memPublished.first)
        let memItems = await memStore.makeSharingItems(for: memImgAsset)
        XCTAssertTrue(memItems.first is NSImage)
        XCTAssertTrue((try? FileManager.default.contentsOfDirectory(atPath: memStagingDir.path))?.isEmpty ?? true)
        await memRepo.close()

        // 2. Mist Shield hides copyPath and share from WeaveWeft card context menu.
        let host = WeaveWeftHost(haptics: SilentTestHaptics())
        host.reveal(openSearch: false, ignoreFullScreenCheck: true)
        host.install(liveMonitoring: true)
        defer { host.shutDown() }

        let externalAsset = WeaveAsset(
            kind: .file,
            scopes: [.deskResident],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/tmp/doc.txt"),
            contentFingerprint: "ctx-ext"
        )
        host.setMistEnabled(true)
        let mistMenuIDs = host.contextMenuEntries(for: externalAsset).map(\.id)
        XCTAssertFalse(mistMenuIDs.contains(where: { $0.contains("weft.action.copyPath") || $0.contains("weft.action.share") }))
        host.setMistEnabled(false)
        let normalMenuIDs = host.contextMenuEntries(for: externalAsset).map(\.id)
        XCTAssertTrue(normalMenuIDs.contains(where: { $0.contains("weft.action.copyPath") }))
        XCTAssertTrue(normalMenuIDs.contains(where: { $0.contains("weft.action.share") }))

        // 3. Multi-selection outbound drag skips missing item instead of aborting entire batch.
        let existingAsset = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("valid item"),
            contentFingerprint: "multi-valid"
        )
        let missingAsset = WeaveAsset(
            kind: .file,
            scopes: [.clipboardHistory],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/tmp/does-not-exist-\(UUID().uuidString).txt"),
            contentFingerprint: "multi-missing"
        )
        host.prepareDragItems = { asset in
            if asset.id == missingAsset.id { return [] }
            let item = NSPasteboardItem()
            item.setString("valid item", forType: .string)
            return [item]
        }
        let dropHost = try XCTUnwrap(host.dropHostView)
        let batchItems = await dropHost.prepareDragItems?([missingAsset, existingAsset]) ?? []
        XCTAssertEqual(batchItems.count, 1)

        // 4. WeaveWeftSharingSession dismissal restores keyboard ownership & pointer state.
        let panel = try XCTUnwrap(host.panel)
        panel.holdsKey = true
        host.sharingSession = WeaveWeftSharingSession(items: ["hello"]) { [weak host] session in
            guard let host, host.sharingSession === session else { return }
            host.sharingSession = nil
            host.syncPanelKeyboardOwnership()
            if host.isRevealed {
                host.handlePointerSample(location: NSEvent.mouseLocation, insideIslandZone: false)
            }
        }
        host.sharingSession?.close()
        try await Task.sleep(for: .milliseconds(40))
        XCTAssertNil(host.sharingSession)
        XCTAssertFalse(panel.holdsKey)
    }

    @MainActor
    func testShellWindowControllerDragYieldMonitorsFollowHubVisibilityAndCheckEventWindow() throws {
        let controller = ApplicationController(automated: true)
        controller.currentUserSettings.general.autoYieldHubOnExternalDrag = true
        controller.windows.allowsMonitorsWhenAutomated = true
        defer { controller.windows.shutDown() }

        // Hub closed initially -> zero monitors attached.
        controller.windows.applyGeneralWindowPreferences(controller.currentUserSettings.general)
        XCTAssertFalse(controller.windows.hasActiveDragYieldMonitors)

        // Show Hub -> monitors attach.
        controller.windows.showHub(activate: false)
        let hub = try XCTUnwrap(controller.windows.hub)
        XCTAssertTrue(hub.isVisible)
        XCTAssertTrue(controller.windows.hasActiveDragYieldMonitors)

        // Left-mouse-down targeting a different window (Settings/other) must NOT yield Hub even inside Hub frame.
        let foreignWindow = NSWindow(
            contentRect: hub.frame,
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        foreignWindow.isReleasedWhenClosed = false
        defer { foreignWindow.orderOut(nil) }

        let foreignMouseDown = try XCTUnwrap(NSEvent.mouseEvent(
            with: .leftMouseDown,
            location: CGPoint(x: hub.frame.midX, y: hub.frame.midY),
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: foreignWindow.windowNumber,
            context: nil,
            eventNumber: 1,
            clickCount: 1,
            pressure: 1
        ))
        controller.windows.handleDragMonitorEvent(foreignMouseDown)
        let dragOutside = try XCTUnwrap(NSEvent.mouseEvent(
            with: .leftMouseDragged,
            location: CGPoint(x: hub.frame.maxX + 100, y: hub.frame.midY),
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: foreignWindow.windowNumber,
            context: nil,
            eventNumber: 2,
            clickCount: 1,
            pressure: 1
        ))
        controller.windows.handleDragMonitorEvent(dragOutside)
        XCTAssertFalse(controller.windows.isHubYieldedForExternalDrag)

        // Close Hub -> monitors tear down immediately.
        controller.windows.closeHub()
        XCTAssertFalse(controller.windows.hasActiveDragYieldMonitors)
    }

    @MainActor
    func testIslandShelfMakeDraggingItemBlockedWhenMistEnabled() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("weavepivot-shelf-mist-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let tempFile = dir.appendingPathComponent("secret.txt")
        try Data("confidential".utf8).write(to: tempFile)

        let dragBoard = NSPasteboard.withUniqueName()
        defer { dragBoard.releaseGlobally() }
        let host = IslandStageHost(
            haptics: SilentTestHaptics(),
            localize: { $0 },
            onOpenHub: {},
            onOpenSettings: {},
            dragPasteboard: dragBoard
        )
        defer { host.shutDown() }

        let thumbImg = NSImage(size: NSSize(width: 16, height: 16))
        thumbImg.lockFocus()
        NSColor.systemTeal.setFill()
        NSBezierPath(rect: NSRect(x: 0, y: 0, width: 16, height: 16)).fill()
        thumbImg.unlockFocus()

        let fileItem = IslandShelfItem(
            id: "shelf-file",
            kind: .file,
            title: "secret.txt",
            subtitle: "12 B",
            filePath: tempFile.path
        )
        let imageItem = IslandShelfItem(
            id: "shelf-image",
            kind: .image,
            title: "snap.png",
            subtitle: "16x16"
        )
        let linkItem = IslandShelfItem(
            id: "shelf-link",
            kind: .link,
            title: "Internal Portal",
            subtitle: "https",
            previewText: "https://primordialweave.dev/internal"
        )
        let textItem = IslandShelfItem(
            id: "shelf-text",
            kind: .text,
            title: "Secret Note",
            subtitle: "Text",
            previewText: "Top secret payload"
        )
        host.shelfThumbnails[imageItem.id] = thumbImg

        let sourceView = NSView(frame: NSRect(x: 0, y: 0, width: 120, height: 120))
        XCTAssertNotNil(host.makeDraggingItem(for: fileItem, in: sourceView))
        XCTAssertNotNil(host.makeDraggingItem(for: imageItem, in: sourceView))
        XCTAssertNotNil(host.makeDraggingItem(for: linkItem, in: sourceView))
        XCTAssertNotNil(host.makeDraggingItem(for: textItem, in: sourceView))

        host.setMistEnabled(true)
        XCTAssertNil(host.makeDraggingItem(for: fileItem, in: sourceView))
        XCTAssertNil(host.makeDraggingItem(for: imageItem, in: sourceView))
        XCTAssertNil(host.makeDraggingItem(for: linkItem, in: sourceView))
        XCTAssertNil(host.makeDraggingItem(for: textItem, in: sourceView))
    }

    @MainActor
    func testWeaveWeftDoubleClickLinkEnforcesNonEmptyHostWhitelist() {
        let host = WeaveWeftHost()
        defer { host.shutDown() }

        var openedURLs: [URL] = []
        var openedInHubIDs: [UUID] = []
        host.openExternalURL = { openedURLs.append($0) }
        host.onOpenInHub = { openedInHubIDs.append($0.id) }

        let invalidPayloads = [
            "https://",
            "http:///etc/passwd",
            "https://:8080",
            "file:///etc/passwd",
            "javascript:alert(1)"
        ]
        for (idx, payload) in invalidPayloads.enumerated() {
            let badAsset = WeaveAsset(
                kind: .link,
                scopes: [.clipboardHistory],
                payloadLocation: .inlineText(payload),
                contentFingerprint: "bad-link-\(idx)"
            )
            host.handleCardDoubleClick(badAsset)
            XCTAssertTrue(openedURLs.isEmpty, "Hostless or disallowed URL '\(payload)' must not open externally")
            XCTAssertEqual(openedInHubIDs.last, badAsset.id)
        }

        let validAsset = WeaveAsset(
            kind: .link,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("  https://primordialweave.dev/path  "),
            contentFingerprint: "good-link"
        )
        host.handleCardDoubleClick(validAsset)
        XCTAssertEqual(openedURLs, [URL(string: "https://primordialweave.dev/path")!])
        XCTAssertEqual(openedInHubIDs.count, invalidPayloads.count)
    }

    func testSourceSymlinkResolutionUnifiedAcrossWeftThumbnailAndWindowPolicy() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("weavepivot-symlink-policy-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let targetSwift = dir.appendingPathComponent("target.swift")
        let swiftContent = "struct SymlinkPreview { let value = 42 }\n"
        try Data(swiftContent.utf8).write(to: targetSwift)
        let swiftSymlink = dir.appendingPathComponent("current.swift")
        try FileManager.default.createSymbolicLink(at: swiftSymlink, withDestinationURL: targetSwift)

        // Direct SourceFileReader rejects unresolved symlinks (TOCTOU protection),
        // while PathSafetyGuard.validateIncomingFileURL resolves final symlinks consistently across Weft/Thumbnail/AssetWindow.
        XCTAssertNil(SourceFileReader.readUTF8(at: swiftSymlink, byteLimit: 4096, allowPrefix: true))
        guard case .success(let resolvedSwift) = PathSafetyGuard.validateIncomingFileURL(swiftSymlink) else {
            return XCTFail("Expected PathSafetyGuard to resolve safe external symlink")
        }
        XCTAssertEqual(resolvedSwift.path, targetSwift.resolvingSymlinksInPath().path)
        XCTAssertEqual(SourceFileReader.readUTF8(at: resolvedSwift, byteLimit: 4096, allowPrefix: true), swiftContent)

        var tsData = Data(count: 4 * 188)
        for packetIndex in 0..<4 {
            let offset = packetIndex * 188
            tsData[offset] = 0x47
            tsData[offset + 3] = 0x10
        }
        let targetTS = dir.appendingPathComponent("video.ts")
        try tsData.write(to: targetTS)
        let tsSymlink = dir.appendingPathComponent("stream.ts")
        try FileManager.default.createSymbolicLink(at: tsSymlink, withDestinationURL: targetTS)

        XCTAssertFalse(SourceFileReader.isMPEGTransportStream(at: tsSymlink))
        guard case .success(let resolvedTS) = PathSafetyGuard.validateIncomingFileURL(tsSymlink) else {
            return XCTFail("Expected PathSafetyGuard to resolve safe TS symlink")
        }
        XCTAssertTrue(SourceFileReader.isMPEGTransportStream(at: resolvedTS))
    }

    @MainActor
    func testBelowIslandWidgetGalleryDetachedGeometryAndHitZones() throws {
        let screen = IslandScreenTop(
            displayID: 1,
            screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            visibleFrame: CGRect(x: 0, y: 0, width: 1512, height: 944),
            safeAreaTop: 38,
            auxLeft: CGRect(x: 0, y: 944, width: 646, height: 38),
            auxRight: CGRect(x: 866, y: 944, width: 646, height: 38)
        )
        let gridSolution = IslandBentoGridSolution(
            placements: [],
            usedColumns: 4,
            usedRows: 2,
            columnBudget: 4,
            occupiedCells: 8,
            suggestedBodyWidth: 628,
            gridHeight: 200
        )
        let normalLayout = try XCTUnwrap(
            IslandLayoutEngine.layout(
                state: .expanded,
                on: screen,
                expandedContent: .modularBento(solution: gridSolution, hasWidgetDrawer: false)
            )
        )
        let editingLayout = try XCTUnwrap(
            IslandLayoutEngine.layout(
                state: .expanded,
                on: screen,
                expandedContent: .modularBento(solution: gridSolution, hasWidgetDrawer: true)
            )
        )

        // Editing mode must NOT inflate the main Island notch shell height; it mounts a detached belowAccessoryRect.
        XCTAssertEqual(editingLayout.islandRect.height, normalLayout.islandRect.height, accuracy: 0.5)
        XCTAssertNil(normalLayout.belowAccessoryRect)
        guard let accessoryRect = editingLayout.belowAccessoryRect,
              let accessoryScreenRect = editingLayout.belowAccessoryScreenRect else {
            return XCTFail("Expected detached belowAccessoryRect in Bento edit mode")
        }
        XCTAssertEqual(
            accessoryRect.minY,
            editingLayout.islandRect.maxY + IslandExpandedContentMetrics.widgetDrawerGap,
            accuracy: 0.5
        )
        XCTAssertEqual(
            accessoryRect.height,
            IslandExpandedContentMetrics.widgetDrawerHeight,
            accuracy: 0.5
        )
        // Panel frame grows downward to host the detached card inside the same transparent NSPanel.
        XCTAssertGreaterThan(editingLayout.panelFrame.height, normalLayout.panelFrame.height)

        let accessoryCenter = CGPoint(x: accessoryScreenRect.midX, y: accessoryScreenRect.midY)
        XCTAssertTrue(editingLayout.containsInteractivePoint(accessoryCenter))
        XCTAssertTrue(editingLayout.containsInHoverZone(accessoryCenter, currentlyInside: true))
    }

    @MainActor
    func testMultiSizePreviewRenderingAndHostPluginGalleryGroupingAndCacheIsolation() async throws {
        // 1. Built-in plugins differentiate across all 4 sizes in .preview mode even with zero live data.
        final class EmptyCalendarProvider: CalendarEventProviding {
            func authorizationState() async -> CalendarAuthorizationState { .notDetermined }
            func requestAccess() async -> CalendarAuthorizationState { .notDetermined }
            func fetchEvents(from startDate: Date, to endDate: Date, includeAllDay: Bool) async -> [CalendarAgendaItem] { [] }
        }
        final class IdleMediaProvider: MediaControlProviding {
            func startObserving(onChange: @escaping @Sendable (MediaPlaybackSnapshot) -> Void) async {}
            func stopObserving() async {}
            func passiveAutomationState(preferredPlayer: MediaPlayerTarget?) async -> MediaAutomationState { .playerNotRunning }
            func currentSnapshot(preferredPlayer: MediaPlayerTarget?) async -> MediaPlaybackSnapshot { .idle }
            func perform(_ command: MediaTransportCommand, preferredPlayer: MediaPlayerTarget?) async -> MediaPlaybackSnapshot { .idle }
            func openPlayer(_ preferredPlayer: MediaPlayerTarget?) async {}
        }
        let calPlugin = CalendarPlugin(provider: EmptyCalendarProvider())
        let mediaPlugin = MediaControlPlugin(provider: IdleMediaProvider())
        let notePlugin = QuickNotePlugin()
        let blobStore = try ManagedBlobStore(mode: .memoryOnly)
        let flowRepo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobStore)
        let flowTasks = TaskEngine()
        let flowPlugin = FlowPlugin(
            runner: FlowPresetRunner(repository: flowRepo, taskEngine: flowTasks),
            orchestrator: WorkflowOrchestrator(
                repository: flowRepo,
                store: WorkflowPersistenceStore(mode: .ephemeral),
                taskEngine: flowTasks
            )
        )

        let cases: [(String, @Sendable (IslandWidgetSize) async -> JadeDeclarativeViewSnapshot)] = [
            ("calendar", { sz in
                await calPlugin.renderIslandWidget(widgetID: CalendarPlugin.widgetID, size: sz, mode: .preview, isCompartment: false, fieldValues: [:])
            }),
            ("media", { sz in
                await mediaPlugin.renderIslandWidget(widgetID: MediaControlPlugin.widgetID, size: sz, mode: .preview, isCompartment: false, fieldValues: [:])
            }),
            ("quicknote", { sz in
                await notePlugin.renderIslandWidget(widgetID: QuickNotePlugin.widgetID, size: sz, mode: .preview, isCompartment: false, fieldValues: [:])
            }),
            ("flow", { sz in
                await flowPlugin.renderIslandWidget(widgetID: "builtin.flow.quickRuns", size: sz, mode: .preview, isCompartment: false, fieldValues: [:])
            }),
        ]
        for (name, renderer) in cases {
            var encodedBySize: Set<String> = []
            for size in IslandWidgetSize.allCases {
                let snap = await renderer(size)
                XCTAssertFalse(snap.nodes.isEmpty, "\(name) \(size.rawValue) preview should not be empty")
                let json = String(decoding: try JSONEncoder().encode(snap), as: UTF8.self)
                encodedBySize.insert(json)
            }
            XCTAssertEqual(encodedBySize.count, 4, "\(name) should render distinct layouts for all 4 size families")
        }

        // QuickNote small1x1 must preserve ShellSmokeHarness contract (no quicknote.composer in 1x1).
        let noteSmall = await notePlugin.renderIslandWidget(
            widgetID: QuickNotePlugin.widgetID,
            size: .small1x1,
            mode: .preview,
            isCompartment: false,
            fieldValues: [:]
        )
        let noteSmallJSON = String(decoding: try JSONEncoder().encode(noteSmall), as: UTF8.self)
        XCTAssertFalse(noteSmallJSON.contains("quicknote.composer"))

        // 2. Host plugin grouping puts builtin.system first, auto-selects it on edit entry,
        //    and isolates live vs preview + per-size snapshot cache keys.
        let host = IslandStageHost(
            haptics: SilentTestHaptics(),
            localize: { key in
                key == "island.widget.plugin.system" ? "System" : key
            },
            onOpenHub: {},
            onOpenSettings: {}
        )
        defer { host.shutDown() }

        host.resolvePluginDisplayName = { pluginID in
            switch pluginID {
            case "builtin.system": return "System"
            case "builtin.calendar": return "Calendar"
            default: return pluginID
            }
        }
        host.onRenderIslandWidget = { _, widgetID, size, mode, isCompartment in
            JadeDeclarativeViewSnapshot(
                title: widgetID,
                subtitle: "\(size.rawValue)-\(mode.rawValue)-\(isCompartment)",
                iconName: "calendar",
                nodes: [.text(id: "t", content: "\(size.rawValue):\(mode.rawValue)", style: .caption)],
                revision: 1
            )
        }
        host.updateRegisteredIslandWidgets([
            IslandWidgetDescriptor(
                id: CalendarPlugin.widgetID,
                pluginID: CalendarPlugin.pluginID,
                displayNameKey: "calendar.widget.title",
                iconName: "calendar",
                supportedSizes: [.small1x1, .wide2x1, .tall1x2, .canvas2x2],
                defaultSize: .wide2x1
            )
        ])

        let groups = host.islandWidgetPluginGroups
        XCTAssertEqual(groups.map(\.id), ["builtin.system", CalendarPlugin.pluginID])
        XCTAssertEqual(groups.first?.displayName, "System")
        XCTAssertEqual(groups.first?.widgets.count, IslandSystemWidgetID.allCases.count)

        host.setBentoEditing(true)
        XCTAssertEqual(host.selectedGalleryPluginID, "builtin.system")

        host.selectGalleryPlugin(CalendarPlugin.pluginID)
        XCTAssertEqual(host.selectedGalleryPluginID, CalendarPlugin.pluginID)

        // Trigger both preview and live snapshot caches for distinct sizes and verify zero collision.
        host.refreshSingleGalleryPreviewSnapshot(
            descriptor: groups[1].widgets[0],
            size: .tall1x2
        )
        host.refreshSingleGalleryPreviewSnapshot(
            descriptor: groups[1].widgets[0],
            size: .small1x1
        )
        try await Task.sleep(for: .milliseconds(80))

        let previewTall = host.widgetSnapshot(
            widgetID: CalendarPlugin.widgetID,
            size: .tall1x2,
            mode: .preview,
            isCompartment: false
        )
        let previewSmall = host.widgetSnapshot(
            widgetID: CalendarPlugin.widgetID,
            size: .small1x1,
            mode: .preview,
            isCompartment: false
        )
        let liveTall = host.widgetSnapshot(
            widgetID: CalendarPlugin.widgetID,
            size: .tall1x2,
            mode: .live,
            isCompartment: false
        )
        XCTAssertEqual(previewTall?.subtitle, "tall1x2-preview-false")
        XCTAssertEqual(previewSmall?.subtitle, "small1x1-preview-false")
        XCTAssertNil(liveTall, "Preview snapshot cache must not leak into live cache key")
    }

    func testMediaRemoteBridgeSnapshotDecodingLiveElapsedAndFiltering() throws {
        // 1. Valid NetEase Cloud Music NDJSON snapshot decodes every field accurately.
        let baseEpoch: Double = 1_765_000_000.0
        let payload: [String: Any] = [
            "type": "snapshot",
            "ok": true,
            "hasInfo": true,
            "isPlaying": true,
            "bundleIdentifier": "com.netease.163music",
            "appName": "网易云音乐",
            "title": "兰亭序",
            "artist": "周杰伦",
            "album": "魔杰座",
            "duration": 253.5,
            "elapsedTime": 40.0,
            "playbackRate": 1.0,
            "timestampEpoch": baseEpoch,
            "emittedAtEpoch": baseEpoch + 0.1,
            "artworkByteCount": 128,
            "artworkHash": "fnv1a64:0123456789abcdef:128",
            "artworkBase64": "AAAA"
        ]
        let lineData = try JSONSerialization.data(withJSONObject: payload)
        let decoded = try XCTUnwrap(MediaRemoteBridgeSnapshot.decode(jsonLine: lineData))
        XCTAssertTrue(decoded.hasUsableTrackMetadata)
        XCTAssertTrue(decoded.isPlaying)
        XCTAssertEqual(decoded.bundleIdentifier, "com.netease.163music")
        XCTAssertEqual(decoded.title, "兰亭序")
        XCTAssertEqual(decoded.artist, "周杰伦")
        XCTAssertEqual(decoded.album, "魔杰座")
        XCTAssertEqual(decoded.duration ?? 0, 253.5, accuracy: 0.01)
        XCTAssertEqual(decoded.artworkHash, "fnv1a64:0123456789abcdef:128")
        XCTAssertEqual(decoded.artworkBase64, "AAAA")

        // Playing wall-clock progression advances elapsed time and clamps at duration.
        let atPlus12 = Date(timeIntervalSince1970: baseEpoch + 12.5)
        XCTAssertEqual(decoded.liveElapsedSeconds(at: atPlus12) ?? -1, 52.5, accuracy: 0.01)
        let pastEnd = Date(timeIntervalSince1970: baseEpoch + 999.0)
        XCTAssertEqual(decoded.liveElapsedSeconds(at: pastEnd) ?? -1, 253.5, accuracy: 0.01)

        // Paused track freezes elapsed time instead of advancing with wall clock.
        let paused = MediaRemoteBridgeSnapshot(
            hasInfo: true,
            isPlaying: false,
            bundleIdentifier: "com.netease.163music",
            appName: "网易云音乐",
            title: "兰亭序",
            artist: "周杰伦",
            duration: 253.5,
            elapsedTime: 40.0,
            playbackRate: 0.0,
            timestampEpoch: baseEpoch
        )
        XCTAssertEqual(paused.liveElapsedSeconds(at: atPlus12) ?? -1, 40.0, accuracy: 0.01)

        // 2. Non-snapshot lines (`ack`, `error`) and malformed payloads are ignored.
        let ackData = Data(#"{"type":"ack","ok":true,"action":"send","accepted":true}"#.utf8)
        let errData = Data(#"{"type":"error","ok":false,"error":"mediaremote_unavailable"}"#.utf8)
        XCTAssertNil(MediaRemoteBridgeSnapshot.decode(jsonLine: ackData))
        XCTAssertNil(MediaRemoteBridgeSnapshot.decode(jsonLine: errData))
        XCTAssertNil(MediaRemoteBridgeSnapshot.decode(jsonLine: Data("not-json".utf8)))
    }

    func testQingyinSystemProviderUsesIsolatedMediaRemoteBridgeAndGracefullyFallsBack() async throws {
        actor MockMediaRemoteBridge: MediaRemoteBridgeServing {
            var snapshot: MediaRemoteBridgeSnapshot?
            var isAvailable = true
            var sentCommands: [MediaTransportCommand] = []
            var soughtSeconds: [Double] = []
            var stopCount = 0
            private var handler: (@Sendable (MediaRemoteBridgeSnapshot) -> Void)?

            func setSnapshot(_ next: MediaRemoteBridgeSnapshot?) {
                snapshot = next
            }
            func setAvailable(_ next: Bool) {
                isAvailable = next
            }
            func setSnapshotHandler(_ handler: (@Sendable (MediaRemoteBridgeSnapshot) -> Void)?) async {
                self.handler = handler
            }
            func ensureActive() async -> Bool { isAvailable }
            func latestSnapshot(requestIfCold: Bool) async -> MediaRemoteBridgeSnapshot? {
                isAvailable ? snapshot : nil
            }
            func sendTransport(_ command: MediaTransportCommand) async -> Bool {
                guard isAvailable else { return false }
                sentCommands.append(command)
                return true
            }
            func seek(toSeconds seconds: Double) async -> Bool {
                guard isAvailable else { return false }
                soughtSeconds.append(seconds)
                return true
            }
            func scheduleIdleTeardown(afterSeconds: TimeInterval) async {}
            func cancelIdleTeardown() async {}
            func stop() async { stopCount += 1 }
            func emitPush(_ snap: MediaRemoteBridgeSnapshot) {
                snapshot = snap
                handler?(snap)
            }
        }

        // Generate a valid tiny PNG artwork payload in memory to verify native artwork thumbnail pipeline.
        let ctx = try XCTUnwrap(CGContext(
            data: nil, width: 16, height: 16, bitsPerComponent: 8, bytesPerRow: 16 * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        ctx.setFillColor(CGColor(red: 0.12, green: 0.62, blue: 0.50, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: 16, height: 16))
        let cgImg = try XCTUnwrap(ctx.makeImage())
        let pngOut = NSMutableData()
        let dest = try XCTUnwrap(CGImageDestinationCreateWithData(pngOut, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(dest, cgImg, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        let pngBase64 = (pngOut as Data).base64EncodedString()

        let mockBridge = MockMediaRemoteBridge()
        let nowEpoch = Date().timeIntervalSince1970
        let netEaseSnap = MediaRemoteBridgeSnapshot(
            hasInfo: true,
            isPlaying: true,
            bundleIdentifier: "com.netease.163music",
            appName: "网易云音乐",
            title: "青花瓷",
            artist: "周杰伦",
            album: "我很忙",
            duration: 239.0,
            elapsedTime: 60.0,
            playbackRate: 1.0,
            timestampEpoch: nowEpoch,
            emittedAtEpoch: nowEpoch,
            artworkByteCount: pngOut.length,
            artworkHash: "fnv1a64:test-qinghuaci:\(pngOut.length)",
            artworkBase64: pngBase64
        )
        await mockBridge.setSnapshot(netEaseSnap)

        let provider = SystemMediaControlProvider(
            mediaRemoteBridge: mockBridge,
            runningBundleChecker: { $0 == "com.netease.163music" },
            activeCoreSourcesProvider: { [] }
        )

        // 1. Live snapshot resolves full metadata, native artwork thumbnail, exact duration & seek support.
        let snap = await provider.currentSnapshot(preferredPlayer: nil)
        XCTAssertEqual(snap.state, .playing)
        XCTAssertEqual(snap.trackTitle, "青花瓷")
        XCTAssertEqual(snap.artist, "周杰伦")
        XCTAssertEqual(snap.album, "我很忙")
        XCTAssertEqual(snap.sourceBundleID, "com.netease.163music")
        XCTAssertEqual(snap.duration ?? 0, 239.0, accuracy: 0.1)
        XCTAssertGreaterThanOrEqual(snap.position ?? 0, 59.5)
        XCTAssertTrue(snap.supportsSeek)
        XCTAssertTrue(snap.supportsTransport)
        XCTAssertNotNil(snap.artworkBase64, "Native MediaRemote artwork must be thumbnailed and surfaced")
        XCTAssertNotNil(snap.artworkDominantHex, "Artwork accent hex should be extracted from native cover")

        // 2. Transport & seek commands route directly to the isolated MediaRemote bridge.
        _ = await provider.perform(.nextTrack, preferredPlayer: nil)
        _ = await provider.seek(toFraction: 0.5, preferredPlayer: nil)
        let commands = await mockBridge.sentCommands
        let seeks = await mockBridge.soughtSeconds
        XCTAssertEqual(commands, [.nextTrack])
        XCTAssertEqual(seeks.count, 1)
        XCTAssertEqual(seeks[0], 119.5, accuracy: 0.5)

        // 3. Graceful fallback when bridge becomes unavailable (e.g., future macOS restriction).
        await mockBridge.setAvailable(false)
        await mockBridge.setSnapshot(nil)
        await provider.stopObserving()
        let stops = await mockBridge.stopCount
        XCTAssertEqual(stops, 1)
    }

    func testQingyinSystemProviderClearsStalePlaybackWhenPlayerTerminates() async throws {
        actor StaleBridgeMock: MediaRemoteBridgeServing {
            var snapshot: MediaRemoteBridgeSnapshot?
            var invalidatedBundles: [String] = []
            func setSnapshot(_ next: MediaRemoteBridgeSnapshot?) { snapshot = next }
            func setSnapshotHandler(_ handler: (@Sendable (MediaRemoteBridgeSnapshot) -> Void)?) async {}
            func ensureActive() async -> Bool { true }
            func latestSnapshot(requestIfCold: Bool) async -> MediaRemoteBridgeSnapshot? { snapshot }
            func sendTransport(_ command: MediaTransportCommand) async -> Bool { true }
            func seek(toSeconds seconds: Double) async -> Bool { true }
            func scheduleIdleTeardown(afterSeconds: TimeInterval) async {}
            func cancelIdleTeardown() async {}
            func stop() async { snapshot = nil }
            func invalidateCachedSnapshot(forBundleIdentifier bundleIdentifier: String) async {
                invalidatedBundles.append(bundleIdentifier)
                if snapshot?.bundleIdentifier == bundleIdentifier {
                    snapshot = nil
                }
            }
        }

        final class RunningBox: @unchecked Sendable {
            private let lock = NSLock()
            private var running = true
            var isRunning: Bool {
                get { lock.withLock { running } }
                set { lock.withLock { running = newValue } }
            }
        }

        let runningBox = RunningBox()
        let mockBridge = StaleBridgeMock()
        let nowEpoch = Date().timeIntervalSince1970
        let playingSnap = MediaRemoteBridgeSnapshot(
            hasInfo: true,
            isPlaying: true,
            bundleIdentifier: "com.netease.163music",
            appName: "网易云音乐",
            title: "兰亭序",
            artist: "周杰伦",
            album: "魔杰座",
            duration: 253.0,
            elapsedTime: 42.0,
            playbackRate: 1.0,
            timestampEpoch: nowEpoch,
            emittedAtEpoch: nowEpoch,
            artworkByteCount: 0,
            artworkHash: "",
            artworkBase64: nil
        )
        await mockBridge.setSnapshot(playingSnap)

        let provider = SystemMediaControlProvider(
            mediaRemoteBridge: mockBridge,
            runningBundleChecker: { bundleID in
                bundleID == "com.netease.163music" && runningBox.isRunning
            },
            activeCoreSourcesProvider: { [] }
        )

        let live = await provider.currentSnapshot(preferredPlayer: nil)
        XCTAssertEqual(live.state, .playing)
        XCTAssertEqual(live.sourceBundleID, "com.netease.163music")

        // Simulate the music player quitting while MediaRemote still holds a stale `isPlaying: true` cache.
        runningBox.isRunning = false
        await provider.handleApplicationTerminated(bundleIdentifier: "com.netease.163music")
        let invalidated = await mockBridge.invalidatedBundles
        XCTAssertTrue(invalidated.contains("com.netease.163music"))

        let afterQuit = await provider.currentSnapshot(preferredPlayer: nil)
        XCTAssertFalse(afterQuit.isPlaying, "Stale MediaRemote playback must clear immediately after the player exits")
    }

    @MainActor
    func testFlowDeckAllSizesFitInsetBoundsAndCompartmentRendering() async throws {
        let blobStore = try ManagedBlobStore(mode: .memoryOnly)
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobStore)
        let tasks = TaskEngine()
        let orchestrator = WorkflowOrchestrator(
            repository: repo,
            store: WorkflowPersistenceStore(mode: .ephemeral),
            taskEngine: tasks
        )
        let flowPlugin = FlowPlugin(
            runner: FlowPresetRunner(repository: repo, taskEngine: tasks),
            orchestrator: orchestrator
        )

        // Clear seeded starter workflows so we exercise true empty-store preview and live empty state.
        orchestrator.workflows = []

        // 1. Empty orchestrator in .preview mode produces localized preview FlowDeck items.
        let emptyPreview = await flowPlugin.renderIslandWidget(
            widgetID: "builtin.flow.quickRuns",
            size: .wide2x1,
            mode: .preview,
            isCompartment: false,
            fieldValues: [:]
        )
        guard case .flowDeck(_, let previewModel) = emptyPreview.nodes.first else {
            return XCTFail("Expected .flowDeck node for FlowPlugin preview")
        }
        XCTAssertEqual(previewModel.layout, .wide2x1)
        XCTAssertEqual(previewModel.status, .active)
        XCTAssertEqual(previewModel.items.count, 4)
        XCTAssertEqual(previewModel.items.first?.name, "island.widget.flowQuickRuns.preview.ocr")
        XCTAssertEqual(previewModel.items.first?.stepIconNames, ["ocr", "textClean", "export"])

        // 2. Empty orchestrator in .live mode emits .empty status.
        let emptyLive = await flowPlugin.renderIslandWidget(
            widgetID: "builtin.flow.quickRuns",
            size: .small1x1,
            mode: .live,
            isCompartment: false,
            fieldValues: [:]
        )
        guard case .flowDeck(_, let emptyLiveModel) = emptyLive.nodes.first else {
            return XCTFail("Expected .flowDeck node for empty live FlowPlugin")
        }
        XCTAssertEqual(emptyLiveModel.status, .empty)
        XCTAssertTrue(emptyLiveModel.items.isEmpty)

        // 3. Populate dense multi-step workflows (including pinned priority) and verify pipeline extraction.
        let wfPinned = SerialWorkflowDefinition(
            name: "截屏识字并清洗复制到剪贴板",
            steps: [
                WorkflowStep(kind: .ocrExtract(languages: [.zhHans, .enUS], cleanLineWraps: true)),
                WorkflowStep(kind: .cleanText(mergeLineWraps: true, trimWhitespace: true, collapseBlankLines: true)),
                WorkflowStep(kind: .onDeviceAI(task: .summarize, instruction: "", outputFormat: .json)),
                WorkflowStep(kind: .deliverOutput(copyTextToPasteboard: true, saveToDesk: true, exportDirectoryPath: nil))
            ],
            isPinned: true,
            iconName: "ocr"
        )
        let wfImage = SerialWorkflowDefinition(
            name: "HEIC Compact & Archive Bundle",
            steps: [
                WorkflowStep(kind: .convertImage(format: .heic, compressionQuality: 0.8, maxPixelDimension: 1920, stripMetadata: true)),
                WorkflowStep(kind: .bundleZip(archiveBaseName: "Export")),
                WorkflowStep(kind: .deliverOutput(copyTextToPasteboard: false, saveToDesk: true, exportDirectoryPath: nil))
            ],
            iconName: "convert"
        )
        let wfRename = SerialWorkflowDefinition(
            name: "批量规范命名归档",
            steps: [
                WorkflowStep(kind: .renamePattern(template: "weave_{index}")),
                WorkflowStep(kind: .bundleZip(archiveBaseName: "Batch"))
            ],
            iconName: "archive"
        )
        let wfClean = SerialWorkflowDefinition(
            name: "Markdown Clean & Export",
            steps: [
                WorkflowStep(kind: .cleanText(mergeLineWraps: true, trimWhitespace: true, collapseBlankLines: true)),
                WorkflowStep(kind: .deliverOutput(copyTextToPasteboard: true, saveToDesk: false, exportDirectoryPath: nil))
            ],
            iconName: "textClean"
        )
        orchestrator.saveWorkflow(wfImage)
        orchestrator.saveWorkflow(wfRename)
        orchestrator.saveWorkflow(wfClean)
        orchestrator.saveWorkflow(wfPinned)

        let compSnap = await flowPlugin.renderIslandWidget(
            widgetID: "builtin.flow.quickRuns",
            size: .wide2x1,
            mode: .live,
            isCompartment: true,
            fieldValues: [:]
        )
        guard case .flowDeck(_, let compModel) = compSnap.nodes.first else {
            return XCTFail("Expected .flowDeck node for FlowPlugin compartment")
        }
        XCTAssertEqual(compModel.layout, .compartment)
        XCTAssertEqual(compModel.items.first?.name, wfPinned.name, "Pinned workflows should surface first")
        XCTAssertEqual(compModel.items.first?.stepCount, 4)
        XCTAssertEqual(compModel.items.first?.stepIconNames, ["ocr", "textClean", "aiSpark", "export"])

        // 4. Verify zero-overflow intrinsic bounds across all 4 Bento footprints (standard & Smart Stack narrow) + empty state.
        for size in IslandWidgetSize.allCases {
            let liveSnap = await flowPlugin.renderIslandWidget(
                widgetID: "builtin.flow.quickRuns",
                size: size,
                mode: .live,
                isCompartment: false,
                fieldValues: [:]
            )
            guard case .flowDeck(_, let liveModel) = liveSnap.nodes.first else {
                return XCTFail("Expected .flowDeck for \(size.rawValue)")
            }
            let emptyModel = JadeFlowDeckModel(
                layout: liveModel.layout,
                status: .empty,
                title: liveModel.title,
                items: [],
                totalCount: 0,
                openStudioActionID: "openStudio",
                isPreviewMode: false
            )

            let frameSize = CGSize(
                width: CGFloat(size.columnSpan) * CGFloat(IslandBentoGridSolver.unitCellWidth)
                    + CGFloat(max(0, size.columnSpan - 1)) * CGFloat(IslandBentoGridSolver.columnSpacing),
                height: CGFloat(size.rowSpan) * CGFloat(IslandBentoGridSolver.unitCellHeight)
                    + CGFloat(max(0, size.rowSpan - 1)) * CGFloat(IslandBentoGridSolver.rowSpacing)
            )
            let widthVariants: [(label: String, innerWidth: CGFloat)] = [
                ("bento", frameSize.width - 24),
                ("smartStack", frameSize.width - 24 - 7)
            ]
            let innerHeight = frameSize.height - 20

            for (variantLabel, innerWidth) in widthVariants {
                for (stateLabel, modelToCheck) in [("populated", liveModel), ("empty", emptyModel)] {
                    let view = JadeObsidianFlowDeckView(
                        pluginID: FlowPlugin.pluginID,
                        surfaceID: "builtin.flow.quickRuns",
                        model: modelToCheck,
                        resolveText: { key in
                            switch key {
                            case "island.widget.flowQuickRuns.title": "快捷织流"
                            case "island.widget.flowQuickRuns.studioShort": "织流工坊"
                            case "island.widget.flowQuickRuns.empty": "暂无可执行织流"
                            case "island.widget.flowQuickRuns.stepsFormat": "%lld 步"
                            case "island.widget.flowQuickRuns.running": "运行中"
                            case "plugin.flow.cmd.openStudio": "打开织流工坊"
                            default: key
                            }
                        },
                        onAction: { _ in }
                    )
                    .frame(width: innerWidth, alignment: .topLeading)
                    .environment(\.jadeSurfacePalette, .obsidianGold)

                    let hosting = NSHostingView(rootView: view)
                    hosting.sizingOptions = [.intrinsicContentSize]
                    hosting.frame = CGRect(origin: .zero, size: CGSize(width: innerWidth, height: innerHeight))
                    hosting.layoutSubtreeIfNeeded()

                    XCTAssertLessThanOrEqual(
                        hosting.fittingSize.width,
                        innerWidth + 0.5,
                        "FlowDeck \(size.rawValue) [\(variantLabel)/\(stateLabel)] min width \(hosting.fittingSize.width) must not exceed \(innerWidth)"
                    )
                    XCTAssertLessThanOrEqual(
                        hosting.fittingSize.height,
                        innerHeight + 0.5,
                        "FlowDeck \(size.rawValue) [\(variantLabel)/\(stateLabel)] min height \(hosting.fittingSize.height) must not exceed \(innerHeight)"
                    )
                }
            }
        }

        // 5. Compartment renders cleanly at standard width without horizontal overflow.
        let compView = JadeObsidianFlowDeckView(
            pluginID: FlowPlugin.pluginID,
            surfaceID: "builtin.flow.quickRuns",
            model: compModel,
            resolveText: { $0 == "island.widget.flowQuickRuns.stepsFormat" ? "%lld 步" : $0 },
            onAction: { _ in }
        )
        .frame(width: 416, alignment: .topLeading)
        .environment(\.jadeSurfacePalette, .obsidianGold)
        let compHosting = NSHostingView(rootView: compView)
        compHosting.sizingOptions = [.intrinsicContentSize]
        compHosting.frame = CGRect(origin: .zero, size: CGSize(width: 416, height: 240))
        compHosting.layoutSubtreeIfNeeded()
        XCTAssertLessThanOrEqual(compHosting.fittingSize.width, 416.5)
        XCTAssertGreaterThan(compHosting.fittingSize.height, 80)
    }

    @MainActor
    func testCalendarSettingsEnglishLunarResetPreviewAllDaySchemaAndCacheInvalidation() async throws {
        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = TimeZone(secondsFromGMT: 0)!
        let frozenCal = utcCal
        let fixedNow = try XCTUnwrap(frozenCal.date(from: DateComponents(year: 2026, month: 12, day: 12, hour: 10, minute: 0)))

        let provider = MockCalendarEventProvider(
            state: .authorized,
            events: [
                CalendarAgendaItem(
                    id: "ev-en-1",
                    title: "Standup",
                    startDate: fixedNow.addingTimeInterval(30 * 60),
                    endDate: fixedNow.addingTimeInterval(60 * 60),
                    calendarTitle: "Work"
                )
            ]
        )
        let plugin = CalendarPlugin(
            provider: provider,
            hostActions: CalendarPluginHostActions(
                isMistEnabled: { false },
                localize: { key in
                    switch key {
                    case "calendar.widget.title": return "Calendar"
                    case "calendar.action.today": return "Today"
                    case "calendar.badge.now": return "Live"
                    case "calendar.allDay": return "All Day"
                    default: return key
                    }
                }
            ),
            nowProvider: { fixedNow },
            calendarProvider: { frozenCal }
        )

        // 1. Declarative schema exposes only the 3 active settings (no redundant hidden permissionLink field).
        guard case .declarative(let schema) = plugin.settingsDescriptor.presentation else {
            return XCTFail("Expected declarative schema for CalendarPlugin")
        }
        let fieldIDs = schema.sections.flatMap(\.fields).map(\.id)
        XCTAssertEqual(fieldIDs, ["includeAllDayEvents", "showLunarDate", "lookaheadHours"])

        let ctx = PluginContext(
            pluginID: CalendarPlugin.pluginID,
            grantedCapabilities: [.pasteboardWrite],
            optionalGrantedCapabilities: [.calendarRead],
            kernelVersion: SemanticVersion(major: 1, minor: 0, patch: 0),
            services: nil
        )
        try await plugin.activate(context: ctx)

        // 2. English UI honors showLunarDate toggle ON and OFF (no longer silently disabled in English).
        let enLunarOnSnap = await plugin.renderIslandWidget(
            widgetID: CalendarPlugin.widgetID,
            size: .canvas2x2,
            mode: .live,
            isCompartment: true,
            fieldValues: [:]
        )
        guard case .calendarDeck(_, let enLunarOn) = enLunarOnSnap.nodes.first else {
            return XCTFail("Expected .calendarDeck node")
        }
        XCTAssertNotNil(enLunarOn.lunarSubtitle)
        XCTAssertNotNil(enLunarOn.todayLunarShort)
        XCTAssertNotNil(enLunarOn.selectedDayLunar)
        XCTAssertTrue(enLunarOn.dayCells.contains(where: { $0.lunarShort != nil }))

        await plugin.handleSettingChanged(key: "showLunarDate", value: .bool(false))
        let enLunarOffSnap = await plugin.renderIslandWidget(
            widgetID: CalendarPlugin.widgetID,
            size: .canvas2x2,
            mode: .live,
            isCompartment: true,
            fieldValues: [:]
        )
        guard case .calendarDeck(_, let enLunarOff) = enLunarOffSnap.nodes.first else {
            return XCTFail("Expected .calendarDeck node")
        }
        XCTAssertNil(enLunarOff.lunarSubtitle)
        XCTAssertNil(enLunarOff.todayLunarShort)
        XCTAssertNil(enLunarOff.selectedDayLunar)
        XCTAssertTrue(enLunarOff.dayCells.allSatisfy { $0.lunarShort == nil })

        // 3. Resetting lookaheadHours to nil falls back to default 24h instead of retaining stale value.
        await plugin.handleSettingChanged(key: "lookaheadHours", value: .string("48"))
        let diag48 = await plugin.diagnosticMetrics()
        XCTAssertEqual(diag48["lookaheadHours"], "48")

        await plugin.handleSettingChanged(key: "lookaheadHours", value: nil)
        let diagReset = await plugin.diagnosticMetrics()
        XCTAssertEqual(diagReset["lookaheadHours"], "24")

        // 4. Preview mode respects includeAllDayEvents toggle.
        let previewAllDayOnSnap = await plugin.renderIslandWidget(
            widgetID: CalendarPlugin.widgetID,
            size: .wide2x1,
            mode: .preview,
            isCompartment: false,
            fieldValues: [:]
        )
        guard case .calendarDeck(_, let previewAllDayOn) = previewAllDayOnSnap.nodes.first else {
            return XCTFail("Expected .calendarDeck preview node")
        }
        XCTAssertTrue(previewAllDayOn.events.contains(where: { $0.isAllDay }))

        await plugin.handleSettingChanged(key: "includeAllDayEvents", value: .bool(false))
        let previewAllDayOffSnap = await plugin.renderIslandWidget(
            widgetID: CalendarPlugin.widgetID,
            size: .wide2x1,
            mode: .preview,
            isCompartment: false,
            fieldValues: [:]
        )
        guard case .calendarDeck(_, let previewAllDayOff) = previewAllDayOffSnap.nodes.first else {
            return XCTFail("Expected .calendarDeck preview node")
        }
        XCTAssertFalse(previewAllDayOff.events.contains(where: { $0.isAllDay }))

        // 5. deactivate() clears transient navigation state so reactivation returns to today.
        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: CalendarPlugin.pluginID,
                surfaceID: CalendarPlugin.widgetID,
                actionID: "calendar.selectDay.2026-12-20"
            ),
            widgetID: CalendarPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        await plugin.deactivate()
        try await plugin.activate(context: ctx)
        let afterReactivateSnap = await plugin.renderIslandWidget(
            widgetID: CalendarPlugin.widgetID,
            size: .canvas2x2,
            mode: .live,
            isCompartment: true,
            fieldValues: [:]
        )
        guard case .calendarDeck(_, let afterReactivate) = afterReactivateSnap.nodes.first else {
            return XCTFail("Expected .calendarDeck after reactivation")
        }
        XCTAssertTrue(afterReactivate.isViewingToday)

        // 6. Permission grant cache invalidation evicts inactive unauthorized Calendar snapshots.
        let host = IslandStageHost(
            haptics: SilentTestHaptics(),
            localize: { $0 },
            onOpenHub: {},
            onOpenSettings: {}
        )
        defer { host.shutDown() }

        await provider.setState(.notDetermined)
        let descriptor = try XCTUnwrap(plugin.islandWidgets.first)
        host.updateRegisteredIslandWidgets([descriptor])
        var prefs = IslandPreferences.defaults
        prefs.widgetPlacements = [
            IslandWidgetPlacementConfig(
                widgetID: CalendarPlugin.widgetID,
                pluginID: CalendarPlugin.pluginID,
                enabled: true,
                size: .wide2x1,
                showInHub: true,
                showAsCompartment: true
            )
        ]
        host.applyIslandPreferences(prefs)
        host.onRenderIslandWidget = { _, widgetID, size, mode, isCompartment in
            await plugin.renderIslandWidget(
                widgetID: widgetID,
                size: size,
                mode: mode,
                isCompartment: isCompartment,
                fieldValues: [:]
            )
        }

        // Prime both compartment and Bento hub caches while unauthorized.
        host.selectPluginCompartment(CalendarPlugin.widgetID)
        await host.refreshActiveIslandWidgetSnapshotsNow()
        let unauthComp = host.widgetSnapshot(widgetID: CalendarPlugin.widgetID, size: .wide2x1, mode: .live, isCompartment: true)
        XCTAssertEqual(unauthComp?.subtitle, "calendar.status.needsAccess")

        host.selectCompartment(.hub)
        await host.refreshActiveIslandWidgetSnapshotsNow()
        let unauthHub = host.widgetSnapshot(widgetID: CalendarPlugin.widgetID, size: .wide2x1, mode: .live, isCompartment: false)
        XCTAssertEqual(unauthHub?.subtitle, "calendar.status.needsAccess")

        // Grant permission and invalidate Calendar caches: active hub refreshes to authorized, inactive compartment cache is evicted.
        await provider.setState(.authorized)
        await host.invalidateAndRefreshWidgetSnapshots(forPluginID: CalendarPlugin.pluginID)

        let authHub = host.widgetSnapshot(widgetID: CalendarPlugin.widgetID, size: .wide2x1, mode: .live, isCompartment: false)
        XCTAssertNotEqual(authHub?.subtitle, "calendar.status.needsAccess")
        let staleComp = host.widgetSnapshot(widgetID: CalendarPlugin.widgetID, size: .wide2x1, mode: .live, isCompartment: true)
        XCTAssertNil(staleComp, "Inactive unauthorized compartment snapshot must be evicted when Calendar permission is granted")
    }
}
