import AppKit
import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import XCTest
@testable import WeaveDesignSystem
@testable import WeaveKernelCore
@testable import WeaveMenuBarPlugin
@testable import WeavePluginKit

final class LianxingMenuBarInstrumentTests: XCTestCase {

    @MainActor
    func testLianxingSupportsFourSizesOpenDropdownActionControlCenterMistAndDualStateCompartment() async throws {
        var dropdownOpened = false
        let sampleItems = MockMenuBarScanner.sampleItems()
        let scanner = MockMenuBarScanner(
            trusted: true,
            items: sampleItems,
            runningBundleIDs: Set(sampleItems.map(\.bundleID))
        )
        let plugin = WeaveMenuBarPlugin(
            hostActions: MenuBarPluginHostActions(
                openDropdown: { dropdownOpened = true }
            ),
            scanner: scanner,
            assessmentController: MockMenuBarAssessmentController(loaded: true, compatible: true, detail: "ready"),
            spacerController: MockMenuBarSpacerController(),
            eligibilityProvider: { .eligible },
            macOSMajorVersionProvider: { 27 },
            observeWorkspaceNotifications: false
        )

        let widget = try XCTUnwrap(plugin.islandWidgets.first)
        XCTAssertEqual(
            widget.supportedSizes,
            [.small1x1, .wide2x1, .tall1x2, .canvas2x2],
            "Lianxing must expose all four Island Bento sizes (`1×1 · 2×1 · 1×2 · 2×2`)"
        )
        XCTAssertEqual(widget.placement, .both)

        let ctx = PluginContext(
            pluginID: WeaveMenuBarPlugin.pluginID,
            grantedCapabilities: [],
            kernelVersion: SemanticVersion(major: 1, minor: 0, patch: 0)
        )
        try await plugin.activate(context: ctx)
        defer { Task { await plugin.deactivate() } }

        // 1. Verify layout projection across all 4 Bento sizes + compartment
        for (size, expectedLayout): (IslandWidgetSize, JadeMenuBarDeckLayout) in [
            (.small1x1, .compact1x1),
            (.wide2x1, .wide2x1),
            (.tall1x2, .tall1x2),
            (.canvas2x2, .canvas2x2),
        ] {
            let snap = await plugin.renderIslandWidget(
                widgetID: WeaveMenuBarPlugin.widgetID,
                size: size,
                isCompartment: false,
                fieldValues: [:]
            )
            guard case .menuBarDeck(_, let model) = snap.nodes.first else {
                return XCTFail("Expected .menuBarDeck for size \(size)")
            }
            XCTAssertEqual(model.layout, expectedLayout)
        }

        // 2. Verify `menubar.openDropdown` action invokes hostActions.openDropdown() (Control Center 4×2 brass pull tab!)
        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: WeaveMenuBarPlugin.pluginID,
                surfaceID: WeaveMenuBarPlugin.widgetID,
                actionID: WeaveMenuBarPlugin.ActionID.openDropdown
            ),
            widgetID: WeaveMenuBarPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: false
        )
        XCTAssertTrue(dropdownOpened, "Dispatching menubar.openDropdown must trigger hostActions.openDropdown")

        // 3. Verify Control Center 4×2, 2×2 & Mist Shutter redaction (zero private app leakage)
        let cc4x2 = await plugin.controlCenterState(
            for: ControlCenterBuiltInID.menuBarDrawer,
            size: .wide4x2,
            mistEnabled: false
        )
        if case .menuBarDeck(_, let m4x2) = cc4x2.cardSnapshot?.nodes.first {
            XCTAssertEqual(m4x2.controlCenterTileSize, .wide4x2)
        } else {
            XCTFail("Expected .menuBarDeck for Control Center 4×2")
        }

        let ccMist = await plugin.controlCenterState(
            for: ControlCenterBuiltInID.menuBarDrawer,
            size: .wide4x2,
            mistEnabled: true
        )
        XCTAssertTrue(ccMist.isMistRedacted)
        if case .menuBarDeck(_, let mistModel) = ccMist.cardSnapshot?.nodes.first {
            XCTAssertEqual(mistModel.status, .mistRedacted)
            XCTAssertTrue(mistModel.items.isEmpty)
        } else {
            XCTFail("Expected .mistRedacted .menuBarDeck under Mist Shield")
        }

        // 4. Verify Compartment State 01 (~142 pt) < State 02 (~320+ pt) dynamic height contract
        let compModel = Self.makePrototypeModel(layout: .compartment)
        let s1Host = NSHostingController(
            rootView: JadeObsidianMenuBarDeckView(
                pluginID: WeaveMenuBarPlugin.pluginID,
                surfaceID: WeaveMenuBarPlugin.widgetID,
                model: compModel,
                initialExpandedDrawer: false,
                resolveText: Self.resolveSampleText,
                onAction: { _ in }
            )
            .environment(\.jadeSurfacePalette, .obsidianGold)
        )
        let s2Host = NSHostingController(
            rootView: JadeObsidianMenuBarDeckView(
                pluginID: WeaveMenuBarPlugin.pluginID,
                surfaceID: WeaveMenuBarPlugin.widgetID,
                model: compModel,
                initialExpandedDrawer: true,
                resolveText: Self.resolveSampleText,
                onAction: { _ in }
            )
            .environment(\.jadeSurfacePalette, .obsidianGold)
        )
        let s1Size = s1Host.sizeThatFits(in: CGSize(width: 584, height: 600))
        let s2Size = s2Host.sizeThatFits(in: CGSize(width: 584, height: 600))
        XCTAssertLessThanOrEqual(s1Size.height, 165)
        XCTAssertGreaterThanOrEqual(s2Size.height, 320, "State 02 Expanded Constellation must reach ≥ 320 pt for multi-row star vault")
        XCTAssertGreaterThan(s2Size.height, s1Size.height + 140)
    }

    @MainActor
    func testLianxingHorologicalInstrumentsVisualProofSheets() throws {
        let proofDir = ProcessInfo.processInfo.environment["WEAVE_LIANXING_PROOF_DIR"]
            ?? ProcessInfo.processInfo.environment["TEST_RUNNER_WEAVE_LIANXING_PROOF_DIR"]

        // Sheet 1: Island 4-Size Obsidian Gold Bento Matrix (`1×1 · 2×1 · 1×2 · 2×2`)
        let bentoBoard = ZStack {
            Color(red: 0.04, green: 0.045, blue: 0.055)
            VStack(alignment: .leading, spacing: 20) {
                Text("LIANXING // 敛星 · 4-SIZE ISLAND BENTO MATRIX (2× RETINA)")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .tracking(1.6)
                    .foregroundStyle(Color(red: 0.89, green: 0.76, blue: 0.48))

                HStack(alignment: .top, spacing: 20) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("1×1 POCKET STAR-GATE IRIS")
                            .font(.system(size: 9, weight: .medium, design: .rounded))
                            .tracking(1.0)
                            .foregroundStyle(Color.white.opacity(0.60))
                        JadeObsidianMenuBarDeckView(
                            pluginID: WeaveMenuBarPlugin.pluginID,
                            surfaceID: WeaveMenuBarPlugin.widgetID,
                            model: Self.makePrototypeModel(layout: .compact1x1),
                            resolveText: Self.resolveSampleText,
                            onAction: { _ in }
                        )
                        .environment(\.jadeSurfacePalette, .obsidianGold)
                        .frame(width: 136, height: 136)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("2×1 HORIZONTAL STAR-TRAY")
                            .font(.system(size: 9, weight: .medium, design: .rounded))
                            .tracking(1.0)
                            .foregroundStyle(Color.white.opacity(0.60))
                        JadeObsidianMenuBarDeckView(
                            pluginID: WeaveMenuBarPlugin.pluginID,
                            surfaceID: WeaveMenuBarPlugin.widgetID,
                            model: Self.makePrototypeModel(layout: .wide2x1),
                            resolveText: Self.resolveSampleText,
                            onAction: { _ in }
                        )
                        .environment(\.jadeSurfacePalette, .obsidianGold)
                        .frame(width: 284, height: 136)
                    }
                }

                HStack(alignment: .top, spacing: 20) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("1×2 VERTICAL STAR-VAULT")
                            .font(.system(size: 9, weight: .medium, design: .rounded))
                            .tracking(1.0)
                            .foregroundStyle(Color.white.opacity(0.60))
                        JadeObsidianMenuBarDeckView(
                            pluginID: WeaveMenuBarPlugin.pluginID,
                            surfaceID: WeaveMenuBarPlugin.widgetID,
                            model: Self.makePrototypeModel(layout: .tall1x2),
                            resolveText: Self.resolveSampleText,
                            onAction: { _ in }
                        )
                        .environment(\.jadeSurfacePalette, .obsidianGold)
                        .frame(width: 136, height: 284)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("2×2 MASTER STAR-VAULT CONSOLE")
                            .font(.system(size: 9, weight: .medium, design: .rounded))
                            .tracking(1.0)
                            .foregroundStyle(Color.white.opacity(0.60))
                        JadeObsidianMenuBarDeckView(
                            pluginID: WeaveMenuBarPlugin.pluginID,
                            surfaceID: WeaveMenuBarPlugin.widgetID,
                            model: Self.makePrototypeModel(layout: .canvas2x2),
                            resolveText: Self.resolveSampleText,
                            onAction: { _ in }
                        )
                        .environment(\.jadeSurfacePalette, .obsidianGold)
                        .frame(width: 284, height: 284)
                    }
                }
            }
            .padding(24)
        }
        let bentoImage = renderRetinaImage(bentoBoard, size: CGSize(width: 488, height: 560))
        XCTAssertGreaterThan(bentoImage.width, 0)

        // Sheet 2: Notch-Fused Lianxing Compartment (`State 01 Veiled Vault` ↔ `State 02 Expanded Constellation`)
        let compModel = Self.makePrototypeModel(layout: .compartment)
        let compBoard = ZStack {
            Color(red: 0.04, green: 0.045, blue: 0.055)
            VStack(alignment: .leading, spacing: 20) {
                Text("STATE 01 // VEILED VAULT — CLOSED STAR-GATE IRIS")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .tracking(1.3)
                    .foregroundStyle(Color(red: 0.89, green: 0.76, blue: 0.48))

                JadeObsidianMenuBarDeckView(
                    pluginID: WeaveMenuBarPlugin.pluginID,
                    surfaceID: WeaveMenuBarPlugin.widgetID,
                    model: compModel,
                    initialExpandedDrawer: false,
                    resolveText: Self.resolveSampleText,
                    onAction: { _ in }
                )
                .environment(\.jadeSurfacePalette, .obsidianGold)
                .frame(width: 584)

                Text("STATE 02 // EXPANDED CONSTELLATION — DEPLOYED STAR DRAWER")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .tracking(1.3)
                    .foregroundStyle(Color(red: 0.96, green: 0.78, blue: 0.44))

                JadeObsidianMenuBarDeckView(
                    pluginID: WeaveMenuBarPlugin.pluginID,
                    surfaceID: WeaveMenuBarPlugin.widgetID,
                    model: compModel,
                    initialExpandedDrawer: true,
                    resolveText: Self.resolveSampleText,
                    onAction: { _ in }
                )
                .environment(\.jadeSurfacePalette, .obsidianGold)
                .frame(width: 584)
            }
            .padding(24)
        }
        let compImage = renderRetinaImage(compBoard, size: CGSize(width: 632, height: 590))
        XCTAssertGreaterThan(compImage.width, 0)

        // Sheet 3: Direct Menu Bar Star-Vault Dropdown + Liquid Celadon Control Center (Light & Dark!)
        let ccAndDropdownBoard = VStack(spacing: 18) {
            Self.makeCeladonShowcaseRow(scheme: .light)
            Self.makeCeladonShowcaseRow(scheme: .dark)
        }
        .padding(20)
        .background(Color(red: 0.52, green: 0.58, blue: 0.59))
        let ccAndDropdownImage = renderRetinaImage(ccAndDropdownBoard, size: CGSize(width: 960, height: 960))
        XCTAssertGreaterThan(ccAndDropdownImage.width, 0)

        if let proofDir, !proofDir.isEmpty {
            let dirURL = URL(fileURLWithPath: proofDir, isDirectory: true)
            try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
            try writePNG(bentoImage, to: dirURL.appendingPathComponent("lianxing-bento-matrix.png"))
            try writePNG(compImage, to: dirURL.appendingPathComponent("lianxing-compartment-states.png"))
            try writePNG(ccAndDropdownImage, to: dirURL.appendingPathComponent("lianxing-dropdown-and-cc.png"))
        }
    }

    @MainActor
    private static func makeCeladonShowcaseRow(scheme: ColorScheme) -> some View {
        let isDark = scheme == .dark
        let dropdownModel = makePrototypeModel(layout: .standalonePopover)
        let cc4x2Model = makePrototypeModel(layout: .wide2x1, controlCenterTileSize: .wide4x2)
        let mistModel = JadeMenuBarDeckModel(
            status: .mistRedacted,
            titleKey: "plugin.menubar.widget.title",
            layout: .compact1x1,
            controlCenterTileSize: .card2x2
        )

        return HStack(alignment: .top, spacing: 18) {
            // Left: Direct Menu Bar Star-Vault Dropdown (`520 pt` wide)
            JadeObsidianMenuBarDeckView(
                pluginID: WeaveMenuBarPlugin.pluginID,
                surfaceID: WeaveMenuBarPlugin.widgetID,
                model: dropdownModel,
                viewportHeight: 360,
                showsBackdrop: false,
                standaloneMenuBarDropdown: true,
                resolveText: resolveSampleText,
                onAction: { _ in }
            )
            .frame(width: 520, height: 420)

            // Right: Liquid Celadon Control Center Suite (`menuBarReveal` Iris + `menuBarScan` Rotary Disc + `4×2` STAR-TRAY + Mist Shutter)
            VStack(alignment: .leading, spacing: 10) {
                Text(isDark ? "DARK CELADON CONTROL CENTER // 玄墨青玉" : "LIGHT CELADON CONTROL CENTER // 宋瓷青玉")
                    .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                    .tracking(1.1)
                    .foregroundStyle(isDark ? Color(red: 0.89, green: 0.76, blue: 0.48) : Color(red: 0.16, green: 0.25, blue: 0.23))

                HStack(spacing: 10) {
                    LianxingControlCenterTile(
                        kind: .revealIris,
                        title: "Reveal Bar",
                        subtitle: "12 HIDDEN",
                        size: .small1x1,
                        isActive: false,
                        action: {}
                    )
                    .frame(width: 84, height: 84)

                    LianxingControlCenterTile(
                        kind: .scanDial,
                        title: "Scan",
                        subtitle: "SCAN · ACTIVE",
                        size: .small1x1,
                        isActive: false,
                        action: {}
                    )
                    .frame(width: 84, height: 84)

                    JadeObsidianMenuBarDeckView(
                        pluginID: WeaveMenuBarPlugin.pluginID,
                        surfaceID: WeaveMenuBarPlugin.widgetID,
                        model: mistModel,
                        compactControlCenterCard: true,
                        resolveText: resolveSampleText,
                        onAction: { _ in }
                    )
                    .frame(width: 158, height: 84)
                }

                // 4×2 Wide STAR-TRAY // 星盘 Card with right-edge brass hinged latch
                JadeObsidianMenuBarDeckView(
                    pluginID: WeaveMenuBarPlugin.pluginID,
                    surfaceID: WeaveMenuBarPlugin.widgetID,
                    model: cc4x2Model,
                    compactControlCenterCard: true,
                    resolveText: resolveSampleText,
                    onAction: { _ in }
                )
                .frame(width: 346, height: 126)

                // 2×2 Compact Card + 2×1 Reveal Pill
                HStack(spacing: 10) {
                    JadeObsidianMenuBarDeckView(
                        pluginID: WeaveMenuBarPlugin.pluginID,
                        surfaceID: WeaveMenuBarPlugin.widgetID,
                        model: makePrototypeModel(layout: .compact1x1, controlCenterTileSize: .card2x2),
                        compactControlCenterCard: true,
                        resolveText: resolveSampleText,
                        onAction: { _ in }
                    )
                    .frame(width: 168, height: 128)

                    VStack(spacing: 10) {
                        LianxingControlCenterTile(
                            kind: .revealIris,
                            title: "Lianxing Reveal",
                            subtitle: "REVEALED",
                            size: .pill2x1,
                            isActive: true,
                            action: {}
                        )
                        .frame(width: 168, height: 59)

                        LianxingControlCenterTile(
                            kind: .scanDial,
                            title: "Scan Bar",
                            subtitle: "SCAN · ACTIVE",
                            size: .pill2x1,
                            isActive: false,
                            action: {}
                        )
                        .frame(width: 168, height: 59)
                    }
                }
            }
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(isDark ? Color(red: 0.08, green: 0.11, blue: 0.11) : Color(red: 0.85, green: 0.90, blue: 0.90))
            )
        }
        .environment(\.jadeSurfacePalette, .celadon)
        .environment(\.colorScheme, scheme)
    }

    private static func makePrototypeModel(
        layout: JadeMenuBarDeckLayout,
        controlCenterTileSize: ControlCenterTileSize? = nil
    ) -> JadeMenuBarDeckModel {
        let specs: [(String, String, Bool, Bool)] = [
            ("com.example.wifi", "WiFi Monitor", false, true),
            ("com.example.audio", "SoundSource", false, false),
            ("com.example.battery", "AlDente Battery", false, false),
            ("com.example.calendar", "Fantastical Calendar", false, false),
            ("com.example.term", "Terminal Helper", false, false),
            ("com.example.cloud", "CloudSync Drive", false, false),
            ("com.example.settings", "Raycast Settings", false, false),
            ("com.example.vpn", "Tailscale VPN", true, false),
            ("com.example.clip", "Clipboard Vault", true, false),
            ("com.example.lock", "1Password Lock", true, false),
            ("com.example.sync", "Dropbox Sync", true, false),
            ("com.example.focus", "Moon Focus", true, false),
            ("com.example.docker", "Docker Code", true, false),
            ("com.example.audio2", "Headphones Monitor", true, false),
            ("com.example.bell", "Notify Bell", true, false),
        ]
        let items = specs.enumerated().map { idx, spec in
            JadeMenuBarDeckAppItem(
                bundleID: spec.0,
                appName: spec.1,
                appBundlePath: nil,
                isHidden: spec.2,
                tier: spec.2 ? .collected : .pinnedVisible,
                isFavoritePinned: spec.3,
                isRunning: true,
                isOverflowed: idx == 10,
                itemCount: idx == 4 ? 2 : 1,
                primaryItemID: "\(spec.0)#0"
            )
        }
        return JadeMenuBarDeckModel(
            status: .active,
            titleKey: "plugin.menubar.widget.title",
            engineStatusKey: "plugin.menubar.status.nativeSwitchesActive",
            engineTone: .jade,
            isTemporarilyRevealed: false,
            hiddenCount: 12,
            totalCount: items.count,
            items: items,
            layout: layout,
            controlCenterTileSize: controlCenterTileSize
        )
    }

    private static func resolveSampleText(_ key: String) -> String {
        switch key {
        case "plugin.menubar.widget.title": return "敛星"
        case "plugin.menubar.label.visibleBar": return "VISIBLE BAR"
        case "plugin.menubar.label.hiddenVault": return "HIDDEN VAULT"
        case "plugin.menubar.label.veiledVault": return "VEILED VAULT"
        case "plugin.menubar.label.veiledCount": return "%lld VEILED"
        case "plugin.menubar.label.veiledApps": return "%lld VEILED APPS"
        case "plugin.menubar.label.meridianBar": return "MERIDIAN PARTITION BAR"
        case "plugin.menubar.label.visibleVeiledShort": return "VISIBLE  |  VEILED"
        case "plugin.menubar.label.starTray": return "STAR-TRAY // 星盘"
        case "plugin.menubar.label.starVaultSubtitle": return "STAR-VAULT · 星穹"
        case "plugin.menubar.label.scanActive": return "SCAN · ACTIVE"
        case "plugin.menubar.label.openDropdown": return "Open Star-Vault"
        case "plugin.menubar.label.mistShielded": return "Star-Vault Shielded"
        case "plugin.menubar.filter.all": return "ALL"
        case "plugin.menubar.filter.running": return "ACTIVE"
        case "plugin.menubar.filter.collected": return "VEILED"
        case "plugin.menubar.status.nativeSwitchesActive": return "AUTO-COLLAPSE ACTIVE"
        case "plugin.menubar.action.reveal": return "Reveal Bar"
        case "plugin.menubar.action.rehide": return "Veil Bar"
        case "plugin.menubar.action.scan": return "Scan Bar"
        case "plugin.menubar.action.open": return "Open"
        case "plugin.menubar.search.placeholder": return "Search menu bar apps…"
        case "controlCenter.menubar.revealed": return "Revealed"
        default: return key
        }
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
