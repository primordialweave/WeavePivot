import AppKit
import Darwin
import QuickLookUI
import SwiftUI
import XCTest
@testable import WeavePluginKit
@testable import WeaveKernelCore
@testable import WeaveServices
@testable import WeaveFlowEngine
@testable import WeaveDesignSystem
@testable import WeaveMediaUI
@testable import WeaveArchiveConvertPlugin
@testable import WeaveCapturePlugin
@testable import WeaveClipboardPlugin
@testable import WeaveDeskPlugin
@testable import WeaveFlowPlugin
@testable import WeaveMediaControlPlugin

@MainActor

// MARK: - Verification Showcase Views (Icon Atlas, Motion Storyboard & Surface Matrix)

struct JadeIconAtlasShowcaseView: View {
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 14)

    var body: some View {
        ZStack {
            JadeWallpaper()
            VStack(alignment: .leading, spacing: 12) {
                JadeSectionHeader(
                    "液态玉器动态图标图鉴 · Liquid-Glass Jade Icons",
                    subtitle: "\(JadeIconName.allCases.count) 枚分层动态玉器 · 后片玉胎 × 白玉内容 × 液态玉玻璃",
                    showsRule: true
                )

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
}

struct JadeIconMotionStoryboardView: View {
    private let showcaseIcons: [JadeIconName] = [
        .brand, .desk, .flow, .capture,
        .bell, .more, .feedbackWave, .warning,
        .scrollCapture, .loupeMagnifier, .rotateClockwise, .eraser,
        .spotlight, .subjectCutout, .qrCode, .galleryFrame
    ]
    private let frames: [(String, CGFloat)] = [
        ("0% 静置", 0.0),
        ("25% 起势", 0.25),
        ("50% 峰位", 0.50),
        ("75% 回落", 0.75),
        ("100% 悬停", 1.0)
    ]

    var body: some View {
        ZStack {
            JadeWallpaper()
            VStack(alignment: .leading, spacing: 12) {
                JadeSectionHeader(
                    "动态玉器 5 关键帧自检表 · Motion Keyframes",
                    subtitle: "460 ms cubic-bezier(0.22, 1, 0.36, 1) + 实时反缓动零速度收口",
                    showsRule: true
                )

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    ForEach(showcaseIcons) { icon in
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(icon.displayName)
                                    .font(.system(size: 13, weight: .semibold))
                                Text(icon.artifactMotif)
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(JadePalette.muted)
                                    .lineLimit(1)
                            }
                            .frame(width: 150, alignment: .leading)

                            Spacer(minLength: 4)

                            HStack(spacing: 6) {
                                ForEach(frames, id: \.0) { label, linearU in
                                    VStack(spacing: 2) {
                                        JadeIcon(name: icon, size: 38, style: .relief, useSemanticMaterial: true)
                                            .environment(\.jadeIconPreviewProgress, JadeIconGeo.rease(linearU))
                                            .environment(\.jadeIconPreviewAnimated, false)
                                        Text(label)
                                            .font(.system(size: 8.2, weight: .medium))
                                            .foregroundStyle(JadePalette.muted)
                                    }
                                    .frame(width: 58)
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

struct JadeComponentShowcaseView: View {
    @State private var segment = 0
    @State private var sliderValue = 72.0
    @State private var switchOn = true
    @State private var checkboxOn = true
    @State private var dropdown = "简体中文"

    var body: some View {
        ZStack {
            JadeWallpaper()
            VStack(alignment: .leading, spacing: 14) {
                JadeSectionHeader("玉石材质谱系 · Jade Material Spectrum", showsRule: true)

                HStack(spacing: 8) {
                    ForEach(JadeMaterial.allCases) { stone in
                        JadePill(stone.displayName, emphasis: .prominent, material: stone, height: 31, horizontalPadding: 10)
                    }
                }

                HStack(spacing: 10) {
                    JadePill("全部", selected: true)
                    JadePill("图片")
                    JadePill("应用", icon: .checkCircle, emphasis: .soft)
                    JadeCircleButton(icon: .eye, label: "预览") {}
                    JadeCircleButton(icon: .grid, label: "网格", selected: true) {}
                    JadeCheckBadge(selected: true, size: 24)
                    JadeCheckBadge(selected: false, size: 24, unselectedShape: .roundedSquare)
                }

                HStack(spacing: 12) {
                    JadeSegmentedControl(titles: ["织流工坊", "预设中心"], selection: $segment, style: .gem)
                    JadeSlider(label: "质量", value: $sliderValue, range: 0...100, display: "\(Int(sliderValue))%")
                    Toggle("开", isOn: $switchOn).toggleStyle(.jadeSwitch).labelsHidden()
                    Toggle("保留", isOn: $checkboxOn).toggleStyle(.jadeCheckbox)
                    JadeDropdown(label: "语言", value: $dropdown, options: ["简体中文", "English"], fixedWidth: 130)
                }

                HStack(spacing: 10) {
                    JadeGlyph(.capture, size: 40)
                    JadeFolderGlyph()
                    JadeArchiveBadge(width: 44, height: 48)
                    JadeFileBadge(symbol: "doc.fill", code: "PDF", material: .cinnabarRed, size: 42)
                    JadeTagPill(title: "织枢", icon: .tag)
                    JadeTagPill(title: "重要", material: .cinnabarRed, emphasis: .prominent)
                    JadeBadge(count: 12, style: .subtle)
                    JadeBadge(count: 99, style: .selected)
                    JadeBadge(count: 5, style: .accent, material: .cinnabarRed)
                    JadeStatusPill(text: "已就绪")
                    ForEach(JadeMaterial.accentChoices) { stone in
                        JadeColorSwatch(material: stone, selected: stone == .imperialEmerald) {}
                    }
                }

                JadeFloatingBar(radius: 17, height: 48) {
                    HStack {
                        JadeCheckBadge(selected: true, size: 22)
                        Text("已选择 3 项").font(JadeTypography.control)
                        Spacer()
                        JadeIconGroup {
                            JadeIconButton(icon: .list, title: "列表", selected: true, size: 28, standAlone: false) {}
                            JadeIconButton(icon: .grid, title: "网格", size: 28, standAlone: false) {}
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

struct JadeIconInspectorProofShowcaseView: View {
    let text: (String) -> String

    private let diagnosticSample: [JadeIconName] = [
        .eyedropper, .broom, .clipboard, .ocr, .bell, .mosaic, .loupeMagnifier, .galleryFrame
    ]

    var body: some View {
        ZStack {
            JadeWallpaper()
            VStack(alignment: .leading, spacing: 14) {
                JadeSectionHeader("Jade Icon Inspector & Optical Diagnostics Proof", showsRule: true)

                JadeIconInspectorCard(icon: .eyedropper, style: .duoJade, text: text, onCopySnippet: { _ in })

                HStack(spacing: 12) {
                    ForEach(diagnosticSample) { icon in
                        VStack(spacing: 6) {
                            JadeIcon(name: icon, size: 64, style: .duoJade, useSemanticMaterial: true)
                                .environment(\.jadeIconPreviewProgress, JadeIconGeo.rease(0.45))
                                .environment(\.jadeIconPreviewAnimated, false)
                                .environment(\.jadeIconDiagnostics, .all)
                            Text(verbatim: icon.rawValue)
                                .font(JadeTypography.micro.monospaced())
                                .foregroundStyle(JadePalette.secondaryInk)
                                .lineLimit(1)
                            Text(text(icon.motionKind.localizationKey))
                                .font(JadeTypography.micro)
                                .foregroundStyle(JadePalette.muted)
                                .lineLimit(1)
                        }
                        .padding(8)
                        .frame(maxWidth: .infinity)
                        .jadeSurface(.inset, radius: 12)
                    }
                }
                .padding(12)
                .jadeSurface(.card, radius: 16)

                HStack(spacing: 12) {
                    JadeIconInspectorCard(icon: .bell, style: .relief, text: text, onCopySnippet: { _ in })
                        .environment(\.colorScheme, .dark)
                        .padding(10)
                        .background(
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .fill(Color(red: 0.09, green: 0.12, blue: 0.11))
                        )
                }
            }
            .padding(18)
            .jadeSurface(.shell, radius: 22)
            .padding(14)
        }
        .foregroundStyle(JadePalette.ink)
    }
}

struct JadeIconTargetedReviewBoardView: View {
    let icons: [JadeIconName]
    var pageIndex: Int = 1
    var pageCount: Int = 1
    var totalIconCount: Int? = nil

    private let sizes: [CGFloat] = [16, 24, 36, 52]
    private let motionStops: [(String, CGFloat)] = [
        ("0%", 0.0),
        ("25%", 0.25),
        ("50%", 0.50),
        ("75%", 0.75),
        ("100%", 1.0)
    ]

    private var headerTitle: String {
        if pageCount > 1 {
            let total = totalIconCount ?? icons.count
            return "Targeted Icon Review Board · Page \(pageIndex)/\(pageCount) (\(icons.count) of \(total) Icons)"
        }
        return "Targeted Icon Review Board · \(icons.count) Icon(s)"
    }

    var body: some View {
        ZStack {
            JadeWallpaper()
            VStack(alignment: .leading, spacing: 10) {
                JadeSectionHeader(
                    headerTitle,
                    showsRule: true
                )

                ForEach(icons) { icon in
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: ".\(icon.rawValue)")
                                .font(.system(size: 12, weight: .semibold).monospaced())
                            Text(icon.displayName)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(JadePalette.secondaryInk)
                            Text(icon.motionKind.rawValue)
                                .font(.system(size: 9.5).monospaced())
                                .foregroundStyle(JadePalette.muted)
                        }
                        .frame(width: 126, alignment: .leading)

                        // Light multi-size strip
                        HStack(alignment: .bottom, spacing: 8) {
                            ForEach(sizes, id: \.self) { sz in
                                JadeIcon(name: icon, size: sz, style: .duoJade, useSemanticMaterial: true)
                                    .environment(\.jadeIconPreviewProgress, 0.0)
                                    .environment(\.jadeIconPreviewAnimated, false)
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .jadeSurface(.inset, radius: 11)

                        // Dark multi-size + Active luminescence preview
                        HStack(alignment: .bottom, spacing: 8) {
                            JadeIcon(name: icon, size: 24, style: .duoJade, useSemanticMaterial: true)
                                .environment(\.jadeIconPreviewProgress, 0.0)
                                .environment(\.jadeIconPreviewAnimated, false)
                            JadeIcon(name: icon, size: 36, style: .duoJade, useSemanticMaterial: true, active: true)
                                .environment(\.jadeIconPreviewProgress, 0.0)
                                .environment(\.jadeIconPreviewAnimated, false)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .fill(Color(red: 0.09, green: 0.12, blue: 0.11))
                        )
                        .environment(\.colorScheme, .dark)

                        // Keylines + Bounds diagnostic overlay
                        JadeIcon(name: icon, size: 52, style: .duoJade, useSemanticMaterial: true)
                            .environment(\.jadeIconPreviewProgress, 0.0)
                            .environment(\.jadeIconPreviewAnimated, false)
                            .environment(\.jadeIconDiagnostics, .all)
                            .padding(6)
                            .jadeSurface(.inset, radius: 11)

                        // 5-frame motion strip
                        HStack(spacing: 6) {
                            ForEach(motionStops, id: \.0) { label, linearU in
                                VStack(spacing: 2) {
                                    JadeIcon(name: icon, size: 34, style: .relief, useSemanticMaterial: true)
                                        .environment(\.jadeIconPreviewProgress, JadeIconGeo.rease(linearU))
                                        .environment(\.jadeIconPreviewAnimated, false)
                                    Text(label)
                                        .font(.system(size: 8.5, weight: .medium).monospacedDigit())
                                        .foregroundStyle(JadePalette.muted)
                                }
                                .frame(width: 46)
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .jadeSurface(.inset, radius: 11)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .jadeSurface(.card, radius: 15)
                }
            }
            .padding(16)
            .jadeSurface(.shell, radius: 22)
            .padding(12)
        }
        .foregroundStyle(JadePalette.ink)
    }
}
