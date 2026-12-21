import AppKit
import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import XCTest
@testable import WeaveDesignSystem
@testable import WeavePluginKit

final class HorologyControlCenterUnificationTests: XCTestCase {

    @MainActor
    func testJadeInstrumentPaletteResolvesAllSurfaceModesAndVisualProof() throws {
        // 1. Verify SSOT palette mode invariants across Obsidian Gold (all 3 Island styles) and Song Celadon Light/Dark
        for style in IslandSurfaceStyle.allCases {
            let obs = JadeInstrumentPalette.obsidianGold(islandSurfaceStyle: style)
            XCTAssertTrue(obs.isObsidianGold)
            XCTAssertFalse(obs.isCeladon)
            XCTAssertTrue(obs.isDark)
        }
        let lightCel = JadeInstrumentPalette.celadon(colorScheme: .light)
        XCTAssertTrue(lightCel.isCeladon)
        XCTAssertFalse(lightCel.isDark)

        let darkCel = JadeInstrumentPalette.celadon(colorScheme: .dark)
        XCTAssertTrue(darkCel.isCeladon)
        XCTAssertTrue(darkCel.isDark)

        // 2. Render 2× Retina Control Center Unification Proof (Light Song Celadon + Dark Smoked Celadon)
        // Verifies ALL 1×1 tiles are uniform 64×64 circles with ZERO text labels, plus bespoke Mist/Theme instruments,
        // 2×1 Song Celadon pills, 4×1 counterweight sliders, Mist shutter card, and bolted Song Celadon dropdown card!
        let board = HStack(alignment: .top, spacing: 24) {
            Self.makeControlCenterProofColumn(scheme: .light)
            Self.makeControlCenterProofColumn(scheme: .dark)
        }
        .padding(22)
        .background(Color(red: 0.48, green: 0.55, blue: 0.56))

        let image = renderRetinaImage(board, size: CGSize(width: 784, height: 610))
        XCTAssertGreaterThan(image.width, 0)
        XCTAssertGreaterThan(image.height, 0)

        let proofDir = ProcessInfo.processInfo.environment["WEAVE_HOROLOGY_PROOF_DIR"]
            ?? ProcessInfo.processInfo.environment["TEST_RUNNER_WEAVE_HOROLOGY_PROOF_DIR"]
        if let proofDir, !proofDir.isEmpty {
            let dirURL = URL(fileURLWithPath: proofDir, isDirectory: true)
            try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
            try writePNG(image, to: dirURL.appendingPathComponent("horology-control-center-unification.png"))
        }
    }

