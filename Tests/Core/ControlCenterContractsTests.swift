import Foundation
import SwiftUI
import XCTest
@testable import WeavePluginKit
@testable import WeaveKernelCore
@testable import WeaveDesignSystem

final class ControlCenterContractsTests: XCTestCase {
    // MARK: - 4-Column Packing Solver

    func testDefaultLayoutPacksIntoFourRowsWithoutOverlaps() {
        let solution = ControlCenterGridSolver.solve(placements: ControlCenterPreferences.defaultPlacements)
        XCTAssertEqual(solution.tiles.count, ControlCenterPreferences.defaultPlacements.count)
        XCTAssertEqual(solution.rowCount, 4)

        let byID = Dictionary(uniqueKeysWithValues: solution.tiles.map { ($0.placement.controlID, $0) })
        // Row 1-2 classic Apple Control Center composition: Capture + Clipboard stacked beside 2x2 Media
        let capture = byID[ControlCenterBuiltInID.captureModule]
        let media = byID[ControlCenterBuiltInID.mediaNowPlaying]
        let clipboard = byID[ControlCenterBuiltInID.clipboardModule]
        XCTAssertEqual(capture?.column, 0)
        XCTAssertEqual(capture?.row, 0)
        XCTAssertEqual(media?.column, 2)
        XCTAssertEqual(media?.row, 0)
        XCTAssertEqual(media?.rowSpan, 2)
        XCTAssertEqual(clipboard?.column, 0)
        XCTAssertEqual(clipboard?.row, 1)

        // Verify zero cell overlaps
        var occupiedCells = Set<String>()
        for tile in solution.tiles {
            for r in tile.row..<(tile.row + tile.rowSpan) {
                for c in tile.column..<(tile.column + tile.columnSpan) {
                    XCTAssertTrue(c >= 0 && c < ControlCenterGridSolver.columns)
                    let cellKey = "\(r):\(c)"
                    XCTAssertTrue(occupiedCells.insert(cellKey).inserted, "Overlap at \(cellKey)")
                }
            }
        }
    }

    func testFullWidthSlidersAndWideCardsSpanAllFourColumns() {
        let placements = [
            ControlCenterPlacementConfig(controlID: "a", pluginID: "p", size: .pill2x1),
            ControlCenterPlacementConfig(controlID: "slider", pluginID: "p", size: .bar4x1),
            ControlCenterPlacementConfig(controlID: "wide", pluginID: "p", size: .wide4x2),
        ]
        let solution = ControlCenterGridSolver.solve(placements: placements)
        XCTAssertEqual(solution.rowCount, 4)
        XCTAssertEqual(solution.tiles[1].column, 0)
        XCTAssertEqual(solution.tiles[1].row, 1)
        XCTAssertEqual(solution.tiles[1].columnSpan, 4)
        XCTAssertEqual(solution.tiles[1].rect.width, ControlCenterGridSolver.gridContentWidth, accuracy: 0.01)
        XCTAssertEqual(solution.tiles[2].column, 0)
        XCTAssertEqual(solution.tiles[2].row, 2)
        XCTAssertEqual(solution.tiles[2].rowSpan, 2)
    }

    func testNearestSupportedSizeMapsStretchFootprintsWithHysteresis() {
        let supported: [ControlCenterTileSize] = [.small1x1, .pill2x1, .card2x2, .wide4x2]
        // Dragging right from 1x1 into 2x1 territory snaps to pill2x1
        let stretchedWide = ControlCenterGridSolver.nearestSupportedSize(
            forWidth: 148,
            height: 64,
            currentSize: .small1x1,
            supported: supported
        )
        XCTAssertEqual(stretchedWide, .pill2x1)

        // Dragging down+right into 2x2 territory snaps to card2x2
        let stretchedSquare = ControlCenterGridSolver.nearestSupportedSize(
            forWidth: 158,
            height: 132,
            currentSize: .pill2x1,
            supported: supported
        )
        XCTAssertEqual(stretchedSquare, .card2x2)

        // Pulling full width into 4x2 territory snaps to wide4x2
        let stretchedBanner = ControlCenterGridSolver.nearestSupportedSize(
            forWidth: 300,
            height: 138,
            currentSize: .card2x2,
            supported: supported
        )
        XCTAssertEqual(stretchedBanner, .wide4x2)

        // Small jitter near 2x1 stays at 2x1 thanks to hysteresis
        let steady = ControlCenterGridSolver.nearestSupportedSize(
            forWidth: 120,
            height: 64,
            currentSize: .pill2x1,
            supported: supported
        )
        XCTAssertEqual(steady, .pill2x1)
    }

