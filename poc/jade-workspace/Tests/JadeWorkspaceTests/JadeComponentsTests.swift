import AppKit
import SwiftUI
import XCTest
@testable import JadeWorkspace

@MainActor
final class JadeComponentsTests: XCTestCase {
    func testJadeMotionCollapsesWhenReduceMotionEnabled() {
        XCTAssertNotNil(JadeMotion.resolve(JadeMotion.interactive, reduceMotion: false))
        XCTAssertNotNil(JadeMotion.resolve(JadeMotion.selection, reduceMotion: false))
        XCTAssertNil(JadeMotion.resolve(JadeMotion.interactive, reduceMotion: true))
        XCTAssertNil(JadeMotion.resolve(JadeMotion.selection, reduceMotion: true))
    }

    func testSegmentedControlUpdatesSelectionAndReportsAccessibilityTrait() throws {
        var selection = 0
        let view = JadeSegmentedControl(
            titles: ["我的流程", "模板广场"],
            selection: Binding(get: { selection }, set: { selection = $0 }),
            style: .gem
        )
        let window = makeHostWindow(content: view.padding(16), size: NSSize(width: 280, height: 80))
        defer { window.orderOut(nil) }
        let host = try XCTUnwrap(window.contentView)

        let buttons = elements(in: host).filter { $0.accessibilityRole?() == .button }
        XCTAssertEqual(buttons.count, 2)
        XCTAssertEqual(buttons[0].isAccessibilitySelected?(), true)
        XCTAssertEqual(buttons[1].isAccessibilitySelected?(), false)

        XCTAssertEqual(buttons[1].accessibilityPerformPress?(), true)
        XCTAssertEqual(selection, 1)
    }

    func testCustomSwitchAndCheckboxToggleValuesAndAccessibility() throws {
        var switchOn = false
        var checkboxOn = true
        let content = VStack(spacing: 12) {
            Toggle("随系统深色模式", isOn: Binding(get: { switchOn }, set: { switchOn = $0 }))
                .toggleStyle(.jadeSwitch)
            Toggle("识别失败时保留原图", isOn: Binding(get: { checkboxOn }, set: { checkboxOn = $0 }))
                .toggleStyle(.jadeCheckbox)
        }
        .padding(16)

        let window = makeHostWindow(content: content, size: NSSize(width: 280, height: 120))
        defer { window.orderOut(nil) }
        let host = try XCTUnwrap(window.contentView)

        let interactive = elements(in: host).filter {
            let role = $0.accessibilityRole?()
            return role == .button || role == .checkBox
        }
        XCTAssertEqual(interactive.count, 2)
        XCTAssertEqual(interactive[0].accessibilityPerformPress?(), true)
        XCTAssertTrue(switchOn)
        XCTAssertEqual(interactive[1].accessibilityPerformPress?(), true)
        XCTAssertFalse(checkboxOn)
    }

