import AppKit
import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import XCTest
@testable import WeaveDesignSystem
@testable import WeaveKernelCore
@testable import WeavePluginKit
@testable import WeaveQuickNotePlugin

final class YujianNoteInstrumentTests: XCTestCase {

    @MainActor
    func testYujianSupportsFourSizesFilterToggleControlCenterMistAndDynamicCompartmentMorph() async throws {
        let plugin = QuickNotePlugin()
        let widget = try XCTUnwrap(plugin.islandWidgets.first)
        XCTAssertEqual(
            widget.supportedSizes,
            [.small1x1, .wide2x1, .tall1x2, .canvas2x2],
            "Yujian must support all four Island Bento footprints including 1×2 Bamboo-Slip Stack"
        )

        let ctx = PluginContext(
            pluginID: QuickNotePlugin.pluginID,
            grantedCapabilities: [.assetStoreReadWrite, .pasteboardWrite],
            kernelVersion: SemanticVersion(major: 1, minor: 0, patch: 0)
        )
        try await plugin.activate(context: ctx)
        defer { Task { await plugin.deactivate() } }

        // Seed active & completed notes
        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: QuickNotePlugin.pluginID,
                surfaceID: QuickNotePlugin.widgetID,
                actionID: "quicknote.add",
                fieldValues: ["draft": .string("Review metal shaders")]
            ),
            widgetID: QuickNotePlugin.widgetID,
            size: .canvas2x2,
            isCompartment: false
        )
        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: QuickNotePlugin.pluginID,
                surfaceID: QuickNotePlugin.widgetID,
                actionID: "quicknote.add",
                fieldValues: ["draft": .string("Calibrate lacquer reflection")]
            ),
            widgetID: QuickNotePlugin.widgetID,
            size: .canvas2x2,
            isCompartment: false
        )

        let seeded = await plugin.currentItems()
        let doneID = try XCTUnwrap(seeded.last?.id)
        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: QuickNotePlugin.pluginID,
                surfaceID: QuickNotePlugin.widgetID,
                actionID: "toggle:note.\(doneID.uuidString)"
            ),
            widgetID: QuickNotePlugin.widgetID,
            size: .canvas2x2,
            isCompartment: false
        )

        // Toggle showCompleted via mechanical counterweight slider action
        let filteredSnap = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: QuickNotePlugin.pluginID,
                surfaceID: QuickNotePlugin.widgetID,
                actionID: "quicknote.toggleShowCompleted",
                fieldValues: ["showCompleted": .bool(false)]
            ),
            widgetID: QuickNotePlugin.widgetID,
            size: .canvas2x2,
            isCompartment: false
        )
        guard case .noteDeck(_, let filteredModel) = filteredSnap?.nodes.first else {
            return XCTFail("Expected .noteDeck after toggleShowCompleted")
        }
        XCTAssertFalse(filteredModel.showCompleted)
        XCTAssertEqual(filteredModel.items.count, 1)
        XCTAssertEqual(filteredModel.doneCount, 1)

        // Restore completed visibility
        let restoredSnap = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: QuickNotePlugin.pluginID,
                surfaceID: QuickNotePlugin.widgetID,
                actionID: "quicknote.toggleShowCompleted",
                fieldValues: ["showCompleted": .bool(true)]
            ),
            widgetID: QuickNotePlugin.widgetID,
            size: .canvas2x2,
            isCompartment: false
        )
        guard case .noteDeck(_, let restoredModel) = restoredSnap?.nodes.first else {
            return XCTFail("Expected .noteDeck after restoring completed items")
        }
        XCTAssertTrue(restoredModel.showCompleted)
        XCTAssertEqual(restoredModel.items.count, 2)

        // Control Center 2×2 & 4×2 tag controlCenterTileSize, and Mist Shield keeps zero private text
        let cc2x2 = await plugin.controlCenterState(for: ControlCenterBuiltInID.quickNoteCard, size: .card2x2, mistEnabled: false)
        XCTAssertFalse(cc2x2.isMistRedacted)
        if case .noteDeck(_, let cc2x2Model) = cc2x2.cardSnapshot?.nodes.first {
            XCTAssertEqual(cc2x2Model.controlCenterTileSize, .card2x2)
        } else {
            XCTFail("Expected .noteDeck snapshot for 2×2 Control Center")
        }

        let cc4x2 = await plugin.controlCenterState(for: ControlCenterBuiltInID.quickNoteCard, size: .wide4x2, mistEnabled: false)
        if case .noteDeck(_, let cc4x2Model) = cc4x2.cardSnapshot?.nodes.first {
            XCTAssertEqual(cc4x2Model.controlCenterTileSize, .wide4x2)
        } else {
            XCTFail("Expected .noteDeck snapshot for 4×2 Control Center")
        }

        let ccMist = await plugin.controlCenterState(for: ControlCenterBuiltInID.quickNoteCard, size: .card2x2, mistEnabled: true)
        XCTAssertTrue(ccMist.isMistRedacted)
        if case .noteDeck(_, let mistModel) = ccMist.cardSnapshot?.nodes.first {
            XCTAssertEqual(mistModel.status, .mistRedacted)
            XCTAssertTrue(mistModel.items.isEmpty)
        } else {
            XCTFail("Expected mistRedacted .noteDeck snapshot for Control Center louver shutter")
        }

        // Compartment State 02 unfolds taller than State 01 so the lifted gold stylus never clips
        let compModel = JadeNoteDeckModel(
            layout: .compartment,
            status: .active,
            title: "quicknote.widget.title",
            draft: "Polish Yujian fluid detent animation",
            items: restoredModel.items,
            totalCount: 3,
            activeCount: 2,
            doneCount: 1,
            pinnedCount: 1,
            showCompleted: true
        )
        let hostQuiet = NSHostingController(
            rootView: JadeObsidianNoteDeckView(
                pluginID: QuickNotePlugin.pluginID,
                surfaceID: QuickNotePlugin.widgetID,
                model: compModel,
                initialComposerOpen: false,
                resolveText: { $0 },
                onAction: { _ in }
            )
            .environment(\.jadeSurfacePalette, .obsidianGold)
        )
        let hostUnfolded = NSHostingController(
            rootView: JadeObsidianNoteDeckView(
                pluginID: QuickNotePlugin.pluginID,
                surfaceID: QuickNotePlugin.widgetID,
                model: compModel,
                initialComposerOpen: true,
                resolveText: { $0 },
                onAction: { _ in }
            )
            .environment(\.jadeSurfacePalette, .obsidianGold)
        )
        let quietSize = hostQuiet.sizeThatFits(in: CGSize(width: 584, height: 400))
        let unfoldedSize = hostUnfolded.sizeThatFits(in: CGSize(width: 584, height: 400))
        XCTAssertGreaterThan(
            unfoldedSize.height,
            quietSize.height,
            "State 02 Unfolded Engraving Deck must allocate extra vertical headroom for the lifted diagonal stylus"
        )
    }

    @MainActor
    func testYujianHorologicalInstrumentsVisualProofSheets() throws {
        let proofDir = ProcessInfo.processInfo.environment["WEAVE_YUJIAN_PROOF_DIR"]
            ?? ProcessInfo.processInfo.environment["TEST_RUNNER_WEAVE_YUJIAN_PROOF_DIR"]

        let items1x1 = [
            JadeNoteDeckItem(id: "1", text: "Ship v0.4.0 Release", isDone: false, isPinned: true, relativeTime: "14:20 // 12.20"),
            JadeNoteDeckItem(id: "2", text: "Refine vernier tick alignment", isDone: false, isPinned: false, relativeTime: "10m"),
            JadeNoteDeckItem(id: "3", text: "Verify DMG package", isDone: true, isPinned: false, relativeTime: "1h")
        ]
        let items2x1 = [
            JadeNoteDeckItem(id: "1", text: "Refine vernier tick alignment", isDone: false, isPinned: true),
            JadeNoteDeckItem(id: "2", text: "Calibrate micro-spring detents", isDone: true, isPinned: false)
        ]
        let items1x2 = [
            JadeNoteDeckItem(id: "1", text: "Monolith UI spec", isDone: false, isPinned: true),
            JadeNoteDeckItem(id: "2", text: "Material shader pass", isDone: false, isPinned: false),
            JadeNoteDeckItem(id: "3", text: "Tactile click physics", isDone: false, isPinned: false),
            JadeNoteDeckItem(id: "4", text: "Song lacquer finish", isDone: false, isPinned: false)
        ]
        let items2x2 = [
            JadeNoteDeckItem(id: "1", text: "Review metal shaders", isDone: false, isPinned: false),
            JadeNoteDeckItem(id: "2", text: "Finalize Q4 roadmap", isDone: false, isPinned: false),
            JadeNoteDeckItem(id: "3", text: "Sync with design team", isDone: false, isPinned: false),
            JadeNoteDeckItem(id: "4", text: "Calibrate lacquer reflection", isDone: true, isPinned: false)
        ]
        let itemsComp = [
            JadeNoteDeckItem(id: "1", text: "Finalize Qingyin metal shader", isDone: false, isPinned: true),
            JadeNoteDeckItem(id: "2", text: "Prepare design handoff", isDone: false, isPinned: false),
            JadeNoteDeckItem(id: "3", text: "Review lacquer specimen palette", isDone: true, isPinned: false)
        ]
        let itemsCC = [
            JadeNoteDeckItem(id: "1", text: "Review shader specs", isDone: false, isPinned: true),
            JadeNoteDeckItem(id: "2", text: "Call studio at 4 PM", isDone: false, isPinned: false),
            JadeNoteDeckItem(id: "3", text: "Finalize glaze physics", isDone: true, isPinned: false)
        ]

        // 1. Island 4-Size Obsidian Black-Gold Bento Matrix (exact live Island dimensions: 136 / 284 pt)
        let bentoSheet = VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .top, spacing: 20) {
                JadeObsidianNoteDeckView(
                    pluginID: QuickNotePlugin.pluginID,
                    surfaceID: "proof.1x1",
                    model: JadeNoteDeckModel(layout: .compact1x1, status: .active, title: "Yujian", items: items1x1, totalCount: 5, activeCount: 2, doneCount: 3, pinnedCount: 1, isPreviewMode: true),
                    resolveText: { $0 },
                    onAction: { _ in }
                )
                .frame(width: 136, height: 136)

                JadeObsidianNoteDeckView(
                    pluginID: QuickNotePlugin.pluginID,
                    surfaceID: "proof.2x1",
                    model: JadeNoteDeckModel(layout: .wide2x1, status: .active, title: "Yujian", items: items2x1, totalCount: 5, activeCount: 3, doneCount: 2, pinnedCount: 1, isPreviewMode: true),
                    resolveText: { $0 },
                    onAction: { _ in }
                )
                .frame(width: 284, height: 136)
            }

            HStack(alignment: .top, spacing: 20) {
                JadeObsidianNoteDeckView(
                    pluginID: QuickNotePlugin.pluginID,
                    surfaceID: "proof.1x2",
                    model: JadeNoteDeckModel(layout: .tall1x2, status: .active, title: "Yujian", items: items1x2, totalCount: 4, activeCount: 4, doneCount: 0, pinnedCount: 1, isPreviewMode: true),
                    resolveText: { $0 },
                    onAction: { _ in }
                )
                .frame(width: 136, height: 284)

                JadeObsidianNoteDeckView(
                    pluginID: QuickNotePlugin.pluginID,
                    surfaceID: "proof.2x2",
                    model: JadeNoteDeckModel(layout: .canvas2x2, status: .active, title: "Yujian", items: items2x2, totalCount: 4, activeCount: 3, doneCount: 1, pinnedCount: 0, isPreviewMode: true),
                    resolveText: { $0 },
                    onAction: { _ in }
                )
                .frame(width: 284, height: 284)
            }
        }
        .padding(28)
        .background(Color(red: 0.045, green: 0.048, blue: 0.054))
        .environment(\.jadeSurfacePalette, .obsidianGold)
        .environment(\.islandSurfaceStyle, .pureObsidian)
        .environment(\.colorScheme, .dark)

        // 2. Independent Compartment State 01 (Quiet Ledger) + State 02 (Unfolded Engraving Deck)
        let compModelQuiet = JadeNoteDeckModel(
            layout: .compartment,
            status: .active,
            title: "Yujian",
            draft: "",
            items: itemsComp,
            totalCount: 4,
            activeCount: 3,
            doneCount: 1,
            pinnedCount: 1,
            isPreviewMode: true
        )
        let compModelUnfolded = JadeNoteDeckModel(
            layout: .compartment,
            status: .active,
            title: "Yujian",
            draft: "Polish Yujian fluid detent animation",
            items: itemsComp,
            totalCount: 4,
            activeCount: 3,
            doneCount: 1,
            pinnedCount: 1,
            isPreviewMode: true
        )
        let compartmentSheet = VStack(spacing: 26) {
            JadeObsidianNoteDeckView(
                pluginID: QuickNotePlugin.pluginID,
                surfaceID: "proof.comp.quiet",
                model: compModelQuiet,
                initialComposerOpen: false,
                resolveText: { $0 },
                onAction: { _ in }
            )
            .frame(width: 584)

            JadeObsidianNoteDeckView(
                pluginID: QuickNotePlugin.pluginID,
                surfaceID: "proof.comp.unfolded",
                model: compModelUnfolded,
                initialComposerOpen: true,
                resolveText: { $0 },
                onAction: { _ in }
            )
            .frame(width: 584)
        }
        .padding(28)
        .background(Color(red: 0.045, green: 0.048, blue: 0.054))
        .environment(\.jadeSurfacePalette, .obsidianGold)
        .environment(\.islandSurfaceStyle, .pureObsidian)
        .environment(\.colorScheme, .dark)

        // 3. Control Center Song Celadon (Light & Dark) — 4×2 Engraving Bar, 2×2 Folded Card, 2×2 Mist Louver Shutter
        let ccSheet = VStack(spacing: 24) {
            ccProofRow(items: itemsCC, scheme: .light)
            ccProofRow(items: itemsCC, scheme: .dark)
        }
        .padding(24)
        .background(Color(red: 0.85, green: 0.90, blue: 0.89))

        let bentoImg = renderRetinaImage(bentoSheet, size: CGSize(width: 496, height: 496))
        let compImg = renderRetinaImage(compartmentSheet, size: CGSize(width: 640, height: 476))
        let ccImg = renderRetinaImage(ccSheet, size: CGSize(width: 720, height: 392))

        XCTAssertGreaterThan(bentoImg.width, 400)
        XCTAssertGreaterThan(compImg.width, 500)
        XCTAssertGreaterThan(ccImg.width, 600)

        if let proofDir, !proofDir.isEmpty {
            let dirURL = URL(fileURLWithPath: proofDir, isDirectory: true)
            try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
            try writePNG(bentoImg, to: dirURL.appendingPathComponent("yujian-bento-matrix.png"))
            try writePNG(compImg, to: dirURL.appendingPathComponent("yujian-compartment-states.png"))
            try writePNG(ccImg, to: dirURL.appendingPathComponent("yujian-control-center.png"))
        }
    }

    @MainActor
    private func ccProofRow(items: [JadeNoteDeckItem], scheme: ColorScheme) -> some View {
        let model2x2 = JadeNoteDeckModel(
            layout: .compact1x1,
            status: .active,
            title: "Yujian",
            items: items,
            totalCount: 3,
            activeCount: 2,
            doneCount: 1,
            pinnedCount: 1,
            isPreviewMode: true,
            controlCenterTileSize: .card2x2
        )
        let model4x2 = JadeNoteDeckModel(
            layout: .wide2x1,
            status: .active,
            title: "Yujian",
            items: items,
            totalCount: 3,
            activeCount: 2,
            doneCount: 1,
            pinnedCount: 1,
            isPreviewMode: true,
            controlCenterTileSize: .wide4x2
        )
        let modelMist = JadeNoteDeckModel(
            layout: .compact1x1,
            status: .mistRedacted,
            title: "Yujian",
            items: [],
            isPreviewMode: true,
            controlCenterTileSize: .card2x2
        )
        return HStack(spacing: 16) {
            JadeObsidianNoteDeckView(
                pluginID: QuickNotePlugin.pluginID,
                surfaceID: "proof.cc.4x2",
                model: model4x2,
                compactControlCenterCard: true,
                resolveText: { $0 },
                onAction: { _ in }
            )
            .frame(width: 316, height: 144)

            JadeObsidianNoteDeckView(
                pluginID: QuickNotePlugin.pluginID,
                surfaceID: "proof.cc.2x2",
                model: model2x2,
                compactControlCenterCard: true,
                resolveText: { $0 },
                onAction: { _ in }
            )
            .frame(width: 162, height: 144)

            JadeObsidianNoteDeckView(
                pluginID: QuickNotePlugin.pluginID,
                surfaceID: "proof.cc.mist",
                model: modelMist,
                compactControlCenterCard: true,
                resolveText: { $0 },
                onAction: { _ in }
            )
            .frame(width: 152, height: 144)
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(scheme == .dark ? Color(red: 0.06, green: 0.09, blue: 0.085) : Color(red: 0.89, green: 0.93, blue: 0.92))
        )
        .environment(\.jadeSurfacePalette, .celadon)
        .environment(\.colorScheme, scheme)
    }

    @MainActor
    private func renderRetinaImage<V: View>(_ view: V, size: CGSize) -> CGImage {
        let scale: CGFloat = 2.0
        let hosting = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
        hosting.frame = CGRect(origin: .zero, size: size)
        hosting.wantsLayer = true
        hosting.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        hosting.layoutSubtreeIfNeeded()

        let pixelW = Int(size.width * scale)
        let pixelH = Int(size.height * scale)
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixelW,
            pixelsHigh: pixelH,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            fatalError("Unable to allocate Retina bitmap rep")
        }
        rep.size = size
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        guard let cg = rep.cgImage else {
            fatalError("Unable to extract CGImage from bitmap rep")
        }
        return cg
    }

    private func writePNG(_ image: CGImage, to url: URL) throws {
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else {
            throw CocoaError(.fileWriteUnknown)
        }
    }
}
