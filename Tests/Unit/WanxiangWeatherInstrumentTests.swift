import AppKit
import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import XCTest
@testable import WeaveDesignSystem
@testable import WeavePluginKit

final class WanxiangWeatherInstrumentTests: XCTestCase {

    // MARK: - Sample Payloads

    private static func sampleModel(
        layout: JadeWeatherDeckLayout,
        status: JadeWeatherDeckStatus = .live,
        locationName: String = "杭州",
        regionSubtitle: String? = "浙江 · 西湖",
        condition: JadeWeatherCondition = .clearDay,
        conditionLabel: String = "晴朗",
        temperatureLabel: String = "22°",
        feelsLikeLabel: String? = "体感 23°",
        highLowLabel: String? = "H:25° L:15°",
        statusBadge: String? = "实时",
        updatedLabel: String? = "14:20",
        solarProgress: Double? = 0.62,
        showsCardFrame: Bool = true
    ) -> JadeWeatherDeckModel {
        JadeWeatherDeckModel(
            layout: layout,
            status: status,
            locationName: locationName,
            regionSubtitle: regionSubtitle,
            condition: condition,
            conditionLabel: conditionLabel,
            temperatureLabel: temperatureLabel,
            feelsLikeLabel: feelsLikeLabel,
            highLowLabel: highLowLabel,
            statusBadge: statusBadge,
            updatedLabel: updatedLabel,
            solarProgress: solarProgress,
            sunriseLabel: "05:42",
            sunsetLabel: "18:28",
            hourly: [
                JadeWeatherHourlyPoint(id: "h1", timeLabel: "现在", temperatureLabel: "22°", condition: condition, precipChance: 0),
                JadeWeatherHourlyPoint(id: "h2", timeLabel: "15时", temperatureLabel: "24°", condition: .clearDay, precipChance: 0),
                JadeWeatherHourlyPoint(id: "h3", timeLabel: "16时", temperatureLabel: "25°", condition: .partlyCloudy, precipChance: 10),
                JadeWeatherHourlyPoint(id: "h4", timeLabel: "17时", temperatureLabel: "23°", condition: .partlyCloudy, precipChance: 15),
                JadeWeatherHourlyPoint(id: "h5", timeLabel: "18时", temperatureLabel: "20°", condition: .clearNight, precipChance: 5),
                JadeWeatherHourlyPoint(id: "h6", timeLabel: "19时", temperatureLabel: "18°", condition: .clearNight, precipChance: 0)
            ],
            daily: [
                JadeWeatherDailyPoint(id: "d1", dayLabel: "今日", condition: .clearDay, lowLabel: "15°", highLabel: "25°", lowFraction: 0.25, highFraction: 0.85, precipChance: 0),
                JadeWeatherDailyPoint(id: "d2", dayLabel: "周二", condition: .partlyCloudy, lowLabel: "16°", highLabel: "24°", lowFraction: 0.30, highFraction: 0.80, precipChance: 20),
                JadeWeatherDailyPoint(id: "d3", dayLabel: "周三", condition: .rain, lowLabel: "13°", highLabel: "19°", lowFraction: 0.14, highFraction: 0.56, precipChance: 80),
                JadeWeatherDailyPoint(id: "d4", dayLabel: "周四", condition: .cloudy, lowLabel: "14°", highLabel: "21°", lowFraction: 0.18, highFraction: 0.66, precipChance: 30),
                JadeWeatherDailyPoint(id: "d5", dayLabel: "周五", condition: .clearDay, lowLabel: "16°", highLabel: "26°", lowFraction: 0.32, highFraction: 0.92, precipChance: 0)
            ],
            metrics: [
                JadeWeatherMetricItem(id: "humidity", label: "湿度", value: "54%", tone: .jade),
                JadeWeatherMetricItem(id: "wind", label: "风速", value: "12 km/h", tone: .jade),
                JadeWeatherMetricItem(id: "uv", label: "紫外线", value: "4 中等", tone: .amber),
                JadeWeatherMetricItem(id: "aqi", label: "空气", value: "36 优", tone: .jade)
            ],
            cities: [
                JadeWeatherCityChip(id: "hz", name: "杭州", isSelected: true, actionID: "city.hz", isLocated: true),
                JadeWeatherCityChip(id: "sh", name: "上海", isSelected: false, actionID: "city.sh"),
                JadeWeatherCityChip(id: "bj", name: "北京", isSelected: false, actionID: "city.bj")
            ],
            refreshActionID: "refresh",
            nextCityActionID: "nextCity",
            cycleSceneActionID: "cycleScene",
            toggleUnitActionID: "toggleUnit",
            locateActionID: "locate",
            addCityActionID: "addCity",
            addCityFieldID: "cityQuery",
            addCityPlaceholder: "输入城市名…",
            removeCityActionID: "removeCity",
            citySuggestions: [
                JadeWeatherCitySuggestion(id: "suzhou", name: "苏州", subtitle: "江苏 · 中国", query: "Suzhou", aliases: ["sz", "suzhou"], isAdded: false),
                JadeWeatherCitySuggestion(id: "tokyo", name: "东京", subtitle: "日本", query: "Tokyo", aliases: ["tyo", "tokyo"], isAdded: false)
            ],
            showsCardFrame: showsCardFrame
        )
    }