    func testCustomSliderExposesAccessibilityValueAndSupportsIncrementDecrement() throws {
        var value = 72.0
        let slider = JadeSlider(
            label: "界面透明度",
            value: Binding(get: { value }, set: { value = $0 }),
            range: 0...100,
            step: 2,
            display: "\(Int(value))%"
        )
        .padding(16)

        let window = makeHostWindow(content: slider, size: NSSize(width: 280, height: 60))
        defer { window.orderOut(nil) }
        let host = try XCTUnwrap(window.contentView)

        let target = try XCTUnwrap(elements(in: host).first { ($0.accessibilityLabel?() ?? "") == "界面透明度" })
        let axValueDescription = (target as? NSObject)?
            .perform(#selector(NSAccessibilityProtocol.accessibilityValueDescription))?
            .takeUnretainedValue() as? String
        let axRawValue = (target as? NSObject)?
            .perform(#selector(NSAccessibilityProtocol.accessibilityValue))?
            .takeUnretainedValue() as? String
        XCTAssertTrue(axValueDescription == "72%" || axRawValue == "72%")
        XCTAssertEqual(target.accessibilityPerformIncrement?(), true)
        XCTAssertEqual(value, 74.0)
        XCTAssertEqual(target.accessibilityPerformDecrement?(), true)
        XCTAssertEqual(value, 72.0)
    }

    func testDropdownExposesAccessibilityLabelAndValue() throws {
        var language = "中文（简体）"
        let dropdown = JadeDropdown(
            label: "识别语言",
            value: Binding(get: { language }, set: { language = $0 }),
            options: ["中文（简体）", "English"]
        )
        .padding(16)

        let window = makeHostWindow(content: dropdown, size: NSSize(width: 240, height: 60))
        defer { window.orderOut(nil) }
        let host = try XCTUnwrap(window.contentView)

        let target = try XCTUnwrap(elements(in: host).first { ($0.accessibilityLabel?() ?? "") == "识别语言" })
        let axValue = (target as? NSObject)?
            .perform(#selector(NSAccessibilityProtocol.accessibilityValue))?
            .takeUnretainedValue() as? String
        XCTAssertEqual(axValue, "中文（简体）")
    }

    func testDeskGlassButtonsAndBatchBarExposeLiveFramesAndRenderForegroundInLiveWindow() throws {
        let window = makeHostWindow(
            content: JadeWorkspaceView(page: .desk),
            size: NSSize(width: 1380, height: 840)
        )
        defer { window.orderOut(nil) }
        RunLoop.main.run(until: Date().addingTimeInterval(0.15))
        window.contentView?.layoutSubtreeIfNeeded()
        window.displayIfNeeded()

        let host = try XCTUnwrap(window.contentView)
        let all = elements(in: host)
        for expected in ["筛选素材类型", "列表", "网格", "反转顺序", "在新窗口打开", "复制", "置顶", "收藏", "移除", "预览", "移动", "导出", "批量处理", "更多批量操作"] {
            let match = try XCTUnwrap(
                all.first { ($0.accessibilityLabel?() ?? $0.accessibilityTitle?()) == expected },
                "Missing live Desk control: \(expected)"
            )
            let frame = try XCTUnwrap(match.accessibilityFrame?())
            XCTAssertGreaterThan(frame.width, 20, "\(expected) collapsed horizontally")
            XCTAssertGreaterThan(frame.height, 20, "\(expected) collapsed vertically")
        }
    }

    func testJadeMaterialSpectrumCoversAllVarietiesAndAccentChoices() {
        XCTAssertEqual(JadeMaterial.allCases.count, 9)
        XCTAssertEqual(JadeMaterial.accentChoices, [.imperialEmerald, .blueWater, .amberHoney, .roseHibiscus, .lavenderViolet])
        for material in JadeMaterial.allCases {
            XCTAssertFalse(material.displayName.isEmpty)
            XCTAssertGreaterThan(material.spec.luster, 0.3)
            XCTAssertTrue(material.softSelectionSpec.isLight)
        }
    }

    func testJadeIconSystemCoversAllIconsWithNonEmptyVectorBlueprintsAndRendersAtlas() throws {
        XCTAssertEqual(JadeIconName.allCases.count, 91)
        for icon in JadeIconName.allCases {
            let restScene = JadeIconScene.forIcon(icon, progress: 0.0)
            let midScene = JadeIconScene.forIcon(icon, progress: 0.5)
            let hoverScene = JadeIconScene.forIcon(icon, progress: 1.0)
            XCTAssertTrue(restScene.hasGeometry, "Icon \(icon.rawValue) has empty rest scene")
            XCTAssertTrue(midScene.hasGeometry, "Icon \(icon.rawValue) has empty mid scene")
            XCTAssertTrue(hoverScene.hasGeometry, "Icon \(icon.rawValue) has empty hover scene")
            XCTAssertFalse(icon.displayName.isEmpty)
            XCTAssertFalse(icon.artifactMotif.isEmpty)
            let bounds = restScene.contentBounds
            XCTAssertEqual(
                bounds.midY,
                JadeIconGeo.center.y,
                accuracy: 0.95,
                "Icon \(icon.rawValue) vertically off-center: midY=\(bounds.midY) (expected ~\(JadeIconGeo.center.y), bounds=\(bounds))"
            )
            XCTAssertEqual(
                bounds.midX,
                JadeIconGeo.center.x,
                accuracy: 1.1,
                "Icon \(icon.rawValue) horizontally off-center: midX=\(bounds.midX) (expected ~\(JadeIconGeo.center.x), bounds=\(bounds))"
            )
        }

        let atlas = JadeIconAtlasShowcaseView()
        let renderer = ImageRenderer(content: atlas.frame(width: 1160, height: 860))
        renderer.scale = 2
        let atlasImage = try XCTUnwrap(renderer.cgImage)
        XCTAssertEqual(atlasImage.width, 2320)
        XCTAssertEqual(atlasImage.height, 1720)

        let storyboard = JadeIconMotionStoryboardView()
        let storyRenderer = ImageRenderer(content: storyboard.frame(width: 1200, height: 780))
        storyRenderer.scale = 2
        let storyImage = try XCTUnwrap(storyRenderer.cgImage)
        XCTAssertEqual(storyImage.width, 2400)
        XCTAssertEqual(storyImage.height, 1560)

        if let outputDir = ProcessInfo.processInfo.environment["JADE_RENDER_PROOF_DIR"], !outputDir.isEmpty {
            let dirURL = URL(fileURLWithPath: outputDir, isDirectory: true)
            try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
            try savePNG(atlasImage, to: dirURL.appendingPathComponent("icon-system-atlas.png"))
            try savePNG(storyImage, to: dirURL.appendingPathComponent("icon-motion-frames.png"))
        }
    }

    func testAllSurfaceTiersAndDisplayComponentsRenderInStandardAndFallbackModes() throws {
        let showcase = JadeComponentShowcaseView()
        let rendererNormal = ImageRenderer(content: showcase.frame(width: 960, height: 590))
        rendererNormal.scale = 2
        let normalImage = try XCTUnwrap(rendererNormal.cgImage)
        XCTAssertEqual(normalImage.width, 1920)
        XCTAssertEqual(normalImage.height, 1180)

        let rendererFallback = ImageRenderer(
            content: showcase
                .environment(\.jadeForceOpaqueFallback, true)
                .frame(width: 960, height: 590)
        )
        rendererFallback.scale = 2
        let fallbackImage = try XCTUnwrap(rendererFallback.cgImage)
        XCTAssertEqual(fallbackImage.width, 1920)
        XCTAssertEqual(fallbackImage.height, 1180)

        if let outputDir = ProcessInfo.processInfo.environment["JADE_RENDER_PROOF_DIR"], !outputDir.isEmpty {
            let dirURL = URL(fileURLWithPath: outputDir, isDirectory: true)
            try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
            try savePNG(normalImage, to: dirURL.appendingPathComponent("component-showcase.png"))
            try savePNG(fallbackImage, to: dirURL.appendingPathComponent("component-showcase-fallback.png"))

            for page in JadePage.allCases {
                let pageRenderer = ImageRenderer(
                    content: ZStack {
                        JadeWallpaper()
                        JadeWorkspaceView(page: page)
                    }
                    .frame(width: 1380, height: 840)
                )
                pageRenderer.scale = 2
                if let cgImage = pageRenderer.cgImage {
                    try savePNG(cgImage, to: dirURL.appendingPathComponent("page-\(page.rawValue).png"))
                }
            }
        }
    }

    private func savePNG(_ cgImage: CGImage, to url: URL) throws {
        let rep = NSBitmapImageRep(cgImage: cgImage)
        let data = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
        try data.write(to: url)
    }

    private func makeHostWindow<V: View>(content: V, size: NSSize) -> NSWindow {
        _ = NSApplication.shared
        let host = NSHostingController(rootView: content.environment(\.accessibilityEnabled, true))
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.contentViewController = host
        window.setContentSize(size)
        window.titleVisibility = .hidden
        window.toolbarStyle = .unified
        window.orderBack(nil)
        window.contentView?.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        return window
    }

    private func elements(in parent: AnyObject) -> [AnyObject] {
        let children = (parent.accessibilityChildren?() ?? []).map { $0 as AnyObject }
        return children + children.flatMap { elements(in: $0) }
    }
}

private struct JadeIconAtlasShowcaseView: View {
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 12)

    var body: some View {
        ZStack {
            JadeWallpaper()
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline) {
                    JadeSectionHeader("液态玉器动态图标图鉴 · Liquid-Glass Jade Icons", subtitle: "91 枚分层动态玉器 · 后片玉胎 × 白玉内容 × 液态玉玻璃", showsRule: true)
                }

                // Optical style comparison row
                HStack(spacing: 12) {
                    stylePreviewCard(title: "全彩液态玉器 (.relief)", subtitle: "后片玉胎 + 白玉内容 + 前片液态玉玻璃", style: .relief, dark: false)
                    stylePreviewCard(title: "轻盈玉玻 (.duoJade)", subtitle: "16–20 pt 导航与列表分层玉质", style: .duoJade, dark: false)
                    stylePreviewCard(title: "阴刻单色 (.engraved)", subtitle: "深玉按钮 / 高对比无障碍", style: .engraved, dark: true)
                }

                // Full categorized atlas
                ForEach(JadeIconName.Category.allCases) { category in
                    let items = JadeIconName.allCases.filter { $0.category == category }
                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(category.rawValue)（\(items.count)）")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(JadePalette.secondaryInk)
                        LazyVGrid(columns: columns, spacing: 7) {
                            ForEach(items) { icon in
                                VStack(spacing: 3) {
                                    JadeGlyph(icon, size: 32)
                                    Text(icon.displayName)
                                        .font(.system(size: 9.5, weight: .medium))
                                        .foregroundStyle(JadePalette.secondaryInk)
                                        .lineLimit(1)
                                }
                                .frame(maxWidth: .infinity)
                            }
                        }
                    }
                }
            }
            .padding(18)
            .jadeSurface(.shell, radius: 22)
            .padding(14)
        }
        .foregroundStyle(JadePalette.ink)
    }

    private func stylePreviewCard(title: String, subtitle: String, style: JadeIconStyle, dark: Bool) -> some View {
        let samples: [JadeIconName] = [.desk, .flow, .clipboard, .capture, .files, .toolbox, .settings]
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(title).font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(dark ? .white : JadePalette.ink)
                Text(subtitle).font(.system(size: 10.5))
                    .foregroundStyle(dark ? .white.opacity(0.80) : JadePalette.muted)
            }
            HStack(spacing: 12) {
                ForEach(samples) { item in
                    JadeIcon(
                        name: item,
                        size: 22,
                        style: style,
                        monochromeColor: dark ? .white : nil
                    )
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            if dark {
                JadeStoneSurface(shape: RoundedRectangle(cornerRadius: 14, style: .continuous), material: .imperialEmerald)
            } else {
                Color.clear.jadeSurface(.card, radius: 14)
            }
        }
    }
}

