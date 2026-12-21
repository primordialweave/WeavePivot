import AppKit
import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import XCTest
@testable import WeaveDesignSystem
@testable import WeaveFlowEngine
@testable import WeaveFlowPlugin
@testable import WeaveKernelCore
@testable import WeavePluginKit
@testable import WeaveServices

final class ZhiliuFlowInstrumentTests: XCTestCase {

    @MainActor
    func testZhiliuSupportsFourSizesCancelRunMistShutterControlCenterAndLegacyCodable() async throws {
        let blobStore = try ManagedBlobStore(mode: .memoryOnly)
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobStore)
        let tasks = TaskEngine()
        let orchestrator = WorkflowOrchestrator(
            repository: repo,
            store: WorkflowPersistenceStore(mode: .ephemeral),
            taskEngine: tasks
        )
        let plugin = FlowPlugin(
            runner: FlowPresetRunner(repository: repo, taskEngine: tasks),
            orchestrator: orchestrator
        )

        // 1. All 4 Island Bento footprints must be supported (including newly opened 1×2 Vertical Jacquard Rack)
        let widget = try XCTUnwrap(plugin.islandWidgets.first)
        XCTAssertEqual(
            widget.supportedSizes,
            [.small1x1, .wide2x1, .tall1x2, .canvas2x2],
            "Zhiliu must support all 4 Island Bento footprints"
        )
        XCTAssertEqual(widget.placement, .both)

        // 2. Seed sample workflows and verify Control Center 2×2 / 4×2 attach explicit controlCenterTileSize
        orchestrator.workflows = [
            SerialWorkflowDefinition(
                name: "OCR & Clean Copy",
                steps: [
                    WorkflowStep(kind: .ocrExtract(languages: [.zhHans, .enUS], cleanLineWraps: true)),
                    WorkflowStep(kind: .cleanText(mergeLineWraps: true, trimWhitespace: true, collapseBlankLines: true)),
                    WorkflowStep(kind: .deliverOutput(copyTextToPasteboard: true, saveToDesk: true, exportDirectoryPath: nil))
                ],
                isPinned: true,
                iconName: "ocr"
            ),
            SerialWorkflowDefinition(
                name: "HEIC Archive Bundle",
                steps: [
                    WorkflowStep(kind: .convertImage(format: .heic, compressionQuality: 0.8, maxPixelDimension: 1920, stripMetadata: true)),
                    WorkflowStep(kind: .bundleZip(archiveBaseName: "Export"))
                ],
                isPinned: false,
                iconName: "convert"
            )
        ]

        let cc2x2 = await plugin.controlCenterState(
            for: ControlCenterBuiltInID.flowCard,
            size: .card2x2,
            mistEnabled: false
        )
        guard case .flowDeck(_, let m2x2) = cc2x2.cardSnapshot?.nodes.first else {
            return XCTFail("Expected .flowDeck for Control Center 2×2 card")
        }
        XCTAssertEqual(m2x2.controlCenterTileSize, .card2x2)

        let cc4x2 = await plugin.controlCenterState(
            for: ControlCenterBuiltInID.flowCard,
            size: .wide4x2,
            mistEnabled: false
        )
        guard case .flowDeck(_, let m4x2) = cc4x2.cardSnapshot?.nodes.first else {
            return XCTFail("Expected .flowDeck for Control Center 4×2 card")
        }
        XCTAssertEqual(m4x2.controlCenterTileSize, .wide4x2)

        // 3. Control Center Mist Shield redacts flowCard completely
        let ccMist = await plugin.controlCenterState(
            for: ControlCenterBuiltInID.flowCard,
            size: .card2x2,
            mistEnabled: true
        )
        XCTAssertTrue(ccMist.isMistRedacted)
        XCTAssertNil(ccMist.cardSnapshot)