    // MARK: - Unit & Contract Verification

    @MainActor
    func testHorologicalPureHelpersAndChromaCoverage() {
        let liveModel = Self.sampleModel(layout: .compact1x1, status: .live)
        let mistModel = Self.sampleModel(layout: .compact1x1, status: .mistRedacted)
        XCTAssertTrue(JadeObsidianWeatherDeckView.compact1x1AllowsFlip(model: liveModel))
        XCTAssertFalse(JadeObsidianWeatherDeckView.compact1x1AllowsFlip(model: mistModel))

        XCTAssertEqual(JadeObsidianWeatherDeckView.normalizedSolarProgress(0.0, condition: .clearDay), 0.06, accuracy: 0.0001)
        XCTAssertEqual(JadeObsidianWeatherDeckView.normalizedSolarProgress(1.5, condition: .clearDay), 0.94, accuracy: 0.0001)
        XCTAssertEqual(JadeObsidianWeatherDeckView.normalizedSolarProgress(nil, condition: .clearNight), 0.84, accuracy: 0.0001)
        XCTAssertEqual(JadeObsidianWeatherDeckView.compactHighLowText(from: "H:25° L:15°"), "15°/25°")

        let fracs = JadeObsidianWeatherDeckView.hourlyFilamentFractions(for: liveModel.hourly)
        XCTAssertEqual(fracs.count, 6)
        XCTAssertTrue(fracs.allSatisfy { $0 >= 0.24 && $0 <= 1.0 })

        let hits = JadeObsidianWeatherDeckView.matchingCitySuggestions(query: "sz", from: liveModel.citySuggestions)
        XCTAssertEqual(hits.first?.id, "suzhou")
    }

    // MARK: - 2× Retina Visual Proofs (Bento 4-Size Matrix + Compartment & Song Celadon)