/// Kubai-style motion self-check storyboard inspecting 16 signature traditional Chinese Liquid-Glass Jade icons
/// across four animation keyframes (`0%` rest → `35%` → `70%` → `100%` hover) at 44 pt scale.
private struct JadeIconMotionStoryboardView: View {
    private let showcaseIcons: [JadeIconName] = [
        .files, .desk, .settings, .bell,
        .clipboard, .capture, .toolbox, .search,
        .trash, .image, .clock, .cloudSync,
        .book, .command, .flask, .bookmark
    ]
    private let frames: [(String, CGFloat)] = [
        ("0% 静置", 0.0),
        ("35% 起势", 0.35),
        ("70% 展开", 0.70),
        ("100% 悬停", 1.0)
    ]

    var body: some View {
        ZStack {
            JadeWallpaper()
            VStack(alignment: .leading, spacing: 12) {
                JadeSectionHeader(
                    "动态玉器关键帧自检表 · Motion Keyframes",
                    subtitle: "参考 kubai-icons · 460 ms cubic-bezier(0.22, 1, 0.36, 1) 悬停形变",
                    showsRule: true
                )

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    ForEach(showcaseIcons) { icon in
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(icon.displayName)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(JadePalette.ink)
                                Text(icon.artifactMotif)
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(JadePalette.muted)
                                    .lineLimit(1)
                            }
                            .frame(width: 158, alignment: .leading)

                            Spacer(minLength: 4)

                            HStack(spacing: 10) {
                                ForEach(frames, id: \.0) { label, progress in
                                    VStack(spacing: 2) {
                                        JadeIcon(
                                            name: icon,
                                            size: 42,
                                            style: .relief,
                                            useSemanticMaterial: true
                                        )
                                        .environment(\.jadeIconPreviewProgress, progress)
                                        Text(label)
                                            .font(.system(size: 8.5, weight: .medium))
                                            .foregroundStyle(JadePalette.muted)
                                    }
                                    .frame(width: 68)
                                }
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .jadeSurface(.card, radius: 15)
                    }
                }
            }
            .padding(18)
            .jadeSurface(.shell, radius: 22)
            .padding(14)
        }
        .foregroundStyle(JadePalette.ink)
    }
}