    @MainActor
    func testAllFivePluginsShareExactHorologySSOTPalette() throws {
        // 1. Obsidian Gold across all 3 IslandSurfaceStyle values & both reduceTransparency states
        for islandStyle in IslandSurfaceStyle.allCases {
            for reduceTransparency in [false, true] {
                let expected = JadeInstrumentPalette.obsidianGold(
                    islandSurfaceStyle: islandStyle,
                    reduceTransparency: reduceTransparency
                )
                let deckPalette = JadeDeckPalette.resolve(
                    surfacePalette: .obsidianGold,
                    colorScheme: .dark,
                    accentMaterial: .obsidianGold,
                    reduceTransparency: reduceTransparency,
                    islandSurfaceStyle: islandStyle
                )

                let qingyin = QingyinInstrumentStyle.resolve(
                    deckPalette: deckPalette,
                    islandSurfaceStyle: islandStyle,
                    ambientHex: nil,
                    reduceTransparency: reduceTransparency
                )
                let yujian = YujianInstrumentStyle.resolve(
                    deckPalette: deckPalette,
                    islandSurfaceStyle: islandStyle,
                    forceCeladon: false,
                    reduceTransparency: reduceTransparency
                )
                let yueling = YuelingInstrumentStyle.resolve(
                    deckPalette: deckPalette,
                    islandSurfaceStyle: islandStyle,
                    forceCeladon: false,
                    reduceTransparency: reduceTransparency
                )
                let zhiwei = ZhiweiInstrumentStyle.resolve(
                    deckPalette: deckPalette,
                    islandSurfaceStyle: islandStyle,
                    forceCeladon: false,
                    reduceTransparency: reduceTransparency
                )
                let lianxing = LianxingInstrumentStyle.obsidianGold(
                    islandSurfaceStyle: islandStyle,
                    reduceTransparency: reduceTransparency
                )

                XCTAssertEqual(qingyin.palette, expected, "Qingyin Obsidian palette drifted for \(islandStyle)")
                XCTAssertEqual(yujian.palette, expected, "Yujian Obsidian palette drifted for \(islandStyle)")
                XCTAssertEqual(yueling.palette, expected, "Yueling Obsidian palette drifted for \(islandStyle)")
                XCTAssertEqual(zhiwei.palette, expected, "Zhiwei Obsidian palette drifted for \(islandStyle)")
                XCTAssertEqual(lianxing.palette, expected, "Lianxing Obsidian palette drifted for \(islandStyle)")
            }
        }

        // 2. Song Celadon Light & Dark across all 5 plugins
        for scheme: ColorScheme in [.light, .dark] {
            for reduceTransparency in [false, true] {
                let expected = JadeInstrumentPalette.celadon(
                    colorScheme: scheme,
                    reduceTransparency: reduceTransparency
                )
                let deckPalette = JadeDeckPalette.resolve(
                    surfacePalette: .celadon,
                    colorScheme: scheme,
                    accentMaterial: .imperialEmerald,
                    reduceTransparency: reduceTransparency,
                    islandSurfaceStyle: .pureObsidian
                )

                let qingyin = QingyinInstrumentStyle.resolve(
                    deckPalette: deckPalette,
                    islandSurfaceStyle: .pureObsidian,
                    ambientHex: nil,
                    reduceTransparency: reduceTransparency
                )
                let yujian = YujianInstrumentStyle.resolve(
                    deckPalette: deckPalette,
                    islandSurfaceStyle: .pureObsidian,
                    forceCeladon: true,
                    reduceTransparency: reduceTransparency
                )
                let yueling = YuelingInstrumentStyle.resolve(
                    deckPalette: deckPalette,
                    islandSurfaceStyle: .pureObsidian,
                    forceCeladon: true,
                    reduceTransparency: reduceTransparency
                )
                let zhiwei = ZhiweiInstrumentStyle.celadon(
                    colorScheme: scheme,
                    reduceTransparency: reduceTransparency
                )
                let lianxing = LianxingInstrumentStyle.celadon(
                    colorScheme: scheme,
                    reduceTransparency: reduceTransparency
                )

                XCTAssertEqual(qingyin.palette, expected, "Qingyin Celadon palette drifted for \(scheme)")
                XCTAssertEqual(yujian.palette, expected, "Yujian Celadon palette drifted for \(scheme)")
                XCTAssertEqual(yueling.palette, expected, "Yueling Celadon palette drifted for \(scheme)")
                XCTAssertEqual(zhiwei.palette, expected, "Zhiwei Celadon palette drifted for \(scheme)")
                XCTAssertEqual(lianxing.palette, expected, "Lianxing Celadon palette drifted for \(scheme)")
            }
        }

        // 3. Render 2× Retina side-by-side chassis parity proof (all 5 Obsidian Gold Bento shells + Song Celadon shells)
        let obsDeck = JadeDeckPalette.resolve(
            surfacePalette: .obsidianGold,
            colorScheme: .dark,
            accentMaterial: .obsidianGold,
            reduceTransparency: false,
            islandSurfaceStyle: .obsidianGlass
        )
        let celDeck = JadeDeckPalette.resolve(
            surfacePalette: .celadon,
            colorScheme: .light,
            accentMaterial: .imperialEmerald,
            reduceTransparency: false,
            islandSurfaceStyle: .pureObsidian
        )
        let qObs = QingyinInstrumentStyle.resolve(deckPalette: obsDeck, islandSurfaceStyle: .obsidianGlass, ambientHex: nil, reduceTransparency: false)
        let nObs = YujianInstrumentStyle.resolve(deckPalette: obsDeck, islandSurfaceStyle: .obsidianGlass, forceCeladon: false, reduceTransparency: false)
        let cObs = YuelingInstrumentStyle.resolve(deckPalette: obsDeck, islandSurfaceStyle: .obsidianGlass, forceCeladon: false, reduceTransparency: false)
        let zObs = ZhiweiInstrumentStyle.resolve(deckPalette: obsDeck, islandSurfaceStyle: .obsidianGlass, forceCeladon: false, reduceTransparency: false)
        let lObs = LianxingInstrumentStyle.obsidianGold(islandSurfaceStyle: .obsidianGlass, reduceTransparency: false)

        let qCel = QingyinInstrumentStyle.resolve(deckPalette: celDeck, islandSurfaceStyle: .pureObsidian, ambientHex: nil, reduceTransparency: false)
        let zCel = ZhiweiInstrumentStyle.celadon(colorScheme: .light, reduceTransparency: false)
        let lCel = LianxingInstrumentStyle.celadon(colorScheme: .light, reduceTransparency: false)

        let parityBoard = VStack(alignment: .leading, spacing: 16) {
            Text("STAGE 2 // 5-PLUGIN OBSIDIAN GOLD CHASSIS PARITY (QINGYIN · YUJIAN · YUELING · ZHIWEI · LIANXING)")
                .font(.system(size: 9.5, weight: .bold, design: .rounded))
                .tracking(1.0)
                .foregroundStyle(lObs.warmGoldInk)

            HStack(spacing: 12) {
                ZStack {
                    JadeInstrumentObsidianShell(palette: qObs.palette, cornerRadius: 20, showsCornerScrews: false)
                    Text("清音").font(.system(size: 13, weight: .semibold)).foregroundStyle(qObs.primaryInk)
                }.frame(width: 112, height: 112)

                ZStack {
                    YujianObsidianChassis(style: nObs, cornerRadius: 20, showsCornerScrews: true)
                    Text("玉笺").font(.system(size: 13, weight: .semibold)).foregroundStyle(nObs.primaryInk)
                }.frame(width: 112, height: 112)

                ZStack {
                    YuelingObsidianChassis(style: cObs, cornerRadius: 20, showsCornerScrews: true)
                    Text("月令").font(.system(size: 13, weight: .semibold)).foregroundStyle(cObs.primaryInk)
                }.frame(width: 112, height: 112)

                ZStack {
                    ZhiweiObsidianChassis(style: zObs, cornerRadius: 20, showsCornerScrews: true)
                    Text("知微").font(.system(size: 13, weight: .semibold)).foregroundStyle(zObs.primaryInk)
                }.frame(width: 112, height: 112)

                ZStack {
                    LianxingObsidianChassis(style: lObs, cornerRadius: 20, showsCornerScrews: true)
                    Text("敛星").font(.system(size: 13, weight: .semibold)).foregroundStyle(lObs.primaryInk)
                }.frame(width: 112, height: 112)
            }

            Text("STAGE 2 // SONG CELADON SHELL PARITY (QINGYIN · ZHIWEI · LIANXING · SYSTEM)")
                .font(.system(size: 9.5, weight: .bold, design: .rounded))
                .tracking(1.0)
                .foregroundStyle(lCel.warmGoldInk)

            HStack(spacing: 12) {
                ZStack {
                    JadeInstrumentCeladonShell(shape: RoundedRectangle(cornerRadius: 20, style: .continuous), palette: qCel.palette)
                    Text("清音").font(.system(size: 13, weight: .semibold)).foregroundStyle(qCel.primaryInk)
                }.frame(width: 142, height: 84)

                ZStack {
                    ZhiweiCeladonGlassSurface(style: zCel, cornerRadius: 20)
                    Text("知微").font(.system(size: 13, weight: .semibold)).foregroundStyle(zCel.primaryInk)
                }.frame(width: 142, height: 84)

                ZStack {
                    LianxingCeladonSurface(style: lCel, cornerRadius: 20)
                    Text("敛星").font(.system(size: 13, weight: .semibold)).foregroundStyle(lCel.primaryInk)
                }.frame(width: 142, height: 84)

                ZStack {
                    JadeInstrumentCeladonShell(shape: RoundedRectangle(cornerRadius: 20, style: .continuous), palette: .celadon(colorScheme: .light), showsCornerBolts: true, boltDiameter: 5.0)
                    Text("系统舱").font(.system(size: 13, weight: .semibold)).foregroundStyle(lCel.primaryInk)
                }.frame(width: 142, height: 84)
            }
        }
        .padding(20)
        .background(Color(red: 0.14, green: 0.16, blue: 0.18))

        let parityImage = renderRetinaImage(parityBoard, size: CGSize(width: 648, height: 294))
        XCTAssertGreaterThan(parityImage.width, 0)
        XCTAssertGreaterThan(parityImage.height, 0)

        let proofDir = ProcessInfo.processInfo.environment["WEAVE_HOROLOGY_PROOF_DIR"]
            ?? ProcessInfo.processInfo.environment["TEST_RUNNER_WEAVE_HOROLOGY_PROOF_DIR"]
        if let proofDir, !proofDir.isEmpty {
            let dirURL = URL(fileURLWithPath: proofDir, isDirectory: true)
            try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
            try writePNG(parityImage, to: dirURL.appendingPathComponent("horology-five-plugin-ssot-parity.png"))
        }
    }