    @MainActor
    func testWanxiangBentoMatrixAndCompartmentCeladon2xRetinaProofs() throws {
        // Proof 1: 4-Size Island Bento Matrix across all 3 IslandSurfaceStyle personas + Mist Shutter
        let resolveL10n: (String) -> String = { key in
            key == "island.action.mist" ? "迷雾盾已开启" : key
        }
        let bentoBoard = VStack(alignment: .leading, spacing: 18) {
            Text("WANXIANG // 万象 · BENTO OBSERVATORY MATRIX (Horology SSOT)")
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundStyle(Color(red: 0.886, green: 0.757, blue: 0.478))

            HStack(alignment: .top, spacing: 16) {
                VStack(spacing: 12) {
                    HStack(spacing: 12) {
                        makeDeck(Self.sampleModel(layout: .compact1x1, condition: .clearDay, temperatureLabel: "22°"),
                                 size: CGSize(width: 102, height: 104), surfaceStyle: .obsidianGlass)
                        makeDeck(Self.sampleModel(layout: .compact1x1, locationName: "京都", condition: .clearNight, conditionLabel: "晴夜", temperatureLabel: "16°"),
                                 size: CGSize(width: 102, height: 104), surfaceStyle: .pureObsidian)
                        makeDeck(Self.sampleModel(layout: .compact1x1, status: .mistRedacted),
                                 size: CGSize(width: 102, height: 104), surfaceStyle: .celadonLustre)
                    }
                    makeDeck(Self.sampleModel(layout: .wide2x1, condition: .partlyCloudy, conditionLabel: "多云", temperatureLabel: "21°"),
                             size: CGSize(width: 216, height: 104), surfaceStyle: .obsidianGlass)
                }

                makeDeck(Self.sampleModel(layout: .tall1x2, locationName: "上海", condition: .rain, conditionLabel: "小雨", temperatureLabel: "17°"),
                         size: CGSize(width: 104, height: 220), surfaceStyle: .obsidianGlass)

                makeDeck(Self.sampleModel(layout: .canvas2x2, condition: .clearDay, conditionLabel: "晴朗", temperatureLabel: "22°"),
                         size: CGSize(width: 220, height: 220), surfaceStyle: .obsidianGlass)

                makeDeck(Self.sampleModel(layout: .canvas2x2, locationName: "深圳", condition: .thunderstorm, conditionLabel: "雷阵雨", temperatureLabel: "26°"),
                         size: CGSize(width: 220, height: 220), surfaceStyle: .pureObsidian)

                makeDeck(Self.sampleModel(layout: .canvas2x2, status: .mistRedacted),
                         size: CGSize(width: 220, height: 220), surfaceStyle: .celadonLustre)
            }
        }
        .padding(22)
        .background(Color(red: 0.055, green: 0.059, blue: 0.071))

        let bentoImg = renderRetinaImage(bentoBoard, size: CGSize(width: 1180, height: 298))
        XCTAssertGreaterThan(bentoImg.width, 0)
        XCTAssertGreaterThan(bentoImg.height, 0)

        // Proof 2: Obsidian Gold Notch Compartment + Song Celadon Light & Dark Popover (`showsCardFrame: false` bolted shell) + Celadon Mist
        let celadonLightPalette = JadeInstrumentPalette.celadon(colorScheme: .light, reduceTransparency: false)
        let celadonDarkPalette = JadeInstrumentPalette.celadon(colorScheme: .dark, reduceTransparency: false)

        let compartmentAndCeladonBoard = VStack(alignment: .leading, spacing: 20) {
            Text("WANXIANG // 万象 · COMPARTMENT + SONG CELADON POPOVER (Light & Dark)")
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundStyle(Color(red: 0.14, green: 0.24, blue: 0.22))

            HStack(alignment: .top, spacing: 20) {
                VStack(alignment: .leading, spacing: 14) {
                    JadeObsidianWeatherDeckView(
                        pluginID: "com.primordialweave.weather",
                        surfaceID: "compartment",
                        model: Self.sampleModel(layout: .compartment, showsCardFrame: true),
                        resolveText: resolveL10n,
                        onAction: { _ in }
                    )
                    .frame(width: 540)
                    .environment(\.jadeSurfacePalette, .obsidianGold)
                    .environment(\.islandSurfaceStyle, .obsidianGlass)
                    .environment(\.colorScheme, .dark)

                    HStack(spacing: 16) {
                        JadeObsidianWeatherDeckView(
                            pluginID: "com.primordialweave.weather",
                            surfaceID: "cc-mist-light",
                            model: Self.sampleModel(layout: .canvas2x2, status: .mistRedacted, showsCardFrame: true),
                            compactControlCenterCard: true,
                            resolveText: resolveL10n,
                            onAction: { _ in }
                        )
                        .frame(width: 220, height: 210)
                        .environment(\.jadeSurfacePalette, .celadon)
                        .environment(\.colorScheme, .light)

                        JadeObsidianWeatherDeckView(
                            pluginID: "com.primordialweave.weather",
                            surfaceID: "cc-card-light",
                            model: Self.sampleModel(layout: .canvas2x2, condition: .clearDay, showsCardFrame: true),
                            compactControlCenterCard: true,
                            resolveText: resolveL10n,
                            onAction: { _ in }
                        )
                        .frame(width: 220, height: 210)
                        .environment(\.jadeSurfacePalette, .celadon)
                        .environment(\.colorScheme, .light)
                    }
                }

                // Song Celadon Light Pinned Popover (exact `ShellPinnedPopoverViews` host: `showsCardFrame: false` inside bolted `JadeInstrumentCeladonShell`)
                JadeObsidianWeatherDeckView(
                    pluginID: "com.primordialweave.weather",
                    surfaceID: "popover-light",
                    model: Self.sampleModel(layout: .compartment, condition: .clearDay, showsCardFrame: false),
                    resolveText: resolveL10n,
                    onAction: { _ in }
                )
                .padding(14)
                .frame(width: 318)
                .background {
                    JadeInstrumentCeladonShell(
                        shape: RoundedRectangle(cornerRadius: 20, style: .continuous),
                        palette: celadonLightPalette,
                        brushedGoldOutline: true,
                        showsCornerBolts: true,
                        rimThickness: 4.8
                    )
                }
                .environment(\.jadeSurfacePalette, .celadon)
                .environment(\.colorScheme, .light)

                // Song Celadon Dark Pinned Popover
                JadeObsidianWeatherDeckView(
                    pluginID: "com.primordialweave.weather",
                    surfaceID: "popover-dark",
                    model: Self.sampleModel(layout: .compartment, locationName: "东京", regionSubtitle: "东京都", condition: .clearNight, conditionLabel: "晴夜", temperatureLabel: "15°", showsCardFrame: false),
                    resolveText: resolveL10n,
                    onAction: { _ in }
                )
                .padding(14)
                .frame(width: 318)
                .background {
                    JadeInstrumentCeladonShell(
                        shape: RoundedRectangle(cornerRadius: 20, style: .continuous),
                        palette: celadonDarkPalette,
                        brushedGoldOutline: true,
                        showsCornerBolts: true,
                        rimThickness: 4.8
                    )
                }
                .environment(\.jadeSurfacePalette, .celadon)
                .environment(\.colorScheme, .dark)
            }
        }
        .padding(22)
        .background(Color(red: 0.72, green: 0.79, blue: 0.78))

        let compImg = renderRetinaImage(compartmentAndCeladonBoard, size: CGSize(width: 1260, height: 615))
        XCTAssertGreaterThan(compImg.width, 0)
        XCTAssertGreaterThan(compImg.height, 0)

        let proofDir = ProcessInfo.processInfo.environment["WEAVE_WANXIANG_PROOF_DIR"]
            ?? ProcessInfo.processInfo.environment["TEST_RUNNER_WEAVE_WANXIANG_PROOF_DIR"]
        if let proofDir, !proofDir.isEmpty {
            let dirURL = URL(fileURLWithPath: proofDir, isDirectory: true)
            try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
            try writePNG(bentoImg, to: dirURL.appendingPathComponent("wanxiang-bento-matrix.png"))
            try writePNG(compImg, to: dirURL.appendingPathComponent("wanxiang-compartment-and-celadon.png"))
        }
    }

