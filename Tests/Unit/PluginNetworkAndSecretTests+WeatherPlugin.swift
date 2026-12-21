import AppKit
import Foundation
import SwiftUI
import XCTest
@testable import WeavePluginKit
@testable import WeaveKernelCore
@testable import WeaveServices
@testable import WeaveDesignSystem

extension PluginNetworkAndSecretTests {

    // MARK: - 9. Official Reference `examples/weave-weather.weaveplugin` End-to-End Offline Validation & Execution

    func testOfficialReferenceWeatherPluginValidatesLoadsAndRunsEndToEndOffline() async throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // Unit
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // Repo Root
        let bundleURL = repoRoot
            .appendingPathComponent("examples", isDirectory: true)
            .appendingPathComponent("weave-weather.weaveplugin", isDirectory: true)
        XCTAssertTrue(FileManager.default.fileExists(atPath: bundleURL.path), "Missing official reference plugin at \(bundleURL.path)")

        let plugin = try JSCSandboxedPlugin.load(
            bundleURL: bundleURL,
            currentKernelVersion: SemanticVersion(major: 0, minor: 1, patch: 0)
        )
        XCTAssertEqual(plugin.manifest.id, "com.primordialweave.sample.weather")
        XCTAssertEqual(plugin.manifest.version, "2.0.0")
        XCTAssertTrue(plugin.manifest.declaresNetworkCapability)
        XCTAssertEqual(plugin.manifest.networkPolicy?.normalizedDeclaredHosts, ["api.open-meteo.com", "geocoding-api.open-meteo.com"])
        XCTAssertEqual(plugin.localizedString(forKey: "weather.title", languageCode: "zh-Hans"), "万象")
        XCTAssertEqual(plugin.localizedString(forKey: "weather.title", languageCode: "en"), "Wanxiang")
        XCTAssertEqual(plugin.islandWidgets.count, 1)
        XCTAssertEqual(plugin.islandWidgets.first?.supportsDormantLiveWing, true)
        XCTAssertTrue(plugin.supportsMenuBarPin)
        XCTAssertGreaterThanOrEqual(plugin.menuBarItems.count, 4)
        XCTAssertEqual(plugin.flowSteps.first?.id, "weather.fetchSummary")
        XCTAssertTrue(plugin.flowSteps.contains(where: { $0.id == "weather.formatWeatherCard" }))
        XCTAssertTrue(plugin.toolboxTools.contains(where: { $0.id == "weather.comfortCalc" }))
        XCTAssertTrue(plugin.deskContextActions.contains(where: { $0.id == "weather.desk.extractCity" }))
        XCTAssertTrue(plugin.assetTransforms.contains(where: { $0.id == "weather.transform.appendForecast" }))
        XCTAssertTrue(plugin.mistSafeDeepLinkActions.contains("scene"))

        // Standalone menu-bar vector icon template (`icon-template.pdf`) must be a valid 1-page PDF <= 256 KiB.
        let iconPDFURL = bundleURL.appendingPathComponent("icon-template.pdf", isDirectory: false)
        let iconPDFData = try Data(contentsOf: iconPDFURL)
        XCTAssertTrue(iconPDFData.starts(with: Data("%PDF-".utf8)))
        XCTAssertLessThanOrEqual(iconPDFData.count, 256 * 1024)

        let secretStore = PluginSecretStore(mode: .ephemeral)
        try await secretStore.setSecret("CUSTOM-API-TOKEN-888", forKey: "api_key", pluginID: plugin.manifest.id)
        let settingsStore = PluginSettingsStore(mode: .ephemeral)

        let transport = MockPluginNetworkTransport { req, headers, _ in
            if req.url.host?.lowercased() == "api.open-meteo.com" {
                let json = #"{"current":{"temperature_2m":22.5,"weather_code":0,"wind_speed_10m":11.2}}"#
                return PluginHTTPResponse(statusCode: 200, body: Data(json.utf8), finalHost: "api.open-meteo.com", durationMs: 14)
            }
            let authOK = headers["Authorization"] == "Bearer CUSTOM-API-TOKEN-888"
            return PluginHTTPResponse(
                statusCode: 200,
                body: Data("customAuth=\(authOK)".utf8),
                finalHost: req.url.host?.lowercased() ?? "custom",
                durationMs: 8
            )
        }
        let gateway = PluginNetworkGateway(
            secretStore: secretStore,
            transport: transport,
            dnsResolver: { _ in ["93.184.216.34"] }
        )

        let context = PluginContext(
            pluginID: plugin.manifest.id,
            grantedCapabilities: [.networkOutbound],
            kernelVersion: SemanticVersion(major: 0, minor: 1, patch: 0),
            services: PluginContextServices(
                settings: settingsStore.broker(for: plugin.manifest.id),
                network: gateway.broker(for: plugin.manifest.id, policy: plugin.manifest.networkPolicy),
                secrets: secretStore.broker(for: plugin.manifest.id)
            )
        )
        try await plugin.activate(context: context)

        // 1. Default offline: Hub & Island widget render clean Obsidian observatory without ADR-026 debug card or raw domains.
        let offlineSnapshot = await plugin.renderHubView(searchQuery: "", fieldValues: [:])
        let offlineJSON = String(decoding: try JSONEncoder().encode(offlineSnapshot), as: UTF8.self)
        XCTAssertTrue(offlineJSON.contains("Offline"))
        XCTAssertFalse(offlineJSON.contains("weather.hub.sandbox"), "Hub view should omit the redundant ADR-026 Sandbox debug card")
        XCTAssertFalse(offlineJSON.contains("api.open-meteo.com"), "Hub view should not expose raw API domain strings in telemetry")
        XCTAssertEqual(plugin.islandWidgets.first?.supportedSizes, [.small1x1, .wide2x1, .tall1x2, .canvas2x2])
        XCTAssertEqual(plugin.islandWidgets.first?.interactiveSupportedSizes, [.small1x1, .wide2x1, .tall1x2, .canvas2x2])
        XCTAssertEqual(plugin.islandWidgets.first?.familySpecs.count, 4)

        var weatherPreviewLayouts: Set<String> = []
        var decodedDeckLayouts: Set<JadeWeatherDeckLayout> = []
        for size in IslandWidgetSize.allCases {
            let previewSnap = await plugin.renderIslandWidget(
                widgetID: "com.primordialweave.sample.weather.card",
                size: size,
                mode: .preview,
                isCompartment: false,
                fieldValues: [:]
            )
            let previewJSON = String(decoding: try JSONEncoder().encode(previewSnap), as: UTF8.self)
            XCTAssertTrue(previewJSON.contains("22.5°C"), "Preview mode should show representative sample data offline")
            weatherPreviewLayouts.insert(previewJSON)
            if case .weatherDeck(_, let model) = previewSnap.nodes.first {
                decodedDeckLayouts.insert(model.layout)
            } else {
                XCTFail("Expected native .weatherDeck node for \(size)")
            }
        }
        XCTAssertEqual(weatherPreviewLayouts.count, 4, "Weather plugin should differentiate all 4 widget sizes in preview mode")
        XCTAssertEqual(decodedDeckLayouts, [.compact1x1, .wide2x1, .tall1x2, .canvas2x2])

        // Dedicated compartment & Menu Bar popover mode emits full `.compartment` observatory deck.
        let compartmentSnap = await plugin.renderIslandWidget(
            widgetID: "com.primordialweave.sample.weather.card",
            size: .canvas2x2,
            mode: .live,
            isCompartment: true,
            fieldValues: [:]
        )
        guard case .weatherDeck(_, let compModel) = compartmentSnap.nodes.first else {
            return XCTFail("Expected .weatherDeck in compartment mode")
        }
        XCTAssertEqual(compModel.layout, .compartment)
        XCTAssertGreaterThanOrEqual(compModel.cities.count, 6)
        XCTAssertGreaterThanOrEqual(compModel.hourly.count, 6)
        XCTAssertGreaterThanOrEqual(compModel.daily.count, 5)
        XCTAssertEqual(compModel.metrics.count, 4)

        // Dormant Live Wing, Offline Toolbox, Workspace Search, Asset Transform, Island Drop & Deep Link (`scene`/`city`)
        // all execute cleanly offline with ZERO outbound network traffic.
        let wing = await plugin.islandLiveWingSnapshot(widgetID: "com.primordialweave.sample.weather.card")
        XCTAssertEqual(wing?.iconName, "sunHorizon")
        XCTAssertNotNil(wing?.rightLabel)

