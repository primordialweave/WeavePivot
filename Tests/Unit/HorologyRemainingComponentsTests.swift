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
@testable import WeaveServices

final class HorologyRemainingComponentsTests: XCTestCase {

    @MainActor
    func testAllElevenRemainingControlCenterMicroInstrumentsAndVisualProof() throws {
        // 1. Verify all 6 system micro-instrument kinds & all 7 plugin micro-instrument kinds instantiate cleanly
        let systemKinds: [(JadeSystemMicroInstrumentKind, String, String?, String?, Bool)] = [
            (.island, "织岛", "悬停唤醒", nil, true),
            (.weft, "织纬", "快速呼出", nil, false),
            (.openDesk, "织台", "素材中枢", nil, false),
            (.workspaceProfile, "工作场景", "专注模式", "focusQuiet", true)
        ]
        let pluginKinds: [(JadePluginMicroInstrumentKind, String, String?, Bool, Bool)] = [
            (.captureAperture, "截图", "区域 · 窗口", true, true),
            (.captureScroll, "滚动截图", "长页拼接", false, false),
            (.captureRecord, "快速录屏", "录制中", true, false),
            (.clipboardLedger, "剪贴板", "记录中", true, true),
            (.clipboardSkipNext, "跳过下次", "已武装", true, false),
            (.toolboxCasket, "百宝箱", "转换与归档", false, false),
            (.toolboxOCR, "批量识字", "离线 OCR", false, false)
        ]

        func makeColumn(scheme: ColorScheme) -> some View {
            VStack(alignment: .leading, spacing: 10) {
                Text(scheme == .light ? "SONG CELADON // LIGHT (11 INSTRUMENTS)" : "SMOKED CELADON // DARK (11 INSTRUMENTS)")
                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(scheme == .light ? Color(red: 0.16, green: 0.27, blue: 0.25) : Color(red: 0.78, green: 0.86, blue: 0.83))

                // 1×1 Pure Circular Zero-Text Orbs (Row 1: 4 System + 2 Capture; Row 2: 1 Capture + 2 Clipboard + 2 Toolbox)
                HStack(spacing: 8) {
                    ForEach(0..<systemKinds.count, id: \.self) { idx in
                        let item = systemKinds[idx]
                        JadeSystemControlInstrumentTile(
                            kind: item.0,
                            title: item.1,
                            subtitle: item.2,
                            iconOverride: item.3,
                            size: .small1x1,
                            isActive: item.4,
                            action: {}
                        )
                    }
                    ForEach(0..<2, id: \.self) { idx in
                        let item = pluginKinds[idx]
                        JadePluginControlCenterInstrumentTile(
                            kind: item.0,
                            title: item.1,
                            subtitle: item.2,
                            size: .small1x1,
                            isActive: item.3,
                            action: {}
                        )
                    }
                }

                HStack(spacing: 8) {
                    ForEach(2..<pluginKinds.count, id: \.self) { idx in
                        let item = pluginKinds[idx]
                        JadePluginControlCenterInstrumentTile(
                            kind: item.0,
                            title: item.1,
                            subtitle: item.2,
                            size: .small1x1,
                            isActive: item.3,
                            action: {}
                        )
                    }
                }

                // 2×1 Song Celadon Capsules (2 columns × 6 rows covering all 11 instruments)
                VStack(spacing: 8) {
                    HStack(spacing: 10) {
                        JadeSystemControlInstrumentTile(
                            kind: .island,
                            title: "织岛",
                            subtitle: "已开启",
                            size: .pill2x1,
                            isActive: true,
                            action: {},
                            onDrillDown: {}
                        )
                        .frame(width: 158, height: 64)
                        JadeSystemControlInstrumentTile(
                            kind: .weft,
                            title: "织纬",
                            subtitle: "快速检索",
                            size: .pill2x1,
                            isActive: false,
                            action: {}
                        )
                        .frame(width: 158, height: 64)
                    }
                    HStack(spacing: 10) {
                        JadeSystemControlInstrumentTile(
                            kind: .openDesk,
                            title: "织台",
                            subtitle: "素材中枢",
                            size: .pill2x1,
                            isActive: false,
                            action: {}
                        )
                        .frame(width: 158, height: 64)
                        JadeSystemControlInstrumentTile(
                            kind: .workspaceProfile,
                            title: "工作场景",
                            subtitle: "专注模式",
                            iconOverride: "focusQuiet",
                            size: .pill2x1,
                            isActive: true,
                            action: {},
                            onDrillDown: {}
                        )
                        .frame(width: 158, height: 64)
                    }
                    HStack(spacing: 10) {
                        JadePluginControlCenterInstrumentTile(
                            kind: .captureAperture,
                            title: "截图",
                            subtitle: "区域 · 窗口",
                            size: .pill2x1,
                            isActive: true,
                            action: {},
                            onDrillDown: {}
                        )
                        .frame(width: 158, height: 64)
                        JadePluginControlCenterInstrumentTile(
                            kind: .captureScroll,
                            title: "滚动截图",
                            subtitle: "长页拼接",
                            size: .pill2x1,
                            isActive: false,
                            action: {}
                        )
                        .frame(width: 158, height: 64)
                    }
                    HStack(spacing: 10) {
                        JadePluginControlCenterInstrumentTile(
                            kind: .captureRecord,
                            title: "快速录屏",
                            subtitle: "录制中",
                            size: .pill2x1,
                            isActive: true,
                            action: {}
                        )
                        .frame(width: 158, height: 64)
                        JadePluginControlCenterInstrumentTile(
                            kind: .clipboardLedger,
                            title: "剪贴板",
                            subtitle: "记录中",
                            size: .pill2x1,
                            isActive: true,
                            action: {},
                            onDrillDown: {}
                        )
                        .frame(width: 158, height: 64)
                    }
                    HStack(spacing: 10) {
                        JadePluginControlCenterInstrumentTile(
                            kind: .clipboardSkipNext,
                            title: "跳过下次",
                            subtitle: "已武装",
                            size: .pill2x1,
                            isActive: true,
                            action: {}
                        )
                        .frame(width: 158, height: 64)
                        JadePluginControlCenterInstrumentTile(
                            kind: .toolboxCasket,
                            title: "百宝箱",
                            subtitle: "转换与归档",
                            size: .pill2x1,
                            isActive: false,
                            action: {}
                        )
                        .frame(width: 158, height: 64)
                    }
                    HStack(spacing: 10) {
                        JadePluginControlCenterInstrumentTile(
                            kind: .toolboxOCR,
                            title: "批量识字",
                            subtitle: "离线 OCR",
                            size: .pill2x1,
                            isActive: false,
                            action: {}
                        )
                        .frame(width: 158, height: 64)
                        Spacer(minLength: 0)
                    }
                }
            }
            .padding(18)
            .background(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(scheme == .light ? Color(red: 0.87, green: 0.91, blue: 0.90) : Color(red: 0.08, green: 0.11, blue: 0.10))
            )
            .environment(\.colorScheme, scheme)
            .environment(\.jadeSurfacePalette, .celadon)
        }

        let ccBoard = HStack(alignment: .top, spacing: 20) {
            makeColumn(scheme: .light)
            makeColumn(scheme: .dark)
        }
        .padding(22)
        .background(Color(red: 0.42, green: 0.50, blue: 0.49))

        let ccImg = renderRetinaImage(ccBoard, size: CGSize(width: 970, height: 660))
        XCTAssertGreaterThan(ccImg.width, 0)

        let proofDir = ProcessInfo.processInfo.environment["WEAVE_REMAINING_PROOF_DIR"]
            ?? ProcessInfo.processInfo.environment["TEST_RUNNER_WEAVE_REMAINING_PROOF_DIR"]
        if let proofDir, !proofDir.isEmpty {
            let dirURL = URL(fileURLWithPath: proofDir, isDirectory: true)
            try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
            try writePNG(ccImg, to: dirURL.appendingPathComponent("remaining-control-center-11-tiles.png"))
        }
    }