    // MARK: - Helpers

    @MainActor
    private func makeDeck(
        _ model: JadeWeatherDeckModel,
        size: CGSize,
        surfaceStyle: IslandSurfaceStyle
    ) -> some View {
        JadeObsidianWeatherDeckView(
            pluginID: "com.primordialweave.weather",
            surfaceID: "bento-\(model.layout.rawValue)",
            model: model,
            resolveText: { $0 == "island.action.mist" ? "迷雾盾已开启" : $0 },
            onAction: { _ in }
        )
        .frame(width: size.width, height: size.height)
        .environment(\.jadeSurfacePalette, .obsidianGold)
        .environment(\.islandSurfaceStyle, surfaceStyle)
        .environment(\.colorScheme, .dark)
    }

    @MainActor
    private func renderRetinaImage<V: View>(_ view: V, size: CGSize) -> CGImage {
        let renderer = ImageRenderer(content: view.frame(width: size.width, height: size.height))
        renderer.scale = 2.0
        guard let cg = renderer.cgImage else {
            XCTFail("ImageRenderer failed to produce CGImage for size \(size)")
            return CGContext(
                data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )!.makeImage()!
        }
        return cg
    }

    private func writePNG(_ image: CGImage, to url: URL) throws {
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw NSError(domain: "WanxiangWeatherInstrumentTests", code: 1)
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else {
            throw NSError(domain: "WanxiangWeatherInstrumentTests", code: 2)
        }
    }
}