private struct JadeComponentShowcaseView: View {
    @State private var segment = 0
    @State private var softSegment = 0
    @State private var sliderValue = 72.0
    @State private var switchOn = true
    @State private var switchOff = false
    @State private var checkboxOn = true
    @State private var dropdown = "中文（简体）"

    var body: some View {
        ZStack {
            JadeWallpaper()
            VStack(alignment: .leading, spacing: 14) {
                JadeSectionHeader("玉石材质谱系 · Jade Material Spectrum", subtitle: "不同玉种对应色彩与光学光泽", showsRule: true)

                HStack(spacing: 8) {
                    ForEach([
                        JadeMaterial.imperialEmerald,
                        .celadonJade,
                        .muttonFatWhite,
                        .blueWater,
                        .amberHoney,
                        .roseHibiscus,
                        .lavenderViolet,
                        .cinnabarRed,
                        .obsidianInk
                    ]) { stone in
                        JadePill(stone.displayName, emphasis: .prominent, material: stone, height: 31, horizontalPadding: 10)
                    }
                }

                HStack(spacing: 10) {
                    JadePill("全部 (24)", selected: true)
                    JadePill("图片 8")
                    JadePill("应用到流程", icon: "checkmark.circle", emphasis: .soft)
                    JadeCircleButton(symbol: "eye", label: "预览") {}
                    JadeCircleButton(symbol: "square.grid.2x2", label: "网格", selected: true) {}
                    JadeCheckBadge(selected: true, size: 24)
                    JadeCheckBadge(selected: false, size: 24, unselectedShape: .roundedSquare)
                }

                HStack(spacing: 12) {
                    JadeSegmentedControl(titles: ["我的流程", "模板广场"], selection: $segment, style: .gem)
                    JadeSegmentedControl(titles: ["舒适", "标准", "紧凑"], icons: ["rectangle.split.2x2", "square.grid.2x2", "list.bullet"], selection: $softSegment, style: .celadon)
                }

                HStack(spacing: 14) {
                    JadeSlider(label: "界面透明度", value: $sliderValue, range: 0...100, display: "\(Int(sliderValue))%")
                    Toggle("开", isOn: $switchOn).toggleStyle(.jadeSwitch).labelsHidden()
                    Toggle("关", isOn: $switchOff).toggleStyle(.jadeSwitch).labelsHidden()
                    Toggle("保留原图", isOn: $checkboxOn).toggleStyle(.jadeCheckbox)
                    JadeDropdown(label: "语言", value: $dropdown, options: ["中文（简体）", "English"], fixedWidth: 146)
                }

                HStack(spacing: 12) {
                    JadeGlyph("viewfinder", size: 40)
                    JadeGlyph("text.alignleft", size: 40)
                    JadeFolderGlyph()
                    JadeArchiveBadge(width: 44, height: 48)
                    JadeFileBadge(symbol: "doc.fill", code: "PDF", material: .cinnabarRed, size: 42)
                    JadeTagPill(title: "设计")
                    JadeStatusPill(text: "已保存 今天 16:42")
                    JadeColorSwatch(material: .imperialEmerald, selected: true) {}
                    JadeColorSwatch(material: .blueWater, selected: false) {}
                    JadeColorSwatch(material: .amberHoney, selected: false) {}
                }

                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("默认卡片 Surface (.card)").font(.system(size: 12.5, weight: .bold))
                        Text("温润白玉高光刃 + 轻盈投影").font(.system(size: 10.5)).foregroundStyle(JadePalette.muted)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .jadeSurface(.card, radius: 15)

                    VStack(alignment: .leading, spacing: 4) {
                        Text("选中卡片 Surface (.card, selected)").font(.system(size: 12.5, weight: .bold))
                        Text("青玉莹润光晕 + 翡翠描边").font(.system(size: 10.5)).foregroundStyle(JadePalette.muted)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .jadeSurface(.card, radius: 15, selected: true)

                    VStack(alignment: .leading, spacing: 4) {
                        Text("内凹玉槽 Surface (.inset)").font(.system(size: 12.5, weight: .bold))
                        Text("雕玉内陷微影 + 底部反光").font(.system(size: 10.5)).foregroundStyle(JadePalette.muted)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .jadeSurface(.inset, radius: 15)
                }

                JadeFloatingBar(radius: 17, height: 44) {
                    HStack {
                        JadeCheckBadge(selected: true, size: 22)
                        Text("已选择 3 项").font(.system(size: 13, weight: .semibold))
                        Spacer()
                        JadeIconGroup {
                            JadeIconButton(symbol: "list.bullet", title: "列表", selected: true, size: 26, standAlone: false) {}
                            JadeIconButton(symbol: "square.grid.2x2", title: "网格", size: 26, standAlone: false) {}
                        }
                    }
                }
            }
            .padding(20)
            .jadeSurface(.shell, radius: 22)
            .padding(16)
        }
        .foregroundStyle(JadePalette.ink)
    }
}