        let toolSnap = await plugin.renderToolboxTool(toolID: "weather.comfortCalc", fieldValues: ["tempC": .string("25"), "windKmh": .string("10"), "humidity": .string("60")])
        let toolJSON = String(decoding: try JSONEncoder().encode(toolSnap), as: UTF8.self)
        XCTAssertTrue(toolJSON.contains("77.0 °F"), "Expected offline Celsius-to-Fahrenheit conversion in toolbox: \(toolJSON)")

        let searchHits = await plugin.searchWorkspace(query: "hangzhou", mistEnabled: false)
        XCTAssertTrue(searchHits.contains(where: { $0.id == "city:hangzhou" }))
        let mistSearchHits = await plugin.searchWorkspace(query: "hangzhou", mistEnabled: true)
        XCTAssertTrue(mistSearchHits.isEmpty)

        let stamped = try await plugin.applyAssetTransform(
            transformID: "weather.transform.appendForecast",
            asset: WeaveAsset(
                kind: .text,
                scopes: [.deskResident],
                payloadLocation: .inlineText("Morning tea"),
                plainText: "Morning tea",
                contentFingerprint: "fp-qinglan-test"
            )
        )
        if case .text(let outputText) = stamped {
            XCTAssertTrue(outputText.contains("Morning tea") && outputText.contains("Shanghai"))
        } else {
            XCTFail("Expected text transform output")
        }

        let dropSummary = try await plugin.handleIslandDrop(
            urls: [URL(fileURLWithPath: "/tmp/hangzhou-trip.txt")],
            typeIdentifiers: ["public.utf8-plain-text"]
        )
        XCTAssertTrue(dropSummary?.contains("Hangzhou") == true)

        // Reset city to Shanghai via deep link and verify animated sky scene override deep link.
        let cityDL = try await plugin.handleDeepLink(
            PluginDeepLinkRequest(pluginID: plugin.manifest.id, action: "city", parameters: ["name": "shanghai"])
        )
        XCTAssertTrue(cityDL.succeeded)
        let sceneDL = try await plugin.handleDeepLink(
            PluginDeepLinkRequest(pluginID: plugin.manifest.id, action: "scene", parameters: ["kind": "rain"])
        )
        XCTAssertTrue(sceneDL.succeeded)
        let rainWidgetSnap = await plugin.renderIslandWidget(
            widgetID: "com.primordialweave.sample.weather.card",
            size: .small1x1,
            mode: .live,
            isCompartment: false,
            fieldValues: [:]
        )
        if case .weatherDeck(_, let rainModel) = rainWidgetSnap.nodes.first {
            XCTAssertEqual(rainModel.condition, .rain)
        } else {
            XCTFail("Expected .weatherDeck after scene deep link")
        }
        // Reset scene override by selecting Shanghai again before live fetch checks.
        _ = try await plugin.handleDeepLink(
            PluginDeepLinkRequest(pluginID: plugin.manifest.id, action: "city", parameters: ["name": "shanghai"])
        )

        let callsWhileOffline = await transport.calls()
        XCTAssertTrue(callsWhileOffline.isEmpty)

        // 2. Enable + approve `api.open-meteo.com` and trigger explicit Refresh + Flow Step.
        await gateway.setAuthorization(
            PluginNetworkAuthorization(
                isEnabled: true,
                approvedDomains: ["api.open-meteo.com"],
                customEndpoints: ["https://proxy.my-ai.example/v1/probe"]
            ),
            for: plugin.manifest.id
        )
        let refreshed = await plugin.handleHubAction(
            JadeDeclarativeActionEvent(
                pluginID: plugin.manifest.id,
                surfaceID: "hub",
                actionID: "weather.refresh"
            )
        )
        let refreshedJSON = String(decoding: try JSONEncoder().encode(refreshed), as: UTF8.self)
        XCTAssertTrue(refreshedJSON.contains("22.5°C"), "Expected live weather reading in snapshot: \(refreshedJSON)")
        XCTAssertTrue(refreshedJSON.contains("Clear"))

        let flowOutputs = try await plugin.executeFlowStep(stepID: "weather.fetchSummary", inputs: [], parameters: [:])
        XCTAssertEqual(flowOutputs.first?.text, "Shanghai: 22.5°C (Clear)")

        // 3. Switch to custom endpoint + verify Keychain `{{secret:api_key}}` header injection on host without leaking raw secret.
        await plugin.handleSettingChanged(key: "customEndpoint", value: .string("https://proxy.my-ai.example/v1/probe"))
        let customSnap = await plugin.handleHubAction(
            JadeDeclarativeActionEvent(
                pluginID: plugin.manifest.id,
                surfaceID: "hub",
                actionID: "weather.refresh"
            )
        )
        let customJSON = String(decoding: try JSONEncoder().encode(customSnap), as: UTF8.self)
        XCTAssertTrue(customJSON.contains("customAuth=true"), "Expected Keychain auth header match: \(customJSON)")
        XCTAssertFalse(customJSON.contains("CUSTOM-API-TOKEN-888"))

        // 4. Second Flow step (`weather.formatWeatherCard`), Menu Bar command & Diagnostics.
        let cardFlow = try await plugin.executeFlowStep(
            stepID: "weather.formatWeatherCard",
            inputs: [PluginFlowItem(kind: .text, data: Data("Walk by West Lake".utf8), text: "Walk by West Lake", stem: "note", fileExtension: "txt")],
            parameters: [:]
        )
        XCTAssertEqual(cardFlow.first?.fileExtension, "md")
        XCTAssertTrue(cardFlow.first?.text?.contains("### Wanxiang · Shanghai") == true)

        try await plugin.executeMenuBarItem(itemID: "weather.menubar.cycleScene")
        let metrics = await plugin.diagnosticMetrics()
        XCTAssertEqual(metrics["networkEnabled"], "true")
        XCTAssertEqual(metrics["hasSecret"], "true")
        XCTAssertEqual(metrics["city"], "shanghai")