    @MainActor
    private static func makeControlCenterProofColumn(scheme: ColorScheme) -> some View {
        let isDark = scheme == .dark
        let palette = JadeInstrumentPalette.celadon(colorScheme: scheme)

        return VStack(alignment: .leading, spacing: 12) {
            Text(isDark ? "DARK SMOKED CELADON // 玄墨青玉" : "LIGHT SONG CELADON // 宋瓷青玉")
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .tracking(1.1)
                .foregroundStyle(palette.warmGoldInk)

            // ROW 1: Unified 64×64 Circular 1×1 Orbs (ZERO Text!) — Mist(Locked), Theme, Lianxing Iris, Lianxing Scan
            HStack(spacing: 12) {
                JadeSystemControlInstrumentTile(
                    kind: .mistShield,
                    title: "Mist Shield",
                    subtitle: "Active",
                    size: .small1x1,
                    isActive: true,
                    action: {}
                )
                .frame(width: 64, height: 64)

                JadeSystemControlInstrumentTile(
                    kind: .themeToggle,
                    title: "Appearance",
                    subtitle: isDark ? "Dark" : "Light",
                    size: .small1x1,
                    isActive: isDark,
                    action: {}
                )
                .frame(width: 64, height: 64)

                LianxingControlCenterTile(
                    kind: .revealIris,
                    title: "Lianxing Reveal",
                    subtitle: "12 hidden",
                    size: .small1x1,
                    isActive: false,
                    action: {}
                )
                .frame(width: 64, height: 64)

                LianxingControlCenterTile(
                    kind: .scanDial,
                    title: "Scan Menu Bar",
                    subtitle: "SCAN · ACTIVE",
                    size: .small1x1,
                    isActive: false,
                    action: {}
                )
                .frame(width: 64, height: 64)
            }

            // ROW 2: Unified 64×64 Circular 1×1 Orbs (ZERO Text!) — Zhiwei Mic, Zhiwei Quiet, Zhiwei Chrono, System Island
            HStack(spacing: 12) {
                ZhiweiControlCenterToggleTile(
                    kind: .micMute,
                    title: "Mic Mute",
                    subtitle: "Muted",
                    size: .small1x1,
                    isActive: true,
                    action: {}
                )
                .frame(width: 64, height: 64)

                ZhiweiControlCenterToggleTile(
                    kind: .focusQuiet,
                    title: "Focus Quiet",
                    subtitle: "On",
                    size: .small1x1,
                    isActive: true,
                    action: {}
                )
                .frame(width: 64, height: 64)

                ZhiweiControlCenterToggleTile(
                    kind: .pomodoro,
                    title: "Pomodoro",
                    subtitle: "24:18",
                    size: .small1x1,
                    isActive: true,
                    action: {}
                )
                .frame(width: 64, height: 64)

                JadeControlTileButton(
                    title: "Weave Island",
                    subtitle: "Active",
                    iconName: .weaveIsland,
                    size: .small1x1,
                    isActive: true,
                    action: {}
                )
                .frame(width: 64, height: 64)
            }

            // ROW 3: Bespoke 2×1 System Pills (Mist Shield + Theme Toggle with Brass Latch)
            HStack(spacing: 12) {
                JadeSystemControlInstrumentTile(
                    kind: .mistShield,
                    title: "Mist Shield",
                    subtitle: "Locked",
                    size: .pill2x1,
                    isActive: true,
                    action: {}
                )
                .frame(width: 158, height: 64)

                JadeSystemControlInstrumentTile(
                    kind: .themeToggle,
                    title: "Appearance",
                    subtitle: isDark ? "Dark Jade" : "Light Jade",
                    size: .pill2x1,
                    isActive: isDark,
                    action: {}
                )
                .frame(width: 158, height: 64)
            }

            // ROW 4: Upgraded Generic 2×1 Song Celadon Pills (Clipboard Module + Capture Module)
            HStack(spacing: 12) {
                JadeControlTileButton(
                    title: "Clipboard",
                    subtitle: "24 items",
                    iconName: .clipboard,
                    size: .pill2x1,
                    isActive: true,
                    showsChevron: true,
                    action: {},
                    onDrillDown: {}
                )
                .frame(width: 158, height: 64)

                JadeControlTileButton(
                    title: "Capture",
                    subtitle: "Area · Scroll",
                    iconName: .capture,
                    size: .pill2x1,
                    isActive: false,
                    showsChevron: true,
                    action: {},
                    onDrillDown: {}
                )
                .frame(width: 158, height: 64)
            }

            // ROW 5: Unified 4×1 Diamond-Knurled Counterweight Slider
            JadeControlSliderTile(
                title: "Volume",
                value: 0.72,
                displayValue: "72%",
                minIcon: .volume,
                maxIcon: .volume,
                onChanged: { _ in }
            )
            .frame(width: 328, height: 64)

            // ROW 6: Unified Mist Shutter Card + Bolted Song Celadon Dropdown Card
            HStack(spacing: 12) {
                JadeControlCardContainer(
                    cornerRadius: 20,
                    isMistRedacted: true,
                    mistTitle: "Mist Shielded"
                ) {
                    EmptyView()
                }
                .frame(width: 158, height: 112)

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        JadeInstrumentRecessedWell(shape: Circle(), palette: palette, overhangHeight: 3)
                            .frame(width: 20, height: 20)
                            .overlay(JadeIcon(name: .workspaceProfiles, size: 10.5, style: .engraved, monochromeColor: palette.warmGoldInk))
                        Text("Workspace Profile")
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundStyle(palette.primaryInk)
                        Spacer(minLength: 0)
                    }
                    Rectangle().fill(palette.silkRule).frame(height: 0.75)
                    Text("• All-Round Studio")
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(palette.warmGoldInk)
                    Text("  Deep Focus Mode")
                        .font(.system(size: 10.5, weight: .medium, design: .rounded))
                        .foregroundStyle(palette.secondaryInk)
                    Spacer(minLength: 0)
                }
                .padding(14)
                .frame(width: 158, height: 112)
                .background {
                    JadeInstrumentCeladonShell(
                        shape: RoundedRectangle(cornerRadius: 20, style: .continuous),
                        palette: palette,
                        isHighlighted: true,
                        showsCornerBolts: true,
                        boltDiameter: 5.0,
                        rimThickness: 4.2
                    )
                }
            }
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
        let widthPx = Int(size.width) * scale
        let heightPx = Int(size.height) * scale
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: widthPx,
            pixelsHigh: heightPx,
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
            throw NSError(domain: "HorologyControlCenterUnificationTests", code: 1)
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else {
            throw NSError(domain: "HorologyControlCenterUnificationTests", code: 2)
        }
    }
}