    @MainActor
    func testAllFourBuiltInSystemBentoWidgetsHorologyVisualProof() throws {
        let host = IslandStageHost(
            localize: { key in
                switch key {
                case "island.v4.widget.clipboard": return "剪贴灵匣"
                case "island.v4.widget.captureCluster": return "捕光瞬截"
                case "island.v4.widget.trayMini": return "暂存叠扇"
                case "island.v4.widget.wukongStage": return "灵猴化身"
                case "island.action.capture": return "区域截图"
                case "capture.scroll.short": return "滚动截图"
                case "capture.record.startShort": return "快速录屏"
                case "island.action.mist": return "迷雾隐私保护"
                case "island.action.clipboard": return "剪贴板"
                case "island.compartment.shelf": return "织台暂存"
                default:
                    if key.contains(".mood.") { return "金睛守望" }
                    return key
                }
            },
            onOpenHub: {},
            onOpenSettings: {}
        )
        host.recentClipboardItems = [
            IslandShelfItem(id: "c1", kind: .text, title: "Horology SSOT Standard v2", subtitle: "Text", previewText: "Obsidian Gold × Song Celadon", isPinned: true),
            IslandShelfItem(id: "c2", kind: .link, title: "https://primordialweave.dev/horology", subtitle: "URL"),
            IslandShelfItem(id: "c3", kind: .image, title: "yishu-rosetta-seal.png", subtitle: "PNG"),
            IslandShelfItem(id: "c4", kind: .file, title: "WeavePivot.xcodeproj", subtitle: "Project")
        ]
        host.recentShelfItems = [
            IslandShelfItem(id: "s1", kind: .image, title: "Hero-Celadon.png", subtitle: "PNG"),
            IslandShelfItem(id: "s2", kind: .file, title: "Release-Brief.pdf", subtitle: "PDF"),
            IslandShelfItem(id: "s3", kind: .text, title: "Shader-Notes.md", subtitle: "MD"),
            IslandShelfItem(id: "s4", kind: .link, title: "https://docs.local/design", subtitle: "URL")
        ]
        host.clipboardTotalCount = 18
        host.deskTotalCount = 6
        host.isScreenRecordingActive = true

        let mistHost = IslandStageHost(
            localize: { $0 == "island.action.mist" ? "迷雾隐私保护" : $0 },
            onOpenHub: {},
            onOpenSettings: {}
        )
        mistHost.mistEnabled = true
        mistHost.recentClipboardItems = host.recentClipboardItems
        mistHost.recentShelfItems = host.recentShelfItems

        let optics = IslandAccentOptics.resolve(for: .obsidianGold)

        func card(_ widgetID: IslandSystemWidgetID, _ size: IslandWidgetSize, host overrideHost: IslandStageHost? = nil, w: CGFloat, h: CGFloat) -> some View {
            IslandWidgetContentBody(
                host: overrideHost ?? host,
                widgetID: widgetID.rawValue,
                size: size,
                mode: .live,
                optics: optics,
                reduceMotion: true
            )
            .frame(width: w, height: h)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }

        let board = VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text("1 // CLIPBOARD VAULT (1×1 · 2×1 · 2×2 · MIST SHUTTER)")
                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Color(red: 0.78, green: 0.67, blue: 0.45))
                HStack(alignment: .top, spacing: 14) {
                    VStack(spacing: 12) {
                        HStack(spacing: 12) {
                            card(.clipboardVault, .small1x1, w: 146, h: 146)
                            card(.clipboardVault, .small1x1, host: mistHost, w: 146, h: 146)
                        }
                        card(.clipboardVault, .wide2x1, w: 304, h: 146)
                    }
                    card(.clipboardVault, .canvas2x2, w: 304, h: 304)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("2 // CAPTURE CLUSTER (1×1 · 2×1 · 2×2 · LIVE RECORDING JEWEL)")
                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Color(red: 0.78, green: 0.67, blue: 0.45))
                HStack(alignment: .top, spacing: 14) {
                    VStack(spacing: 12) {
                        HStack(spacing: 12) {
                            card(.captureCluster, .small1x1, w: 146, h: 146)
                            card(.wukongStage, .small1x1, w: 146, h: 146)
                        }
                        card(.captureCluster, .wide2x1, w: 304, h: 146)
                    }
                    card(.captureCluster, .canvas2x2, w: 304, h: 304)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("3 // TRAY MINI (1×1 · 2×1 · 2×2 · MIST) & WUKONG STAGE (2×1)")
                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Color(red: 0.78, green: 0.67, blue: 0.45))
                HStack(alignment: .top, spacing: 14) {
                    VStack(spacing: 12) {
                        HStack(spacing: 12) {
                            card(.trayMini, .small1x1, w: 146, h: 146)
                            card(.trayMini, .small1x1, host: mistHost, w: 146, h: 146)
                        }
                        card(.trayMini, .wide2x1, w: 304, h: 146)
                        card(.wukongStage, .wide2x1, w: 304, h: 146)
                    }
                    card(.trayMini, .canvas2x2, w: 304, h: 304)
                }
            }
        }
        .padding(24)
        .background(Color(red: 0.036, green: 0.040, blue: 0.040))
        .environment(\.colorScheme, .dark)
        .environment(\.jadeSurfacePalette, .obsidianGold)
        .environment(\.islandSurfaceStyle, .pureObsidian)

        let bentoImg = renderRetinaImage(board, size: CGSize(width: 670, height: 1216))
        XCTAssertGreaterThan(bentoImg.width, 0)

        let proofDir = ProcessInfo.processInfo.environment["WEAVE_REMAINING_PROOF_DIR"]
            ?? ProcessInfo.processInfo.environment["TEST_RUNNER_WEAVE_REMAINING_PROOF_DIR"]
        if let proofDir, !proofDir.isEmpty {
            let dirURL = URL(fileURLWithPath: proofDir, isDirectory: true)
            try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
            try writePNG(bentoImg, to: dirURL.appendingPathComponent("system-bento-widgets-matrix.png"))
        }
    }

    @MainActor
    private func renderRetinaImage<V: View>(_ view: V, size: CGSize) -> CGImage {
        let renderer = ImageRenderer(content: view.frame(width: size.width, height: size.height))
        renderer.scale = 2.0
        guard let cgImage = renderer.cgImage else {
            fatalError("ImageRenderer failed to render Horology remaining components proof")
        }
        return cgImage
    }

    private func writePNG(_ image: CGImage, to url: URL) throws {
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw NSError(domain: "HorologyRemainingProof", code: 1)
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else {
            throw NSError(domain: "HorologyRemainingProof", code: 2)
        }
    }
}