    func testTargetReorderActionResolvesNonOscillatingSwapsAcrossMixedSizes() {
        let placements = ControlCenterPreferences.defaultPlacements
        let solution = ControlCenterGridSolver.solve(placements: placements)
        let captureTile = solution.tiles.first(where: { $0.placement.controlID == ControlCenterBuiltInID.captureModule })!
        let clipboardTile = solution.tiles.first(where: { $0.placement.controlID == ControlCenterBuiltInID.clipboardModule })!

        // Staying near own center produces nil (zero jitter)
        XCTAssertNil(
            ControlCenterGridSolver.targetReorderAction(
                for: ControlCenterBuiltInID.captureModule,
                pointX: captureTile.rect.x + captureTile.rect.width * 0.5,
                pointY: captureTile.rect.y + captureTile.rect.height * 0.5,
                placements: placements
            )
        )

        // Dragging Capture down onto Clipboard's center cleanly swaps Capture <-> Clipboard while keeping 2x2 Media anchored
        let action = ControlCenterGridSolver.targetReorderAction(
            for: ControlCenterBuiltInID.captureModule,
            pointX: clipboardTile.rect.x + clipboardTile.rect.width * 0.5,
            pointY: clipboardTile.rect.y + clipboardTile.rect.height * 0.5,
            placements: placements
        )
        XCTAssertEqual(action, .swap(withIndex: 2))
        if let action {
            let reordered = ControlCenterGridSolver.applying(action, for: ControlCenterBuiltInID.captureModule, to: placements)
            let updatedSolution = ControlCenterGridSolver.solve(placements: reordered)
            let updatedMedia = updatedSolution.tiles.first(where: { $0.placement.controlID == ControlCenterBuiltInID.mediaNowPlaying })
            XCTAssertEqual(updatedMedia?.column, 2, "2x2 Media stays anchored on the right during left-column swap")
            // After applying the swap, holding the cursor at the exact same point must NOT bounce back
            XCTAssertNil(
                ControlCenterGridSolver.targetReorderAction(
                    for: ControlCenterBuiltInID.captureModule,
                    pointX: clipboardTile.rect.x + clipboardTile.rect.width * 0.5,
                    pointY: clipboardTile.rect.y + clipboardTile.rect.height * 0.5,
                    placements: reordered
                )
            )
        }
    }

    // MARK: - External Plugin Security Sanitization & Codable Compatibility

    func testExternalControlSanitizationBlocksBuiltinPrefixAndForcesUnpinned() {
        let spoofed = ControlCenterControlDescriptor(
            id: "builtin.spoof",
            pluginID: "builtin.system",
            titleKey: "fake",
            kind: .toggle,
            defaultPinned: true,
            order: 1
        )
        XCTAssertNil(spoofed.sanitizedForExternalPlugin(ownerPluginID: "com.example.ext"))

        let valid = ControlCenterControlDescriptor(
            id: "ext.toggle",
            pluginID: "wrong.owner",
            titleKey: "ext.title",
            iconName: "sunHorizon",
            kind: .widgetCard,
            defaultPinned: true,
            linkedIslandWidgetID: "builtin.media.nowPlaying",
            order: 5
        )
        let sanitized = valid.sanitizedForExternalPlugin(ownerPluginID: "com.example.ext")
        XCTAssertNotNil(sanitized)
        XCTAssertEqual(sanitized?.pluginID, "com.example.ext")
        XCTAssertEqual(sanitized?.defaultPinned, false)
        XCTAssertNil(sanitized?.linkedIslandWidgetID, "External plugins must not link builtin. island widgets")
        XCTAssertEqual(sanitized?.order, 50)
    }

    func testLegacyExternalContributionsManifestDecodesWithoutControlCenterField() throws {
        let legacyJSON = Data("""
        {
          "menuBarItems": [
            { "id": "m1", "pluginID": "com.example.legacy", "titleKey": "legacy.item", "isChecked": false, "isEnabled": true, "order": 10 }
          ],
          "supportsMenuBarPin": true
        }
        """.utf8)
        let manifest = try JSONDecoder().decode(ExternalPluginContributionsManifest.self, from: legacyJSON)
        XCTAssertTrue(manifest.controlCenterControls.isEmpty)
        XCTAssertEqual(manifest.menuBarItems.count, 1)
        XCTAssertFalse(manifest.declaredPoints.contains(.controlCenter))
    }

