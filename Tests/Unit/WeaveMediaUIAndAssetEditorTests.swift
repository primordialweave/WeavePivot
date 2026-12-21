import AppKit
import CoreGraphics
import Foundation
import SwiftUI
import UniformTypeIdentifiers
import XCTest
@testable import WeavePluginKit
@testable import WeaveKernelCore
@testable import WeaveServices
@testable import WeaveMediaUI
@testable import WeaveArchiveConvertPlugin
@testable import WeaveCalendarPlugin
@testable import WeaveCapturePlugin
@testable import WeaveClipboardPlugin
@testable import WeaveDeskPlugin
@testable import WeaveFlowPlugin
@testable import WeaveMediaControlPlugin
@testable import WeaveMenuBarPlugin
@testable import WeaveZhiweiPlugin
@testable import WeaveQuickNotePlugin
@testable import WeaveTranslatePlugin

@MainActor
final class WeaveMediaUIAndAssetEditorTests: XCTestCase {
    private static func makeSolidCGImage(
        width: Int = 240,
        height: Int = 160,
        red: CGFloat = 0.145,
        green: CGFloat = 0.565,
        blue: CGFloat = 0.431
    ) throws -> CGImage {
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            throw NSError(domain: "WeaveMediaUIAndAssetEditorTests", code: 1)
        }
        ctx.setFillColor(CGColor(srgbRed: red, green: green, blue: blue, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        guard let image = ctx.makeImage() else {
            throw NSError(domain: "WeaveMediaUIAndAssetEditorTests", code: 2)
        }
        return image
    }

    // MARK: - 1. Standalone AssetWindow & Image Editor decoupled from CapturePlugin

    func testStandaloneAssetWindowAndEditorWorkWhenCapturePluginDisabled() async throws {
        let controller = ApplicationController(automated: true)
        controller.launch()
        defer { controller.cleanUp() }

        XCTAssertTrue(controller.capturePlugin.manifest.canDisable)
        await controller.setPluginEnabled(false, pluginID: BuiltInPluginID.capture)
        XCTAssertFalse(controller.isPluginEnabled(BuiltInPluginID.capture))
        XCTAssertFalse(controller.capturePlugin.isActivated)

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("weavepivot-s2w1-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let baseImage = try Self.makeSolidCGImage(width: 240, height: 160)
        let pngData = try SystemScreenCaptureBroker.encodePNG(from: baseImage)

        let sampleURL = tempDir.appendingPathComponent("standalone-input.png")
        try pngData.write(to: sampleURL, options: .atomic)
        let loadedFromFileCandidate = await AssetWindowController.loadImage(at: sampleURL)
        let loadedFromFile = try XCTUnwrap(loadedFromFileCandidate)
        XCTAssertEqual(loadedFromFile.pixels.width, 240)
        XCTAssertEqual(loadedFromFile.pixels.height, 160)

        let blobStore = try ManagedBlobStore(mode: .memoryOnly)
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobStore)
        let blobID = UUID()
        _ = try await blobStore.writeBlob(id: blobID, data: pngData, fileExtension: "png")
        let asset = WeaveAsset(
            kind: .image,
            scopes: [.deskResident],
            payloadLocation: .managedBlob(blobID: blobID, fileExtension: "png"),
            contentFingerprint: "s2w1-img-\(blobID.uuidString)",
            byteCount: Int64(pngData.count)
        )
        _ = try await repo.upsert(asset)
        let loadedCandidate = await AssetWindowController.loadImage(for: asset, repository: repo)
        let loaded = try XCTUnwrap(loadedCandidate)
        await repo.close()
        XCTAssertEqual(loaded.pixels.width, 240)
        XCTAssertEqual(loaded.pixels.height, 160)

        var document = CaptureAnnotationDocument()
        document.append(
            CaptureAnnotationItem(
                tool: .rectangle,
                startNormalized: CGPoint(x: 0.25, y: 0.25),
                endNormalized: CGPoint(x: 0.75, y: 0.75),
                strokeHex: 0xE63946,
                lineWidthScale: 2.0,
                fillStyle: .filled
            )
        )
        document.append(
            CaptureAnnotationItem(
                tool: .arrow,
                startNormalized: CGPoint(x: 0.10, y: 0.15),
                endNormalized: CGPoint(x: 0.40, y: 0.45),
                strokeHex: 0xFFFFFF,
                lineWidthScale: 1.5
            )
        )

        let editorView = AssetImageEditorView(
            image: loaded.pixels,
            suggestedName: "standalone-test",
            sourceURL: sampleURL,
            localize: { $0 },
            onCopyText: { _ in },
            onCopyColor: { _ in },
            isMistEnabled: { false },
            document: .constant(document)
        )
        let hosting = NSHostingController(rootView: editorView)
        hosting.sizingOptions = []
        let window = AssetImageWindow(
            contentRect: CGRect(x: 0, y: 0, width: 640, height: 480),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentViewController = hosting
        defer {
            window.contentViewController = nil
            window.close()
        }
        hosting.view.frame = CGRect(x: 0, y: 0, width: 640, height: 480)
        hosting.view.layoutSubtreeIfNeeded()

        let rendered = try XCTUnwrap(document.renderEditedImage(onto: loaded.pixels))
        XCTAssertEqual(rendered.width, 240)
        XCTAssertEqual(rendered.height, 160)
        let baseCenter = try XCTUnwrap(CapturePrecisionInstrumentEngine.sampleRGBA(in: loaded.pixels, normalizedPoint: CGPoint(x: 0.5, y: 0.5)))
        let editedCenter = try XCTUnwrap(CapturePrecisionInstrumentEngine.sampleRGBA(in: rendered, normalizedPoint: CGPoint(x: 0.5, y: 0.5)))
        XCTAssertNotEqual(editedCenter, baseCenter)
        XCTAssertGreaterThan(Int(editedCenter.red), Int(baseCenter.red) + 30)

        let exportedPNG = try SystemScreenCaptureBroker.encodePNG(from: rendered)
        let exportedURL = try NonOverwritingExport.publish(
            in: tempDir,
            stem: "standalone-export",
            fileExtension: "png",
            suffixSeparator: "-"
        ) { stageURL in
            try exportedPNG.write(to: stageURL, options: .atomic)
        }
        let reloadedExportCandidate: AssetWindowController.EditableImage? = await AssetWindowController.loadImage(at: exportedURL)
        let reloadedExport = try XCTUnwrap(reloadedExportCandidate)
        XCTAssertEqual(reloadedExport.pixels.width, 240)
        XCTAssertEqual(reloadedExport.pixels.height, 160)

        // [D1-P2-2] End-to-end `openDeskAssetWindow` / `AssetWindowController.show` while `CapturePlugin` is disabled.
        let deskBlobID = UUID()
        let deskAsset = WeaveAsset(
            kind: .image,
            scopes: [.deskResident],
            payloadLocation: .managedBlob(blobID: deskBlobID, fileExtension: "png"),
            contentFingerprint: "s2w1-e2e-desk-win-\(deskBlobID.uuidString)",
            byteCount: Int64(pngData.count)
        )
        _ = try await controller.deskStore.repository.publishManagedAssets([
            SQLiteAssetRepository.ManagedAssetDraft(
                asset: deskAsset,
                title: "Standalone Desk Window",
                searchText: "Standalone Desk Window",
                blobData: pngData
            )
        ])
        controller.openDeskAssetWindow(deskAsset)
        XCTAssertEqual(
            controller.assetWindows.portalAssetIDs(in: .deskResident, repository: controller.deskStore.repository),
            [deskAsset.id]
        )
        XCTAssertTrue(
            controller.assetWindows.portalAssetIDs(in: .clipboardHistory, repository: controller.deskStore.repository).isEmpty
        )
        await controller.assetWindows.awaitPendingOpens()
        let activeWin = controller.assetWindows.activeWindow(
            for: deskAsset.id,
            scope: .deskResident,
            repository: controller.deskStore.repository
        )
        let presentedWindow = try XCTUnwrap(activeWin, "openDeskAssetWindow must open AssetImageWindow when CapturePlugin is disabled")
        XCTAssertFalse(presentedWindow.isReleasedWhenClosed)
        XCTAssertTrue(controller.assetWindows.isActiveWindow(presentedWindow))
        XCTAssertEqual(
            controller.assetWindows.portalAssetIDs(in: .deskResident, repository: controller.deskStore.repository),
            [deskAsset.id]
        )
        controller.assetWindows.closeAll()
        XCTAssertTrue(
            controller.assetWindows.portalAssetIDs(in: .deskResident, repository: controller.deskStore.repository).isEmpty
        )
        XCTAssertNil(controller.assetWindows.activeWindow(
            for: deskAsset.id,
            scope: .deskResident,
            repository: controller.deskStore.repository
        ))

        XCTAssertFalse(controller.isPluginEnabled(BuiltInPluginID.capture))
        XCTAssertFalse(controller.capturePlugin.isActivated)
        await controller.cleanUpAsync()
    }

    // MARK: - 2. [P2-Obs-2] CapturePretransformedBaseImage Equatable & Canvas Observation

    func testCapturePretransformedBaseImageEquatableComparesBaseTransformAndImageIdentity() throws {
        let imageA = try Self.makeSolidCGImage(width: 64, height: 64, red: 0.2, green: 0.7, blue: 0.5)
        let imageB = try Self.makeSolidCGImage(width: 64, height: 64, red: 0.2, green: 0.7, blue: 0.5)

        final class IdentitySentinel {}
        let sentinel1 = IdentitySentinel()
        let sentinel2 = IdentitySentinel()
        let identity = CaptureCanvasTransform()
        let croppedRotated = CaptureCanvasTransform(
            cropRectNormalized: CGRect(x: 0.1, y: 0.1, width: 0.8, height: 0.8),
            quarterTurns: 1
        )

        withExtendedLifetime((sentinel1, sentinel2)) {
            let baseID1 = ObjectIdentifier(sentinel1)
            let baseID2 = ObjectIdentifier(sentinel2)

            let baseline = CapturePretransformedBaseImage(baseImageID: baseID1, transform: identity, image: imageA)
            let identical = CapturePretransformedBaseImage(baseImageID: baseID1, transform: identity, image: imageA)
            let diffBaseID = CapturePretransformedBaseImage(baseImageID: baseID2, transform: identity, image: imageA)
            let diffTransform = CapturePretransformedBaseImage(baseImageID: baseID1, transform: croppedRotated, image: imageA)
            let diffImageRef = CapturePretransformedBaseImage(baseImageID: baseID1, transform: identity, image: imageB)

            XCTAssertEqual(baseline, identical)
            XCTAssertNotEqual(baseline, diffBaseID, "Different baseImageID must break equality even with identical CGImage ref and transform")
            XCTAssertNotEqual(baseline, diffTransform, "Different transform must break equality even with identical CGImage ref and baseImageID")
            XCTAssertNotEqual(baseline, diffImageRef, "Different CGImage ObjectIdentifier must break equality even with identical baseImageID and transform")
        }

        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let canvasSource = try String(
            contentsOf: repoRoot.appendingPathComponent("WeavePivot/WeaveMediaUI/CaptureAnnotationCanvasView.swift"),
            encoding: .utf8
        )
        XCTAssertTrue(
            canvasSource.contains(".onChange(of: pretransformedBaseImage)"),
            "CaptureAnnotationCanvasView must observe pretransformedBaseImage directly (P2-Obs-2)"
        )
        XCTAssertFalse(
            canvasSource.contains("pretransformedBaseImage.map { ObjectIdentifier($0.image) }"),
            "CaptureAnnotationCanvasView must not discard baseImageID/transform by mapping only ObjectIdentifier(image)"
        )
    }

    // MARK: - 3. Migrated WeaveMediaUI & WeaveKernelCore Contract Parity

    func testMigratedWeaveMediaUIAndWeaveKernelCoreContractsPreserveBehavior() throws {
        // BuiltInPluginID covers all 11 canonical IDs uniquely.
        let allIDs = [
            BuiltInPluginID.desk,
            BuiltInPluginID.clipboard,
            BuiltInPluginID.capture,
            BuiltInPluginID.flow,
            BuiltInPluginID.archiveConvert,
            BuiltInPluginID.quickNote,
            BuiltInPluginID.calendar,
            BuiltInPluginID.mediaControl,
            BuiltInPluginID.menuBar,
            BuiltInPluginID.zhiwei,
            BuiltInPluginID.translate
        ]
        XCTAssertEqual(allIDs.count, 11)
        XCTAssertEqual(Set(allIDs).count, 11)
        XCTAssertEqual(allIDs, ApplicationController.builtInPluginIDs)
        XCTAssertEqual(BuiltInPluginID.desk, DeskPlugin.pluginID)
        XCTAssertEqual(BuiltInPluginID.clipboard, ClipboardPlugin.pluginID)
        XCTAssertEqual(BuiltInPluginID.capture, CapturePlugin.pluginID)
        XCTAssertEqual(BuiltInPluginID.flow, FlowPlugin.pluginID)
        XCTAssertEqual(BuiltInPluginID.archiveConvert, ArchiveConvertPlugin.pluginID)
        XCTAssertEqual(BuiltInPluginID.quickNote, QuickNotePlugin.pluginID)
        XCTAssertEqual(BuiltInPluginID.calendar, CalendarPlugin.pluginID)
        XCTAssertEqual(BuiltInPluginID.mediaControl, MediaControlPlugin.pluginID)
        XCTAssertEqual(BuiltInPluginID.menuBar, WeaveMenuBarPlugin.pluginID)
        XCTAssertEqual(BuiltInPluginID.zhiwei, WeaveZhiweiPlugin.pluginID)
        XCTAssertEqual(BuiltInPluginID.translate, WeaveTranslatePlugin.pluginID)

        // WeftArtifactClassifier parity in WeaveMediaUI.
        let codeAsset = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("import SwiftUI\nstruct SampleView: View { var body: some View { EmptyView() } }"),
            contentFingerprint: "s2w1-code-\(UUID().uuidString)"
        )
        if case .bambooCodeSlip = WeftArtifactClassifier.classify(codeAsset) {
            // Expected classification
        } else {
            XCTFail("Expected Swift source snippet to classify as bambooCodeSlip")
        }

        let wideImage = try Self.makeSolidCGImage(width: 320, height: 160)
        let docDownscaled = CaptureAnnotationDocument.downscaleIfNeeded(wideImage, maxDimension: 120)
        let curtainDownscaled = CaptureDiffCurtainEngine.downscaleIfNeeded(wideImage, maxDimension: 120)
        XCTAssertEqual(docDownscaled.width, 120)
        XCTAssertEqual(docDownscaled.height, 60)
        XCTAssertEqual(curtainDownscaled.width, docDownscaled.width)
        XCTAssertEqual(curtainDownscaled.height, docDownscaled.height)

        let composite = try XCTUnwrap(CaptureCompositeImageLayer.make(from: wideImage))
        XCTAssertFalse(composite.pngData.isEmpty)

        let framed = try XCTUnwrap(
            CaptureGalleryFrameRenderer.render(
                image: wideImage,
                config: CaptureGalleryFrameConfig(isEnabled: true)
            )
        )
        XCTAssertGreaterThan(framed.width, wideImage.width)
        XCTAssertGreaterThan(framed.height, wideImage.height)

        let contrast = CaptureContrastAnalyzer.analyze(
            foreground: WeaveRGBA(hex: 0x0C1A16),
            background: WeaveRGBA(hex: 0xF5F8F6)
        )
        XCTAssertGreaterThan(contrast.wcagRatio, 10.0)

        let tokenA = AssetViewportContentToken("v1")
        let tokenB = AssetViewportContentToken("v1")
        let tokenC = AssetViewportContentToken("v2")
        XCTAssertEqual(tokenA, tokenB)
        XCTAssertNotEqual(tokenA, tokenC)
        XCTAssertEqual(AssetImageZoomRequest(scale: 1.5, revision: 1), AssetImageZoomRequest(scale: 1.5, revision: 1))

        _ = WeftBambooBacking(reduceTransparency: true)
        _ = WeftAncientZhiSealView(size: 20)
        _ = WeftSlipcaseCoverShape()

        // Pure WeaveKernelCore Island contracts migrated from StageHosts.
        let items = [
            IslandSearchItem(id: "c1", group: .clipboard, title: "Secret Token", body: "abc", kindLabel: "Text"),
            IslandSearchItem(id: "cmd1", group: .command, title: "Open Settings", kindLabel: "Command")
        ]
        let mistHits = IslandSearchEngine.search("Secret", in: items, mistEnabled: true)
        XCTAssertEqual(mistHits.count, 1)
        XCTAssertTrue(mistHits[0].isRedacted)

        var arbitrator = IslandWingArbitrator()
        let now = ProcessInfo.processInfo.systemUptime
        arbitrator.submit(
            IslandWingClaim(
                id: "s2w1.claim",
                pluginID: BuiltInPluginID.clipboard,
                side: .left,
                priority: .ambient,
                label: "Wing",
                symbolName: "clipboard",
                submittedAt: now,
                expiresAt: now + 30
            )
        )
        XCTAssertEqual(arbitrator.resolve(at: now).activeLeft?.id, "s2w1.claim")

        var recognizer = IslandSwipeCompartmentRecognizer()
        _ = recognizer.process(.init(isBeganOrMayBegin: true))
        XCTAssertEqual(recognizer.process(.init(deltaX: 40, deltaY: 0, isDirectionInverted: false)), .switchCompartment(1))
    }

    // MARK: - 4. [D1-P2-1] Complete 8 Built-in Plugin Snapshots Before Registry Activation

    func testPreLaunchPluginSnapshotsIncludeAllEightBuiltInPlugins() async {
        let controller = ApplicationController(automated: true)
        defer { controller.cleanUp() }

        let ids = controller.effectivePluginSnapshots.map(\.id)
        XCTAssertEqual(ids.count, 11)
        XCTAssertEqual(Set(ids).count, 11)
        XCTAssertEqual(ids, ApplicationController.builtInPluginIDs)
        XCTAssertTrue(ids.contains(BuiltInPluginID.quickNote))
        XCTAssertTrue(ids.contains(BuiltInPluginID.calendar))
        XCTAssertTrue(ids.contains(BuiltInPluginID.mediaControl))
        XCTAssertTrue(ids.contains(BuiltInPluginID.menuBar))
        XCTAssertTrue(ids.contains(BuiltInPluginID.zhiwei))
        XCTAssertTrue(ids.contains(BuiltInPluginID.translate))

        await controller.cleanUpAsync()
    }

    // MARK: - 5. Multi-File Folder + File Composite Thumbnail & Hover Motion

    func testMultiFileFolderMotionExpandsOnHoverAndRespectsReduceMotion() {
        // Grid (3 cards): hover lifts all cards higher, widens horizontal spread, increases tilt, and dips front flap.
        let gridRest = WeftMultiFileFolderMotion.fileSlotPoses(count: 3, isList: false, isHovered: false, reduceMotion: false)
        let gridHover = WeftMultiFileFolderMotion.fileSlotPoses(count: 3, isList: false, isHovered: true, reduceMotion: false)
        XCTAssertEqual(gridRest.count, 3)
        XCTAssertEqual(gridHover.count, 3)
        XCTAssertLessThan(gridHover[2].y, gridRest[2].y, "Lead file card must lift upward on hover")
        XCTAssertGreaterThan(gridHover[2].scale, gridRest[2].scale, "Lead file card must scale up subtly on hover")
        XCTAssertLessThan(gridHover[0].x, gridRest[0].x, "Left file card must fan further left on hover")
        XCTAssertGreaterThan(gridHover[1].x, gridRest[1].x, "Right file card must fan further right on hover")
        XCTAssertLessThan(gridHover[0].angle, gridRest[0].angle, "Left card rotation should open wider on hover")
        XCTAssertGreaterThan(gridHover[1].angle, gridRest[1].angle, "Right card rotation should open wider on hover")

        let gridFlapRest = WeftMultiFileFolderMotion.flapPose(isList: false, isHovered: false, reduceMotion: false)
        let gridFlapHover = WeftMultiFileFolderMotion.flapPose(isList: false, isHovered: true, reduceMotion: false)
        XCTAssertGreaterThan(gridFlapHover.offsetY, gridFlapRest.offsetY, "Front folder flap must dip open on hover")
        XCTAssertLessThan(gridFlapHover.scaleY, gridFlapRest.scaleY, "Front folder flap must foreshorten on hover")

        // List (clamped to max 2 visible cards): hover lifts and fans cleanly.
        let listRest = WeftMultiFileFolderMotion.fileSlotPoses(count: 5, isList: true, isHovered: false, reduceMotion: false)
        let listHover = WeftMultiFileFolderMotion.fileSlotPoses(count: 5, isList: true, isHovered: true, reduceMotion: false)
        XCTAssertEqual(listRest.count, 2, "List thumbnail must cap visible file sheets at 2")
        XCTAssertEqual(listHover.count, 2)
        XCTAssertLessThan(listHover[1].y, listRest[1].y, "List front file must lift upward on hover")
        XCTAssertGreaterThan(listHover[1].x - listHover[0].x, listRest[1].x - listRest[0].x, "List cards must fan wider on hover")

        // Reduce Motion: hover preserves exact resting spatial poses and resting flap.
        let gridReduced = WeftMultiFileFolderMotion.fileSlotPoses(count: 3, isList: false, isHovered: true, reduceMotion: true)
        XCTAssertEqual(gridReduced, gridRest, "Reduce Motion must suppress spatial card displacement on hover")
        let flapReduced = WeftMultiFileFolderMotion.flapPose(isList: false, isHovered: true, reduceMotion: true)
        XCTAssertEqual(flapReduced, gridFlapRest, "Reduce Motion must suppress front flap displacement on hover")

        // Smoke-render WeftFolderTabBackShape & WeftMultiFileFolderThumbnail in List, Grid, and Mist Shield modes.
        let folderPath = WeftFolderTabBackShape().path(in: CGRect(x: 0, y: 0, width: 104, height: 64))
        XCTAssertFalse(folderPath.isEmpty)

        let samplePaths = ["/tmp/alpha.png", "/tmp/beta.pdf", "/tmp/gamma.mp4"]
        for (isList, isMasked) in [(true, false), (false, false), (true, true), (false, true)] {
            let host = NSHostingView(
                rootView: WeftMultiFileFolderThumbnail(
                    filePaths: samplePaths,
                    bundleThumbnails: [:],
                    isMasked: isMasked,
                    isList: isList,
                    cornerRadius: isList ? 10 : 12
                )
                .frame(width: isList ? 76 : 180, height: isList ? 54 : 114)
            )
            host.frame = NSRect(x: 0, y: 0, width: isList ? 76 : 180, height: isList ? 54 : 114)
            host.layoutSubtreeIfNeeded()
            XCTAssertGreaterThan(host.fittingSize.width, 0)
        }
    }
}
