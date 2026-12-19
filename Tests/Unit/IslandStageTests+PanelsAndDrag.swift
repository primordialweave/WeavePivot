import AppKit
import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
import XCTest
@testable import WeavePluginKit
@testable import WeaveKernelCore
@testable import WeaveServices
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
    func testNotchedIslandCollarStaysAtScreenTopWhenCompartmentCanvasGrows() throws {
        _ = NSApplication.shared
        let screen = notchedScreen(midXHalfPoint: true)
        let initial = try XCTUnwrap(IslandLayoutEngine.layout(
            state: .expanded, on: screen, expandedContent: .activity(taskCount: 0, hasActiveQueue: false)
        ))
        let tallPlugin = try XCTUnwrap(IslandLayoutEngine.layout(
            state: .expanded, on: screen, expandedContent: .plugin(preferredWidth: 548, preferredHeight: 360)
        ))
        // Tall plugin compartments fit inside the invariant elastic baseline canvas without resizing `IslandPanel`;
        // opening the below-Island widget drawer (`hasWidgetDrawer: true`) grows `panelFrame.height`.
        XCTAssertEqual(tallPlugin.panelFrame.height, initial.panelFrame.height, accuracy: 0.01)
        let taller = try XCTUnwrap(IslandLayoutEngine.layout(
            state: .expanded, on: screen, expandedContent: .modularBento(solution: .empty, hasWidgetDrawer: true)
        ))
        XCTAssertGreaterThan(taller.panelFrame.height, initial.panelFrame.height)

        let host = IslandStageHost(localize: { $0 }, onOpenHub: {}, onOpenSettings: {})
        host.context.state = .expanded
        host.layout = initial
        host.reduceMotion = true
        host.reduceTransparency = true
        host.islandPreferences.companionMode = .classic

        let panel = IslandPanel(frame: initial.panelFrame)
        defer { panel.orderOut(nil) }
        let container = IslandHostContainerView(
            rootView: AnyView(IslandStageView(host: host)), callbacks: IslandPanelCallbacks()
        )
        panel.contentView = container
        container.layoutSubtreeIfNeeded()

        // Model the intermediate frame: AppKit has resized, while the silhouette is still at its old size.
        panel.setFrame(taller.panelFrame, display: false)
        container.layoutSubtreeIfNeeded()
        XCTAssertEqual(panel.frame.maxY, screen.screenFrame.maxY, accuracy: 0.01)
        XCTAssertEqual(container.bounds.height, taller.panelFrame.height, accuracy: 0.01)

        let bitmap = try XCTUnwrap(container.bitmapImageRepForCachingDisplay(in: container.bounds))
        container.cacheDisplay(in: container.bounds, to: bitmap)
        let collar = try XCTUnwrap(bitmap.colorAt(x: bitmap.pixelsWide / 2, y: 1)?.usingColorSpace(.sRGB))
        XCTAssertGreaterThanOrEqual(collar.alphaComponent, 0.99)
        XCTAssertLessThanOrEqual(max(collar.redComponent, collar.greenComponent, collar.blueComponent), 0.01)
    }

    @MainActor
    func testWeaveWeftTakeDownAndUndoPreserveManagedPayloadAndDeskScope() async throws {
        let blobStore = try ManagedBlobStore(mode: .memoryOnly)
        let repository = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobStore)
        let blobID = UUID()
        let richText = Data(#"{\rtf1\ansi Weft regression}"#.utf8)
        let fingerprint = try await repository.storeManagedBlob(id: blobID, data: richText, fileExtension: "rtf")
        let managed = try await repository.upsert(WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory, .deskResident],
            payloadLocation: .managedBlob(blobID: blobID, fileExtension: "rtf"),
            plainText: "Weft regression",
            contentFingerprint: fingerprint,
            byteCount: Int64(richText.count)
        ))
        let external = try await repository.upsert(WeaveAsset(
            kind: .file,
            scopes: [.deskResident],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/synthetic/reference.txt"),
            contentFingerprint: "weft-external-reference"
        ))

        let host = WeaveWeftHost()
        host.updateAssets([managed, external])
        host.handleCardClick(managed, shiftHeld: true)
        host.handleCardClick(external, shiftHeld: true)
        host.takeDown(managed)

        let persistedWhileHidden = try await repository.query(AssetQuery(scope: .deskResident))
        let payloadWhileHidden = try await repository.readManagedBlob(id: blobID, fileExtension: "rtf")
        XCTAssertEqual(Set(persistedWhileHidden.map(\.id)), [managed.id, external.id])
        XCTAssertEqual(persistedWhileHidden.first(where: { $0.id == managed.id })?.scopes, managed.scopes)
        XCTAssertEqual(payloadWhileHidden, richText)
        XCTAssertEqual(host.hiddenFromWeftIDs, [managed.id, external.id])
        XCTAssertTrue(host.selectedIDs.isEmpty)
        host.updateAssets(persistedWhileHidden)
        XCTAssertTrue(host.displayedItems.isEmpty)

        XCTAssertTrue(host.undoLastAction())
        XCTAssertFalse(host.undoLastAction())
        XCTAssertEqual(Set(host.displayedItems.map(\.id)), [managed.id, external.id])
        let payloadAfterUndo = try await repository.readManagedBlob(id: blobID, fileExtension: "rtf")
        XCTAssertEqual(payloadAfterUndo, richText)
    }

    @MainActor
    func testJadePinOverlayManagerSupportsImageAndSelectableTextHold() {
        @MainActor final class HoldBox {
            var observedSets: [Set<UUID>] = []
        }
        let box = HoldBox()
        let manager = JadePinOverlayManager()
        manager.onHeldAssetIDsChanged = { ids in
            box.observedSets.append(ids)
        }

        let imageID = UUID()
        let textID = UUID()
        let sampleImage = NSImage(size: NSSize(width: 240, height: 160))

        manager.pin(assetID: imageID, payload: .image(sampleImage), presentWindow: false)
        manager.pin(assetID: textID, payload: .text(title: "Snippet", body: "let jade = true", onCopy: { _ in }), presentWindow: false)

        XCTAssertEqual(manager.count, 2)
        XCTAssertTrue(manager.isHeld(imageID))
        XCTAssertTrue(manager.isHeld(textID))
        XCTAssertEqual(box.observedSets.last, [imageID, textID])

        // Idempotent re-pin does not duplicate windows.
        manager.pin(assetID: textID, payload: .text(title: "Snippet", body: "let jade = true", onCopy: { _ in }), presentWindow: false)
        XCTAssertEqual(manager.count, 2)

        manager.unpin(assetID: imageID)
        XCTAssertEqual(manager.heldAssetIDs, [textID])

        manager.dismissAll()
        XCTAssertEqual(manager.count, 0)
        XCTAssertEqual(box.observedSets.last, [])
    }

    func testUserSettingsPhase2GoldRimAndWeftDefaultsAndLegacyDecoding() throws {
        let defaults = UserSettings.defaults
        XCTAssertEqual(defaults.islandGoldRimStyle, .pulseOnEvent)
        XCTAssertTrue(defaults.weftHoverEnabled)
        XCTAssertFalse(defaults.weftHoverZoomEnabled)
        XCTAssertEqual(defaults.weftSize, .medium)

        // Legacy JSON missing all Phase 2 fields decodes safely with approved defaults.
        let legacyJSON = #"{"clipboardPersistenceEnabled":true,"clipboardRetentionDays":30,"clipboardMaxItems":500}"#
        let decodedLegacy = try JSONDecoder().decode(UserSettings.self, from: Data(legacyJSON.utf8))
        XCTAssertEqual(decodedLegacy.islandGoldRimStyle, .pulseOnEvent)
        XCTAssertTrue(decodedLegacy.weftHoverEnabled)
        XCTAssertFalse(decodedLegacy.weftHoverZoomEnabled)
        XCTAssertEqual(decodedLegacy.weftSize, .medium)

        var custom = UserSettings.defaults
        custom.islandGoldRimStyle = .ambientFlow
        custom.weftHoverEnabled = false
        custom.weftHoverZoomEnabled = true
        custom.weftSize = .large
        let roundTrip = try JSONDecoder().decode(UserSettings.self, from: JSONEncoder().encode(custom))
        XCTAssertEqual(roundTrip, custom)
    }

    @MainActor
    func testWeaveWeftFullScreenDetectorHandlesNotchedMacNativeFullScreenAndDesktopWindows() {
        let notchFrame = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let notchVisible = CGRect(x: 0, y: 77, width: 1512, height: 872)

        // Native macOS full-screen TextEdit on notched 14" screen has bounds (0, 33, 1512, 949) (`MT-14`).
        XCTAssertTrue(
            WeaveWeftFullScreenDetector.evaluateFullScreen(
                screenFrame: notchFrame,
                visibleFrame: notchVisible,
                safeAreaTop: 32,
                primaryScreenHeight: 982,
                axFullScreen: nil,
                frontmostWindowRects: [CGRect(x: 0, y: 33, width: 1512, height: 949)]
            )
        )
        // Authoritative AXFullScreen == true is always recognized immediately.
        XCTAssertTrue(
            WeaveWeftFullScreenDetector.evaluateFullScreen(
                screenFrame: notchFrame,
                visibleFrame: notchVisible,
                safeAreaTop: 32,
                primaryScreenHeight: 982,
                axFullScreen: true,
                frontmostWindowRects: [CGRect(x: 0, y: 33, width: 1512, height: 949)]
            )
        )
        // Standard desktop window must NOT trigger full-screen guard.
        XCTAssertFalse(
            WeaveWeftFullScreenDetector.evaluateFullScreen(
                screenFrame: notchFrame,
                visibleFrame: notchVisible,
                safeAreaTop: 32,
                primaryScreenHeight: 982,
                axFullScreen: false,
                frontmostWindowRects: [CGRect(x: 66, y: 48, width: 1380, height: 840)]
            )
        )
        // Maximized non-fullscreen window above Dock (height 872, stops above Dock) must NOT trigger full-screen guard.
        XCTAssertFalse(
            WeaveWeftFullScreenDetector.evaluateFullScreen(
                screenFrame: notchFrame,
                visibleFrame: notchVisible,
                safeAreaTop: 32,
                primaryScreenHeight: 982,
                axFullScreen: nil,
                frontmostWindowRects: [CGRect(x: 0, y: 33, width: 1512, height: 872)]
            )
        )
        // Manually zoomed non-fullscreen window when Dock is auto-hidden AND AXFullScreen explicitly reports false.
        XCTAssertFalse(
            WeaveWeftFullScreenDetector.evaluateFullScreen(
                screenFrame: notchFrame,
                visibleFrame: CGRect(x: 0, y: 0, width: 1512, height: 949),
                safeAreaTop: 32,
                primaryScreenHeight: 982,
                axFullScreen: false,
                frontmostWindowRects: [CGRect(x: 0, y: 33, width: 1512, height: 949)]
            )
        )
        // Fullscreen video player covering entire notched display (0, 0, 1512, 982) triggers even without AX.
        XCTAssertTrue(
            WeaveWeftFullScreenDetector.evaluateFullScreen(
                screenFrame: notchFrame,
                visibleFrame: notchVisible,
                safeAreaTop: 32,
                primaryScreenHeight: 982,
                axFullScreen: false,
                frontmostWindowRects: [CGRect(x: 0, y: 0, width: 1512, height: 982)]
            )
        )
        // Non-notched/external display with auto-hidden menu bar (topBarGap == 0) must NOT false-positive
        // when the frontmost window is a normal desktop window.
        let externalFrame = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let autoHiddenMenuBarVisible = CGRect(x: 0, y: 64, width: 1920, height: 1016)
        XCTAssertFalse(
            WeaveWeftFullScreenDetector.evaluateFullScreen(
                screenFrame: externalFrame,
                visibleFrame: autoHiddenMenuBarVisible,
                safeAreaTop: 0,
                primaryScreenHeight: 1080,
                axFullScreen: false,
                frontmostWindowRects: [CGRect(x: 100, y: 120, width: 1200, height: 800)]
            )
        )
        XCTAssertFalse(
            WeaveWeftFullScreenDetector.evaluateFullScreen(
                screenFrame: externalFrame,
                visibleFrame: autoHiddenMenuBarVisible,
                safeAreaTop: 0,
                primaryScreenHeight: 1080,
                axFullScreen: nil,
                frontmostWindowRects: [CGRect(x: 100, y: 120, width: 1200, height: 800)]
            )
        )
    }

    @MainActor
    func testWeaveWeftPassiveHoverAcquiresNonActivatingKeyForSpaceAndReleasesOnExit() {
        let host = WeaveWeftHost()
        let item = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("Hover Space Preview"),
            contentFingerprint: "hover-space"
        )
        host.updateAssets([item])
        // Reveal before installing panel so the panel stays unordered/invisible during unit tests.
        host.reveal(openSearch: false, ignoreFullScreenCheck: true)
        host.install(liveMonitoring: true)
        defer { host.shutDown() }

        guard let panel = NSApp.windows.first(where: { String(describing: type(of: $0)).contains("WeaveWeftPanel") }) else {
            XCTFail("Expected WeaveWeftPanel to be created")
            return
        }
        // Before hovering any card, passive panel does NOT claim key (`MT-15`).
        XCTAssertFalse(panel.canBecomeKey)

        // Hovering a hanging card enables non-activating key status so Space/Backspace reach the panel (`MT-17`).
        host.setCardHovering(item, hovering: true)
        XCTAssertTrue(panel.canBecomeKey)
        XCTAssertFalse(panel.canBecomeMain)

        // Leaving the card releases keyboard focus cleanly back to the underlying app.
        host.setCardHovering(item, hovering: false)
        XCTAssertFalse(panel.canBecomeKey)
    }

    // MARK: - Regression Tests for 2026-11-28 Hover Flicker & Island Manual Report Fixes

    func testDragApproachDetectorLatchesMouseDownBaselineAndClearsPointerInsideOnApproach() {
        // ISL-MT-13: synchronous `.leftMouseDown` latches pre-drag pasteboard count so an 8 Hz idle
        // poll cannot miss the baseline even if Finder bumps changeCount before the next poll tick.
        var detector = DragApproachDetector()
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let range: ClosedRange<CGFloat> = 462...1050

        detector.noteMouseDown(pasteboardChangeCount: 42)
        XCTAssertEqual(detector.phase, .pressed)
        XCTAssertEqual(detector.baselineChangeCount, 42)

        // Rapid second `.leftMouseDown` before an 8 Hz mouse-up poll must still latch the fresh baseline.
        detector.noteMouseDown(pasteboardChangeCount: 44)
        XCTAssertEqual(detector.phase, .pressed)
        XCTAssertEqual(detector.baselineChangeCount, 44)
        XCTAssertFalse(detector.isNear)

        // First poll arrives AFTER Finder already bumped drag pasteboard to 45 while moving near top edge.
        let signals = detector.process(
            DragSample(time: 1.0, primaryButtonDown: true, pointer: CGPoint(x: 756, y: 952), pasteboardChangeCount: 45),
            screenFrame: screen,
            horizontalRange: range,
            hasFileURL: { true }
        )
        XCTAssertEqual(detector.phase, .draggingFiles)
        XCTAssertTrue(detector.isNear)
        XCTAssertEqual(signals, [.approached])

        // ISL-MT-14: State machine clears stale `pointerInside` on `.dragApproached`, clears `isDropHovered`
        // when `.dropZoneChanged(nil)` arrives, and collapses back to `.dormant` on `.dragRetreated`.
        var ctx = IslandContext()
        ctx.pointerInside = true
        _ = IslandStateMachine.reduce(&ctx, event: .dragApproached)
        XCTAssertEqual(ctx.state, .awake)
        XCTAssertTrue(ctx.isDragMagnetActive)
        XCTAssertFalse(ctx.pointerInside)

        _ = IslandStateMachine.reduce(&ctx, event: .dropZoneChanged(.desk))
        XCTAssertTrue(ctx.isDropHovered)
        XCTAssertEqual(ctx.hoveredDropZone, .desk)

        _ = IslandStateMachine.reduce(&ctx, event: .dropZoneChanged(nil))
        XCTAssertFalse(ctx.isDropHovered)
        XCTAssertNil(ctx.hoveredDropZone)

        _ = IslandStateMachine.reduce(&ctx, event: .dragRetreated)
        XCTAssertEqual(ctx.state, .dormant)
        XCTAssertFalse(ctx.isDragMagnetActive)
        XCTAssertFalse(ctx.isDropHovered)

        // `.dragApproached` must never override `.error`, and from `.compact` must release key into `.awake`.
        var errCtx = IslandContext(state: .error)
        _ = IslandStateMachine.reduce(&errCtx, event: .dragApproached)
        XCTAssertEqual(errCtx.state, .error)
        XCTAssertFalse(errCtx.isDragMagnetActive)

        var compactCtx = IslandContext(state: .compact, holdsKey: true)
        let compactEffects = IslandStateMachine.reduce(&compactCtx, event: .dragApproached)
        XCTAssertEqual(compactCtx.state, .awake)
        XCTAssertFalse(compactCtx.holdsKey)
        XCTAssertTrue(compactCtx.isDragMagnetActive)
        XCTAssertTrue(compactEffects.contains(.releaseKeyboard))
    }

    func testDormantLiveWingsShoulderClickAndWeftBoundaryExclusivity() {
        let notch = notchedScreen()
        // ISL-MT-03: Dormant live mist wings (`earRadius == 8`) accept clicks on both left/right wing
        // bodies and the top concave shoulder flare without inflating the lower body into menu bar items.
        let liveDormant = IslandLayoutEngine.layout(
            state: .dormant,
            on: notch,
            isDragMagnetActive: false,
            hasLiveDormantWings: true
        )!
        XCTAssertEqual(liveDormant.earRadius, 8)
        let leftWingCenter = CGPoint(x: liveDormant.islandScreenRect.minX + 18, y: liveDormant.islandScreenRect.midY)
        let rightWingCenter = CGPoint(x: liveDormant.islandScreenRect.maxX - 18, y: liveDormant.islandScreenRect.midY)
        XCTAssertTrue(liveDormant.containsDormantClickPoint(leftWingCenter, isWeftVisible: false))
        XCTAssertTrue(liveDormant.containsDormantClickPoint(rightWingCenter, isWeftVisible: false))

        // Top concave shoulder flare accepts clicks and hover, while lower body outside 1.5 pt remains menu-bar pass-through,
        // and points far above `screenFrame.maxY` (upper stacked display) do NOT falsely match.
        let leftShoulder = CGPoint(x: liveDormant.islandScreenRect.minX - 5, y: liveDormant.screenFrame.maxY - 2)
        let adjacentMenuIcon = CGPoint(x: liveDormant.islandScreenRect.minX - 5, y: liveDormant.islandScreenRect.minY + 4)
        let upperStackedMonitorPoint = CGPoint(x: liveDormant.islandScreenRect.minX - 5, y: liveDormant.screenFrame.maxY + 200)
        XCTAssertTrue(liveDormant.containsDormantClickPoint(leftShoulder, isWeftVisible: false))
        XCTAssertTrue(liveDormant.containsInHoverZone(leftShoulder, currentlyInside: false))
        XCTAssertFalse(liveDormant.containsDormantClickPoint(adjacentMenuIcon, isWeftVisible: false))
        XCTAssertFalse(liveDormant.containsDormantClickPoint(upperStackedMonitorPoint, isWeftVisible: false))
        XCTAssertFalse(liveDormant.containsInHoverZone(upperStackedMonitorPoint, currentlyInside: false))

        // While Weft is visible, exact seam pixel `y == screenFrame.maxY - safeAreaTop` yields strictly to Weft.
        let seamPixel = CGPoint(x: liveDormant.islandScreenRect.midX, y: notch.screenFrame.maxY - notch.safeAreaTop)
        let aboveSeam = CGPoint(x: liveDormant.islandScreenRect.midX, y: notch.screenFrame.maxY - notch.safeAreaTop + 1)
        XCTAssertFalse(liveDormant.containsDormantClickPoint(seamPixel, isWeftVisible: true))
        XCTAssertTrue(liveDormant.containsDormantClickPoint(aboveSeam, isWeftVisible: true))
    }

    func testDormantHoverZoneAppliesExitHysteresisToPreventJitter() {
        let notch = notchedScreen()
        let dormant = IslandLayoutEngine.layout(state: .dormant, on: notch)!
        // 4 pt outside dormant edge does NOT enter fresh, but stays inside once hovered (hysteresis).
        let edgeJitter = CGPoint(x: dormant.islandScreenRect.minX - 4, y: dormant.islandScreenRect.midY)
        XCTAssertFalse(dormant.containsInHoverZone(edgeJitter, currentlyInside: false))
        XCTAssertTrue(dormant.containsInHoverZone(edgeJitter, currentlyInside: true))
    }

    @MainActor
    func testNotchIslandOpenRimPathStartsBelowTopSeamAndGPUGoldRimLayerUpdatesCleanly() {
        let shape = NotchIslandShape(
            midX: 150,
            width: 186,
            height: 32,
            earRadius: 8,
            bottomRadius: 10,
            isNotchFused: true
        )
        let openPath = shape.openRimPath(topClipY: 1.5)
        XCTAssertFalse(openPath.isEmpty)
        XCTAssertGreaterThanOrEqual(openPath.boundingRect.minY, 1.49)
        XCTAssertEqual(openPath.boundingRect.maxY, 32, accuracy: 0.5)

        // ISL-MT-23: Verify GPU CoreAnimation rim view updates across normal, flat, high-contrast,
        // and reduceMotion states and stops cleanly with zero timers.
        let rimView = DormantGoldRimNSView(frame: NSRect(x: 0, y: 0, width: 220, height: 42))
        rimView.update(
            shape: shape,
            ambientActive: true,
            pulseToken: 1,
            reduceMotion: false,
            flat: false,
            increasedContrast: false
        )
        XCTAssertNil(rimView.hitTest(NSPoint(x: 110, y: 20)))
        rimView.update(
            shape: shape,
            ambientActive: false,
            pulseToken: 2,
            reduceMotion: false,
            flat: true,
            increasedContrast: true
        )
        rimView.update(
            shape: shape,
            ambientActive: true,
            pulseToken: 3,
            reduceMotion: true,
            flat: false,
            increasedContrast: false
        )
        rimView.stopAnimations()
    }

    @MainActor
    func testNonActivatingPanelsEnableMouseMovedAndTooltipActiveAlways() {
        // ISL-MT-18: Verify WeaveWeftPanel and JadePinnedWindow accept mouseMoved events and do not hide on deactivate,
        // and JadeTooltipPresenter keeps tooltips visible over non-activating panels (`hidesOnDeactivate == false`).
        let weftPanel = WeaveWeftPanel(contentView: NSView())
        XCTAssertTrue(weftPanel.acceptsMouseMovedEvents)
        XCTAssertFalse(weftPanel.hidesOnDeactivate)

        let pinned = JadePinnedWindow(
            payload: .text(title: "Pin", body: "Hello", onCopy: { _ in }),
            onClose: {}
        )
        XCTAssertTrue(pinned.acceptsMouseMovedEvents)
        XCTAssertFalse(pinned.hidesOnDeactivate)

        // Verify passive reveal does not trigger an extra `gustToken` breeze kick (single smooth slide-down),
        // and passive re-reveal while already visible keeps state intact without flicker.
        let weftHost = WeaveWeftHost()
        let item = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("Stable Hover Card"),
            contentFingerprint: "stable-hover-card"
        )
        weftHost.updateAssets([item])
        let gustBeforeReveal = weftHost.gustToken
        weftHost.reveal(openSearch: false, ignoreFullScreenCheck: true)
        XCTAssertEqual(weftHost.gustToken, gustBeforeReveal)
        weftHost.reveal(openSearch: false, ignoreFullScreenCheck: true)
        XCTAssertEqual(weftHost.gustToken, gustBeforeReveal)
        XCTAssertTrue(weftHost.isRevealed)
        // Explicit breeze on live new-item arrival still bumps gustToken when revealed.
        weftHost.triggerBreeze()
        XCTAssertEqual(weftHost.gustToken, gustBeforeReveal + (weftHost.reduceMotion ? 0 : 1))
        weftHost.dismiss()
        XCTAssertFalse(weftHost.isRevealed)
    }

    @MainActor
    func testNonActivatingKeyReleaseKeepsVisiblePanelOrderedAndReleasesKeyCleanly() {
        let weftPanel = WeaveWeftPanel(contentView: NSView())
        weftPanel.setFrame(NSRect(x: 100, y: 600, width: 400, height: 180), display: false)
        weftPanel.holdsKey = true
        weftPanel.orderFrontRegardless()
        weftPanel.makeKey()
        XCTAssertTrue(weftPanel.isVisible)

        weftPanel.releaseKeyboard()
        XCTAssertFalse(weftPanel.holdsKey)
        XCTAssertFalse(weftPanel.isKeyWindow)
        // Crucial regression guard: releasing non-activating key must NEVER orderOut/blink the visible panel.
        XCTAssertTrue(weftPanel.isVisible)

        weftPanel.orderOut(nil)
    }

    @MainActor
    func testWeftKeepAliveMinScreenYHugsLowestCardBottomAndIgnoresCollapsedRects() {
        let panelFrame = CGRect(x: 0, y: 760, width: 1440, height: 208) // maxY = 968
        let cardA = UUID()
        let cardB = UUID()
        // Cards hang from y=25..138 in top-down window coords (well above panel bottom 208).
        let minY = WeaveWeftHost.keepAliveMinScreenY(
            panelFrame: panelFrame,
            cardHitRectsInWindow: [
                cardA: CGRect(x: 400, y: 25, width: 140, height: 100),
                cardB: CGRect(x: 560, y: 30, width: 140, height: 108)
            ],
            weftSize: .medium
        )
        // 968 - (138 + 12) = 818, which is 58 pt tighter than panelFrame.minY (760).
        XCTAssertEqual(minY, 818, accuracy: 0.5)
        XCTAssertGreaterThan(minY, panelFrame.minY + 40)

        // Collapsed / off-top transient rects (maxY <= 40) fall back to card-height geometry instead of
        // prematurely collapsing the keep-alive band to the top seam.
        let fallbackMinY = WeaveWeftHost.keepAliveMinScreenY(
            panelFrame: panelFrame,
            cardHitRectsInWindow: [
                cardA: CGRect(x: 400, y: -120, width: 140, height: 100)
            ],
            weftSize: .medium
        )
        let expectedFallbackBottom = WeaveWeftLayout.ropeTop
            + WeaveWeftLayout.sag(width: panelFrame.width)
            + WeaveWeftLayout.photoMaxHeight(size: .medium)
            + WeaveWeftLayout.cardFrameInset * 2
            + 18
        XCTAssertEqual(fallbackMinY, panelFrame.maxY - (expectedFallbackBottom + 12), accuracy: 0.5)

        // Empty weft hugs the compact empty hint pill rather than falling back to full card height.
        let emptyMinY = WeaveWeftHost.keepAliveMinScreenY(
            panelFrame: panelFrame,
            cardHitRectsInWindow: [:],
            weftSize: .large,
            isEmpty: true
        )
        let expectedEmptyBottom = WeaveWeftLayout.ropeTop
            + WeaveWeftLayout.sag(width: panelFrame.width)
            + 58
        XCTAssertEqual(emptyMinY, panelFrame.maxY - (expectedEmptyBottom + 12), accuracy: 0.5)
        XCTAssertGreaterThan(emptyMinY, fallbackMinY + 60)
    }

    @MainActor
    func testWeftPrunesStaleCardHitRectsAndAvoidsDoubleSearchFocusBump() {
        let weftHost = WeaveWeftHost()
        let itemA = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("Item A"),
            contentFingerprint: "item-a"
        )
        weftHost.updateAssets([itemA])
        weftHost.updateCardHitRects([itemA.id: CGRect(x: 100, y: 24, width: 120, height: 96)])

        weftHost.reveal(openSearch: false, ignoreFullScreenCheck: true)
        let tokenBefore = weftHost.searchFocusToken
        weftHost.reveal(openSearch: true, ignoreFullScreenCheck: true)
        XCTAssertEqual(weftHost.searchFocusToken, tokenBefore + 1)

        // Removing all assets while dismissed/revealed must clear stale hit rects so phantom cards never hit-test.
        weftHost.updateAssets([])
        XCTAssertTrue(weftHost.displayedItems.isEmpty)
        XCTAssertNil(weftHost.hoveredAssetID)
    }

    @MainActor
    func testJadePinWindowDragGeometryAndClickThroughControlEscape() {
        let imageWindow = JadePinnedWindow(
            payload: .image(NSImage(size: NSSize(width: 360, height: 240))),
            onClose: {}
        )
        let frame = CGRect(x: 200, y: 200, width: 360, height: 240)
        imageWindow.setFrame(frame, display: false)

        // 1. Top bar drag works for image pin (outside top-right control strip and outer 6pt resize border).
        XCTAssertTrue(
            JadePinInteractionGeometry.shouldStartWindowDrag(
                atWindowPoint: CGPoint(x: 140, y: 220),
                windowSize: frame.size,
                isTextPayload: false,
                buttonCount: 2
            )
        )
        // Clicking the top-right control strip must NOT hijack button clicks as a window drag.
        XCTAssertFalse(
            JadePinInteractionGeometry.shouldStartWindowDrag(
                atWindowPoint: CGPoint(x: 335, y: 220),
                windowSize: frame.size,
                isTextPayload: false,
                buttonCount: 2
            )
        )
        // Outer resize border must remain resizable.
        XCTAssertFalse(
            JadePinInteractionGeometry.shouldStartWindowDrag(
                atWindowPoint: CGPoint(x: 180, y: 238),
                windowSize: frame.size,
                isTextPayload: false,
                buttonCount: 2
            )
        )
        // Text pins drag from top header strip, while body keeps text selection free.
        XCTAssertTrue(
            JadePinInteractionGeometry.shouldStartWindowDrag(
                atWindowPoint: CGPoint(x: 80, y: 215),
                windowSize: frame.size,
                isTextPayload: true,
                buttonCount: 3
            )
        )
        XCTAssertFalse(
            JadePinInteractionGeometry.shouldStartWindowDrag(
                atWindowPoint: CGPoint(x: 80, y: 120),
                windowSize: frame.size,
                isTextPayload: true,
                buttonCount: 3
            )
        )

        // 2. Enabling click-through (PIN) makes the body pass clicks through, EXCEPT when hovering the
        //    top-right control strip so the user can always unlock PIN or click X to close.
        imageWindow.setClickThrough(true)
        XCTAssertTrue(imageWindow.clickThroughEnabled)

        // Pointer over image body -> clicks pass through.
        imageWindow.updatePassThroughHitTesting(forScreenPoint: CGPoint(x: frame.minX + 120, y: frame.minY + 120))
        XCTAssertTrue(imageWindow.ignoresMouseEvents)

        // Pointer moves onto top-right control strip (PIN / X) -> hit-testing re-enabled!
        imageWindow.updatePassThroughHitTesting(forScreenPoint: CGPoint(x: frame.maxX - 24, y: frame.maxY - 20))
        XCTAssertFalse(imageWindow.ignoresMouseEvents)

        // User clicks PIN again to unlock -> full window becomes interactive again.
        imageWindow.toggleClickThrough()
        XCTAssertFalse(imageWindow.clickThroughEnabled)
        XCTAssertFalse(imageWindow.ignoresMouseEvents)

        imageWindow.close()
    }

    @MainActor
    func testWeftToggleSearchModeRestoresMouseHitTestingAndCancelsStaleCopiedFlash() async throws {
        let host = WeaveWeftHost()
        let item = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("Weft CR-19 Fixture"),
            contentFingerprint: "weft-cr19"
        )
        host.updateAssets([item])
        host.reveal(openSearch: false, ignoreFullScreenCheck: true)
        host.install(liveMonitoring: true)
        defer { host.shutDown() }

        let panel = try XCTUnwrap(host.panel)
        // Simulate passive click-through state when pointer is outside cards, then activate search via shortcut.
        panel.ignoresMouseEvents = true
        host.toggleSearchMode()
        XCTAssertTrue(host.isSearchActive)
        XCTAssertFalse(panel.ignoresMouseEvents)
        XCTAssertTrue(panel.canBecomeKey)

        // Rapid double copy cancels the first flash task so the second feedback is not cleared prematurely.
        host.onCopyAsset = { _, _, _ in .copiedOnly }
        host.triggerCopy(for: item, plainTextOnly: false, autoDismiss: false)
        try await Task.sleep(for: .milliseconds(700))
        XCTAssertTrue(host.copiedIDs.contains(item.id))

        host.triggerCopy(for: item, plainTextOnly: true, autoDismiss: false)
        // 650 ms later (> 1.15 s from the first copy, < 1.15 s from the second copy), badge must still be visible.
        try await Task.sleep(for: .milliseconds(650))
        XCTAssertTrue(host.copiedIDs.contains(item.id))
        XCTAssertEqual(host.copiedFeedbackByID[item.id], "clipboard.copiedPlainText")

        // After the second flash completes (~600 ms more), badge clears cleanly.
        try await Task.sleep(for: .milliseconds(700))
        XCTAssertFalse(host.copiedIDs.contains(item.id))
        XCTAssertNil(host.copiedFeedbackByID[item.id])
    }

    struct SilentTestHaptics: WeaveHapticsPerforming {
        @MainActor func perform(_ kind: WeaveHapticKind, reduceMotion: Bool) {}
    }

    @MainActor
    func testWeftRetainsKeyForImmediateUndoAfterTakingDownLastCardAndReleasesOnExit() throws {
        let host = WeaveWeftHost(haptics: SilentTestHaptics())
        let item = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("Last Card Undo Fixture"),
            contentFingerprint: "mt17-last-card"
        )
        host.updateAssets([item])
        host.reveal(openSearch: false, ignoreFullScreenCheck: true)
        let beforeWindows = Set(NSApp.windows.map(ObjectIdentifier.init))
        host.install(liveMonitoring: true)
        defer { host.shutDown() }

        let panel = try XCTUnwrap(NSApp.windows.first {
            !beforeWindows.contains(ObjectIdentifier($0)) && String(describing: type(of: $0)).contains("WeaveWeftPanel")
        })
        panel.setFrame(CGRect(x: -9000, y: -9000, width: 1440, height: 208), display: false)
        host.updateCardHitRects([item.id: CGRect(x: 640, y: 20, width: 160, height: 120)])

        // 1. Blank area releases keyboard and stays click-through.
        let blankPoint = CGPoint(x: panel.frame.minX + 1400, y: panel.frame.maxY - 75)
        host.handlePointerSample(location: blankPoint, insideIslandZone: true)
        XCTAssertFalse(panel.canBecomeKey)
        XCTAssertTrue(panel.ignoresMouseEvents)

        // 2. Hovering card acquires non-activating key eligibility.
        let cardPoint = CGPoint(x: panel.frame.minX + 720, y: panel.frame.maxY - 75)
        host.handlePointerSample(location: cardPoint, insideIslandZone: true)
        XCTAssertEqual(host.hoveredAssetID, item.id)
        XCTAssertTrue(panel.canBecomeKey)
        XCTAssertFalse(panel.ignoresMouseEvents)

        // 3. Taking down the last card keeps panel key-eligible for an immediate `⌘Z` even across 60 Hz pointer polls (`MT-17`).
        host.takeDown(item)
        XCTAssertTrue(host.displayedItems.isEmpty)
        XCTAssertNil(host.hoveredAssetID)
        XCTAssertTrue(panel.canBecomeKey)

        host.handlePointerSample(location: cardPoint, insideIslandZone: true)
        XCTAssertTrue(panel.canBecomeKey)

        // 4. Immediate `⌘Z` restores the card and clears pending-undo key hold once stack empties.
        let cmdZ = try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: .command,
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: panel.windowNumber,
            context: nil,
            characters: "z",
            charactersIgnoringModifiers: "z",
            isARepeat: false,
            keyCode: 6
        ))
        panel.keyDown(with: cmdZ)
        XCTAssertEqual(host.displayedItems.map(\.id), [item.id])
        XCTAssertFalse(panel.canBecomeKey)

        // 5. Taking down again and moving pointer below the Weft band releases keyboard immediately.
        host.takeDown(item)
        XCTAssertTrue(panel.canBecomeKey)
        let outsideBelow = CGPoint(x: panel.frame.minX + 720, y: panel.frame.minY - 120)
        host.handlePointerSample(location: outsideBelow, insideIslandZone: false)
        XCTAssertFalse(panel.canBecomeKey)
    }

    @MainActor
    func testMistShieldClearsPreExistingWeftSearchQuery() {
        let weftHost = WeaveWeftHost(haptics: SilentTestHaptics())
        let item = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("Confidential Query Target"),
            contentFingerprint: "mt21-weft-query"
        )
        weftHost.updateAssets([item])
        weftHost.reveal(openSearch: true, ignoreFullScreenCheck: true)
        weftHost.searchQuery = "Confidential"
        XCTAssertEqual(weftHost.displayedItems.count, 1)

        weftHost.setMistEnabled(true)
        XCTAssertTrue(weftHost.mistEnabled)
        XCTAssertEqual(weftHost.searchQuery, "")
    }

    @MainActor
    func testOpenWeftAcceptsExternalFileDragWithoutDismissingOnFocusLoss() throws {
        @MainActor final class DragProbeBox {
            var active = false
        }
        let dragProbe = DragProbeBox()
        let weftHost = WeaveWeftHost(haptics: SilentTestHaptics())
        weftHost.externalFileDragProbe = { dragProbe.active }
        weftHost.reveal(openSearch: true, ignoreFullScreenCheck: true)
        let beforeWindows = Set(NSApp.windows.map(ObjectIdentifier.init))
        weftHost.install(liveMonitoring: true)
        defer { weftHost.shutDown() }

        let panel = try XCTUnwrap(NSApp.windows.first {
            !beforeWindows.contains(ObjectIdentifier($0)) && String(describing: type(of: $0)).contains("WeaveWeftPanel")
        })
        panel.setFrame(CGRect(x: -9000, y: -9000, width: 1440, height: 256), display: false)

        let emptyCordPoint = CGPoint(x: panel.frame.minX + 300, y: panel.frame.maxY - 80)
        weftHost.handlePointerSample(location: emptyCordPoint, insideIslandZone: false)
        XCTAssertTrue(panel.ignoresMouseEvents, "Blank Weft cord must remain click-through outside external file drags")

        dragProbe.active = true
        weftHost.handlePointerSample(location: emptyCordPoint, insideIslandZone: false)
        XCTAssertFalse(panel.ignoresMouseEvents, "Open Weft must accept mouse/drop delivery during external .fileURL drags")
        XCTAssertTrue(weftHost.isRevealed)

        // Focus shift during an active external file drag must not dismiss search-revealed Weft (`MT-18`).
        if let weftPanel = panel as? WeaveWeftPanel {
            weftPanel.onKeyFocusLost?()
        }
        XCTAssertTrue(weftHost.isRevealed)
    }

    @MainActor
    func testWeftSharingPreservesSourceWindowAndUsesOriginalFile() throws {
        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent("weft-share-\(UUID().uuidString).txt")
        try Data("Synthetic share fixture".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let host = WeaveWeftHost(haptics: SilentTestHaptics())
        host.reveal(openSearch: true, ignoreFullScreenCheck: true)
        host.install(liveMonitoring: true)
        defer { host.shutDown() }
        let panel = try XCTUnwrap(host.panel)
        panel.setFrame(CGRect(x: -9000, y: -9000, width: 1440, height: 256), display: false)
        let asset = WeaveAsset(
            kind: .file,
            scopes: [.clipboardHistory],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: file.path),
            contentFingerprint: "weft-share-file"
        )
        host.thumbnailProvider = { _ in NSImage(size: NSSize(width: 16, height: 16)) }
        XCTAssertEqual(host.sharingItems(for: asset) as? [URL], [file])

        host.sharingSession = WeaveWeftSharingSession(items: [file]) { _ in }
        let outside = CGPoint(x: panel.frame.midX, y: panel.frame.minY - 100)
        host.handlePointerSample(location: outside, insideIslandZone: false)
        XCTAssertNil(host.hoverLeaveTimer)
        host.dismissIfClickedOutside(at: outside)
        panel.onKeyFocusLost?()
        XCTAssertTrue(host.isRevealed)
        XCTAssertNotNil(host.sharingSession)
        host.handleEscape()
        XCTAssertNil(host.sharingSession)
        XCTAssertTrue(host.isRevealed)

        host.sharingSession = WeaveWeftSharingSession(items: [file]) { _ in }
        host.setMistEnabled(true)
        XCTAssertNil(host.sharingSession)
        XCTAssertTrue(host.sharingItems(for: asset).isEmpty)
        host.setMistEnabled(false)
        try FileManager.default.removeItem(at: file)
        XCTAssertTrue(host.sharingItems(for: asset).isEmpty)
        host.dismissIfClickedOutside(at: outside)
        XCTAssertFalse(host.isRevealed)
    }

    @MainActor
    func testWeftShareSelectionUsesOriginalPayloadOnceAndBlocksInvalidatedActions() throws {
        @MainActor final class Authorization {
            var isAllowed = true
        }
        let authorization = Authorization()
        var sent: [[String]] = []
        let targets: @MainActor ([Any]) -> [WeaveWeftSharingSession.Target] = { _ in
            [.init(title: "Synthetic service", perform: { payload in
                sent.append(payload.compactMap { $0 as? String })
            })]
        }
        let active = WeaveWeftSharingSession(
            items: ["Synthetic original"],
            resolveTargets: targets,
            canShare: { _ in authorization.isAllowed }
        ) { _ in }
        let entry = try XCTUnwrap(active.entries(title: "Share via", emptyMessage: "None").last)
        guard case let .action(_, _, _, _, _, _, chooseTarget) = entry.kind else {
            return XCTFail("The sharing selector must provide an executable row for the resolved service.")
        }
        XCTAssertTrue(sent.isEmpty)
        authorization.isAllowed = false
        chooseTarget()
        XCTAssertTrue(sent.isEmpty)
        authorization.isAllowed = true
        chooseTarget()
        chooseTarget()
        XCTAssertEqual(sent, [["Synthetic original"]])

        let closed = WeaveWeftSharingSession(items: ["Obsolete fixture"], resolveTargets: targets) { _ in }
        let obsoleteEntry = try XCTUnwrap(closed.entries(title: "Share via", emptyMessage: "None").last)
        guard case let .action(_, _, _, _, _, _, staleAction) = obsoleteEntry.kind else {
            return XCTFail("Expected an actionable row before closing the selector.")
        }
        closed.close()
        staleAction()
        XCTAssertTrue(closed.entries(title: "Share via", emptyMessage: "None").isEmpty)
        XCTAssertEqual(sent, [["Synthetic original"]])
    }

    @MainActor
    func testWeftAndIslandRetainedSearchKeepInstantHitsDuringDebounceAndInvertShiftFormat() async throws {
        let weftHost = WeaveWeftHost(haptics: SilentTestHaptics())
        let richData = Data("<b>Styled</b>".utf8)
        let recent = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "html"),
            plainText: "Recent alpha match",
            contentFingerprint: "weft-instant-recent",
            byteCount: Int64(richData.count)
        )
        let archived = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("Archived alpha match"),
            contentFingerprint: "weft-instant-archived"
        )
        weftHost.updateAssets([recent])
        weftHost.onSearchRetainedAssets = { query, _ in
            query.lowercased().contains("alpha") ? [recent, archived] : []
        }
        weftHost.reveal(openSearch: true, ignoreFullScreenCheck: true)
        weftHost.searchQuery = "alpha"

        // Immediately (before the 150ms retained-search debounce completes), the fast in-memory match stays visible.
        XCTAssertEqual(weftHost.displayedItems.map(\.id), [recent.id])

        // After debounce completes, the older retained archive match is merged in smoothly.
        try await Task.sleep(for: .milliseconds(250))
        XCTAssertEqual(Set(weftHost.displayedItems.map(\.id)), Set([recent.id, archived.id]))

        // When default format is Plain Text, Shift shortcut inverts to copy Original Format (`plainTextOnly == false`).
        var settings = UserSettings.defaults
        settings.clipboardPrefersPlainText = true
        weftHost.applySettings(settings)
        var capturedFlags: [Bool] = []
        weftHost.onCopyAsset = { _, plainTextOnly, _ in
            capturedFlags.append(plainTextOnly)
            return .copiedOnly
        }
        weftHost.searchQuery = ""
        weftHost.updateAssets([recent])
        XCTAssertTrue(weftHost.performShortcut(rank: 1, plainTextOnly: false))
        XCTAssertTrue(weftHost.performShortcut(rank: 1, plainTextOnly: true))
        try await Task.sleep(for: .milliseconds(40))
        XCTAssertEqual(capturedFlags, [true, false])
    }

    func testDetachedCapsuleTrailingPositionAndFlatWeftGeometry() throws {
        // 1. Notchless display supports centered vs trailing detached capsule while staying in screen bounds.
        let external = externalScreen()
        let centered = try XCTUnwrap(
            IslandLayoutEngine.layout(state: .dormant, on: external, detachedPosition: .center)
        )
        let trailing = try XCTUnwrap(
            IslandLayoutEngine.layout(state: .dormant, on: external, detachedPosition: .trailing)
        )
        XCTAssertEqual(centered.mode, .detachedCapsule)
        XCTAssertEqual(trailing.mode, .detachedCapsule)
        XCTAssertGreaterThan(trailing.islandScreenRect.midX, centered.islandScreenRect.midX + 400)
        XCTAssertLessThanOrEqual(trailing.islandScreenRect.maxX, external.screenFrame.maxX)
        XCTAssertGreaterThanOrEqual(trailing.islandScreenRect.minX, external.screenFrame.minX)

        let trailingExpanded = try XCTUnwrap(
            IslandLayoutEngine.layout(state: .expanded, on: external, detachedPosition: .trailing)
        )
        XCTAssertLessThanOrEqual(trailingExpanded.islandScreenRect.maxX, external.screenFrame.maxX)
        XCTAssertGreaterThanOrEqual(trailingExpanded.islandScreenRect.minX, external.screenFrame.minX)

        // 2. Physical notched display ignores trailing preference and remains fused to camera cutout.
        let notch = notchedScreen()
        let notchCenter = try XCTUnwrap(
            IslandLayoutEngine.layout(state: .dormant, on: notch, detachedPosition: .center)
        )
        let notchTrailing = try XCTUnwrap(
            IslandLayoutEngine.layout(state: .dormant, on: notch, detachedPosition: .trailing)
        )
        XCTAssertEqual(notchTrailing.mode, .notchFused)
        XCTAssertEqual(notchTrailing.islandScreenRect.midX, notchCenter.islandScreenRect.midX, accuracy: 0.01)

        // 3. Golden Weft flat layout stays completely horizontal at ropeTop while catenary sags in center.
        let width: CGFloat = 1440
        XCTAssertEqual(WeaveWeftLayout.ropeY(x: width / 2, width: width, flat: true), WeaveWeftLayout.ropeTop, accuracy: 0.001)
        XCTAssertEqual(WeaveWeftLayout.ropeY(x: 200, width: width, flat: true), WeaveWeftLayout.ropeTop, accuracy: 0.001)
        XCTAssertGreaterThan(WeaveWeftLayout.ropeY(x: width / 2, width: width, flat: false), WeaveWeftLayout.ropeTop + 10)
    }

    @MainActor
    func testWeftArtifactClassifierCoversAllTraditionalFormsAndRendersDualTheme() throws {
        // 1. Regular image vs WeavePivot capture screenshot -> Song scroll painting (`宋画立轴`)
        let photo = WeaveAsset(
            kind: .image,
            scopes: [.clipboardHistory],
            payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "png"),
            contentFingerprint: "img-photo-1",
            sourceBundleID: "com.apple.Preview"
        )
        XCTAssertEqual(WeftArtifactClassifier.classify(photo), .scrollPainting(isScreenshot: false))

        let capture = WeaveAsset(
            kind: .image,
            scopes: [.clipboardHistory],
            payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "png"),
            contentFingerprint: "capture-png:deadbeef",
            sourceBundleID: "com.willxue.pw.weavepivot"
        )
        XCTAssertEqual(WeftArtifactClassifier.classify(capture), .scrollPainting(isScreenshot: true))

        // 2. Plain text vs Rich text -> Xuan paper note (`乌丝栏宣纸花笺`)
        let plainText = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("青玉温润，清雅有序"),
            contentFingerprint: "txt-plain-1"
        )
        XCTAssertEqual(WeftArtifactClassifier.classify(plainText), .xuanPaperNote(isRichText: false))

        let richText = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "rtf"),
            plainText: "宋版花笺富文本",
            contentFingerprint: "txt-rich-1"
        )
        XCTAssertEqual(WeftArtifactClassifier.classify(richText), .xuanPaperNote(isRichText: true))

        // 3. Code & JSON snippets -> Bamboo code slip (`墨竹简牍`)
        let swiftCode = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("struct JadeCard: View {\n    func body() -> Int { return 1 }\n}"),
            contentFingerprint: "code-swift-1"
        )
        XCTAssertEqual(WeftArtifactClassifier.classify(swiftCode), .bambooCodeSlip(languageTag: "SWIFT"))

        let jsonSnippet = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("{\"theme\": \"celadon\", \"version\": 2}"),
            contentFingerprint: "code-json-1"
        )
        XCTAssertEqual(WeftArtifactClassifier.classify(jsonSnippet), .bambooCodeSlip(languageTag: "JSON"))

        // 4. Color values -> Pigment color dish (`丹青颜料碟`)
        let hexColor = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("#2D9E75"),
            contentFingerprint: "color-1"
        )
        if case let .pigmentColorDish(normalizedHex, _) = WeftArtifactClassifier.classify(hexColor) {
            XCTAssertEqual(normalizedHex, "#2D9E75")
        } else {
            XCTFail("Expected .pigmentColorDish for #2D9E75")
        }

        // 5. Links & URL text -> Notched jade plaque (`削肩青玉牌`)
        let linkAsset = WeaveAsset(
            kind: .link,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("https://developer.apple.com/design"),
            contentFingerprint: "link-1"
        )
        XCTAssertEqual(WeftArtifactClassifier.classify(linkAsset), .jadeLinkPlaque)

        let urlTextAsset = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("https://swift.org/documentation"),
            contentFingerprint: "link-text-1"
        )
        XCTAssertEqual(WeftArtifactClassifier.classify(urlTextAsset), .jadeLinkPlaque)

        // 6. Local file vs directory -> Thread-bound folio (`线装书匣`)
        let docFile = WeaveAsset(
            kind: .file,
            scopes: [.deskResident],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/tmp/WeavePivot-Design.pdf"),
            contentFingerprint: "file-doc-1"
        )
        XCTAssertEqual(WeftArtifactClassifier.classify(docFile, isDirectoryOverride: false), .threadBoundFolio(isDirectory: false))
        XCTAssertEqual(WeftArtifactClassifier.classify(docFile, isDirectoryOverride: true), .threadBoundFolio(isDirectory: true))

        // 7. Multi-file Finder bundle -> Song brocade slipcase (`玉别书函 · 一函多册`)
        // Even if the lead file is a `.zip` or `.png`, a multi-file bundle must stay `.folioSlipcase`.
        let multiFileBundle = WeaveAsset(
            kind: .file,
            scopes: [.clipboardHistory],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/tmp/WeavePivot-Release.zip"),
            contentFingerprint: "file-bundle-3",
            bundledFilePaths: [
                "/tmp/WeavePivot-Release.zip",
                "/tmp/WeavePivot-Design.pdf",
                "/tmp/WeavePivot-Preview.png"
            ]
        )
        XCTAssertEqual(
            WeftArtifactClassifier.classify(multiFileBundle, isDirectoryOverride: false),
            .folioSlipcase(fileCount: 3)
        )

        let twoFileBundle = WeaveAsset(
            kind: .file,
            scopes: [.clipboardHistory],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/tmp/draft-a.md"),
            contentFingerprint: "file-bundle-2",
            bundledFilePaths: ["/tmp/draft-a.md", "/tmp/draft-b.md"]
        )
        XCTAssertEqual(
            WeftArtifactClassifier.classify(twoFileBundle, isDirectoryOverride: false),
            .folioSlipcase(fileCount: 2)
        )

        // 8. Archive package -> Sealed archive casket (`八棱封缄宝匣`)
        let zipFile = WeaveAsset(
            kind: .file,
            scopes: [.deskResident],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/tmp/WeavePivot-Release.zip"),
            contentFingerprint: "file-zip-1"
        )
        XCTAssertEqual(WeftArtifactClassifier.classify(zipFile, isDirectoryOverride: false), .sealedArchiveCasket(extensionLabel: "ZIP"))

        // 8B. Video file -> Film reel light-box (`影戏胶片光匣`)
        let videoFile = WeaveAsset(
            kind: .file,
            scopes: [.deskResident],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/tmp/WeavePivot-Demo.mp4"),
            contentFingerprint: "file-video-1"
        )
        XCTAssertEqual(WeftArtifactClassifier.classify(videoFile, isDirectoryOverride: false), .filmReelFrame(extensionLabel: "MP4"))

        // 8C. Audio file -> Acoustic vinyl jade disc (`律吕黑胶玉盘`)
        let audioFile = WeaveAsset(
            kind: .file,
            scopes: [.deskResident],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/tmp/Guqin-Flow.flac"),
            contentFingerprint: "file-audio-1"
        )
        XCTAssertEqual(WeftArtifactClassifier.classify(audioFile, isDirectoryOverride: false), .acousticJadeDisc(extensionLabel: "FLAC"))

        // 9. Legacy AppearancePreferences JSON without `weftCardStyle` migrates safely to `.artifact`.
        let legacyAppearanceJSON = """
        {
          "themeMode": "celadonLight",
          "weftLayoutStyle": "catenary"
        }
        """.data(using: .utf8)!
        let decodedAppearance = try JSONDecoder().decode(AppearancePreferences.self, from: legacyAppearanceJSON)
        XCTAssertEqual(decodedAppearance.weftCardStyle, .artifact)

        // 10. Smoke-render all 10 sculpted forms + Mist Shield veil in both Celadon Light and Obsidian Dark.
        let renderSamples: [(WeaveAsset, WeftArtifactForm)] = [
            (capture, .scrollPainting(isScreenshot: true)),
            (richText, .xuanPaperNote(isRichText: true)),
            (swiftCode, .bambooCodeSlip(languageTag: "SWIFT")),
            (hexColor, WeftArtifactClassifier.classify(hexColor)),
            (linkAsset, .jadeLinkPlaque),
            (docFile, .threadBoundFolio(isDirectory: true)),
            (multiFileBundle, .folioSlipcase(fileCount: 3)),
            (twoFileBundle, .folioSlipcase(fileCount: 2)),
            (zipFile, .sealedArchiveCasket(extensionLabel: "ZIP")),
            (videoFile, .filmReelFrame(extensionLabel: "MP4")),
            (audioFile, .acousticJadeDisc(extensionLabel: "FLAC"))
        ]
        XCTAssertEqual(Set(renderSamples.map(\.1.kind)), Set(WeftArtifactKind.allCases))
        for scheme in [ColorScheme.light, ColorScheme.dark] {
            for masked in [false, true] {
                for (asset, form) in renderSamples {
                    let view = WeftArtifactBodyView(
                        asset: asset,
                        form: form,
                        contentSize: CGSize(width: 148, height: 102),
                        thumbnail: nil,
                        isMasked: masked,
                        isSelected: false,
                        isHovering: false,
                        reduceTransparency: false
                    )
                    .padding(10)
                    .environment(\.colorScheme, scheme)
                    let renderer = ImageRenderer(content: view)
                    renderer.scale = 1.0
                    XCTAssertNotNil(renderer.cgImage, "Failed to render \(form.kind.rawValue) in \(scheme) masked=\(masked)")
                }
            }
        }

        // 10. Smoke-render the carved Han Miuzhuan `織` cinnabar seal across scroll sizes.
        for sealSize in [CGFloat(16), 20, 48] {
            let sealRenderer = ImageRenderer(content: WeftAncientZhiSealView(size: sealSize).padding(4))
            sealRenderer.scale = 2.0
            XCTAssertNotNil(sealRenderer.cgImage, "Failed to render WeftAncientZhiSealView at size \(sealSize)")
        }
    }

    @MainActor
    func testWeftTextPreviewDoesNotUseFilenameFiligree() throws {
        let path = "/Users/Fixture/Projects/RELEASE-NOTES.md"
        let notes = [
            WeaveAsset(kind: .text, scopes: [.clipboardHistory], payloadLocation: .inlineText(path),
                       contentFingerprint: "weft-path-text"),
            WeaveAsset(kind: .text, scopes: [.clipboardHistory],
                       payloadLocation: .inlineText("<!DOCTYPE html>\n<html lang=\"zh-CN\">\n<head>"),
                       contentFingerprint: "weft-html-text"),
            WeaveAsset(kind: .text, scopes: [.clipboardHistory],
                       payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "rtf"),
                       plainText: "First line of copied rich text\nSecond line",
                       contentFingerprint: "weft-rich-text", customAlias: "Text snippet")
        ]
        let file = WeaveAsset(
            kind: .file, scopes: [.clipboardHistory],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: path),
            contentFingerprint: "weft-path-file"
        )

        func pixels(for asset: WeaveAsset, filigree: Bool) throws -> Data {
            var appearance = AppearancePreferences.defaults
            appearance.showsFiligree = filigree
            let view = WeftArtifactBodyView(
                asset: asset, form: WeftArtifactClassifier.classify(asset, isDirectoryOverride: false),
                contentSize: CGSize(width: 148, height: 102), thumbnail: nil,
                isMasked: false, isSelected: false, isHovering: false, reduceTransparency: false
            )
            .environment(\.jadeAppearance, appearance)
            .environment(\.colorScheme, .light)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            let image = try XCTUnwrap(renderer.cgImage)
            let stride = image.width * 4
            let bitmap = try XCTUnwrap(CGContext(
                data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: stride,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            bitmap.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return Data(bytes: try XCTUnwrap(bitmap.data), count: stride * image.height)
        }

        func changedChannelCount(_ lhs: Data, _ rhs: Data) -> Int {
            XCTAssertEqual(lhs.count, rhs.count)
            return zip(lhs, rhs).reduce(into: 0) { count, pair in
                if abs(Int(pair.0) - Int(pair.1)) > 12 { count += 1 }
            }
        }

        for note in notes {
            guard case .xuanPaperNote = WeftArtifactClassifier.classify(note) else {
                return XCTFail("Expected a text preview for \(note.contentFingerprint)")
            }
            let withFiligree = try pixels(for: note, filigree: true)
            let withoutFiligree = try pixels(for: note, filigree: false)
            XCTAssertEqual(changedChannelCount(withFiligree, withoutFiligree), 0, note.contentFingerprint)
        }
        let fileWithFiligree = try pixels(for: file, filigree: true)
        let fileWithoutFiligree = try pixels(for: file, filigree: false)
        XCTAssertGreaterThan(changedChannelCount(fileWithFiligree, fileWithoutFiligree), 0, "The filename plaque retains its border motif")

        if let path = ProcessInfo.processInfo.environment["WEFT_TEXT_PREVIEW_PROOF_DIR"] {
            let folder = URL(fileURLWithPath: path, isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for style in [WeftCardStyle.artifact, .classic] {
                let host = WeaveWeftHost()
                var appearance = AppearancePreferences.defaults
                appearance.weftCardStyle = style
                appearance.motionRhythm = .reduced
                host.setAppearance(appearance, colorScheme: .light)
                host.updateAssets(notes + [file])
                host.reveal(ignoreFullScreenCheck: true)

                let image = try XCTUnwrap(renderInteractivePillCGImage(
                    WeaveWeftView(host: host).frame(width: 860, height: 220),
                    size: CGSize(width: 860, height: 220),
                    scale: 2
                ))
                let data = try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
                try data.write(to: folder.appendingPathComponent("weft-text-\(style.rawValue).png"), options: .atomic)
            }
        }
    }
}