    func testWeatherExampleContributionsDecodeControlCenterControls() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let url = repoRoot.appendingPathComponent("examples/weave-weather.weaveplugin/contributions.json")
        let data = try Data(contentsOf: url)
        let decoded = try JSONDecoder().decode(ExternalPluginContributionsManifest.self, from: data)
        XCTAssertEqual(decoded.controlCenterControls.count, 2)
        XCTAssertTrue(decoded.declaredPoints.contains(.controlCenter))
        for raw in decoded.controlCenterControls {
            let safe = raw.sanitizedForExternalPlugin(ownerPluginID: "com.primordialweave.sample.weather")
            XCTAssertNotNil(safe)
            XCTAssertEqual(safe?.defaultPinned, false)
        }
    }

    // MARK: - Settings Persistence & Portable Bundle Compatibility

    func testPersistedPreferencesBackwardCompatAndPortableRoundTrip() throws {
        let legacyPrefsJSON = Data("""
        {
          "languageRawValue": "en",
          "pinnedMenuBarPluginIDs": ["builtin.menubar"]
        }
        """.utf8)
        let decoded = try JSONDecoder().decode(PersistedPreferences.self, from: legacyPrefsJSON)
        XCTAssertEqual(decoded.controlCenter, .defaults)

        var custom = decoded
        custom.controlCenter = ControlCenterPreferences(
            placements: [
                ControlCenterPlacementConfig(
                    controlID: ControlCenterBuiltInID.zhiweiVolume,
                    pluginID: BuiltInPluginID.zhiwei,
                    size: .bar4x1
                )
            ],
            hasUserCustomized: true
        )
        let bundle = custom.makePortableBundle()
        XCTAssertEqual(bundle.controlCenter?.placements.count, 1)

        var imported = PersistedPreferences()
        imported.applyPortableBundle(bundle, preserveLaunchAtLogin: false)
        XCTAssertEqual(imported.controlCenter.placements.map(\.controlID), [ControlCenterBuiltInID.zhiweiVolume])
        XCTAssertTrue(imported.controlCenter.hasUserCustomized)
    }

    // MARK: - PluginRegistry Control Center Dispatch, Mist Shield & Legacy Bridge

    func testRegistryDiscoversControlsActivatesOnDemandEnforcesMistAndBridgesLegacy() async throws {
        let registry = PluginRegistry()
        let ccPlugin = MockControlCenterPlugin()
        let legacyPlugin = MockLegacyMenuBarOnlyPlugin()

        try await registry.register(ccPlugin)
        try await registry.register(legacyPlugin)

        // Dormant plugins still surface static Control Center descriptors without waking
        let controls = await registry.availableControlCenterControls()
        XCTAssertTrue(controls.contains(where: { $0.id == "mock.cc.toggle" }))
        XCTAssertTrue(controls.contains(where: { $0.id == "mock.cc.sensitiveCard" }))
        XCTAssertTrue(controls.contains(where: { $0.pluginID == "com.test.legacy" && $0.legacyMenuBarItemID == "legacy.cmd" }))
        XCTAssertEqual(ccPlugin.activateCount, 0)

        // Mist Shield redacts sensitive control before touching plugin
        let mistState = await registry.controlCenterState(
            pluginID: ccPlugin.manifest.id,
            controlID: "mock.cc.sensitiveCard",
            size: .card2x2,
            mistEnabled: true
        )
        XCTAssertTrue(mistState.isMistRedacted)

        // Performing action activates dormant plugin on demand
        let nextState = try await registry.performControlCenterAction(
            pluginID: ccPlugin.manifest.id,
            controlID: "mock.cc.toggle",
            action: .trigger,
            size: .pill2x1,
            mistEnabled: false
        )
        XCTAssertEqual(ccPlugin.activateCount, 1)
        XCTAssertEqual(nextState?.isActive, true)

        // Linked Island widget card hydrates snapshot automatically when active
        let cardState = await registry.controlCenterState(
            pluginID: ccPlugin.manifest.id,
            controlID: "mock.cc.sensitiveCard",
            size: .card2x2,
            mistEnabled: false
        )
        XCTAssertFalse(cardState.isMistRedacted)
        XCTAssertNotNil(cardState.cardSnapshot)

        // Legacy MenuBarContributing plugin executes via bridged control ID
        let bridged = try XCTUnwrap(controls.first(where: { $0.pluginID == "com.test.legacy" }))
        _ = try await registry.performControlCenterAction(
            pluginID: "com.test.legacy",
            controlID: bridged.id,
            action: .trigger,
            size: .pill2x1,
            mistEnabled: false
        )
        XCTAssertEqual(legacyPlugin.executedIDs, ["legacy.cmd"])
    }

    // MARK: - Dual-Palette Deck Tokens

    func testJadeDeckPaletteSeparatesObsidianGoldFromCeladon() {
        let obsidian = JadeDeckPalette.resolve(
            surfacePalette: .obsidianGold,
            colorScheme: .dark,
            accentMaterial: .obsidianGold
        )
        let celadonLight = JadeDeckPalette.resolve(
            surfacePalette: .celadon,
            colorScheme: .light,
            accentMaterial: .imperialEmerald
        )
        let celadonDark = JadeDeckPalette.resolve(
            surfacePalette: .celadon,
            colorScheme: .dark,
            accentMaterial: .imperialEmerald
        )

        XCTAssertTrue(obsidian.isObsidianGold)
        XCTAssertEqual(obsidian.iconAccentMaterial, .obsidianGold)
        XCTAssertFalse(celadonLight.isObsidianGold)
        XCTAssertFalse(celadonLight.isDark)
        XCTAssertEqual(celadonLight.iconAccentMaterial, .imperialEmerald)
        XCTAssertFalse(celadonDark.isObsidianGold)
        XCTAssertTrue(celadonDark.isDark)
        XCTAssertEqual(celadonDark.iconAccentMaterial, .imperialEmerald)
    }
}