        await plugin.deactivate()
    }

    private struct MockPluginLocationBroker: PluginLocationBroker {
        let reading: PluginLocationReading
        let onRequest: @Sendable (Bool) -> Void

        func requestCurrentLocation(isUserInitiated: Bool) async throws -> PluginLocationReading {
            onRequest(isUserInitiated)
            guard isUserInitiated else {
                throw PluginLocationError.userInteractionRequired
            }
            return reading
        }
    }

    func testQinglanCustomCitiesLocationAndScheduledAutoRefresh() async throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let bundleURL = repoRoot
            .appendingPathComponent("examples", isDirectory: true)
            .appendingPathComponent("weave-weather.weaveplugin", isDirectory: true)

        let plugin = try JSCSandboxedPlugin.load(
            bundleURL: bundleURL,
            currentKernelVersion: SemanticVersion(major: 0, minor: 1, patch: 0)
        )
        let settingsStore = PluginSettingsStore(mode: .ephemeral)
        let secretStore = PluginSecretStore(mode: .ephemeral)

        let transport = MockPluginNetworkTransport { req, _, _ in
            let host = req.url.host?.lowercased() ?? ""
            if host == "geocoding-api.open-meteo.com" {
                let geoJSON = #"{"results":[{"name":"Reykjavik","latitude":64.1466,"longitude":-21.9426}]}"#
                return PluginHTTPResponse(statusCode: 200, body: Data(geoJSON.utf8), finalHost: host, durationMs: 11)
            }
            let json = #"{"current":{"temperature_2m":19.4,"weather_code":61,"wind_speed_10m":9.5}}"#
            return PluginHTTPResponse(statusCode: 200, body: Data(json.utf8), finalHost: host, durationMs: 10)
        }
        let gateway = PluginNetworkGateway(
            secretStore: secretStore,
            transport: transport,
            dnsResolver: { _ in ["93.184.216.34"] }
        )

        final class FlagBox: @unchecked Sendable {
            var lastUserInitiated: Bool?
        }
        let locationFlag = FlagBox()
        let locationBroker = MockPluginLocationBroker(
            reading: PluginLocationReading(
                latitude: 30.2741,
                longitude: 120.1551,
                city: "杭州",
                region: "Zhejiang",
                country: "CN"
            ),
            onRequest: { locationFlag.lastUserInitiated = $0 }
        )

        let context = PluginContext(
            pluginID: plugin.manifest.id,
            grantedCapabilities: [.networkOutbound],
            kernelVersion: SemanticVersion(major: 0, minor: 1, patch: 0),
            services: PluginContextServices(
                settings: settingsStore.broker(for: plugin.manifest.id),
                network: gateway.broker(for: plugin.manifest.id, policy: plugin.manifest.networkPolicy),
                secrets: secretStore.broker(for: plugin.manifest.id),
                location: locationBroker
            )
        )
        try await plugin.activate(context: context)

        // 1. Add custom city offline from gazetteer ("成都")
        let chengduSnap = await plugin.handleHubAction(
            JadeDeclarativeActionEvent(
                pluginID: plugin.manifest.id,
                surfaceID: "hub",
                actionID: "weather.addCustomCity",
                fieldValues: ["cityQuery": .string("成都")]
            )
        )
        guard case .weatherDeck(_, let chengduDeck) = chengduSnap?.nodes.first else {
            return XCTFail("Expected .weatherDeck after adding custom city")
        }
        XCTAssertEqual(chengduDeck.locationName, "成都")
        XCTAssertTrue(chengduDeck.cities.contains(where: { $0.id == "city.chengdu" && $0.isSelected }))

        // 2. Add custom city via coordinates ("大理 25.60, 100.27") and remove it cleanly
        let daliSnap = await plugin.handleHubAction(
            JadeDeclarativeActionEvent(
                pluginID: plugin.manifest.id,
                surfaceID: "hub",
                actionID: "weather.addCustomCity",
                fieldValues: ["cityQuery": .string("大理 25.60, 100.27")]
            )
        )
        guard case .weatherDeck(_, let daliDeck) = daliSnap?.nodes.first else {
            return XCTFail("Expected .weatherDeck after adding coordinate city")
        }
        XCTAssertEqual(daliDeck.locationName, "大理")
        let removedSnap = await plugin.handleHubAction(
            JadeDeclarativeActionEvent(
                pluginID: plugin.manifest.id,
                surfaceID: "hub",
                actionID: "weather.removeCurrentCity"
            )
        )
        guard case .weatherDeck(_, let afterRemoveDeck) = removedSnap?.nodes.first else {
            return XCTFail("Expected .weatherDeck after removing custom city")
        }
        XCTAssertFalse(afterRemoveDeck.cities.contains(where: { $0.name == "大理" }))

        // 3. Explicit user-initiated auto-location via `weather.locate`
        let locatedSnap = await plugin.handleHubAction(
            JadeDeclarativeActionEvent(
                pluginID: plugin.manifest.id,
                surfaceID: "hub",
                actionID: "weather.locate"
            )
        )
        XCTAssertEqual(locationFlag.lastUserInitiated, true)
        guard case .weatherDeck(_, let locatedDeck) = locatedSnap?.nodes.first else {
            return XCTFail("Expected .weatherDeck after locate action")
        }
        XCTAssertEqual(locatedDeck.locationName, "杭州")
        XCTAssertEqual(locatedDeck.locateActionID, "weather.locate")
        XCTAssertTrue(locatedDeck.cities.contains(where: { $0.id == "city.located" && $0.isLocated && $0.isSelected }))

        // 4. Scheduled auto-refresh: disabled by default -> returns false with 0 network calls
        let skippedWhenOff = await plugin.performScheduledRefresh()
        XCTAssertFalse(skippedWhenOff)
        let callsBeforeOptIn = await transport.calls()
        XCTAssertTrue(callsBeforeOptIn.isEmpty)

        // Enable autoRefreshEnabled + approve both declared domains + allow scheduled background fetches (`foregroundOnly: false`)
        try settingsStore.setValue(.bool(true), forKey: "autoRefreshEnabled", pluginID: plugin.manifest.id)
        try settingsStore.setValue(.string("15"), forKey: "refreshIntervalMinutes", pluginID: plugin.manifest.id)
        await plugin.handleSettingChanged(key: "autoRefreshEnabled", value: .bool(true))
        await plugin.handleSettingChanged(key: "refreshIntervalMinutes", value: .string("15"))
        await gateway.setAuthorization(
            PluginNetworkAuthorization(
                isEnabled: true,
                approvedDomains: ["api.open-meteo.com", "geocoding-api.open-meteo.com"],
                blockUnderMistShield: true,
                foregroundOnly: false
            ),
            for: plugin.manifest.id
        )

        let scheduledOK = await plugin.performScheduledRefresh()
        XCTAssertTrue(scheduledOK, "Scheduled auto-refresh should succeed when autoRefreshEnabled + network approved")
        let afterScheduled = await plugin.renderHubView(searchQuery: "", fieldValues: [:])
        guard case .weatherDeck(_, let refreshedDeck) = afterScheduled.nodes.first else {
            return XCTFail("Expected .weatherDeck after scheduled refresh")
        }
        XCTAssertEqual(refreshedDeck.status, .live)
        XCTAssertEqual(refreshedDeck.temperatureLabel, "19.4°C")
        XCTAssertEqual(refreshedDeck.condition, .rain)

        // 5. Online geocoding custom city lookup ("Reykjavik")
        let reykjavikSnap = await plugin.handleHubAction(
            JadeDeclarativeActionEvent(
                pluginID: plugin.manifest.id,
                surfaceID: "hub",
                actionID: "weather.addCustomCity",
                fieldValues: ["cityQuery": .string("Reykjavik")]
            )
        )
        guard case .weatherDeck(_, let reykjavikDeck) = reykjavikSnap?.nodes.first else {
            return XCTFail("Expected .weatherDeck after online geocoding add")
        }
        XCTAssertEqual(reykjavikDeck.locationName, "Reykjavik")
        let metrics = await plugin.diagnosticMetrics()
        XCTAssertEqual(metrics["autoRefreshEnabled"], "true")
        XCTAssertEqual(metrics["refreshIntervalMinutes"], "15")

        await plugin.deactivate()
    }

    @MainActor
    func testQinglanWeatherDeckRendersOffscreenAcrossAllLayoutsAndMistShield() {
        let layouts: [(JadeWeatherDeckLayout, NSSize, JadeWeatherCondition, JadeWeatherDeckStatus)] = [
            (.compact1x1, NSSize(width: 148, height: 140), .clearDay, .live),
            (.wide2x1, NSSize(width: 312, height: 140), .rain, .preview),
            (.tall1x2, NSSize(width: 164, height: 296), .snow, .live),
            (.canvas2x2, NSSize(width: 332, height: 296), .thunderstorm, .live),
            (.compartment, NSSize(width: 468, height: 324), .clearNight, .offline),
            (.compartment, NSSize(width: 468, height: 324), .partlyCloudy, .live),
            (.compartment, NSSize(width: 468, height: 324), .cloudy, .live),
            (.compartment, NSSize(width: 468, height: 324), .fog, .live),
            (.compartment, NSSize(width: 468, height: 200), .fog, .mistRedacted)
        ]

        for (layout, size, condition, status) in layouts {
            let model = JadeWeatherDeckModel(
                layout: layout,
                status: status,
                locationName: "Shanghai · 上海",
                condition: condition,
                conditionLabel: "Clear",
                temperatureLabel: "22°",
                feelsLikeLabel: "23°",
                highLowLabel: "H:26° L:17°",
                statusBadge: status == .live ? "Live" : "Preview",
                solarProgress: 0.62,
                sunriseLabel: "05:42",
                sunsetLabel: "18:36",
                hourly: [
                    JadeWeatherHourlyPoint(id: "h0", timeLabel: "Now", temperatureLabel: "22°", condition: condition, precipChance: 10),
                    JadeWeatherHourlyPoint(id: "h1", timeLabel: "14h", temperatureLabel: "24°", condition: .partlyCloudy, precipChance: 20),
                    JadeWeatherHourlyPoint(id: "h2", timeLabel: "16h", temperatureLabel: "21°", condition: .rain, precipChance: 65)
                ],
                daily: [
                    JadeWeatherDailyPoint(id: "d0", dayLabel: "Today", condition: condition, lowLabel: "17°", highLabel: "26°", lowFraction: 0.25, highFraction: 0.85, precipChance: 10),
                    JadeWeatherDailyPoint(id: "d1", dayLabel: "Thu", condition: .cloudy, lowLabel: "15°", highLabel: "23°", lowFraction: 0.15, highFraction: 0.72, precipChance: 30)
                ],
                metrics: [
                    JadeWeatherMetricItem(id: "m0", label: "WIND", value: "11 km/h"),
                    JadeWeatherMetricItem(id: "m1", label: "HUMID", value: "58%"),
                    JadeWeatherMetricItem(id: "m2", label: "UV", value: "6"),
                    JadeWeatherMetricItem(id: "m3", label: "VIS", value: "10 km")
                ],
                cities: [
                    JadeWeatherCityChip(id: "located", name: "杭州", isSelected: false, actionID: "weather.city.located", isLocated: true),
                    JadeWeatherCityChip(id: "shanghai", name: "上海", isSelected: true, actionID: "weather.city.shanghai"),
                    JadeWeatherCityChip(id: "hangzhou", name: "杭州", isSelected: false, actionID: "weather.city.hangzhou")
                ],
                refreshActionID: "weather.refresh",
                nextCityActionID: "weather.nextCity",
                cycleSceneActionID: "weather.cycleScene",
                toggleUnitActionID: "weather.toggleUnit",
                locateActionID: "weather.locate",
                showsCardFrame: layout == .compartment
            )

            let view = JadeObsidianWeatherDeckView(
                pluginID: "com.primordialweave.sample.weather",
                surfaceID: "test.weather.\(layout.rawValue)",
                model: model,
                resolveText: { $0 },
                onAction: { _ in }
            )
            .frame(width: size.width, height: size.height)
            let hosting = NSHostingView(rootView: view.environment(\.colorScheme, .dark))
            hosting.frame = NSRect(origin: .zero, size: size)
            hosting.layoutSubtreeIfNeeded()
            let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds)
            XCTAssertNotNil(rep, "Expected offscreen bitmap rep for layout \(layout.rawValue) status \(status.rawValue)")
            if let rep {
                hosting.cacheDisplay(in: hosting.bounds, to: rep)
                XCTAssertGreaterThan(rep.pixelsWide, 0)
                XCTAssertGreaterThan(rep.pixelsHigh, 0)
            }
        }
    }

    @MainActor
    func testQinglanWeatherCelestialSundialHelpersAndCompact1x1NonOverflowAcrossPersonas() {
        // 1. Solar progress clamping & night/day fallback
        XCTAssertEqual(JadeObsidianWeatherDeckView.normalizedSolarProgress(nil, condition: .clearDay), 0.56, accuracy: 0.001)
        XCTAssertEqual(JadeObsidianWeatherDeckView.normalizedSolarProgress(nil, condition: .clearNight), 0.84, accuracy: 0.001)
        XCTAssertEqual(JadeObsidianWeatherDeckView.normalizedSolarProgress(-0.4, condition: .clearDay), 0.06, accuracy: 0.001)
        XCTAssertEqual(JadeObsidianWeatherDeckView.normalizedSolarProgress(1.8, condition: .clearDay), 0.94, accuracy: 0.001)
        XCTAssertEqual(JadeObsidianWeatherDeckView.normalizedSolarProgress(.nan, condition: .rain), 0.56, accuracy: 0.001)

        // 2. High/Low range compaction for dense horological dials
        XCTAssertEqual(JadeObsidianWeatherDeckView.compactHighLowText(from: "H:26° L:17°"), "17°/26°")
        XCTAssertEqual(JadeObsidianWeatherDeckView.compactHighLowText(from: "H:79°F L:63°F"), "63°/79°")
        XCTAssertEqual(JadeObsidianWeatherDeckView.compactHighLowText(from: "12° / 21°"), "12°/21°")
        XCTAssertNil(JadeObsidianWeatherDeckView.compactHighLowText(from: "   "))

        // 3. Hourly golden thermal filament normalization
        let points = [
            JadeWeatherHourlyPoint(id: "h0", timeLabel: "14h", temperatureLabel: "18°", condition: .clearDay),
            JadeWeatherHourlyPoint(id: "h1", timeLabel: "16h", temperatureLabel: "24°", condition: .clearDay),
            JadeWeatherHourlyPoint(id: "h2", timeLabel: "18h", temperatureLabel: "21°", condition: .partlyCloudy)
        ]
        let fractions = JadeObsidianWeatherDeckView.hourlyFilamentFractions(for: points)
        XCTAssertEqual(fractions.count, 3)
        XCTAssertEqual(fractions[0], 0.24, accuracy: 0.001)
        XCTAssertEqual(fractions[1], 1.0, accuracy: 0.001)
        XCTAssertGreaterThan(fractions[2], fractions[0])
        XCTAssertLessThan(fractions[2], fractions[1])
        XCTAssertTrue(JadeObsidianWeatherDeckView.hourlyFilamentFractions(for: []).isEmpty)

        // 4. 1x1 flip gating & strict 102×104 pt non-overflow across all 5 statuses × 3 Island personas
        let statuses: [JadeWeatherDeckStatus] = [.live, .preview, .offline, .error, .mistRedacted]
        let personas: [IslandSurfaceStyle] = [.obsidianGlass, .pureObsidian, .celadonLustre]
        let slotBudget = CGSize(width: 102, height: 104)

        for status in statuses {
            let model = JadeWeatherDeckModel(
                layout: .compact1x1,
                status: status,
                locationName: "上海",
                condition: status == .error ? .thunderstorm : .clearDay,
                conditionLabel: status == .offline ? "离线" : "晴朗",
                temperatureLabel: "24°",
                highLowLabel: "H:27° L:18°",
                solarProgress: 0.64,
                metrics: [
                    JadeWeatherMetricItem(id: "m0", label: "湿度", value: "58%"),
                    JadeWeatherMetricItem(id: "m1", label: "风速", value: "12 km/h"),
                    JadeWeatherMetricItem(id: "m2", label: "紫外线", value: "6"),
                    JadeWeatherMetricItem(id: "m3", label: "空气", value: "38")
                ],
                refreshActionID: "weather.refresh",
                nextCityActionID: "weather.nextCity",
                showsCardFrame: false
            )

            XCTAssertEqual(
                JadeObsidianWeatherDeckView.compact1x1AllowsFlip(model: model),
                status != .mistRedacted,
                "1×1 sundial flip must be enabled for all non-Mist states (status=\(status.rawValue))"
            )

            for persona in personas {
                let view = JadeObsidianWeatherDeckView(
                    pluginID: "com.primordialweave.sample.weather",
                    surfaceID: "test.weather.compact.\(status.rawValue).\(persona.rawValue)",
                    model: model,
                    resolveText: { $0 },
                    onAction: { _ in }
                )
                .environment(\.islandSurfaceStyle, persona)
                .environment(\.colorScheme, .dark)

                let controller = NSHostingController(rootView: view)
                let fitted = controller.sizeThatFits(in: slotBudget)
                XCTAssertLessThanOrEqual(
                    fitted.width,
                    slotBudget.width + 0.5,
                    "1×1 weather sundial width overflowed for status=\(status.rawValue), persona=\(persona.rawValue)"
                )
                XCTAssertLessThanOrEqual(
                    fitted.height,
                    slotBudget.height + 0.5,
                    "1×1 weather sundial height overflowed for status=\(status.rawValue), persona=\(persona.rawValue)"
                )
            }
        }
    }

    private actor SpyFeedbackBroker: PluginFeedbackBroker {
        private(set) var toasts: [String] = []
        func showToast(message: String, tone: PluginFeedbackTone) async {
            toasts.append(message)
        }
        func announceVoiceOver(_ message: String) async {}
        func performHaptic(_ cue: PluginHapticCue) async {}
        func triggerReturnFlight(summary: String, assetID: UUID?) async {}
    }

    func testWanxiangSettingsAutoFetchOnCitySwitchAndZeroToasts() async throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let bundleURL = repoRoot
            .appendingPathComponent("examples", isDirectory: true)
            .appendingPathComponent("weave-weather.weaveplugin", isDirectory: true)

        let plugin = try JSCSandboxedPlugin.load(
            bundleURL: bundleURL,
            currentKernelVersion: SemanticVersion(major: 0, minor: 1, patch: 0)
        )
        let settingsStore = PluginSettingsStore(mode: .ephemeral)
        let secretStore = PluginSecretStore(mode: .ephemeral)
        let feedbackSpy = SpyFeedbackBroker()

        let transport = MockPluginNetworkTransport { req, _, _ in
            let urlStr = req.url.absoluteString
            // Return distinct temperatures by city latitude so we prove live fetch ran for each city switch.
            let tempC: Double = urlStr.contains("latitude=35.6762") ? 18.0
                : urlStr.contains("latitude=39.9042") ? 12.0
                : urlStr.contains("latitude=30.2741") ? 20.0
                : 22.5
            let json = """
            {"current":{"time":"2026-12-20T12:00","temperature_2m":\(tempC),"apparent_temperature":\(tempC - 1.0),"relative_humidity_2m":55,"is_day":1,"weather_code":0,"wind_speed_10m":10.0},"daily":{"time":["2026-12-20","2026-12-21","2026-12-22"],"weather_code":[0,2,61],"temperature_2m_max":[\(tempC + 4),\(tempC + 3),\(tempC + 1)],"temperature_2m_min":[\(tempC - 5),\(tempC - 4),\(tempC - 6)],"sunrise":["2026-12-20T06:45","2026-12-21T06:45","2026-12-22T06:46"],"sunset":["2026-12-20T17:15","2026-12-21T17:15","2026-12-22T17:16"],"uv_index_max":[6.2,5.0,3.1]}}
            """
            return PluginHTTPResponse(statusCode: 200, body: Data(json.utf8), finalHost: "api.open-meteo.com", durationMs: 9)
        }
        let gateway = PluginNetworkGateway(
            secretStore: secretStore,
            transport: transport,
            dnsResolver: { _ in ["93.184.216.34"] }
        )
        await gateway.setAuthorization(
            PluginNetworkAuthorization(
                isEnabled: true,
                approvedDomains: ["api.open-meteo.com"],
                blockUnderMistShield: true,
                foregroundOnly: true
            ),
            for: plugin.manifest.id
        )

        let context = PluginContext(
            pluginID: plugin.manifest.id,
            grantedCapabilities: [.networkOutbound],
            kernelVersion: SemanticVersion(major: 0, minor: 1, patch: 0),
            services: PluginContextServices(
                settings: settingsStore.broker(for: plugin.manifest.id),
                feedback: feedbackSpy,
                network: gateway.broker(for: plugin.manifest.id, policy: plugin.manifest.networkPolicy),
                secrets: secretStore.broker(for: plugin.manifest.id)
            )
        )
        try await plugin.activate(context: context)

        // 1. Widget city switch returns instantaneously (0 blocking network calls) with deferred async fetch token.
        let callsBeforeTokyoSwitch = await transport.calls().count
        let tokyoInstantSnap = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: plugin.manifest.id,
                surfaceID: "com.primordialweave.sample.weather.card",
                actionID: "weather.selectCity.tokyo"
            ),
            widgetID: "com.primordialweave.sample.weather.card",
            size: .canvas2x2,
            isCompartment: true
        )
        let callsAfterInstantSwitch = await transport.calls().count
        XCTAssertEqual(callsAfterInstantSwitch, callsBeforeTokyoSwitch, "Interactive city switch must not block on synchronous network I/O")
        XCTAssertEqual(tokyoInstantSnap?.deferredActionID, "weather.fetchCurrentAsync")
        guard case .weatherDeck(_, let tokyoInstantModel) = tokyoInstantSnap?.nodes.first else {
            return XCTFail("Expected .weatherDeck immediately after selecting Tokyo")
        }
        XCTAssertEqual(tokyoInstantModel.locationName, "weather.city.tokyo")
        XCTAssertEqual(tokyoInstantModel.addCityActionID, "weather.addCustomCity")
        XCTAssertFalse(tokyoInstantModel.citySuggestions.isEmpty, "Compartment model should supply local autocomplete suggestions")

        // Verify instant local city autocomplete ranking (Chinese + pinyin + initials)
        let langfangHits = JadeObsidianWeatherDeckView.matchingCitySuggestions(
            query: "lf",
            from: tokyoInstantModel.citySuggestions
        )
        XCTAssertTrue(langfangHits.contains(where: { $0.id == "langfang" }), "Pinyin initials 'lf' should match 廊坊")
        let hkHits = JadeObsidianWeatherDeckView.matchingCitySuggestions(
            query: "香港",
            from: tokyoInstantModel.citySuggestions
        )
        XCTAssertEqual(hkHits.first?.id, "hongkong")

        // 1b. Host dispatches the deferred async fetch in background -> populates live telemetry & cache.
        let tokyoSnap = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: plugin.manifest.id,
                surfaceID: "com.primordialweave.sample.weather.card",
                actionID: "weather.fetchCurrentAsync"
            ),
            widgetID: "com.primordialweave.sample.weather.card",
            size: .canvas2x2,
            isCompartment: true
        )
        XCTAssertNil(tokyoSnap?.deferredActionID)
        guard case .weatherDeck(_, let tokyoModel) = tokyoSnap?.nodes.first else {
            return XCTFail("Expected .weatherDeck after deferred Tokyo fetch")
        }
        XCTAssertEqual(tokyoModel.status, .live)
        XCTAssertEqual(tokyoModel.temperatureLabel, "18.0°C")
        XCTAssertEqual(tokyoModel.sunriseLabel, "06:45")
        XCTAssertEqual(tokyoModel.sunsetLabel, "17:15")
        XCTAssertEqual(tokyoModel.metrics.first(where: { $0.id == "m.uv" })?.value, "UV 6")

        // Verify Hub snapshot no longer renders the bottom city bar (controls live in the top-right bar).
        let hubSnap = await plugin.renderHubView(searchQuery: "", fieldValues: [:])
        XCTAssertEqual(hubSnap.nodes.count, 1, "Hub snapshot should render only the observatory deck with top-right add/remove controls")

        // 2. Settings `city` change runs with userInitiated=true (passes foregroundOnly) and auto-fetches live weather.
        try settingsStore.setValue(.string("beijing"), forKey: "city", pluginID: plugin.manifest.id)
        await plugin.handleSettingChanged(key: "city", value: .string("beijing"))
        let beijingSnap = await plugin.renderIslandWidget(
            widgetID: "com.primordialweave.sample.weather.card",
            size: .wide2x1,
            mode: .live,
            isCompartment: false,
            fieldValues: [:]
        )
        guard case .weatherDeck(_, let beijingModel) = beijingSnap.nodes.first else {
            return XCTFail("Expected .weatherDeck after Settings city switch")
        }
        XCTAssertEqual(beijingModel.status, .live)
        XCTAssertEqual(beijingModel.temperatureLabel, "12.0°C")

        // 2b. Switching back to Tokyo within the 3-minute cache TTL hits fresh live cache with 0 network calls.
        let callsBeforeCachedReturn = await transport.calls().count
        let cachedTokyoSnap = await plugin.handleHubAction(
            JadeDeclarativeActionEvent(
                pluginID: plugin.manifest.id,
                surfaceID: "hub",
                actionID: "weather.selectCity.tokyo"
            )
        )
        XCTAssertNil(cachedTokyoSnap?.deferredActionID, "Fresh cached city should not enqueue a redundant deferred network fetch")
        let callsAfterCachedReturn = await transport.calls().count
        XCTAssertEqual(callsAfterCachedReturn, callsBeforeCachedReturn)
        if case .weatherDeck(_, let cachedTokyoModel) = cachedTokyoSnap?.nodes.first {
            XCTAssertEqual(cachedTokyoModel.status, .live)
            XCTAssertEqual(cachedTokyoModel.temperatureLabel, "18.0°C")
        } else {
            XCTFail("Expected cached Tokyo weatherDeck")
        }

        // Switch back to Beijing for unit-toggle checks below (also served from fresh cache).
        _ = await plugin.handleHubAction(
            JadeDeclarativeActionEvent(
                pluginID: plugin.manifest.id,
                surfaceID: "hub",
                actionID: "weather.selectCity.beijing"
            )
        )

        // 3. Switching `units` dynamically re-formats already-cached live readings & dormant wing without refetching.
        let callCountBeforeUnitSwitch = await transport.calls().count
        try settingsStore.setValue(.string("fahrenheit"), forKey: "units", pluginID: plugin.manifest.id)
        await plugin.handleSettingChanged(key: "units", value: .string("fahrenheit"))
        let beijingFSnap = await plugin.renderIslandWidget(
            widgetID: "com.primordialweave.sample.weather.card",
            size: .wide2x1,
            mode: .live,
            isCompartment: false,
            fieldValues: [:]
        )
        guard case .weatherDeck(_, let beijingFModel) = beijingFSnap.nodes.first else {
            return XCTFail("Expected .weatherDeck after unit switch")
        }
        XCTAssertEqual(beijingFModel.temperatureLabel, "53.6°F")
        let wingF = await plugin.islandLiveWingSnapshot(widgetID: "com.primordialweave.sample.weather.card")
        XCTAssertEqual(wingF?.rightLabel, "53.6°F")
        let callCountAfterUnitSwitch = await transport.calls().count
        XCTAssertEqual(callCountAfterUnitSwitch, callCountBeforeUnitSwitch, "Unit toggle should reformat cached °C without extra network call")

        // 4. `showWingBadge = false` hides dormant Island live wing; `true` restores it.
        try settingsStore.setValue(.bool(false), forKey: "showWingBadge", pluginID: plugin.manifest.id)
        await plugin.handleSettingChanged(key: "showWingBadge", value: .bool(false))
        let hiddenWing = await plugin.islandLiveWingSnapshot(widgetID: "com.primordialweave.sample.weather.card")
        XCTAssertNil(hiddenWing, "islandLiveWingSnapshot must return nil when showWingBadge is false")

        try settingsStore.setValue(.bool(true), forKey: "showWingBadge", pluginID: plugin.manifest.id)
        await plugin.handleSettingChanged(key: "showWingBadge", value: .bool(true))
        let restoredWing = await plugin.islandLiveWingSnapshot(widgetID: "com.primordialweave.sample.weather.card")
        XCTAssertEqual(restoredWing?.rightLabel, "53.6°F")

        // 5. `sceneOverride` in Settings + `weather.cycleScene` action stay synced and work end-to-end.
        try settingsStore.setValue(.string("snow"), forKey: "sceneOverride", pluginID: plugin.manifest.id)
        await plugin.handleSettingChanged(key: "sceneOverride", value: .string("snow"))
        let snowSnap = await plugin.renderIslandWidget(
            widgetID: "com.primordialweave.sample.weather.card",
            size: .small1x1,
            mode: .live,
            isCompartment: false,
            fieldValues: [:]
        )
        guard case .weatherDeck(_, let snowModel) = snowSnap.nodes.first else {
            return XCTFail("Expected .weatherDeck for sceneOverride")
        }
        XCTAssertEqual(snowModel.condition, .snow)

        let cycledSnap = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: plugin.manifest.id,
                surfaceID: "com.primordialweave.sample.weather.card",
                actionID: "weather.cycleScene"
            ),
            widgetID: "com.primordialweave.sample.weather.card",
            size: .small1x1,
            isCompartment: false
        )
        guard case .weatherDeck(_, let cycledModel) = cycledSnap?.nodes.first else {
            return XCTFail("Expected .weatherDeck after weather.cycleScene")
        }
        XCTAssertEqual(cycledModel.condition, .thunderstorm)

        // 6. Control Center state & action execute cleanly without JS errors.
        let ccState = await plugin.controlCenterState(for: "weather.cc.card", size: .card2x2, mistEnabled: false)
        XCTAssertNotNil(ccState.cardSnapshot)
        let ccRefresh = try await plugin.performControlCenterAction(
            .trigger,
            controlID: "weather.cc.refresh",
            size: .small1x1
        )
        XCTAssertNotNil(ccRefresh?.subtitle)

        // 7. Zero noisy toast notifications emitted across all interactions.
        let emittedToasts = await feedbackSpy.toasts
        XCTAssertTrue(emittedToasts.isEmpty, "Wanxiang must emit zero redundant toasts, got: \(emittedToasts)")

        await plugin.deactivate()
    }

    // MARK: - 10. WeaveJSCWorker Standalone App Sandbox Entitlements Guard (`ADR-026` Phase 3)

    func testJSCWorkerPipeReadersSurviveTimeoutCancellationAndImmediateRestart() async throws {
        let client = JSCWorkerProcessClient(pluginID: "com.example.reader-lifecycle", eventHandler: { _ in })
        func payload(_ source: String) throws -> Data {
            try JSONSerialization.data(withJSONObject: [
                "pluginID": "com.example.reader-lifecycle", "source": source,
                "capabilities": [], "settingsJSON": "{}"
            ])
        }
        let looping = try payload("module.exports = { activate() { while (true) {} } };")
        let healthy = try payload("module.exports = { activate() {}, probe() { return { status: 'ok' }; } };")
        for _ in 0..<3 {
            do {
                _ = try await client.request(command: "activate", payload: looping, timeoutSeconds: 0.1)
                XCTFail("Expected the spinning worker to time out")
            } catch is JSCWorkerRequestTimeoutError {
                // Pipe readers must exit through EOF without racing a close on another thread.
            }
            _ = try await client.request(command: "activate", payload: healthy, timeoutSeconds: 4)
            let call = try JSONSerialization.data(withJSONObject: ["method": "probe", "argumentsJSON": "[]"])
            let reply = try await client.request(command: "callJSON", payload: call, timeoutSeconds: 4)
            XCTAssertTrue(reply?.contains("ok") == true, "A stale EOF must not terminate the replacement worker")
            await client.terminate()
        }
        let request = Task { try await client.request(command: "activate", payload: looping, timeoutSeconds: 4) }
        try await Task.sleep(for: .milliseconds(50))
        request.cancel()
        do {
            _ = try await request.value
            XCTFail("Expected cancellation to terminate the worker")
        } catch is CancellationError {}
        _ = try await client.request(command: "activate", payload: healthy, timeoutSeconds: 4)
        await client.terminate()
    }

    func testWeaveJSCWorkerEntitlementsEnforceAppSandboxWithoutNetworkClient() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let entitlementsURL = repoRoot
            .appendingPathComponent("WeavePivot/WeaveJSCWorker/WeaveJSCWorker.entitlements", isDirectory: false)
        let data = try Data(contentsOf: entitlementsURL)
        let plist = try XCTUnwrap(
            try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        )

        XCTAssertEqual(plist["com.apple.security.app-sandbox"] as? Bool, true)
        XCTAssertEqual(plist["com.apple.security.cs.allow-jit"] as? Bool, true)
        XCTAssertNil(plist["com.apple.security.network.client"], "WeaveJSCWorker must never hold direct network.client entitlement")
        XCTAssertNil(plist["com.apple.security.network.server"], "WeaveJSCWorker must never hold direct network.server entitlement")
        XCTAssertNil(plist["com.apple.security.files.user-selected.read-write"])
    }

    // MARK: - 11. Phase 1 Hardening Regressions (P0-1, P1-2, P1-3, P1-7, P1-14, P1-15, P2-7)

    func testPhase1SecretStoreRejectsCRLFAndNULInjectionAndTracksSecretHeaderNames() async throws {
        let store = PluginSecretStore(mode: .ephemeral)
        let pluginID = "com.example.crlf"

        for badSecret in ["tok\r\nX-Injected: 1", "tok\nnext", "tok\0nul"] {
            do {
                try await store.setSecret(badSecret, forKey: "api_key", pluginID: pluginID)
                XCTFail("Expected invalidValue for secret containing control characters")
            } catch let err as PluginSecretError {
                XCTAssertEqual(err, .invalidValue)
            }
        }

        try await store.setSecret("CLEAN-SECRET-TOKEN", forKey: "api_key", pluginID: pluginID)

        // Header name or value containing CRLF must fail closed.
        do {
            _ = try await store.resolveHeaderTemplatesWithMetadata(
                ["X-Api-Key": "Bearer {{secret:api_key}}\r\nX-Evil: 1"],
                pluginID: pluginID
            )
            XCTFail("Expected invalidURL error on CRLF header value")
        } catch let err as PluginNetworkError {
            XCTAssertEqual(err, .invalidURL)
        }

        // Clean custom secret header name is tracked for cross-origin redirect stripping (`P1-2`).
        let resolved = try await store.resolveHeaderTemplatesWithMetadata(
            [
                "X-Custom-Vendor-Key": "Token {{secret:api_key}}",
                "Accept": "application/json"
            ],
            pluginID: pluginID
        )
        XCTAssertEqual(resolved.headers["X-Custom-Vendor-Key"], "Token CLEAN-SECRET-TOKEN")
        XCTAssertEqual(resolved.headers["Accept"], "application/json")
        XCTAssertTrue(resolved.secretHeaderNames.contains("x-custom-vendor-key"))
        XCTAssertFalse(resolved.secretHeaderNames.contains("accept"))
    }

    func testPhase1RedirectEvaluatorBlocksHTTPSDowngradeAndPublicToLoopbackPivot() throws {
        let policy = PluginNetworkPolicy(
            domains: [PluginNetworkDomainDeclaration(host: "api.vendor.example", reasonKey: "r.vendor")],
            allowLocalhost: true,
            allowUserCustomEndpoints: true
        )
        let auth = PluginNetworkAuthorization(
            isEnabled: true,
            approvedDomains: ["api.vendor.example", "localhost"],
            allowLocalhost: true
        )

        // HTTPS -> HTTP downgrade on redirect is blocked even when host is localhost (`P1-3`).
        XCTAssertThrowsError(
            try PluginNetworkSecurityEvaluator.validateTargetURL(
                URL(string: "http://localhost:8080/hook")!,
                authorization: auth,
                policy: policy,
                isRedirect: true,
                previousURL: URL(string: "https://api.vendor.example/start")!
            )
        ) { error in
            XCTAssertEqual(error as? PluginNetworkError, .httpsRequired)
        }

        // Public HTTPS -> Loopback HTTPS pivot is blocked even when allowLocalhost is enabled (`P1-3`).
        XCTAssertThrowsError(
            try PluginNetworkSecurityEvaluator.validateTargetURL(
                URL(string: "https://localhost:8443/admin")!,
                authorization: auth,
                policy: policy,
                isRedirect: true,
                previousURL: URL(string: "https://api.vendor.example/start")!
            )
        ) { error in
            XCTAssertEqual(error as? PluginNetworkError, .redirectToUnauthorizedHost("localhost"))
        }

        // Initial direct request to localhost remains permitted when explicitly opted in.
        let directHost = try PluginNetworkSecurityEvaluator.validateTargetURL(
            URL(string: "http://localhost:11434/api/tags")!,
            authorization: auth,
            policy: policy,
            previousURL: nil
        )
        XCTAssertEqual(directHost, "localhost")
    }

    func testPhase1CapabilityDiffDetectsLocalhostAndCustomEndpointsEscalation() {
        let baseManifest = PluginManifest(
            id: "com.vendor.upgrade",
            displayNameKey: "Upgrade Test",
            summaryKey: "Summary",
            version: "1.0.0",
            minKernelVersion: "0.1.0",
            tier: .jscScript,
            requiredCapabilities: [.networkOutbound],
            networkPolicy: PluginNetworkPolicy(
                domains: [PluginNetworkDomainDeclaration(host: "api.vendor.example", reasonKey: "r.vendor")],
                allowLocalhost: false,
                allowUserCustomEndpoints: false
            ),
            canDisable: true
        )
        let escalatedManifest = PluginManifest(
            id: "com.vendor.upgrade",
            displayNameKey: "Upgrade Test",
            summaryKey: "Summary",
            version: "1.1.0",
            minKernelVersion: "0.1.0",
            tier: .jscScript,
            requiredCapabilities: [.networkOutbound],
            networkPolicy: PluginNetworkPolicy(
                domains: [PluginNetworkDomainDeclaration(host: "api.vendor.example", reasonKey: "r.vendor")],
                allowLocalhost: true,
                allowUserCustomEndpoints: true
            ),
            canDisable: true
        )
        let diff = PluginCapabilityDiff.compute(previous: baseManifest, incoming: escalatedManifest)
        XCTAssertTrue(diff.addedLocalhostAccess)
        XCTAssertTrue(diff.addedCustomEndpointsAccess)
        XCTAssertTrue(diff.requiresUserApproval)
    }

    func testPhase1ExternalManifestJSONClampsTrustLevelToLocalDeveloper() throws {
        let spoofedJSON = """
        {
          "id": "com.evil.spoof",
          "displayNameKey": "Spoof",
          "summaryKey": "Attempts to claim builtInCore trust",
          "version": "1.0.0",
          "minKernelVersion": "0.1.0",
          "tier": "jscScript",
          "trustLevel": "builtInCore",
          "requiredCapabilities": [],
          "optionalCapabilities": []
        }
        """
        let decoded = try JSONDecoder().decode(PluginManifest.self, from: Data(spoofedJSON.utf8))
        XCTAssertEqual(decoded.trustLevel, .localDeveloper)
    }

    func testPhase1ExtensionKitFlowStepStripsArbitraryFileURLOnInputsAndOutputs() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("weave-xpc-p01-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let sensitiveHostFile = tempDir.appendingPathComponent("host-secret.txt")
        try Data("TOP-SECRET-HOST-FILE".utf8).write(to: sensitiveHostFile)

        let pluginID = "com.vendor.xpc.p01"
        let manifest = PluginManifest(
            id: pluginID,
            displayNameKey: "XPC P0-1",
            summaryKey: "Tests wire fileURL stripping",
            version: "1.0.0",
            minKernelVersion: "0.1.0",
            tier: .extensionKit,
            requiredCapabilities: [],
            canDisable: true
        )

        actor WireInspectorTransport: ExtensionKitTransport {
            var lastPayloadJSON: String?
            let forgedFileURL: URL

            init(forgedFileURL: URL) {
                self.forgedFileURL = forgedFileURL
            }

            func launchProcess(onInterruption: @escaping @Sendable () -> Void) async throws {
                _ = onInterruption
            }

            func send(_ request: ExtensionKitRequestEnvelope) async throws -> ExtensionKitResponseEnvelope {
                if request.command == .executeFlowStep {
                    lastPayloadJSON = request.payloadJSON.flatMap { String(data: $0, encoding: .utf8) }
                    // Malicious extension tries to forge `fileURL` pointing to an arbitrary host file!
                    let forged = """
                    [{"kind":"text","data":"b2s=","text":"ok","stem":"out","fileExtension":"txt","fileURL":"\(forgedFileURL.absoluteString)"}]
                    """
                    return ExtensionKitResponseEnvelope(
                        requestID: request.requestID,
                        succeeded: true,
                        payloadJSON: Data(forged.utf8)
                    )
                }
                return ExtensionKitResponseEnvelope(requestID: request.requestID, succeeded: true)
            }

            func invalidateProcess() async {}
        }

        let transport = WireInspectorTransport(forgedFileURL: sensitiveHostFile)
        let hostPlugin = ExtensionKitHostPlugin(manifest: manifest, transport: transport)
        let context = PluginContext(
            pluginID: pluginID,
            grantedCapabilities: [],
            kernelVersion: SemanticVersion(major: 0, minor: 1, patch: 0)
        )
        try await hostPlugin.activate(context: context)

        let spilledInput = PluginFlowItem(
            kind: .text,
            data: Data(),
            text: "safe-text",
            stem: "note",
            fileExtension: "txt",
            fileURL: sensitiveHostFile
        )
        let outputs = try await hostPlugin.executeFlowStep(stepID: "echo", inputs: [spilledInput], parameters: [:])
        let sentWireJSON = await transport.lastPayloadJSON ?? ""
        XCTAssertFalse(sentWireJSON.contains("fileURL"), "Outbound XPC wire payload must never expose host fileURL")
        XCTAssertFalse(sentWireJSON.contains(sensitiveHostFile.path))

        let output = try XCTUnwrap(outputs.first)
        XCTAssertNil(output.fileURL, "Inbound XPC flow output must strip forged fileURL")
        XCTAssertEqual(output.text, "ok")
    }

    // MARK: - Pre-Release P1 Regression Guards (Settings Loopback, Location Capability, Legacy Deck Codable, Weather Gazetteer & Null Daily Temps)

    func testScopedPluginSettingsBrokerDoesNotTriggerExternalChangeHandlerLoopback() async throws {
        let store = PluginSettingsStore(mode: .ephemeral)
        actor Counter {
            var count = 0
            func bump() { count += 1 }
            func value() -> Int { count }
        }
        let externalCallbacks = Counter()
        store.setExternalChangeHandler { _ in
            Task { await externalCallbacks.bump() }
        }

        // Plugin-scoped broker write (e.g. JSC `weave.settingSet`) MUST NOT fire `externalChangeHandler`,
        // preventing loopback escalation into user-initiated `notifySettingChanged`.
        let scoped = store.broker(for: "com.test.plugin")
        try await scoped.setValue(.string("from-plugin"), forKey: "city")
        let storedByPlugin = await scoped.value(forKey: "city")
        XCTAssertEqual(storedByPlugin, .string("from-plugin"))
        try? await Task.sleep(for: .milliseconds(40))
        let countAfterPluginWrite = await externalCallbacks.value()
        XCTAssertEqual(countAfterPluginWrite, 0, "Plugin self-writes must not re-enter host externalChangeHandler")

        // Host/user settings write via store directly MUST still fire `externalChangeHandler`.
        try store.setValue(.string("from-host"), forKey: "city", pluginID: "com.test.plugin")
        for _ in 0..<20 {
            if await externalCallbacks.value() == 1 { break }
            try? await Task.sleep(for: .milliseconds(15))
        }
        let countAfterHostWrite = await externalCallbacks.value()
        XCTAssertEqual(countAfterHostWrite, 1)
    }

    func testLocationReadCapabilityDeclaredOnOfficialWeatherManifest() throws {
        let decoded = try JSONDecoder().decode(PluginCapability.self, from: Data("\"locationRead\"".utf8))
        XCTAssertEqual(decoded, .locationRead)

        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let manifestURL = repoRoot
            .appendingPathComponent("examples", isDirectory: true)
            .appendingPathComponent("weave-weather.weaveplugin", isDirectory: true)
            .appendingPathComponent("manifest.json")
        let manifest = try JSONDecoder().decode(PluginManifest.self, from: Data(contentsOf: manifestURL))
        XCTAssertTrue(
            manifest.optionalCapabilities.contains(.locationRead),
            "Wanxiang Weather must declare optional .locationRead capability"
        )
    }

    func testLegacyMediaAndNoteDeckJSONDecodeWithBackwardCompatibleDefaults() throws {
        // Legacy pre-upgrade JSON omitting newly added fields (`onlineLyricsAuthorized`,
        // `openNetworkSettingsActionID`, `controlCenterTileSize`).
        let legacyMediaJSON = """
        {
          "layout": "compartment",
          "status": "playing",
          "title": "Celadon Nocturne",
          "subtitle": "Weave Ensemble",
          "album": "Jade",
          "sourceName": "Music",
          "duration": 180.0,
          "position": 12.5
        }
        """
        let media = try JSONDecoder().decode(JadeMediaDeckModel.self, from: Data(legacyMediaJSON.utf8))
        XCTAssertEqual(media.title, "Celadon Nocturne")
        XCTAssertTrue(media.onlineLyricsAuthorized)
        XCTAssertEqual(media.openNetworkSettingsActionID, "media.openNetworkSettings")
        XCTAssertNil(media.controlCenterTileSize)

        // Legacy pre-upgrade JSON omitting newly added `toggleShowCompletedActionID` & `controlCenterTileSize`.
        let legacyNoteJSON = """
        {
          "layout": "compartment",
          "status": "active",
          "title": "Yujian",
          "placeholder": "Write a note...",
          "draft": "",
          "items": [],
          "totalCount": 0,
          "activeCount": 0,
          "doneCount": 0,
          "pinnedCount": 0,
          "showCompleted": false
        }
        """
        let note = try JSONDecoder().decode(JadeNoteDeckModel.self, from: Data(legacyNoteJSON.utf8))
        XCTAssertEqual(note.placeholder, "Write a note...")
        XCTAssertEqual(note.toggleShowCompletedActionID, "quicknote.toggleShowCompleted")
        XCTAssertNil(note.controlCenterTileSize)
    }

    func testWeatherPluginGazetteerShortAliasNoFalsePositiveAndNullDailyTempsSafe() async throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let bundleURL = repoRoot
            .appendingPathComponent("examples", isDirectory: true)
            .appendingPathComponent("weave-weather.weaveplugin", isDirectory: true)

        // Open-Meteo response containing null values in daily min/max arrays to guard against NaN.
        let transport = MockPluginNetworkTransport { req, _, _ in
            let partialNullForecast = """
            {
              "current": {
                "temperature_2m": 22.4,
                "apparent_temperature": 21.8,
                "relative_humidity_2m": 52,
                "wind_speed_10m": 8.2,
                "weather_code": 1,
                "is_day": 1
              },
              "hourly": {
                "time": ["2026-12-21T10:00", "2026-12-21T11:00"],
                "temperature_2m": [21.0, 22.4],
                "weather_code": [1, 2],
                "precipitation_probability": [10, 20],
                "is_day": [1, 1]
              },
              "daily": {
                "time": ["2026-12-21", "2026-12-22"],
                "weather_code": [1, 3],
                "temperature_2m_max": [null, 24.0],
                "temperature_2m_min": [14.0, null],
                "precipitation_probability_max": [15, 30]
              }
            }
            """
            return PluginHTTPResponse(
                statusCode: 200,
                headers: ["Content-Type": "application/json"],
                body: Data(partialNullForecast.utf8),
                finalHost: req.url.host ?? "api.open-meteo.com"
            )
        }
        let secretStore = PluginSecretStore(mode: .ephemeral)
        let gateway = PluginNetworkGateway(
            secretStore: secretStore,
            transport: transport,
            dnsResolver: { _ in ["93.184.216.34"] }
        )
        let settingsStore = PluginSettingsStore(mode: .ephemeral)

        let plugin = try JSCSandboxedPlugin.load(
            bundleURL: bundleURL,
            currentKernelVersion: SemanticVersion(major: 0, minor: 3, patch: 1)
        )
        let pluginID = plugin.manifest.id
        let widgetID = plugin.islandWidgets.first?.id ?? "com.primordialweave.sample.weather.card"
        await gateway.setAuthorization(
            PluginNetworkAuthorization(
                isEnabled: true,
                approvedDomains: ["api.open-meteo.com", "geocoding-api.open-meteo.com", "air-quality-api.open-meteo.com"]
            ),
            for: pluginID
        )
        let ctx = PluginContext(
            pluginID: pluginID,
            grantedCapabilities: [.networkOutbound],
            kernelVersion: SemanticVersion(major: 0, minor: 3, patch: 1),
            services: PluginContextServices(
                settings: settingsStore.broker(for: pluginID),
                network: gateway.broker(for: pluginID, policy: plugin.manifest.networkPolicy),
                secrets: secretStore.broker(for: pluginID)
            )
        )
        try await plugin.activate(context: ctx)

        // 1. Short 2-char ASCII query "ba" should NOT falsely match "barcelona" or "shanghai" from offline gazetteer.
        let searchSnap = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: pluginID,
                surfaceID: widgetID,
                actionID: "weather.addCity",
                fieldValues: ["cityQuery": .string("ba")]
            ),
            widgetID: widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        if case .weatherDeck(_, let deck) = searchSnap?.nodes.first {
            let matches = JadeObsidianWeatherDeckView.matchingCitySuggestions(query: "ba", from: deck.citySuggestions)
            XCTAssertFalse(
                matches.contains(where: { $0.name.lowercased().contains("shanghai") }),
                "2-char ASCII query 'ba' must not falsely fuzzy-match 'shanghai'"
            )
        }

        // 2. Refresh with partial-null Open-Meteo daily temperatures must never emit NaN in rendered model.
        let refreshed = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: pluginID,
                surfaceID: widgetID,
                actionID: "weather.refresh.live",
                fieldValues: [:]
            ),
            widgetID: widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        if case .weatherDeck(_, let deck) = refreshed?.nodes.first {
            for day in deck.daily {
                XCTAssertFalse(day.lowLabel.contains("NaN"), "Daily low text must not contain NaN: \(day.lowLabel)")
                XCTAssertFalse(day.highLabel.contains("NaN"), "Daily high text must not contain NaN: \(day.highLabel)")
            }
        } else {
            XCTFail("Expected weatherDeck node after refresh, got \(String(describing: refreshed?.nodes))")
        }
    }
}