        // 4. `cancelRun` action executes cleanly and returns refreshed live snapshot
        let cancelledSnap = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: FlowPlugin.pluginID,
                surfaceID: "builtin.flow.quickRuns",
                actionID: "cancelRun"
            ),
            widgetID: "builtin.flow.quickRuns",
            size: .canvas2x2,
            isCompartment: true
        )
        XCTAssertNotNil(cancelledSnap)

        // 5. Backward-compatible Codable decoding of legacy JadeFlowDeckModel JSON without new optional fields
        let legacyJSON = """
        {
            "layout": "wide2x1",
            "status": "active",
            "title": "island.widget.flowQuickRuns.title",
            "items": [],
            "totalCount": 0,
            "openStudioActionID": "openStudio",
            "isPreviewMode": false
        }
        """
        let decoded = try JSONDecoder().decode(JadeFlowDeckModel.self, from: Data(legacyJSON.utf8))
        XCTAssertEqual(decoded.layout, .wide2x1)
        XCTAssertNil(decoded.activeWorkflowID)
        XCTAssertNil(decoded.activeStepIndex)
        XCTAssertNil(decoded.controlCenterTileSize)
    }

    @MainActor
    func testZhiliuHorologicalInstrumentsVisualProofSheets() throws {
        let items: [JadeFlowDeckItem] = [
            JadeFlowDeckItem(
                id: "wf-1",
                name: "OCR & Clean Copy",
                iconName: "ocr",
                stepCount: 4,
                stepIconNames: ["ocr", "textClean", "aiSpark", "export"],
                isPinned: true,
                lastRunState: .succeeded,
                lastRunDurationLabel: "0.6s",
                actionID: "run:wf-1"
            ),
            JadeFlowDeckItem(
                id: "wf-2",
                name: "HEIC Archive Bundle",
                iconName: "convert",
                stepCount: 3,
                stepIconNames: ["convert", "archive", "export"],
                isPinned: true,
                lastRunState: .succeeded,
                lastRunDurationLabel: "1.4s",
                actionID: "run:wf-2"
            ),
            JadeFlowDeckItem(
                id: "wf-3",
                name: "Translate & Save Desk",
                iconName: "translate",
                stepCount: 3,
                stepIconNames: ["ocr", "translate", "desk"],
                isPinned: false,
                lastRunState: .cancelled,
                lastRunDurationLabel: "2.1s",
                actionID: "run:wf-3"
            ),
            JadeFlowDeckItem(
                id: "wf-4",
                name: "Batch Rename & Export",
                iconName: "batchRename",
                stepCount: 2,
                stepIconNames: ["batchRename", "export"],
                isPinned: false,
                lastRunState: .failed,
                lastRunDurationLabel: "0.3s",
                actionID: "run:wf-4"
            )
        ]

        let lastRun = JadeFlowDeckLastRun(
            workflowName: "OCR & Clean Copy",
            state: .succeeded,
            durationLabel: "0.6s"
        )

        func resolve(_ key: String) -> String {
            switch key {
            case "island.widget.flowQuickRuns.title": "Quick Flows"
            case "island.widget.flowQuickRuns.studioShort": "Studio"
            case "island.widget.flowQuickRuns.empty": "No flows yet"
            case "island.widget.flowQuickRuns.running": "Running"
            case "island.widget.flowQuickRuns.filter.all": "ALL"
            case "island.widget.flowQuickRuns.filter.pinned": "PINNED"
            case "island.widget.flowQuickRuns.filter.emptyPinned": "No pinned flows"
            case "island.widget.flowQuickRuns.stop": "STOP"
            case "island.action.mist": "Mist Shielded"
            case "plugin.flow.cmd.openStudio": "Open Flow Studio"
            default: key
            }
        }

        // 1. 4-Size Island Bento Matrix (`1×1 · 2×1 · 1×2 · 2×2`)
        let bentoBoard = VStack(alignment: .leading, spacing: 14) {
            Text("ZHILIU // 织流 · 4-SIZE ISLAND BENTO MATRIX (2× RETINA)")
                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                .tracking(1.1)
                .foregroundStyle(Color(red: 0.92, green: 0.83, blue: 0.62))

            HStack(alignment: .top, spacing: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("1×1 POCKET LOOM SHUTTLE")
                        .font(.system(size: 8.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.white.opacity(0.60))
                    JadeObsidianFlowDeckView(
                        pluginID: FlowPlugin.pluginID,
                        surfaceID: "zhiliu.1x1",
                        model: JadeFlowDeckModel(layout: .compact1x1, status: .active, items: items, totalCount: items.count, lastRunSummary: lastRun),
                        resolveText: resolve,
                        onAction: { _ in }
                    )
                    .frame(width: 148, height: 112)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("2×1 DUAL WEFT-TRACK CONSOLE")
                        .font(.system(size: 8.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.white.opacity(0.60))
                    JadeObsidianFlowDeckView(
                        pluginID: FlowPlugin.pluginID,
                        surfaceID: "zhiliu.2x1",
                        model: JadeFlowDeckModel(layout: .wide2x1, status: .active, items: items, totalCount: items.count, lastRunSummary: lastRun),
                        resolveText: resolve,
                        onAction: { _ in }
                    )
                    .frame(width: 306, height: 112)
                }
            }

            HStack(alignment: .top, spacing: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("1×2 VERTICAL JACQUARD RACK")
                        .font(.system(size: 8.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.white.opacity(0.60))
                    JadeObsidianFlowDeckView(
                        pluginID: FlowPlugin.pluginID,
                        surfaceID: "zhiliu.1x2",
                        model: JadeFlowDeckModel(layout: .tall1x2, status: .active, items: items, totalCount: items.count, lastRunSummary: lastRun),
                        resolveText: resolve,
                        onAction: { _ in }
                    )
                    .frame(width: 148, height: 224)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("2×2 MASTER JACQUARD LOOM CONSOLE")
                        .font(.system(size: 8.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.white.opacity(0.60))
                    JadeObsidianFlowDeckView(
                        pluginID: FlowPlugin.pluginID,
                        surfaceID: "zhiliu.2x2",
                        model: JadeFlowDeckModel(layout: .canvas2x2, status: .active, items: items, totalCount: items.count, lastRunSummary: lastRun),
                        resolveText: resolve,
                        onAction: { _ in }
                    )
                    .frame(width: 306, height: 224)
                }
            }
        }
        .padding(22)
        .background(Color(red: 0.04, green: 0.045, blue: 0.052))
        .environment(\.jadeSurfacePalette, .obsidianGold)
        .environment(\.islandSurfaceStyle, .obsidianGlass)
        .environment(\.colorScheme, .dark)

        let bentoImg = renderRetinaImage(bentoBoard, size: CGSize(width: 516, height: 432))
        XCTAssertGreaterThan(bentoImg.width, 0)

        // 2. Dual-State Notch Compartment (`State 01 Quiet Loom Rack` vs `State 02 Active Shuttle Transit + STOP Latch`)
        let runningItems: [JadeFlowDeckItem] = items.enumerated().map { idx, item in
            guard idx == 0 else { return item }
            return JadeFlowDeckItem(
                id: item.id,
                name: item.name,
                iconName: item.iconName,
                stepCount: item.stepCount,
                stepIconNames: item.stepIconNames,
                isPinned: item.isPinned,
                lastRunState: .running,
                lastRunDurationLabel: nil,
                actionID: item.actionID
            )
        }

        let compBoard = VStack(alignment: .leading, spacing: 18) {
            Text("STATE 01 // QUIET LOOM RACK — INDEPENDENT ZHILIU COMPARTMENT")
                .font(.system(size: 9.5, weight: .bold, design: .rounded))
                .tracking(1.0)
                .foregroundStyle(Color(red: 0.92, green: 0.83, blue: 0.62))

            JadeObsidianFlowDeckView(
                pluginID: FlowPlugin.pluginID,
                surfaceID: "zhiliu.comp.s1",
                model: JadeFlowDeckModel(
                    layout: .compartment,
                    status: .active,
                    items: items,
                    totalCount: items.count,
                    lastRunSummary: lastRun
                ),
                resolveText: resolve,
                onAction: { _ in }
            )
            .frame(width: 556)

            Text("STATE 02 // ACTIVE SHUTTLE TRANSIT — LIVE STEP TRACK & CINNABAR STOP LATCH")
                .font(.system(size: 9.5, weight: .bold, design: .rounded))
                .tracking(1.0)
                .foregroundStyle(Color(red: 1.0, green: 0.78, blue: 0.42))

            JadeObsidianFlowDeckView(
                pluginID: FlowPlugin.pluginID,
                surfaceID: "zhiliu.comp.s2",
                model: JadeFlowDeckModel(
                    layout: .compartment,
                    status: .active,
                    items: runningItems,
                    totalCount: runningItems.count,
                    runningWorkflowName: "OCR & Clean Copy",
                    lastRunSummary: lastRun,
                    activeWorkflowID: "wf-1",
                    activeStepIndex: 1,
                    activeStepTotal: 4,
                    activeStepIcons: ["ocr", "textClean", "aiSpark", "export"],
                    cancelRunActionID: "cancelRun"
                ),
                resolveText: resolve,
                onAction: { _ in }
            )
            .frame(width: 556)
        }
        .padding(22)
        .background(Color(red: 0.04, green: 0.045, blue: 0.052))
        .environment(\.jadeSurfacePalette, .obsidianGold)
        .environment(\.islandSurfaceStyle, .obsidianGlass)
        .environment(\.colorScheme, .dark)

        let compImg = renderRetinaImage(compBoard, size: CGSize(width: 600, height: 486))
        XCTAssertGreaterThan(compImg.width, 0)

        // 3. Song Celadon Control Center Suite (Light & Dark side by side: 1×1 Zero-Text Orbs, 2×1 Pill, 2×2 Card, Mist Shutter, 4×2 Bar)
        let ccBoard = HStack(alignment: .top, spacing: 20) {
            Self.makeControlCenterColumn(scheme: .light, items: items, lastRun: lastRun, resolve: resolve)
            Self.makeControlCenterColumn(scheme: .dark, items: items, lastRun: lastRun, resolve: resolve)
        }
        .padding(22)
        .background(Color(red: 0.46, green: 0.54, blue: 0.55))

        let ccImg = renderRetinaImage(ccBoard, size: CGSize(width: 780, height: 468))
        XCTAssertGreaterThan(ccImg.width, 0)

        let proofDir = ProcessInfo.processInfo.environment["WEAVE_ZHILIU_PROOF_DIR"]
            ?? ProcessInfo.processInfo.environment["TEST_RUNNER_WEAVE_ZHILIU_PROOF_DIR"]
        if let proofDir, !proofDir.isEmpty {
            let dirURL = URL(fileURLWithPath: proofDir, isDirectory: true)
            try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
            try writePNG(bentoImg, to: dirURL.appendingPathComponent("zhiliu-bento-matrix.png"))
            try writePNG(compImg, to: dirURL.appendingPathComponent("zhiliu-compartment-states.png"))
            try writePNG(ccImg, to: dirURL.appendingPathComponent("zhiliu-control-center.png"))
        }
    }

    @MainActor
    private static func makeControlCenterColumn(
        scheme: ColorScheme,
        items: [JadeFlowDeckItem],
        lastRun: JadeFlowDeckLastRun,
        resolve: @escaping (String) -> String
    ) -> some View {
        let isDark = scheme == .dark
        let palette = JadeInstrumentPalette.celadon(colorScheme: scheme)

        return VStack(alignment: .leading, spacing: 12) {
            Text(isDark ? "DARK CELADON // 玄墨青玉 · 织流控制中心" : "LIGHT CELADON // 宋瓷青玉 · 织流控制中心")
                .font(.system(size: 9.8, weight: .bold, design: .rounded))
                .tracking(1.0)
                .foregroundStyle(palette.warmGoldInk)

            // Row 1: Two 1×1 Pure Circular Zero-Text Loom Orbs (Idle + Active Running) & One 2×1 Pill
            HStack(spacing: 12) {
                ZhiliuControlCenterTile(
                    title: "Flow",
                    subtitle: "4",
                    size: .small1x1,
                    isActive: false,
                    action: {}
                )
                .frame(width: 64, height: 64)

                ZhiliuControlCenterTile(
                    title: "Flow",
                    subtitle: "Running",
                    size: .small1x1,
                    isActive: true,
                    action: {}
                )
                .frame(width: 64, height: 64)

                ZhiliuControlCenterTile(
                    title: "Quick Flows",
                    subtitle: "4 flows",
                    size: .pill2x1,
                    isActive: false,
                    action: {},
                    onDrillDown: {}
                )
                .frame(width: 176, height: 64)
            }

            // Row 2: 2×2 Song Celadon Loom Card + 2×2 Jacquard Loom Mist Shutter
            HStack(spacing: 12) {
                JadeObsidianFlowDeckView(
                    pluginID: FlowPlugin.pluginID,
                    surfaceID: "zhiliu.cc.2x2",
                    model: JadeFlowDeckModel(
                        layout: .compact1x1,
                        status: .active,
                        items: items,
                        totalCount: items.count,
                        lastRunSummary: lastRun,
                        controlCenterTileSize: .card2x2
                    ),
                    compactControlCenterCard: true,
                    resolveText: resolve,
                    onAction: { _ in }
                )
                .frame(width: 158, height: 140)

                JadeObsidianFlowDeckView(
                    pluginID: FlowPlugin.pluginID,
                    surfaceID: "zhiliu.cc.mist",
                    model: JadeFlowDeckModel(
                        layout: .compact1x1,
                        status: .mistRedacted,
                        title: "island.widget.flowQuickRuns.title",
                        controlCenterTileSize: .card2x2
                    ),
                    compactControlCenterCard: true,
                    resolveText: resolve,
                    onAction: { _ in }
                )
                .frame(width: 158, height: 140)
            }

            // Row 3: 4×2 Wide Song Celadon Jacquard Bar
            JadeObsidianFlowDeckView(
                pluginID: FlowPlugin.pluginID,
                surfaceID: "zhiliu.cc.4x2",
                model: JadeFlowDeckModel(
                    layout: .wide2x1,
                    status: .active,
                    items: items,
                    totalCount: items.count,
                    lastRunSummary: lastRun,
                    controlCenterTileSize: .wide4x2
                ),
                compactControlCenterCard: true,
                resolveText: resolve,
                onAction: { _ in }
            )
            .frame(width: 328, height: 140)
        }
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(isDark ? Color(red: 0.082, green: 0.102, blue: 0.104) : Color(red: 0.855, green: 0.905, blue: 0.892))
        )
        .environment(\.colorScheme, scheme)
        .environment(\.jadeSurfacePalette, .celadon)
    }

    @MainActor
    private func renderRetinaImage<V: View>(_ view: V, size: CGSize) -> CGImage {
        let hosting = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
        hosting.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(
            contentRect: NSRect(origin: CGPoint(x: -10000, y: -10000), size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.backgroundColor = .clear
        window.isOpaque = false
        window.contentView = hosting
        hosting.layoutSubtreeIfNeeded()
        defer { window.orderOut(nil) }

        let scale = 2
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(size.width) * scale,
            pixelsHigh: Int(size.height) * scale,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )!
        rep.size = size
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        return rep.cgImage!
    }

    private func writePNG(_ image: CGImage, to url: URL) throws {
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw NSError(domain: "ZhiliuFlowInstrumentTests", code: 1)
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else {
            throw NSError(domain: "ZhiliuFlowInstrumentTests", code: 2)
        }
    }
}