private final class MockControlCenterPlugin: @unchecked Sendable, ControlCenterContributing, IslandWidgetContributing {
    let manifest = PluginManifest(
        id: "com.test.controlcenter",
        displayNameKey: "test.cc",
        version: "1.0.0",
        minKernelVersion: "0.1.0",
        tier: .builtInCore,
        requiredCapabilities: [],
        activationEvents: [.onCommand("manual")],
        canDisable: true
    )

    private let lock = NSLock()
    private var _activateCount = 0
    private var _isOn = false

    var activateCount: Int { lock.withLock { _activateCount } }

    let islandWidgets: [IslandWidgetDescriptor] = [
        IslandWidgetDescriptor(
            id: "com.test.controlcenter.widget",
            pluginID: "com.test.controlcenter",
            displayNameKey: "test.widget",
            iconName: "sunHorizon"
        )
    ]

    let controlCenterControls: [ControlCenterControlDescriptor] = [
        ControlCenterControlDescriptor(
            id: "mock.cc.toggle",
            pluginID: "com.test.controlcenter",
            titleKey: "test.toggle",
            iconName: "bolt",
            kind: .toggle,
            supportedSizes: [.pill2x1, .small1x1],
            defaultSize: .pill2x1,
            isSensitive: false
        ),
        ControlCenterControlDescriptor(
            id: "mock.cc.sensitiveCard",
            pluginID: "com.test.controlcenter",
            titleKey: "test.card",
            iconName: "sunHorizon",
            kind: .widgetCard,
            supportedSizes: [.card2x2],
            defaultSize: .card2x2,
            isSensitive: true,
            linkedIslandWidgetID: "com.test.controlcenter.widget"
        ),
    ]

    func activate(context: PluginContext) async throws {
        lock.withLock { _activateCount += 1 }
    }

    func deactivate() async {}

    func controlCenterState(
        for controlID: String,
        size: ControlCenterTileSize,
        mistEnabled: Bool
    ) async -> ControlCenterControlState {
        let on = lock.withLock { _isOn }
        return ControlCenterControlState(controlID: controlID, isActive: on, isEnabled: true)
    }

    func performControlCenterAction(
        _ action: ControlCenterControlAction,
        controlID: String,
        size: ControlCenterTileSize
    ) async throws -> ControlCenterControlState? {
        let next = lock.withLock { () -> Bool in
            _isOn.toggle()
            return _isOn
        }
        return ControlCenterControlState(controlID: controlID, isActive: next, isEnabled: true)
    }

    func renderIslandWidget(
        widgetID: String,
        size: IslandWidgetSize,
        isCompartment: Bool,
        fieldValues: [String: PluginSettingValue]
    ) async -> JadeDeclarativeViewSnapshot {
        JadeDeclarativeViewSnapshot(
            title: "Mock Card",
            iconName: "sunHorizon",
            nodes: [.text(id: "t1", content: "Live", style: .body)]
        )
    }
}

private final class MockLegacyMenuBarOnlyPlugin: @unchecked Sendable, MenuBarContributing {
    let manifest = PluginManifest(
        id: "com.test.legacy",
        displayNameKey: "test.legacy",
        version: "1.0.0",
        minKernelVersion: "0.1.0",
        tier: .builtInCore,
        requiredCapabilities: [],
        activationEvents: [.onCommand("manual")],
        canDisable: true
    )

    private let lock = NSLock()
    private var _executedIDs: [String] = []
    var executedIDs: [String] { lock.withLock { _executedIDs } }

    let supportsMenuBarPin = true
    let menuBarItems = [
        PluginMenuBarItemDescriptor(
            id: "legacy.cmd",
            pluginID: "com.test.legacy",
            titleKey: "test.legacy.cmd",
            order: 10
        )
    ]

    func activate(context: PluginContext) async throws {}
    func deactivate() async {}

    func executeMenuBarItem(itemID: String) async throws {
        lock.withLock { _executedIDs.append(itemID) }
    }
}
