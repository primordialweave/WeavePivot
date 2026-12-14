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

extension JadeDesignSystemAndIconsTests {
    func testObsidianDarkAssetsIconsAndSurfaceSnapshotsRenderCleanly() throws {
        defer {
            JadeAppearanceRuntime.shared.sync(preferences: .defaults, systemIsDark: false)
        }

        // 1. All 4 App Icon styles render in both Light & Dark schemes (Ivory synthesizes via native CoreGraphics even in bundleless unit tests).
        XCTAssertNotNil(JadeAppIconRenderer.image(for: .ivory, isDark: false))
        XCTAssertNotNil(JadeAppIconRenderer.image(for: .ivory, isDark: true))

        // 2. Dark mode resolves pale stones (`muttonFatWhite` & `celadonJade`) into dark sculpted jade surfaces.
        let lightStone = JadeMaterial.muttonFatWhite.resolvedSpec(for: .light)
        let darkStone = JadeMaterial.muttonFatWhite.resolvedSpec(for: .dark)
        XCTAssertNotEqual(lightStone.body, darkStone.body)
        XCTAssertFalse(darkStone.isLight)
        let darkCeladon = JadeMaterial.celadonJade.resolvedSpec(for: .dark)
        XCTAssertNotEqual(JadeMaterial.celadonJade.spec.body, darkCeladon.body)
        XCTAssertFalse(darkCeladon.isLight)
        XCTAssertNotEqual(
            JadeMaterial.destructiveForeground(for: .light),
            JadeMaterial.destructiveForeground(for: .dark)
        )

        // 3. Offscreen ImageRenderer check of Jade Surface Matrix in BOTH Celadon Light & Obsidian Dark with custom personalization.
        for scheme in [ColorScheme.light, ColorScheme.dark] {
            let prefs = AppearancePreferences(
                themeMode: scheme == .dark ? .obsidianDark : .celadonLight,
                backdropStyle: scheme == .dark ? .celadonGlaze : .landscape,
                surfaceTranslucency: scheme == .dark ? .solid : .warm,
                density: scheme == .dark ? .compact : .standard,
                cornerSoftness: scheme == .dark ? .crisp : .plush,
                showsFiligree: scheme == .light,
                sidebarStyle: scheme == .dark ? .compactIcons : .expanded,
                motionRhythm: .spring,
                fontStyle: scheme == .dark ? .serif : .system,
                fontScale: scheme == .dark ? .large : .standard,
                codeFontScale: .standard
            )
            JadeAppearanceRuntime.shared.sync(preferences: prefs, systemIsDark: scheme == .dark)
            let view = JadeComponentShowcaseView()
                .environment(\.jadeAppearance, prefs)
                .environment(\.colorScheme, scheme)
                .fontDesign(prefs.fontStyle.swiftUIDesign)
            let cgImage = try XCTUnwrap(
                renderInteractiveViewCGImage(view, size: CGSize(width: 920, height: 640), scale: 1.0),
                "Expected non-nil Jade snapshot for \(scheme)"
            )
            XCTAssertGreaterThan(cgImage.width, 800)
            XCTAssertGreaterThan(cgImage.height, 500)
        }
    }

    /// Guardrail (`JUI-15`): verifies feature-level icon mappings use 100% unique, dedicated Jade icons with zero mis-borrowing.
    func testAllFeatureIconMappingsHaveUniqueDedicatedIcons() {
        let toolboxIcons = ToolboxToolID.allCases.map(\.jadeIcon)
        XCTAssertEqual(Set(toolboxIcons).count, toolboxIcons.count, "Every Toolbox tool must have a unique dedicated JadeIconName")
        XCTAssertEqual(ToolboxToolID.aiCutout.jadeIcon, .subjectCutout)
        XCTAssertEqual(ToolboxToolID.imageStitch.jadeIcon, .imageStitch)
        XCTAssertEqual(ToolboxToolID.textRedactor.jadeIcon, .textRedact)
        XCTAssertEqual(ToolboxToolID.qrBarcode.jadeIcon, .qrCode)

        let workshopIcons = ToolboxWorkshopCategory.allCases.map(\.jadeIcon)
        XCTAssertEqual(Set(workshopIcons).count, workshopIcons.count)

        let captureToolIcons = CaptureAnnotationTool.allCases.map(\.jadeIcon)
        XCTAssertEqual(
            Set(captureToolIcons).count,
            captureToolIcons.count,
            "Every CaptureAnnotationTool must map to a unique dedicated JadeIconName"
        )
        XCTAssertEqual(CaptureAnnotationTool.line.jadeIcon, .lineStroke)
        XCTAssertEqual(CaptureAnnotationTool.blur.jadeIcon, .gaussianBlur)
        XCTAssertEqual(CaptureAnnotationTool.solidRedact.jadeIcon, .solidRedact)
        XCTAssertEqual(CaptureAnnotationTool.seamlessErase.jadeIcon, .eraser)
        XCTAssertEqual(CaptureAnnotationTool.spotlight.jadeIcon, .spotlight)
        XCTAssertEqual(CaptureAnnotationTool.magnifier.jadeIcon, .loupeMagnifier)
        XCTAssertEqual(CaptureAnnotationTool.stepCounter.jadeIcon, .stepBadge)

        let captureChromeExtras: [JadeIconName] = [
            .cursor, .rotateClockwise, .flipHorizontal, .flipVertical,
            .foldCutHorizontal, .foldCutVertical, .eyedropper, .pixelRuler,
            .scrollCapture, .galleryFrame, .subjectCutout
        ]
        let allCaptureIcons = captureToolIcons + captureChromeExtras
        XCTAssertEqual(Set(allCaptureIcons).count, allCaptureIcons.count)
    }

    func testTextTransformKindIconsResolveToUniqueValidJadeIcons() throws {
        XCTAssertEqual(TextTransformKind.allCases.count, 13)

        var resolvedIcons: [JadeIconName] = []
        for kind in TextTransformKind.allCases {
            let icon = try XCTUnwrap(
                JadeIconName(rawValue: kind.iconName),
                "TextTransformKind.\(kind.rawValue) iconName '\(kind.iconName)' is not a canonical JadeIconName"
            )
            XCTAssertTrue(
                JadeIconScene.forIcon(icon, progress: 0.0).hasGeometry,
                "TextTransformKind.\(kind.rawValue) icon .\(icon.rawValue) has empty rest geometry"
            )
            XCTAssertTrue(
                JadeIconScene.forIcon(icon, progress: 1.0).hasGeometry,
                "TextTransformKind.\(kind.rawValue) icon .\(icon.rawValue) has empty hover geometry"
            )
            resolvedIcons.append(icon)
        }

        XCTAssertEqual(
            Set(resolvedIcons).count,
            resolvedIcons.count,
            "All 13 TextTransformKind cases must resolve to 100% unique JadeIconName values"
        )
    }

    func testIslandShellContextMenuEntriesUseNativeSelectionAndUniqueSemanticIcons() throws {
        let board = NSPasteboard(name: .init("test.island.menu.\(UUID().uuidString)"))
        var hubOpenCount = 0
        var shortcuts: [GlobalShortcutAction] = []
        let host = IslandStageHost(
            localize: { $0 },
            onOpenHub: { hubOpenCount += 1 },
            onOpenSettings: {},
            onShortcutAction: { shortcuts.append($0) },
            dragPasteboard: board
        )
        defer {
            host.shutDown()
            board.releaseGlobally()
        }
        host.reduceMotion = true

        let availableSurfaces: [(IslandSurfaceStyle, String)] = [
            (.obsidianGlass, "settings.island.surface.obsidianGlass"),
            (.pureObsidian, "settings.island.surface.pureObsidian"),
            (.celadonLustre, "settings.island.surface.celadonLustre")
        ]
        let expectedIcons: [String: JadeIconName] = [
            "island-compartments": .columns,
            "open-hub": .desk,
            "show-weft": .goldenWeft,
            "settings.island.surface.obsidianGlass": .overlayLayers,
            "settings.island.surface.pureObsidian": .weaveIsland,
            "settings.island.surface.celadonLustre": .jadeMaterial,
            "island.action.mist": .mistVeil,
            "settings.island.hideInCapture": .eyeSlash,
            "settings.island.openSettings": .settings
        ]
        XCTAssertFalse(host.islandShellContextMenuEntries().contains { $0.id == "show-weft" })
        host.onWeftRevealRequested = { _, _ in }

        let visibleEntries = host.islandShellContextMenuEntries().compactMap { entry -> (String, JadeIconName)? in
            switch entry.kind {
            case let .action(_, icon, _, _, _, _, _), let .submenu(_, icon, _, _):
                guard let icon else { return nil }
                return (entry.id, icon)
            default:
                return nil
            }
        }
        XCTAssertEqual(visibleEntries.count, expectedIcons.count)
        XCTAssertEqual(Set(visibleEntries.map(\.0)).count, expectedIcons.count)
        XCTAssertEqual(Set(visibleEntries.map(\.1)).count, expectedIcons.count)
        for (id, icon) in visibleEntries {
            XCTAssertEqual(icon, expectedIcons[id])
            XCTAssertNotEqual(icon, .check)
            XCTAssertNotEqual(icon, .checkCircle)
            XCTAssertTrue(JadeIconScene.forIcon(icon, progress: 0).hasGeometry)
            XCTAssertTrue(JadeIconScene.forIcon(icon, progress: 1).hasGeometry)
        }

        for (activeStyle, selectedSurfaceID) in availableSurfaces {
            for mist in [false, true] {
                for hideInCapture in [false, true] {
                    host.surfaceStyle = activeStyle
                    host.mistEnabled = mist
                    host.islandPreferences.hideInScreenCaptureAndSharing = hideInCapture
                    let selected = Set(host.islandShellContextMenuEntries()
                        .filter(\.isSelectedAction).map(\.id))
                    var expected: Set<String> = [selectedSurfaceID]
                    if mist { expected.insert("island.action.mist") }
                    if hideInCapture { expected.insert("settings.island.hideInCapture") }
                    XCTAssertEqual(selected, expected)
                }
            }
        }

        host.mistEnabled = false
        let menu = host.islandShellContextMenuEntries()
        let compartments = try XCTUnwrap(menu.first { $0.id == "island-compartments" })
        guard case .submenu(_, .columns, true, let children) = compartments.kind else {
            return XCTFail("Island compartments must be an enabled navigation submenu")
        }
        XCTAssertEqual(children.map(\.id), host.availableCompartments.map { "island.compartment.\($0.rawValue)" })
        XCTAssertTrue(children.allSatisfy { $0.isFocusable && !$0.isSelectedAction })

        let shelf = try XCTUnwrap(children.first { $0.id == "island.compartment.shelf" })
        guard case .action(_, .islandShelf, _, _, false, true, let selectShelf) = shelf.kind else {
            return XCTFail("Shelf must be selectable from the submenu")
        }
        selectShelf()
        XCTAssertEqual(host.context.activeCompartment, .shelf)
        XCTAssertEqual(host.islandCompartmentMenuEntries().filter(\.isSelectedAction).map(\.id), [shelf.id])

        let openHub = try XCTUnwrap(menu.first { $0.id == "open-hub" })
        let showWeft = try XCTUnwrap(menu.first { $0.id == "show-weft" })
        guard case .action(_, .desk, _, _, false, true, let openHubAction) = openHub.kind,
              case .action(_, .goldenWeft, _, _, false, true, let showWeftAction) = showWeft.kind else {
            return XCTFail("Window and Weft commands must be actionable without a selected state")
        }
        openHubAction()
        showWeftAction()
        XCTAssertEqual(hubOpenCount, 1)
        XCTAssertEqual(shortcuts, [.showClipboard])
    }

    func testFlowOperatorCatalogHasZeroDuplicateIconsWithinEveryCategory() throws {
        let blobStore = try ManagedBlobStore(mode: .memoryOnly)
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobStore)
        let engine = TaskEngine()
        let board = NSPasteboard(name: NSPasteboard.Name("com.willxue.pw.weavepivot.flowicons.\(UUID().uuidString)"))
        let clipboardStore = ClipboardStore(repository: repo, broker: PasteboardBroker(board: board))
        let archiveStore = ArchiveConvertStore(repository: repo, taskEngine: engine)

        let clipboardPlugin = ClipboardPlugin(store: clipboardStore, liveMonitoring: false)
        let archivePlugin = ArchiveConvertPlugin(store: archiveStore)

        // Mirrors ApplicationController+PluginEcosystem.swift native coverage filtering.
        let nativeCoveredStepIDs: Set<String> = ["archive.imageConvert"]

        // 1. Validate canonical icon resolution & non-empty geometry across all three operator sources.
        for template in WorkflowStepTemplate.builtInTemplates {
            let icon = try XCTUnwrap(
                JadeIconName(rawValue: template.iconName),
                "WorkflowStepTemplate.\(template.rawValue) iconName '\(template.iconName)' is not a canonical JadeIconName"
            )
            XCTAssertTrue(JadeIconScene.forIcon(icon, progress: 0.0).hasGeometry)
            XCTAssertTrue(JadeIconScene.forIcon(icon, progress: 1.0).hasGeometry)
        }
        for step in archivePlugin.flowSteps + clipboardPlugin.flowSteps {
            let icon = try XCTUnwrap(
                JadeIconName(rawValue: step.iconName),
                "FlowStepDescriptor '\(step.id)' iconName '\(step.iconName)' is not a canonical JadeIconName"
            )
            XCTAssertTrue(JadeIconScene.forIcon(icon, progress: 0.0).hasGeometry)
            XCTAssertTrue(JadeIconScene.forIcon(icon, progress: 1.0).hasGeometry)
        }

        // 2. Verify zero duplicate iconNames within each standalone source.
        let builtInIcons = WorkflowStepTemplate.builtInTemplates.map(\.iconName)
        XCTAssertEqual(Set(builtInIcons).count, builtInIcons.count, "WorkflowStepTemplate.builtInTemplates must have unique iconNames")

        let archiveIcons = archivePlugin.flowSteps.map(\.iconName)
        XCTAssertEqual(Set(archiveIcons).count, archiveIcons.count, "ArchiveConvertPlugin.flowSteps must have unique iconNames")

        let clipboardIcons = clipboardPlugin.flowSteps.map(\.iconName)
        XCTAssertEqual(Set(clipboardIcons).count, clipboardIcons.count, "ClipboardPlugin.flowSteps must have unique iconNames")

        // 3. Verify merged Flow Studio operator catalog has ZERO duplicate iconNames within any FlowOperatorCategory.
        var byCategory: [FlowOperatorCategory: [(id: String, iconName: String)]] = [:]
        for template in WorkflowStepTemplate.builtInTemplates {
            byCategory[template.category, default: []].append((id: "core.\(template.id)", iconName: template.iconName))
        }
        for step in archivePlugin.flowSteps where !nativeCoveredStepIDs.contains(step.id) {
            byCategory[step.category, default: []].append((id: "archive.\(step.id)", iconName: step.iconName))
        }
        for step in clipboardPlugin.flowSteps {
            byCategory[step.category, default: []].append((id: "clipboard.\(step.id)", iconName: step.iconName))
        }

        for (category, entries) in byCategory {
            var seen: [String: String] = [:]
            for entry in entries {
                if let existingID = seen[entry.iconName] {
                    XCTFail(
                        "Duplicate Flow operator iconName '\(entry.iconName)' in category .\(category.rawValue): '\(existingID)' collides with '\(entry.id)'"
                    )
                } else {
                    seen[entry.iconName] = entry.id
                }
            }
        }
    }

    func testSidebarBrandWordmarksShareUniformInkColor() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let shellURL = repoRoot.appendingPathComponent("WeavePivot/App/ShellViews.swift")
        let source = try String(contentsOf: shellURL, encoding: .utf8)

        let fnAnchor = try XCTUnwrap(source.range(of: "private func sidebar(compact: Bool) -> some View"))
        let afterAnchor = source[fnAnchor.upperBound...]
        let openBrace = try XCTUnwrap(afterAnchor.firstIndex(of: "{"))
        var depth = 0
        var closeBrace: String.Index?
        for idx in source[openBrace...].indices {
            let ch = source[idx]
            if ch == "{" { depth += 1 }
            else if ch == "}" {
                depth -= 1
                if depth == 0 {
                    closeBrace = idx
                    break
                }
            }
        }
        let bodyEnd = try XCTUnwrap(closeBrace)
        let sidebarBody = String(source[openBrace...bodyEnd])

        XCTAssertTrue(sidebarBody.contains(#"Image("brand-weavepivot-wordmark-zh")"#))
        XCTAssertTrue(sidebarBody.contains(#"Image("brand-weavepivot-wordmark-en")"#))
        XCTAssertFalse(
            sidebarBody.contains(".foregroundStyle(JadePalette.muted)"),
            "Sidebar brand wordmarks (zh & en) must not diverge to JadePalette.muted"
        )

        let inkMatches = sidebarBody.components(separatedBy: ".foregroundStyle(JadePalette.ink)").count - 1
        XCTAssertEqual(inkMatches, 2, "Both Chinese and English brand wordmarks in sidebar must use JadePalette.ink")

        for asset in ["brand-weavepivot-wordmark-zh", "brand-weavepivot-wordmark-en"] {
            let svgURL = repoRoot.appendingPathComponent(
                "WeavePivot/Resources/Assets.xcassets/\(asset).imageset/\(asset).svg"
            )
            let svg = try String(contentsOf: svgURL, encoding: .utf8)
            XCTAssertTrue(svg.contains("fill=\"#103e34\""))
            XCTAssertFalse(svg.contains("fill-opacity"))
        }
    }

    func testDeskAndClipboardHubToolbarsOmitDuplicateMistToggleButton() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()

        let shellSource = try String(
            contentsOf: repoRoot.appendingPathComponent("WeavePivot/App/ShellViews.swift"),
            encoding: .utf8
        )
        XCTAssertTrue(
            shellSource.contains("icon: .mistVeil"),
            "Workspace global top bar must retain the global Mist Shield button"
        )

        for relPath in [
            "WeavePivot/Plugins/DeskPlugin/DeskHubView.swift",
            "WeavePivot/Plugins/ClipboardPlugin/ClipboardHubView.swift",
            "WeavePivot/Plugins/ClipboardPlugin/ClipboardHubView+SidebarAndFilters.swift",
            "WeavePivot/Plugins/ClipboardPlugin/ClipboardHubView+ListAndGrid.swift",
            "WeavePivot/Plugins/ClipboardPlugin/ClipboardHubView+InspectorAndSheets.swift"
        ] {
            let hubSource = try String(
                contentsOf: repoRoot.appendingPathComponent(relPath),
                encoding: .utf8
            )
            XCTAssertFalse(
                hubSource.contains("icon: .mistVeil"),
                "\(relPath) must not duplicate the global Mist Shield toggle button"
            )
            XCTAssertFalse(
                hubSource.contains("onToggleMist"),
                "\(relPath) must not retain unused onToggleMist wiring"
            )
        }
    }

    func testGeneralSettingsExcludesDeskControlsMovedToDeskPluginSettings() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()

        let generalURL = repoRoot.appendingPathComponent("WeavePivot/App/Settings/GeneralSettingsView.swift")
        let generalSource = try String(contentsOf: generalURL, encoding: .utf8)
        XCTAssertTrue(generalSource.contains("struct GeneralSettingsView: View"))

        XCTAssertFalse(generalSource.contains("DeskPlugin.pluginID"))
        XCTAssertFalse(generalSource.contains("settings.desk."))
        XCTAssertFalse(generalSource.contains("deskCopyExternalFilesOnImport"))
        XCTAssertFalse(generalSource.contains("deskUnpinnedCleanupReminderDays"))

        let blobs = try ManagedBlobStore(mode: .memoryOnly)
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobs)
        let deskPlugin = DeskPlugin(store: DeskStore(repository: repo, taskEngine: TaskEngine()))
        guard case .declarative(let schema) = deskPlugin.settingsDescriptor.presentation else {
            return XCTFail("Expected declarative settings schema on DeskPlugin")
        }
        let fieldIDs = schema.sections.flatMap(\.fields).map(\.id)
        XCTAssertTrue(fieldIDs.contains("deskDefaultViewMode"))
        XCTAssertTrue(fieldIDs.contains("deskCopyExternalFilesOnImport"))
        XCTAssertTrue(fieldIDs.contains("deskUnpinnedCleanupReminderDays"))
    }

    func testGeneralPreferencesAllFiveGroupsPersistenceAndPortableBackup() async throws {
        // 1. Legacy JSON without `general` or `lastActiveHubTabRawValue` decodes cleanly to safe defaults.
        let legacyPrefs = try JSONDecoder().decode(PersistedPreferences.self, from: Data("{}".utf8))
        XCTAssertEqual(legacyPrefs.userSettings.general, .defaults)
        XCTAssertFalse(legacyPrefs.userSettings.general.launchAtLoginEnabled)
        XCTAssertFalse(legacyPrefs.userSettings.general.confirmBeforeQuit)
        XCTAssertEqual(legacyPrefs.userSettings.general.appPresenceMode, .islandAndMenuBar)
        XCTAssertEqual(legacyPrefs.lastActiveHubTabRawValue, "desk")

        // 2. Multi-display placement geometry honors cursor, active window, primary display, and rejects degenerate rects.
        let primary = ScreenPlacementCandidate(
            displayID: 1,
            frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            visibleFrame: CGRect(x: 0, y: 0, width: 1512, height: 949),
            isPrimary: true
        )
        let external = ScreenPlacementCandidate(
            displayID: 2,
            frame: CGRect(x: 1512, y: 0, width: 2560, height: 1440),
            visibleFrame: CGRect(x: 1512, y: 0, width: 2560, height: 1415),
            isPrimary: false
        )
        let degenerate = ScreenPlacementCandidate(
            displayID: 99,
            frame: CGRect(x: -100, y: 0, width: 0, height: 800),
            visibleFrame: CGRect(x: -100, y: 0, width: 0, height: 800),
            isPrimary: false
        )
        let screens = [degenerate, primary, external]

        XCTAssertEqual(
            ShellWindowController.resolveTargetVisibleFrame(
                policy: .mouseCursor,
                screens: screens,
                mouseLocation: CGPoint(x: 2100, y: 600),
                activeWindowDisplayID: 1
            ),
            external.visibleFrame
        )
        XCTAssertEqual(
            ShellWindowController.resolveTargetVisibleFrame(
                policy: .activeWindow,
                screens: screens,
                mouseLocation: CGPoint(x: 300, y: 300),
                activeWindowDisplayID: 2
            ),
            external.visibleFrame
        )
        XCTAssertEqual(
            ShellWindowController.resolveTargetVisibleFrame(
                policy: .primaryDisplay,
                screens: screens,
                mouseLocation: CGPoint(x: 2100, y: 600),
                activeWindowDisplayID: 2
            ),
            primary.visibleFrame
        )

        // 3. Controller runtime wiring: Launch-at-Login opt-in, startup tab memory, portable backup, and reset.
        let controller = ApplicationController(automated: true)
        controller.launch()
        defer { controller.cleanUp() }

        let mockLogin = InMemoryLaunchAtLoginController(initialState: .disabled)
        controller.launchAtLoginController = mockLogin

        XCTAssertTrue(controller.setLaunchAtLoginEnabled(true))
        XCTAssertEqual(mockLogin.setCallHistory, [true])
        XCTAssertEqual(controller.launchAtLoginState, .enabled)
        XCTAssertTrue(controller.currentUserSettings.general.launchAtLoginEnabled)

        controller.selectedHubTab = .clipboard
        XCTAssertEqual(controller.settingsStore.current.lastActiveHubTabRawValue, "clipboard")
        XCTAssertEqual(controller.resolvedPreferredHubTab(), .clipboard)

        controller.updateGeneralPreferences { general in
            general.defaultHubTab = .captures
        }
        XCTAssertEqual(controller.resolvedPreferredHubTab(), .captures)
        controller.updateGeneralPreferences { general in
            general.defaultHubTab = .toolbox
        }
        XCTAssertEqual(controller.resolvedPreferredHubTab(), .toolbox)
        XCTAssertTrue(controller.availableDefaultHubTabs().contains(.captures))
        XCTAssertTrue(controller.availableDefaultHubTabs().contains(.toolbox))

        controller.updateGeneralPreferences { general in
            general.defaultHubTab = .flow
            general.appPresenceMode = .dockAndMenuBar
            general.openHubWindowOnLaunch = true
            general.confirmBeforeQuit = true
            general.hubTargetScreen = .activeWindow
            general.hubSpacesBehavior = .stayOnAssignedSpace
            general.autoYieldHubOnExternalDrag = true
            general.autoHideHubOnFocusLoss = true
            general.hapticFeedbackStyle = .crisp
            general.soundEffectsEnabled = false
        }
        XCTAssertTrue(controller.shouldConfirmBeforeQuit(appleEvent: nil, allowWhenAutomated: true))
        let logoutEvent = NSAppleEventDescriptor(
            eventClass: AEEventClass(kCoreEventClass),
            eventID: AEEventID(kAEQuitApplication),
            targetDescriptor: nil,
            returnID: AEReturnID(kAutoGenerateReturnID),
            transactionID: AETransactionID(kAnyTransactionID)
        )
        logoutEvent.setAttribute(
            NSAppleEventDescriptor(typeCode: OSType(kAELogOut)),
            forKeyword: AEKeyword(kAEQuitReason)
        )
        XCTAssertFalse(controller.shouldConfirmBeforeQuit(appleEvent: logoutEvent, allowWhenAutomated: true))

        // Cancelling quit confirmation must leave ShellState running so Hub/Settings can close and reopen cleanly.
        controller.apply(.openHub)
        XCTAssertTrue(controller.state.isRunning)
        XCTAssertTrue(controller.state.hubOpen)
        var quitCancelled = false
        controller.windows.presentQuitConfirmation(
            onConfirm: { XCTFail("Cancel path must not confirm quit.") },
            onCancel: { quitCancelled = true }
        )
        controller.windows.dismissQuitConfirmation()
        XCTAssertFalse(quitCancelled)
        XCTAssertTrue(controller.state.isRunning)
        controller.apply(.closeHub)
        XCTAssertFalse(controller.state.hubOpen)
        controller.apply(.openHub)
        XCTAssertTrue(controller.state.hubOpen, "Hub must reopen normally after cancelling quit confirmation")
        controller.apply(.closeHub)
        var updatedLimits = controller.currentUserSettings
        updatedLimits.clipboardManagedBlobSoftLimitBytes = 1024 * 1024 * 1024
        controller.updateClipboardSettings(updatedLimits)
        controller.apply(.chooseLanguage(.en))
        XCTAssertEqual(controller.resolvedPreferredHubTab(), .flow)

        // Export portable JSON and verify zero launchAtLogin privilege escalation or sensitive payload leakage.
        let exportedData = try controller.exportPortablePreferencesData()
        let exportedJSON = try XCTUnwrap(String(data: exportedData, encoding: .utf8))
        XCTAssertFalse(exportedJSON.contains("customSensitiveRegexPatterns"))
        XCTAssertFalse(exportedJSON.contains("clipboardPinboards"))

        // Reset to factory defaults, then import portable JSON back.
        await controller.resetGeneralAndWorkspacePreferencesToDefaults()
        XCTAssertEqual(controller.currentUserSettings.general, .defaults)
        XCTAssertFalse(controller.currentUserSettings.general.confirmBeforeQuit)
        XCTAssertEqual(controller.launchAtLoginState, .disabled)
        XCTAssertEqual(controller.currentUserSettings.clipboardManagedBlobSoftLimitBytes, UserSettings.defaultManagedBlobSoftLimitBytes)

        try await controller.importPortablePreferencesData(exportedData)
        XCTAssertEqual(controller.state.language, .en)
        XCTAssertEqual(controller.currentUserSettings.general.defaultHubTab, .flow)
        XCTAssertEqual(controller.currentUserSettings.general.appPresenceMode, .dockAndMenuBar)
        XCTAssertTrue(controller.currentUserSettings.general.openHubWindowOnLaunch)
        XCTAssertTrue(controller.currentUserSettings.general.confirmBeforeQuit)
        XCTAssertFalse(controller.currentUserSettings.general.launchAtLoginEnabled, "Importing preferences must never silently enable Launch at Login")
        XCTAssertEqual(controller.currentUserSettings.general.hubTargetScreen, .activeWindow)
        XCTAssertEqual(controller.currentUserSettings.general.hubSpacesBehavior, .stayOnAssignedSpace)
        XCTAssertTrue(controller.currentUserSettings.general.autoYieldHubOnExternalDrag)
        XCTAssertTrue(controller.currentUserSettings.general.autoHideHubOnFocusLoss)
        XCTAssertEqual(controller.currentUserSettings.general.hapticFeedbackStyle, .crisp)
        XCTAssertFalse(controller.currentUserSettings.general.soundEffectsEnabled)
        XCTAssertEqual(controller.currentUserSettings.clipboardManagedBlobSoftLimitBytes, 1024 * 1024 * 1024)

        // 4. Render all 5 groups of GeneralSettingsView in an offscreen host window to verify layout & L0-L4 surfaces.
        let rendered = renderInteractiveViewCGImage(
            SettingsPanelShell(icon: .settings, title: controller.text("settings.tab.general")) {
                GeneralSettingsView(controller: controller)
            }
            .frame(width: 860, height: 960),
            size: CGSize(width: 860, height: 960)
        )
        let cgImage = try XCTUnwrap(rendered)
        XCTAssertGreaterThan(cgImage.width, 800)
        XCTAssertGreaterThan(cgImage.height, 900)
    }

    func testAppearanceAndIslandResetBoundariesAndPreviewRender() async throws {
        let controller = ApplicationController(automated: true)
        controller.launch()
        defer { controller.cleanUp() }

        // Configure both Appearance and Island/Weft settings away from defaults.
        controller.setAccentMaterial(.amberHoney)
        controller.updateAppearance { prefs in
            prefs.themeMode = .obsidianDark
            prefs.backdropStyle = .bamboo
            prefs.surfaceTranslucency = .solid
            prefs.density = .compact
            prefs.cornerSoftness = .plush
            prefs.showsFiligree = false
            prefs.sidebarStyle = .compactIcons
            prefs.motionRhythm = .snappy
            prefs.fontStyle = .serif
            prefs.fontScale = .large
            prefs.codeFontScale = .large
            prefs.appIconStyle = .obsidian
            prefs.menuBarIconStyle = .celadonTinted
            prefs.menuBarShowsStatusDot = false
            prefs.weftLayoutStyle = .flat
            prefs.weftCardStyle = .classic
            prefs.detachedCapsulePosition = .trailing
        }
        controller.updateIslandPreferences { island in
            island.hoverAction = .peekIsland
            island.rimStyle = .hidden
        }
        var weftSettings = controller.currentUserSettings
        weftSettings.weftHoverZoomEnabled = true
        weftSettings.weftSize = .large
        controller.updateClipboardSettings(weftSettings)

        // Resetting Appearance must reset Appearance fields while preserving Island & Weft settings.
        controller.resetAppearanceToDefaults()
        XCTAssertEqual(controller.appearanceState.accentMaterial, .imperialEmerald)
        XCTAssertEqual(controller.appearancePreferences.themeMode, .celadonLight)
        XCTAssertEqual(controller.appearancePreferences.backdropStyle, .landscape)
        XCTAssertEqual(controller.appearancePreferences.surfaceTranslucency, .warm)
        XCTAssertEqual(controller.appearancePreferences.density, .standard)
        XCTAssertEqual(controller.appearancePreferences.cornerSoftness, .warm)
        XCTAssertTrue(controller.appearancePreferences.showsFiligree)
        XCTAssertEqual(controller.appearancePreferences.sidebarStyle, .expanded)
        XCTAssertEqual(controller.appearancePreferences.motionRhythm, .spring)
        XCTAssertEqual(controller.appearancePreferences.fontStyle, .system)
        XCTAssertEqual(controller.appearancePreferences.fontScale, .standard)
        XCTAssertEqual(controller.appearancePreferences.codeFontScale, .standard)
        XCTAssertEqual(controller.appearancePreferences.appIconStyle, .followTheme)
        XCTAssertEqual(controller.appearancePreferences.menuBarIconStyle, .monochromeTemplate)
        XCTAssertTrue(controller.appearancePreferences.menuBarShowsStatusDot)
        // Island & Weft must be untouched by Appearance reset.
        XCTAssertEqual(controller.appearancePreferences.weftLayoutStyle, .flat)
        XCTAssertEqual(controller.appearancePreferences.weftCardStyle, .classic)
        XCTAssertEqual(controller.appearancePreferences.detachedCapsulePosition, .trailing)
        XCTAssertEqual(controller.currentUserSettings.island.hoverAction, .peekIsland)
        XCTAssertEqual(controller.currentUserSettings.island.rimStyle, .hidden)
        XCTAssertTrue(controller.currentUserSettings.weftHoverZoomEnabled)
        XCTAssertEqual(controller.currentUserSettings.weftSize, .large)

        // Mutate Appearance again, then reset Island — Appearance must remain untouched.
        controller.updateAppearance { $0.themeMode = .obsidianDark }
        controller.resetIslandPreferencesToDefaults()
        XCTAssertEqual(controller.appearancePreferences.themeMode, .obsidianDark)
        XCTAssertEqual(controller.appearancePreferences.weftLayoutStyle, .catenary)
        XCTAssertEqual(controller.appearancePreferences.weftCardStyle, .artifact)
        XCTAssertEqual(controller.appearancePreferences.detachedCapsulePosition, .center)
        XCTAssertEqual(controller.currentUserSettings.island, .defaults)
        XCTAssertEqual(controller.currentUserSettings.weftHoverZoomEnabled, UserSettings.defaults.weftHoverZoomEnabled)
        XCTAssertEqual(controller.currentUserSettings.weftSize, UserSettings.defaults.weftSize)

        // Verify AppearanceSettingsView excludes duplicated Golden Weft controls (moved to IslandSettingsView).
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let appearanceSource = try String(
            contentsOf: repoRoot.appendingPathComponent("WeavePivot/App/Settings/AppearanceSettingsView.swift"),
            encoding: .utf8
        )
        XCTAssertFalse(appearanceSource.contains("settings.weft."))
        XCTAssertFalse(appearanceSource.contains("weftLayoutStyle"))
        XCTAssertFalse(appearanceSource.contains("weftCardStyle"))
        let islandSource = try String(
            contentsOf: repoRoot.appendingPathComponent("WeavePivot/App/Settings/IslandSettingsView.swift"),
            encoding: .utf8
        )
        XCTAssertTrue(islandSource.contains("settings.weft.hoverZoom"))

        // Render AppearanceSettingsView + AppearancePreviewColumn together.
        let rendered = renderInteractiveViewCGImage(
            HStack(alignment: .top, spacing: 12) {
                SettingsPanelShell(icon: .palette, title: controller.text("settings.tab.appearance")) {
                    AppearanceSettingsView(controller: controller)
                }
                AppearancePreviewColumn(controller: controller)
                    .frame(width: 260)
            }
            .frame(width: 980, height: 860),
            size: CGSize(width: 980, height: 860)
        )
        let previewImage = try XCTUnwrap(rendered)
        XCTAssertGreaterThan(previewImage.width, 900)
        XCTAssertGreaterThan(previewImage.height, 800)
    }

    func testIslandSettingsCleanupResetLabelHapticsGateAndRender() async throws {
        let controller = ApplicationController(automated: true)
        defer { controller.cleanUp() }

        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let islandSource = try String(
            contentsOf: repoRoot.appendingPathComponent("WeavePivot/App/Settings/IslandSettingsView.swift"),
            encoding: .utf8
        )
        // Dedicated Island reset key (never Appearance reset key) and dead quickActionIDs UI removed.
        XCTAssertTrue(islandSource.contains("settings.island.resetDefaults"))
        XCTAssertFalse(islandSource.contains("settings.appearance.resetDefaults"))
        XCTAssertFalse(islandSource.contains("settings.island.quickActions"))
        XCTAssertFalse(islandSource.contains("quickActionIDs"))
        // Haptics toggle respects global haptic feedback master switch, and persona card resolves accentMaterial.
        XCTAssertTrue(islandSource.contains("globalHapticsOff"))
        XCTAssertTrue(islandSource.contains("IslandAccentOptics.resolve(for: accentMaterial)"))
        // Dedicated top-tab editor replaces Hub card/size controls, and right-side Hair Clone toggle is present.
        XCTAssertTrue(islandSource.contains("settings.island.trailingHairClone"))
        XCTAssertTrue(islandSource.contains("maxDedicatedCompartments"))
        XCTAssertFalse(islandSource.contains("settings.island.widgets.modeHub"))
        XCTAssertFalse(islandSource.contains("settings.island.widgets.modeCompartment"))
        XCTAssertFalse(islandSource.contains("settings.island.widgets.hubOverflow"))
        XCTAssertFalse(islandSource.contains("settings.island.widgets.capacityFormat"))

        // Verify bilingual strings in Settings.xcstrings for dedicated Island reset, truthful rim palette, Hair Clone, top tabs, and removed dead keys.
        let (strings, _) = try TestResourceCatalogLoader.loadAllStrings(repoRoot: repoRoot)
        let resetLocs = strings["settings.island.resetDefaults"]?["localizations"] as? [String: [String: [String: String]]]
        let followAccentLocs = strings["settings.island.rimPalette.followAccent"]?["localizations"] as? [String: [String: [String: String]]]
        let hairCloneLocs = strings["settings.island.trailingHairClone"]?["localizations"] as? [String: [String: [String: String]]]
        let widgetsTitleLocs = strings["settings.island.widgets.title"]?["localizations"] as? [String: [String: [String: String]]]
        XCTAssertEqual(resetLocs?["zh-Hans"]?["stringUnit"]?["value"], "恢复织岛默认设置")
        XCTAssertEqual(resetLocs?["en"]?["stringUnit"]?["value"], "Reset Island Defaults")
        XCTAssertEqual(followAccentLocs?["zh-Hans"]?["stringUnit"]?["value"], "跟随强调色")
        XCTAssertEqual(followAccentLocs?["en"]?["stringUnit"]?["value"], "Follow Accent")
        XCTAssertEqual(hairCloneLocs?["zh-Hans"]?["stringUnit"]?["value"], "显示右侧猴毛分身")
        XCTAssertEqual(hairCloneLocs?["en"]?["stringUnit"]?["value"], "Show Right-Side Hair Clone")
        XCTAssertEqual(widgetsTitleLocs?["zh-Hans"]?["stringUnit"]?["value"], "顶部独立舱室")
        XCTAssertEqual(widgetsTitleLocs?["en"]?["stringUnit"]?["value"], "Dedicated Top Tabs")
        XCTAssertNil(strings["settings.island.quickActions"])
        XCTAssertNil(strings["settings.island.quickAction.moveLeft"])
        XCTAssertNil(strings["settings.island.quickAction.moveRight"])
        XCTAssertNil(strings["settings.island.widgets.capacityFormat"])
        XCTAssertNil(strings["settings.island.widgets.hubOverflow"])
        XCTAssertNil(strings["settings.island.widgets.modeCompartment"])
        XCTAssertNil(strings["settings.island.widgets.modeHub"])

        // Verify showsTrailingHairClone persistence default & live satellite gating.
        let emptyDecoded = try JSONDecoder().decode(IslandPreferences.self, from: Data("{}".utf8))
        XCTAssertTrue(emptyDecoded.showsTrailingHairClone)
        var disabledClone = IslandPreferences()
        disabledClone.showsTrailingHairClone = false
        let roundTripped = try JSONDecoder().decode(IslandPreferences.self, from: JSONEncoder().encode(disabledClone))
        XCTAssertFalse(roundTripped.showsTrailingHairClone)

        controller.islandHost.setActiveTaskCount(1)
        XCTAssertEqual(controller.islandHost.activeSatelliteBadge, .activeTask(count: 1))
        controller.updateIslandPreferences { $0.showsTrailingHairClone = false }
        XCTAssertNil(controller.islandHost.activeSatelliteBadge)
        XCTAssertNil(controller.islandHost.activeSatelliteCanvasRect)
        controller.updateIslandPreferences { $0.showsTrailingHairClone = true }
        XCTAssertEqual(controller.islandHost.activeSatelliteBadge, .activeTask(count: 1))
        controller.islandHost.setActiveTaskCount(0)

        // Render IslandSettingsView with follow-accent rim palette and global haptics disabled.
        controller.updateGeneralPreferences { $0.hapticFeedbackStyle = .off }
        controller.updateIslandPreferences { $0.rimPalette = .followAccent }
        let rendered = renderInteractiveViewCGImage(
            SettingsPanelShell(icon: .weaveIsland, title: controller.text("settings.tab.island")) {
                IslandSettingsView(controller: controller)
            }
            .frame(width: 820, height: 1180),
            size: CGSize(width: 820, height: 1180)
        )
        let islandImage = try XCTUnwrap(rendered)
        XCTAssertGreaterThan(islandImage.width, 800)
        XCTAssertGreaterThan(islandImage.height, 1100)
    }

    func testPluginsSettingsFixesCustomProfileLifecycleL10nAndRender() async throws {
        let controller = ApplicationController(automated: true)
        defer { controller.cleanUp() }

        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()

        let pluginsViewSource = try String(
            contentsOf: repoRoot.appendingPathComponent("WeavePivot/App/Settings/PluginsAndMarketplaceSettingsView.swift"),
            encoding: .utf8
        )
        XCTAssertFalse(pluginsViewSource.contains("manifest.tier.rawValue"))
        XCTAssertFalse(pluginsViewSource.contains("settings.plugin.network.status.offline"))
        XCTAssertFalse(pluginsViewSource.contains("trustedKeyLabelDraft"))
        XCTAssertTrue(pluginsViewSource.contains("plugin.capability.networkOutbound"))
        XCTAssertTrue(pluginsViewSource.contains("pendingUninstallPluginID"))
        XCTAssertTrue(pluginsViewSource.contains("settings.plugins.confirmUninstall"))
        XCTAssertTrue(pluginsViewSource.contains("customProfileEditorExpanded"))
        XCTAssertTrue(pluginsViewSource.contains("trustedKeysExpanded"))

        let (strings, _) = try TestResourceCatalogLoader.loadAllStrings(repoRoot: repoRoot)
        func localizedValue(_ key: String, locale: String) -> String? {
            let locs = strings[key]?["localizations"] as? [String: [String: [String: String]]]
            return locs?[locale]?["stringUnit"]?["value"]
        }
        XCTAssertNil(strings["settings.plugins.tier.builtInCore"])
        XCTAssertEqual(localizedValue("settings.plugins.confirmUninstall", locale: "zh-Hans"), "确认卸载")
        XCTAssertEqual(localizedValue("settings.plugins.confirmUninstall", locale: "en"), "Confirm Uninstall")
        XCTAssertEqual(localizedValue("settings.plugins.profilesSection", locale: "zh-Hans"), "工作场景")
        XCTAssertEqual(localizedValue("profile.coding", locale: "zh-Hans"), "编码模式")
        XCTAssertEqual(localizedValue("profile.visualCapture", locale: "zh-Hans"), "截图采集")
        XCTAssertEqual(localizedValue("profile.focusPresentation", locale: "zh-Hans"), "专注演示")

        // Built-in profile name collision must be rejected.
        controller.apply(.chooseLanguage(.zhHans))
        let builtInName = controller.text(WorkspaceProfile.coding.localizationKey)
        XCTAssertNil(controller.saveCurrentAsCustomWorkspaceProfile(name: builtInName))

        // Saving the same custom profile name updates in place rather than duplicating.
        controller.updateIslandPreferences { $0.hideInScreenCaptureAndSharing = false }
        let saved = try XCTUnwrap(
            controller.saveCurrentAsCustomWorkspaceProfile(
                name: "Daily Focus",
                islandScenario: .minimalFocus,
                hidesIslandInScreenCapture: true
            )
        )
        let updated = try XCTUnwrap(
            controller.saveCurrentAsCustomWorkspaceProfile(
                name: "daily focus",
                islandScenario: .minimalFocus,
                hidesIslandInScreenCapture: true
            )
        )
        XCTAssertEqual(updated.id, saved.id)
        XCTAssertEqual(controller.pluginState.customWorkspaceProfiles.filter { $0.id == saved.id }.count, 1)

        // Applying then deleting an active custom profile restores Island linkage overrides.
        await controller.applyCustomWorkspaceProfile(updated)
        XCTAssertEqual(controller.pluginState.activeCustomProfileID, saved.id)
        XCTAssertTrue(controller.appearanceState.islandPreferences.hideInScreenCaptureAndSharing)

        controller.deleteCustomWorkspaceProfile(id: saved.id)
        XCTAssertNil(controller.pluginState.activeCustomProfileID)
        XCTAssertFalse(controller.appearanceState.islandPreferences.hideInScreenCaptureAndSharing)

        let rendered = renderInteractiveViewCGImage(
            SettingsPanelShell(icon: .plugins, title: controller.text("settings.tab.plugins")) {
                PluginsAndMarketplaceSettingsView(
                    controller: controller,
                    onOpenPluginSettings: { _ in }
                )
            }
            .frame(width: 820, height: 960),
            size: CGSize(width: 820, height: 960)
        )
        let pluginsImage = try XCTUnwrap(rendered)
        XCTAssertGreaterThan(pluginsImage.width, 800)
        XCTAssertGreaterThan(pluginsImage.height, 900)
    }

    func testAboutSettingsRedesignedCardsAndNavigationCallbacks() async throws {
        let controller = ApplicationController(automated: true)
        defer { controller.cleanUp() }

        controller.apply(.chooseLanguage(.zhHans))
        controller.revealApplicationDataDirectoryInFinder() // No-op in automated mode

        var openedPrivacy = false
        var openedIsland = false
        var openedDesk = false
        var openedPlugins = false
        var openedShortcuts = false

        let lightImage = try XCTUnwrap(
            renderInteractiveViewCGImage(
                SettingsPanelShell(icon: .info, title: controller.text("settings.tab.about")) {
                    AboutSettingsView(
                        controller: controller,
                        onOpenPrivacy: { openedPrivacy = true },
                        onOpenIsland: { openedIsland = true },
                        onOpenDeskSettings: { openedDesk = true },
                        onOpenPlugins: { openedPlugins = true },
                        onOpenShortcuts: { openedShortcuts = true }
                    )
                }
                .environment(\.colorScheme, .light)
                .frame(width: 820, height: 760),
                size: CGSize(width: 820, height: 760)
            )
        )
        XCTAssertGreaterThan(lightImage.width, 800)
        XCTAssertGreaterThan(lightImage.height, 700)

        controller.apply(.chooseLanguage(.en))
        controller.setMistEnabled(true)

        let darkImage = try XCTUnwrap(
            renderInteractiveViewCGImage(
                SettingsPanelShell(icon: .info, title: controller.text("settings.tab.about")) {
                    AboutSettingsView(
                        controller: controller,
                        onOpenPrivacy: { openedPrivacy = true },
                        onOpenIsland: { openedIsland = true },
                        onOpenDeskSettings: { openedDesk = true },
                        onOpenPlugins: { openedPlugins = true },
                        onOpenShortcuts: { openedShortcuts = true }
                    )
                }
                .environment(\.colorScheme, .dark)
                .frame(width: 820, height: 760),
                size: CGSize(width: 820, height: 760)
            )
        )
        XCTAssertGreaterThan(darkImage.width, 800)
        XCTAssertGreaterThan(darkImage.height, 700)
        XCTAssertFalse(openedPrivacy || openedIsland || openedDesk || openedPlugins || openedShortcuts)

        let interactiveWindow = makeHostWindow(
            content: AboutSettingsView(
                controller: controller,
                onOpenPrivacy: { openedPrivacy = true },
                onOpenIsland: { openedIsland = true },
                onOpenDeskSettings: { openedDesk = true },
                onOpenPlugins: { openedPlugins = true },
                onOpenShortcuts: { openedShortcuts = true }
            ),
            size: NSSize(width: 820, height: 760)
        )
        defer { interactiveWindow.orderOut(nil) }
        let rootView = try XCTUnwrap(interactiveWindow.contentView)
        let allElements = elements(in: rootView)
        func pressElement(identifier: String) throws {
            let match = try XCTUnwrap(
                allElements.first(where: { $0.accessibilityIdentifier?() == identifier }),
                "Missing AboutSettingsView element with identifier \(identifier)"
            )
            if match.accessibilityPerformPress?() == true {
                return
            }
            if let childButton = elements(in: match).first(where: { $0.accessibilityPerformPress?() == true }) {
                XCTAssertEqual(childButton.accessibilityPerformPress?(), true)
                return
            }
            XCTFail("Element \(identifier) could not perform press")
        }

        try pressElement(identifier: "settings.about.triad.island")
        try pressElement(identifier: "settings.about.triad.desk")
        try pressElement(identifier: "settings.about.triad.flow")
        try pressElement(identifier: "settings.about.openPrivacy")
        try pressElement(identifier: "settings.about.openShortcuts")
        XCTAssertTrue(openedIsland)
        XCTAssertTrue(openedDesk)
        XCTAssertTrue(openedPlugins)
        XCTAssertTrue(openedPrivacy)
        XCTAssertTrue(openedShortcuts)
    }

    func testJadeSwitchAndCheckboxFocusStateAndLocalizedAccessibilityValues() throws {
        let hostView = VStack(spacing: 12) {
            Toggle("Switch", isOn: .constant(true))
                .toggleStyle(.jadeSwitch)
            Toggle("Checkbox", isOn: .constant(true))
                .toggleStyle(.jadeCheckbox)
        }
        .padding(16)
        let window = makeHostWindow(content: hostView, size: NSSize(width: 320, height: 140))
        defer { window.orderOut(nil) }
        XCTAssertNotNil(window.contentView)

        let catalogURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("WeavePivot/Resources/Localizable.xcstrings")
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: catalogURL)) as? [String: Any])
        let strings = try XCTUnwrap(root["strings"] as? [String: [String: Any]])
        let onLocs = strings["a11y.switch.on"]?["localizations"] as? [String: [String: [String: String]]]
        let offLocs = strings["a11y.switch.off"]?["localizations"] as? [String: [String: [String: String]]]
        XCTAssertEqual(onLocs?["en"]?["stringUnit"]?["value"], "On")
        XCTAssertEqual(onLocs?["zh-Hans"]?["stringUnit"]?["value"], "开启")
        XCTAssertEqual(offLocs?["en"]?["stringUnit"]?["value"], "Off")
        XCTAssertEqual(offLocs?["zh-Hans"]?["stringUnit"]?["value"], "关闭")

        let tempBundleRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("weave-l10n-switch-\(UUID().uuidString).bundle", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempBundleRoot) }
        let enLproj = tempBundleRoot.appendingPathComponent("en.lproj", isDirectory: true)
        let zhLproj = tempBundleRoot.appendingPathComponent("zh-Hans.lproj", isDirectory: true)
        try FileManager.default.createDirectory(at: enLproj, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: zhLproj, withIntermediateDirectories: true)
        try "\"a11y.switch.on\" = \"On\";\n\"a11y.switch.off\" = \"Off\";\n".write(
            to: enLproj.appendingPathComponent("Localizable.strings"), atomically: true, encoding: .utf8
        )
        try "\"a11y.switch.on\" = \"开启\";\n\"a11y.switch.off\" = \"关闭\";\n".write(
            to: zhLproj.appendingPathComponent("Localizable.strings"), atomically: true, encoding: .utf8
        )
        let testBundle = try XCTUnwrap(Bundle(url: tempBundleRoot))

        XCTAssertEqual(JadeSwitchToggleStyle.localizedAccessibilityValue(isOn: true, language: .en, bundle: testBundle), "On")
        XCTAssertEqual(JadeSwitchToggleStyle.localizedAccessibilityValue(isOn: false, language: .en, bundle: testBundle), "Off")
        XCTAssertEqual(JadeSwitchToggleStyle.localizedAccessibilityValue(isOn: true, language: .zhHans, bundle: testBundle), "开启")
        XCTAssertEqual(JadeSwitchToggleStyle.localizedAccessibilityValue(isOn: false, language: .zhHans, bundle: testBundle), "关闭")
        XCTAssertEqual(
            JadeSwitchToggleStyle.localizedAccessibilityValue(isOn: true, language: .system, locale: Locale(identifier: "zh_CN"), bundle: testBundle),
            "开启"
        )
        XCTAssertEqual(
            JadeSwitchToggleStyle.localizedAccessibilityValue(isOn: false, language: .system, locale: Locale(identifier: "en_US"), bundle: testBundle),
            "Off"
        )
    }

    func testBuiltInPluginIDsSingleSourceOfTruthIncludesAllEightBuiltIns() async throws {
        XCTAssertEqual(ApplicationController.builtInPluginIDs.count, 10)
        XCTAssertEqual(Set(ApplicationController.builtInPluginIDs).count, 10)
        XCTAssertTrue(ApplicationController.builtInPluginIDs.contains(MediaControlPlugin.pluginID))
        XCTAssertTrue(ApplicationController.builtInPluginIDs.contains(BuiltInPluginID.menuBar))
        XCTAssertTrue(ApplicationController.builtInPluginIDs.contains(BuiltInPluginID.zhiwei))
        XCTAssertEqual(ApplicationController.builtInOptionalPluginIDs.count, 9)
        XCTAssertFalse(ApplicationController.builtInOptionalPluginIDs.contains(DeskPlugin.pluginID))
        XCTAssertTrue(ApplicationController.builtInOptionalPluginIDs.contains(MediaControlPlugin.pluginID))
        XCTAssertTrue(ApplicationController.builtInOptionalPluginIDs.contains(BuiltInPluginID.menuBar))
        XCTAssertTrue(ApplicationController.builtInOptionalPluginIDs.contains(BuiltInPluginID.zhiwei))

        let controller = ApplicationController(automated: true)
        controller.launch()
        defer { controller.cleanUp() }
        for _ in 0..<100 {
            await controller.refreshPluginRegistryState()
            if controller.pluginSnapshots.count == 10 { break }
            try await Task.sleep(for: .milliseconds(20))
        }

        let registeredIDs = Set(controller.pluginSnapshots.map(\.id))
        XCTAssertEqual(registeredIDs, Set(ApplicationController.builtInPluginIDs))
        XCTAssertEqual(
            ApplicationController.builtInPluginIDs.filter { controller.isPluginEnabled($0) }.count,
            controller.pluginSnapshots.filter { controller.isPluginEnabled($0.id) }.count
        )
    }

    func testIslandGalleryShowsSystemWidgetNamesInBothLanguages() throws {
        _ = NSApplication.shared
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        for language in ["zh-Hans", "en"] {
            let table = try TestResourceCatalogLoader.loadLanguageTable(language, repoRoot: repoRoot)
            let host = IslandStageHost(
                haptics: IslandStageTests.SilentTestHaptics(),
                localize: { table[$0] ?? $0 },
                onOpenHub: {}, onOpenSettings: {}, dragPasteboard: board
            )
            defer { host.shutDown() }
            for widget in IslandSystemWidgetID.allCases {
                host.selectGalleryShowcase(widgetID: widget.rawValue, size: .small1x1)
                let item = try XCTUnwrap(host.activeGalleryShowcaseItem)
                XCTAssertEqual(item.widget.id, widget.rawValue)
                let key = item.widget.displayNameKey
                let name = try XCTUnwrap(table[key], "\(language): \(key)")
                XCTAssertNotEqual(name, key)

                let gallery = IslandBelowWidgetGalleryCard(host: host, optics: .obsidianGold, reduceMotion: true)
                    .environment(\.colorScheme, .dark)
                    .environment(\.jadeSurfacePalette, .obsidianGold)
                    .environment(\.jadeAccentMaterial, .obsidianGold)
                    .environment(\.jadeLanguage, language == "en" ? .en : .zhHans)
                    .environment(\.jadeForceOpaqueFallback, language == "en")
                let window = makeHostWindow(
                    content: gallery,
                    size: NSSize(width: 650, height: IslandExpandedContentMetrics.widgetDrawerHeight)
                )
                defer { window.orderOut(nil) }
                let view = try XCTUnwrap(window.contentView)
                // Check the footer itself, independently of the preview card's accessibility label.
                let labels = elements(in: view).compactMap { element -> String? in
                    guard element.accessibilityRole?() == .staticText else { return nil }
                    if let label = element.accessibilityLabel?(), !label.isEmpty { return label }
                    let selector = #selector(NSAccessibilityProtocol.accessibilityValue)
                    guard let node = element as? NSObject, node.responds(to: selector) else { return nil }
                    return node.perform(selector)?.takeUnretainedValue() as? String
                }
                XCTAssertTrue(labels.contains(name), "\(language): \(labels)")
                XCTAssertFalse(labels.contains(key))
                if let directory = ProcessInfo.processInfo.environment["WEAVE_ISLAND_PROOF_DIR"],
                   let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                    view.cacheDisplay(in: view.bounds, to: bitmap)
                    let file = URL(fileURLWithPath: directory).appendingPathComponent("\(widget.rawValue)-\(language).png")
                    try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: file)
                }
            }
        }
    }

    func testAboutCopyrightAndSloganInBothLanguages() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let (strings, _) = try TestResourceCatalogLoader.loadAllStrings(repoRoot: repoRoot)
        let copyright = strings["settings.about.copyright"]?["localizations"] as? [String: [String: [String: String]]]
        let tagline = strings["settings.about.tagline"]?["localizations"] as? [String: [String: [String: String]]]

        XCTAssertEqual(copyright?["zh-Hans"]?["stringUnit"]?["value"], "© 2026 Will（willxue）· 原初织界 · 基于 GPL-3.0-only 开源")
        XCTAssertEqual(copyright?["en"]?["stringUnit"]?["value"], "© 2026 Will (willxue) · Primordial Weave · GPL-3.0-only")
        XCTAssertEqual(tagline?["zh-Hans"]?["stringUnit"]?["value"], "以织为枢，万事有序")
        XCTAssertEqual(tagline?["en"]?["stringUnit"]?["value"], "Weave your work into harmony.")

        // Also verify ShellL10n O(1) domain String Catalog routing
        XCTAssertEqual(ShellL10n.tableName(for: "settings.about.copyright"), "Settings")
        XCTAssertEqual(ShellL10n.tableName(for: "toolbox.suggest.json"), "Toolbox")
        XCTAssertEqual(ShellL10n.tableName(for: "gallery.base.add"), "Gallery")
        XCTAssertEqual(ShellL10n.tableName(for: "clipboard.title"), "Plugins")
        XCTAssertNil(ShellL10n.tableName(for: "designSystem.icon.home"))
    }

    func testAboutGitHubButtonOpensProjectURL() throws {
        let controller = ApplicationController(automated: true)
        defer { controller.cleanUp() }
        var openedURLs: [URL] = []
        let window = makeHostWindow(
            content: AboutSettingsView(controller: controller, onOpenPrivacy: {})
                .environment(\.openURL, OpenURLAction { url in
                    openedURLs.append(url)
                    return .handled
                }),
            size: NSSize(width: 820, height: 760)
        )
        defer { window.orderOut(nil) }

        let button = try XCTUnwrap(elements(in: try XCTUnwrap(window.contentView)).first {
            $0.accessibilityIdentifier?() == "settings.about.projectLink"
        })
        XCTAssertEqual(button.accessibilityLabel?() ?? button.accessibilityTitle?(), "primordialweave/WeavePivot")
        XCTAssertTrue(openedURLs.isEmpty)
        XCTAssertEqual(button.accessibilityPerformPress?(), true)
        XCTAssertEqual(openedURLs.map(\.absoluteString), ["https://github.com/primordialweave/WeavePivot"])
    }

    func testBundleDisplayNameFollowsSystemLanguageViaInfoPlistCatalog() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()

        let infoPlistURL = repoRoot.appendingPathComponent("WeavePivot/Resources/Info.plist")
        let plistData = try Data(contentsOf: infoPlistURL)
        let plist = try XCTUnwrap(
            PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any]
        )
        XCTAssertEqual(plist["LSHasLocalizedDisplayName"] as? Bool, true)
        XCTAssertEqual(plist["CFBundleDisplayName"] as? String, "$(PRODUCT_NAME)")

        let infoCatalogURL = repoRoot.appendingPathComponent("WeavePivot/Resources/InfoPlist.xcstrings")
        let catalogData = try Data(contentsOf: infoCatalogURL)
        let catalog = try XCTUnwrap(JSONSerialization.jsonObject(with: catalogData) as? [String: Any])
        let strings = try XCTUnwrap(catalog["strings"] as? [String: [String: Any]])

        for key in ["CFBundleDisplayName", "CFBundleName"] {
            let locs = try XCTUnwrap(strings[key]?["localizations"] as? [String: [String: [String: String]]])
            XCTAssertEqual(locs["zh-Hans"]?["stringUnit"]?["value"], "织枢", "zh-Hans \(key) must be 织枢")
            XCTAssertEqual(locs["en"]?["stringUnit"]?["value"], "WeavePivot", "en \(key) must be WeavePivot")
        }

        for usageKey in [
            "NSCalendarsUsageDescription",
            "NSCalendarsFullAccessUsageDescription",
            "NSAppleEventsUsageDescription",
            "NSHumanReadableCopyright",
        ] {
            let locs = try XCTUnwrap(strings[usageKey]?["localizations"] as? [String: [String: [String: String]]])
            let zhValue = try XCTUnwrap(locs["zh-Hans"]?["stringUnit"]?["value"])
            let enValue = try XCTUnwrap(locs["en"]?["stringUnit"]?["value"])
            XCTAssertTrue(zhValue.contains("织枢") || zhValue.contains("原初织界"), "zh-Hans \(usageKey) should be localized")
            XCTAssertFalse(enValue.isEmpty)
        }
    }

    func testPrivacyPermissionsSettingsAccessibilityRequirementEmptyStateMistBadgeAndRender() throws {
        // 1. Required requester vs optional auto-paste Accessibility status logic
        let optionalClipboard = PluginPermissionRequester(
            pluginID: BuiltInPluginID.clipboard,
            displayNameKey: "plugin.clipboard.name",
            capability: .accessibilityEventPost,
            isOptional: true,
            isPluginActive: true
        )
        let requiredMenuBar = PluginPermissionRequester(
            pluginID: BuiltInPluginID.menuBar,
            displayNameKey: "plugin.menubar.name",
            capability: .accessibilityEventPost,
            isOptional: false,
            isPluginActive: true
        )
        XCTAssertFalse(
            PrivacyPermissionsSettingsView.isAccessibilityRequired(
                requesters: [optionalClipboard],
                autoPasteEnabled: false
            )
        )
        XCTAssertTrue(
            PrivacyPermissionsSettingsView.isAccessibilityRequired(
                requesters: [optionalClipboard],
                autoPasteEnabled: true
            )
        )
        XCTAssertTrue(
            PrivacyPermissionsSettingsView.isAccessibilityRequired(
                requesters: [optionalClipboard, requiredMenuBar],
                autoPasteEnabled: false
            )
        )

        // 2. Mist shortcut badge helper hides badge when shortcut is cleared
        let mistDefault = GlobalShortcutAction.toggleMist.defaultCombination
        let activeStatuses: [GlobalShortcutAction: ShortcutBindingStatus] = [
            .toggleMist: .registered(mistDefault)
        ]
        XCTAssertEqual(
            PrivacyPermissionsSettingsView.registeredMistShortcutDisplay(statuses: activeStatuses),
            mistDefault.displayString
        )
        let clearedStatuses: [GlobalShortcutAction: ShortcutBindingStatus] = [
            .toggleMist: .unassigned
        ]
        XCTAssertNil(PrivacyPermissionsSettingsView.registeredMistShortcutDisplay(statuses: clearedStatuses))
        XCTAssertNil(PrivacyPermissionsSettingsView.registeredMistShortcutDisplay(statuses: [:]))

        // 3. Bilingual catalog coverage for updated & new Privacy keys
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let (strings, _) = try TestResourceCatalogLoader.loadAllStrings(repoRoot: repoRoot)
        for key in [
            "settings.privacy.grantAccess",
            "settings.privacy.confirmRevokeAllNetwork",
            "settings.privacy.networkAuthorizedCount",
            "settings.privacy.domainsApprovedCount",
            "settings.privacy.noSystemPermissions",
            "privacy.permission.screenRecording.desc",
        ] {
            let locs = try XCTUnwrap(strings[key]?["localizations"] as? [String: [String: [String: String]]], "Missing \(key)")
            let zh = try XCTUnwrap(locs["zh-Hans"]?["stringUnit"]?["value"], "Missing zh-Hans \(key)")
            let en = try XCTUnwrap(locs["en"]?["stringUnit"]?["value"], "Missing en \(key)")
            XCTAssertFalse(zh.isEmpty, "Empty zh-Hans \(key)")
            XCTAssertFalse(en.isEmpty, "Empty en \(key)")
            if key == "settings.privacy.networkAuthorizedCount" || key == "settings.privacy.domainsApprovedCount" {
                XCTAssertTrue(zh.contains("%d"), "zh-Hans \(key) must include %d")
                XCTAssertTrue(en.contains("%d"), "en \(key) must include %d")
            }
        }

        // 4. Render PrivacyPermissionsSettingsView in light & dark schemes (including cleared Mist & empty permissions)
        let controller = ApplicationController(automated: true)
        controller.launch()
        defer { controller.cleanUp() }

        _ = controller.rebindShortcut(nil, for: .toggleMist)
        XCTAssertNil(
            PrivacyPermissionsSettingsView.registeredMistShortcutDisplay(
                statuses: controller.islandHost.shortcutStatuses
            )
        )

        for scheme: ColorScheme in [.light, .dark] {
            let view = PrivacyPermissionsSettingsView(
                controller: controller,
                onOpenClipboardSettings: {},
                onOpenPluginSettings: { _ in }
            )
            .frame(width: 720, height: 780)
            .environment(\.colorScheme, scheme)
            let image = renderInteractiveViewCGImage(view, size: CGSize(width: 720, height: 780), scale: 1)
            XCTAssertNotNil(image, "PrivacyPermissionsSettingsView should render in \(scheme)")
        }

        controller.pluginState.permissionAuditEntries = []
        let emptyView = PrivacyPermissionsSettingsView(
            controller: controller,
            onOpenClipboardSettings: {},
            onOpenPluginSettings: { _ in }
        )
        .frame(width: 720, height: 640)
        .environment(\.colorScheme, .dark)
        XCTAssertNotNil(renderInteractiveViewCGImage(emptyView, size: CGSize(width: 720, height: 640), scale: 1))
    }

    func testAboutSettingsDeveloperModeUpdateStatusAndActivePluginCount() throws {
        // 1. Developer mode truthfully gates showsDesignSystemSettings (DEBUG / WEAVE_DEV_UI)
        let suiteName = "com.primordialweave.WeavePivot.aboutDevMode.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("weavepivot-about-devmode-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let settingsStore = SettingsStore(
            mode: .persistent(fileURL: tempDir.appendingPathComponent("settings.json")),
            legacyDefaults: defaults
        )
        let controller = ApplicationController(
            automated: true,
            storageConfiguration: ApplicationStorageConfiguration(
                settingsStore: settingsStore
            )
        )
        defer { controller.cleanUp() }

        XCTAssertFalse(controller.runtimeState.developerModeEnabled)
        XCTAssertFalse(controller.showsDesignSystemSettings)
        XCTAssertFalse(
            SettingsDestination.footerDestinations(showDesignSystem: controller.showsDesignSystemSettings)
                .contains(.designSystem)
        )

        controller.toggleDeveloperMode()
        XCTAssertTrue(controller.runtimeState.developerModeEnabled)
        #if DEBUG || WEAVE_DEV_UI
        XCTAssertTrue(controller.showsDesignSystemSettings)
        XCTAssertTrue(
            SettingsDestination.footerDestinations(showDesignSystem: controller.showsDesignSystemSettings)
                .contains(.designSystem)
        )
        #else
        XCTAssertFalse(controller.showsDesignSystemSettings)
        #endif

        controller.toggleDeveloperMode()
        XCTAssertFalse(controller.runtimeState.developerModeEnabled)
        XCTAssertFalse(controller.showsDesignSystemSettings)

        // 2. Dynamic update pill presentation across coordinator phases
        let localize: (String) -> String = { key in
            switch key {
            case "settings.update.versionAvailable": return "Version %@ is available"
            default: return key
            }
        }
        let idle = AboutSettingsView.updateActionPresentation(phase: .idle, releaseVersion: nil, localize: localize)
        XCTAssertEqual(idle, .init(title: "settings.update.check", emphasis: .soft))

        let available = AboutSettingsView.updateActionPresentation(
            phase: .available,
            releaseVersion: "1.2.3",
            localize: localize
        )
        XCTAssertEqual(available, .init(title: "Version 1.2.3 is available", emphasis: .prominent))

        let downloading = AboutSettingsView.updateActionPresentation(
            phase: .downloading(0.42),
            releaseVersion: "1.2.3",
            localize: localize
        )
        XCTAssertEqual(downloading, .init(title: "settings.update.downloading", emphasis: .prominent))

        let verifying = AboutSettingsView.updateActionPresentation(
            phase: .verifying,
            releaseVersion: "1.2.3",
            localize: localize
        )
        XCTAssertEqual(verifying, .init(title: "settings.update.verifying", emphasis: .prominent))

        let ready = AboutSettingsView.updateActionPresentation(
            phase: .installerReady(URL(fileURLWithPath: "/tmp/WeavePivot.dmg")),
            releaseVersion: "1.2.3",
            localize: localize
        )
        XCTAssertEqual(ready, .init(title: "settings.update.installerReady", emphasis: .prominent))

        let failed = AboutSettingsView.updateActionPresentation(
            phase: .failed(.check),
            releaseVersion: nil,
            localize: localize
        )
        XCTAssertEqual(failed, .init(title: "settings.update.check", emphasis: .soft))

        // 3. Active plugin count excludes quarantined / failed / disabled snapshots
        XCTAssertEqual(AboutSettingsView.resolvedActivePluginCount(snapshots: [], fallbackEnabledCount: 5), 5)
        let manifest = { (id: String) in
            PluginManifest(
                id: id,
                displayNameKey: "plugin.mock.title",
                version: "1.0.0",
                minKernelVersion: "0.1.0",
                tier: .extensionKit,
                requiredCapabilities: [],
                canDisable: true
            )
        }
        let snapshots = [
            PluginSnapshot(manifest: manifest("a"), state: .active, contributionPoints: [], grantedCapabilities: []),
            PluginSnapshot(manifest: manifest("b"), state: .disabled, contributionPoints: [], grantedCapabilities: []),
            PluginSnapshot(manifest: manifest("c"), state: .failed("boom"), contributionPoints: [], grantedCapabilities: []),
            PluginSnapshot(manifest: manifest("d"), state: .quarantined(failures: 3, reason: "crash"), contributionPoints: [], grantedCapabilities: []),
            PluginSnapshot(manifest: manifest("e"), state: .active, contributionPoints: [], grantedCapabilities: [])
        ]
        XCTAssertEqual(AboutSettingsView.resolvedActivePluginCount(snapshots: snapshots, fallbackEnabledCount: 5), 2)

        // 4. Updated About bilingual keys exist and preserve placeholders
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let (strings, _) = try TestResourceCatalogLoader.loadAllStrings(repoRoot: repoRoot)
        for key in [
            "settings.about.section.runtime",
            "settings.about.section.support",
            "settings.about.spec.presence",
            "settings.about.spec.stack",
            "settings.about.spec.security",
            "settings.about.spec.storage",
            "settings.about.spec.storagePersistent",
            "settings.about.spec.storageDegraded",
            "settings.about.posture.mistActive",
            "settings.about.triad.deskMetric",
            "settings.about.triad.flowMetric",
            "settings.about.triad.islandAdaptive",
            "settings.about.triad.islandDetached",
            "settings.about.copyDiagnostics",
            "settings.about.diagnosticsCopied",
            "settings.about.diagnosticsCopyFailed",
            "settings.about.revealDataDir",
        ] {
            let locs = try XCTUnwrap(strings[key]?["localizations"] as? [String: [String: [String: String]]], "Missing \(key)")
            let zh = try XCTUnwrap(locs["zh-Hans"]?["stringUnit"]?["value"], "Missing zh-Hans \(key)")
            let en = try XCTUnwrap(locs["en"]?["stringUnit"]?["value"], "Missing en \(key)")
            XCTAssertFalse(zh.isEmpty, "Empty zh-Hans \(key)")
            XCTAssertFalse(en.isEmpty, "Empty en \(key)")
            if key == "settings.about.triad.deskMetric" || key == "settings.about.triad.flowMetric" {
                XCTAssertTrue(zh.contains("%1$d") && zh.contains("%2$d"), "zh-Hans \(key) placeholders")
                XCTAssertTrue(en.contains("%1$d") && en.contains("%2$d"), "en \(key) placeholders")
            }
        }
    }

    func testDeskPluginSettingsSyncMenuBarPinVisibilityAndSearchKeywords() throws {
        let suiteName = "com.primordialweave.WeavePivot.deskSettings.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("weavepivot-desk-settings-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let settingsStore = SettingsStore(
            mode: .persistent(fileURL: tempDir.appendingPathComponent("settings.json")),
            legacyDefaults: defaults
        )
        let controller = ApplicationController(
            automated: true,
            storageConfiguration: ApplicationStorageConfiguration(
                settingsStore: settingsStore
            )
        )
        defer { controller.cleanUp() }

        let descriptor = try XCTUnwrap(controller.pluginSettingsDescriptor(for: DeskPlugin.pluginID))
        guard case .declarative(let schema) = descriptor.presentation else {
            return XCTFail("Desk plugin settings must be declarative")
        }
        let allFields = schema.sections.flatMap(\.fields)
        let viewModeField = try XCTUnwrap(allFields.first(where: { $0.id == "deskDefaultViewMode" }))
        let doubleClickField = try XCTUnwrap(allFields.first(where: { $0.id == "deskDoubleClickAction" }))
        let removeAfterDragField = try XCTUnwrap(allFields.first(where: { $0.id == "deskRemoveUnpinnedAfterDragOut" }))
        let reminderField = try XCTUnwrap(allFields.first(where: { $0.id == "deskUnpinnedCleanupReminderDays" }))

        // 1. Single source of truth for deskDefaultViewMode between Settings and DeskStore.
        XCTAssertEqual(
            controller.declarativeSettingValue(for: viewModeField, pluginID: DeskPlugin.pluginID),
            .string("list")
        )
        controller.setDeclarativeSettingValue(.string("grid"), for: viewModeField, pluginID: DeskPlugin.pluginID)
        XCTAssertEqual(controller.deskStore.viewMode, .grid)
        XCTAssertEqual(settingsStore.current.deskViewModeRawValue, "grid")
        XCTAssertEqual(
            controller.declarativeSettingValue(for: viewModeField, pluginID: DeskPlugin.pluginID),
            .string("grid")
        )

        // Switching inside DeskHub updates Settings immediately.
        controller.deskStore.viewMode = .list
        XCTAssertEqual(
            controller.declarativeSettingValue(for: viewModeField, pluginID: DeskPlugin.pluginID),
            .string("list")
        )

        // 1b. Double-click action & drag-out auto-remove sync cleanly between Settings, UserSettings and DeskStore.
        XCTAssertEqual(
            controller.declarativeSettingValue(for: doubleClickField, pluginID: DeskPlugin.pluginID),
            .string(DeskDoubleClickAction.quickLook.rawValue)
        )
        controller.setDeclarativeSettingValue(.string(DeskDoubleClickAction.copy.rawValue), for: doubleClickField, pluginID: DeskPlugin.pluginID)
        XCTAssertEqual(controller.currentUserSettings.deskDoubleClickAction, .copy)
        XCTAssertEqual(controller.deskStore.doubleClickAction, .copy)

        XCTAssertEqual(
            controller.declarativeSettingValue(for: removeAfterDragField, pluginID: DeskPlugin.pluginID),
            .bool(false)
        )
        controller.setDeclarativeSettingValue(.bool(true), for: removeAfterDragField, pluginID: DeskPlugin.pluginID)
        XCTAssertTrue(controller.currentUserSettings.deskRemoveUnpinnedAfterDragOut)
        XCTAssertTrue(controller.deskStore.removeUnpinnedAfterDragOut)

        // 2. Stale unpinned cleanup reminder propagates directly to DeskStore.
        XCTAssertNil(controller.deskStore.unpinnedCleanupReminderDays)
        controller.setDeclarativeSettingValue(.string("30"), for: reminderField, pluginID: DeskPlugin.pluginID)
        XCTAssertEqual(controller.currentUserSettings.deskUnpinnedCleanupReminderDays, 30)
        XCTAssertEqual(controller.deskStore.unpinnedCleanupReminderDays, 30)

        controller.setDeclarativeSettingValue(.string("off"), for: reminderField, pluginID: DeskPlugin.pluginID)
        XCTAssertNil(controller.currentUserSettings.deskUnpinnedCleanupReminderDays)
        XCTAssertNil(controller.deskStore.unpinnedCleanupReminderDays)

        // 3. Menu bar pin row hides completely for non-pinnable plugins like Desk.
        XCTAssertFalse(PluginMenuBarPinRow.shouldShow(supportsPinning: false, canPin: false, isPinned: false))
        XCTAssertTrue(PluginMenuBarPinRow.shouldShow(supportsPinning: true, canPin: false, isPinned: false))
        XCTAssertTrue(PluginMenuBarPinRow.shouldShow(supportsPinning: false, canPin: true, isPinned: false))
        XCTAssertTrue(PluginMenuBarPinRow.shouldShow(supportsPinning: false, canPin: false, isPinned: true))

        // 4. Settings search keywords aggregate declarative section/field/option labels.
        let zhKeywords = ShellSettingsView.pluginSearchKeywords(
            pluginID: DeskPlugin.pluginID,
            descriptor: descriptor,
            summaryKey: "plugin.desk.summary",
            localize: { key in controller.localizedPluginText(key, pluginID: DeskPlugin.pluginID) }
        )
        XCTAssertTrue(zhKeywords.contains("deskDefaultViewMode"))
        XCTAssertTrue(zhKeywords.contains("deskDoubleClickAction"))
        XCTAssertTrue(zhKeywords.contains("deskRemoveUnpinnedAfterDragOut"))
        XCTAssertTrue(zhKeywords.contains(controller.localizedPluginText("plugin.desk.settings.copyExternalOnImport", pluginID: DeskPlugin.pluginID)))
        XCTAssertTrue(zhKeywords.contains(controller.localizedPluginText("plugin.desk.settings.doubleClickAction", pluginID: DeskPlugin.pluginID)))
        XCTAssertTrue(zhKeywords.contains(controller.localizedPluginText("plugin.desk.settings.removeUnpinnedAfterDragOut", pluginID: DeskPlugin.pluginID)))
        XCTAssertTrue(zhKeywords.contains(controller.localizedPluginText("settings.desk.cleanupReminder", pluginID: DeskPlugin.pluginID)))

        // 5. Desk plugin settings view renders in light & dark mode without crashing.
        let hostView = PluginSettingsHostView(
            controller: controller,
            pluginID: DeskPlugin.pluginID,
            onOpenPrivacy: {},
            onPluginDisabled: {}
        )
        XCTAssertNotNil(renderInteractiveViewCGImage(hostView.environment(\.colorScheme, .light), size: CGSize(width: 720, height: 640), scale: 1))
        XCTAssertNotNil(renderInteractiveViewCGImage(hostView.environment(\.colorScheme, .dark), size: CGSize(width: 720, height: 640), scale: 1))

        // 6. New Desk settings & stale-unpinned banner bilingual strings exist cleanly in catalog.
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let (strings, _) = try TestResourceCatalogLoader.loadAllStrings(repoRoot: repoRoot)
        for key in [
            "component.cleanup.stale.bannerTitle",
            "component.cleanup.stale.inspect",
            "component.cleanup.stale.cleanNow",
            "component.cleanup.stale.cleaned",
            "component.cleanup.stale.none",
            "plugin.desk.settings.copyExternalOnImport",
            "plugin.desk.settings.doubleClickAction",
            "plugin.desk.settings.doubleClick.quickLook",
            "plugin.desk.settings.doubleClick.openWindow",
            "plugin.desk.settings.doubleClick.copy",
            "plugin.desk.settings.removeUnpinnedAfterDragOut",
            "settings.desk.cleanupReminder",
        ] {
            let locs = try XCTUnwrap(strings[key]?["localizations"] as? [String: [String: [String: String]]], "Missing \(key)")
            let zh = try XCTUnwrap(locs["zh-Hans"]?["stringUnit"]?["value"], "Missing zh-Hans \(key)")
            let en = try XCTUnwrap(locs["en"]?["stringUnit"]?["value"], "Missing en \(key)")
            XCTAssertFalse(zh.isEmpty, "Empty zh-Hans \(key)")
            XCTAssertFalse(en.isEmpty, "Empty en \(key)")
        }
    }

    // MARK: - Helpers

    func savePNG(_ cgImage: CGImage, to url: URL) throws {
        let rep = NSBitmapImageRep(cgImage: cgImage)
        let data = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
        try data.write(to: url)
    }

    func makeHostWindow<V: View>(content: V, size: NSSize) -> NSWindow {
        _ = NSApplication.shared
        let host = NSHostingController(rootView: content.environment(\.accessibilityEnabled, true))
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentViewController = host
        window.setContentSize(size)
        window.titleVisibility = .hidden
        window.toolbarStyle = .unified
        window.orderBack(nil)
        window.contentView?.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        return window
    }

    /// Renders an interactive SwiftUI view containing `@FocusState` inside a real offscreen
    /// `NSWindow` + `NSHostingView` so SwiftUI's FocusGraph is active (avoiding `ImageRenderer`'s
    /// "Accessing FocusState's value outside of the body of a View" runtime warning).
    func renderInteractiveViewCGImage<V: View>(
        _ content: V,
        size: CGSize,
        scale: CGFloat = 1
    ) -> CGImage? {
        _ = NSApplication.shared
        let host = NSHostingView(
            rootView: content
                .frame(width: size.width, height: size.height)
                .transaction {
                    $0.animation = nil
                    $0.disablesAnimations = true
                }
        )
        host.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.orderOut(nil) }
        host.layoutSubtreeIfNeeded()
        window.displayIfNeeded()

        let pixelWidth = max(1, Int((size.width * scale).rounded()))
        let pixelHeight = max(1, Int((size.height * scale).rounded()))
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixelWidth,
            pixelsHigh: pixelHeight,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            return nil
        }
        rep.size = size
        host.cacheDisplay(in: host.bounds, to: rep)
        return rep.cgImage
    }

    func elements(in parent: AnyObject) -> [AnyObject] {
        let children = (parent.accessibilityChildren?() ?? []).map { $0 as AnyObject }
        return children + children.flatMap { elements(in: $0) }
    }

    func testSourceSyntaxHighlighterLinearTimeOnAdversarialEscapedQuotesAndCancellation() async throws {
        // 1. 16 KiB+ adversarial unclosed escaped-quote payload (previously O(N^2) / ~700ms).
        let payload = "let s = \"" + String(repeating: "\\\"", count: 8_192) + "\nlet ok = true\n"
        let start = CFAbsoluteTimeGetCurrent()
        let tokens = SourceSyntaxHighlighter.tokens(in: payload, language: .typescript)
        let elapsed = CFAbsoluteTimeGetCurrent() - start
        XCTAssertLessThan(elapsed, 0.5, "Adversarial escaped-quote highlighting must stay linear O(N), took \(elapsed)s")
        XCTAssertTrue(tokens.contains {
            $0.kind == .keyword && (payload as NSString).substring(with: $0.range) == "let"
        })

        // 2. Unclosed backtick & malformed HTML tag must complete in linear time as well.
        let unclosedBacktick = "const raw = `" + String(repeating: "\\`", count: 8_192)
        let backtickStart = CFAbsoluteTimeGetCurrent()
        _ = SourceSyntaxHighlighter.tokens(in: unclosedBacktick, language: .javascript)
        XCTAssertLessThan(CFAbsoluteTimeGetCurrent() - backtickStart, 0.5)

        let unclosedHTML = String(repeating: "<div data-a=\"x", count: 2_048)
        let htmlStart = CFAbsoluteTimeGetCurrent()
        _ = SourceSyntaxHighlighter.tokens(in: unclosedHTML, language: .html)
        XCTAssertLessThan(CFAbsoluteTimeGetCurrent() - htmlStart, 0.5)

        // 3. Cooperative task cancellation inside large source (> 4,096 UTF-16 code units).
        let largeSource = String(repeating: "const value = 42;\n", count: 1_024)
        let cancelledTask = Task { () -> [SourceSyntaxHighlighter.Token] in
            try? await Task.sleep(for: .milliseconds(10))
            return SourceSyntaxHighlighter.tokens(in: largeSource, language: .javascript)
        }
        cancelledTask.cancel()
        let cancelledTokens = await cancelledTask.value
        XCTAssertTrue(cancelledTokens.isEmpty)

        // 4. Out-of-bounds token ranges are safely ignored by buildAttributedString.
        let built = SourceSyntaxHighlighter.buildAttributedString(
            text: "let x = 1",
            tokens: [
                SourceSyntaxHighlighter.Token(range: NSRange(location: 0, length: 3), kind: .keyword),
                SourceSyntaxHighlighter.Token(range: NSRange(location: 50, length: 10), kind: .string)
            ],
            fontSize: 13,
            isDark: false,
            highContrast: true
        )
        XCTAssertEqual(built.string, "let x = 1")
    }

    func testAssetWindowRevalidateCancelsOldRepoOpeningPreservesLatestBreaksCycleAndLRU() async throws {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("weavepivot-assetwin-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        // 1. decodeExternalImage / loadImage(at:) rejects FIFO and directory URLs cleanly.
        let fifoURL = directory.appendingPathComponent("image-pipe.png")
        XCTAssertEqual(mkfifo(fifoURL.path, 0o600), 0)
        let fifoLoaded = await AssetWindowController.loadImage(at: fifoURL)
        XCTAssertNil(fifoLoaded)
        let dirURL = directory.appendingPathComponent("fake.png", isDirectory: true)
        try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
        let dirLoaded = await AssetWindowController.loadImage(at: dirURL)
        XCTAssertNil(dirLoaded)

        // 2. WeakApplicationControllerBox breaks AssetWindowContent <-> ApplicationController retain cycle.
        let retained = autoreleasepool { () -> (content: AssetWindowContent, box: WeakApplicationControllerBox) in
            let ephemeralController = ApplicationController(automated: true)
            let box = WeakApplicationControllerBox(ephemeralController)
            let cycleAsset = WeaveAsset(
                kind: .text,
                scopes: [.clipboardHistory],
                payloadLocation: .inlineText("weak cycle"),
                contentFingerprint: "weak-cycle"
            )
            let content = AssetWindowContent(
                asset: cycleAsset,
                image: nil,
                fileURL: nil,
                bundle: nil,
                scope: .clipboardHistory,
                thumbnailService: ephemeralController.thumbnailService,
                controllerBox: box
            )
            XCTAssertTrue(box.value === ephemeralController)
            return (content, box)
        }
        withExtendedLifetime(retained.content) {
            XCTAssertNil(retained.box.value, "AssetWindowContent must not strongly retain ApplicationController")
        }

        // 3. BoundedAnnotationDocumentCache enforces 16-entry LRU eviction.
        var cache = BoundedAnnotationDocumentCache()
        XCTAssertEqual(BoundedAnnotationDocumentCache.defaultLimit, 16)
        let urls = (0..<17).map { directory.appendingPathComponent("img-\($0).png") }
        var sampleDoc = CaptureAnnotationDocument()
        sampleDoc.rotateClockwise90()
        for idx in 0..<16 {
            cache.set(sampleDoc, for: urls[idx])
        }
        XCTAssertEqual(cache.count, 16)
        cache.touch(urls[0])
        cache.set(sampleDoc, for: urls[16])
        XCTAssertEqual(cache.count, 16)
        XCTAssertNotNil(cache.document(for: urls[0]), "Most recently touched entry should stay cached")
        XCTAssertNil(cache.document(for: urls[1]), "Least recently used entry should be evicted")

        // 4. revalidate cancels stale-repo opening tasks even when windows dictionary is still empty.
        let repoA = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let repoB = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let controller = ApplicationController(automated: true)
        controller.clipboardStore = ClipboardStore(repository: repoA, broker: PasteboardBroker(board: board))
        defer { controller.assetWindows.closeAll() }

        let titleA = "StaleRepoWindow-\(UUID().uuidString)"
        let assetA = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("from repo A"),
            contentFingerprint: titleA,
            customAlias: titleA
        )
        try await repoA.upsert(assetA)
        controller.assetWindows.show(assetA, scope: .clipboardHistory, repository: repoA, controller: controller)
        controller.clipboardStore = ClipboardStore(repository: repoB, broker: PasteboardBroker(board: board))
        controller.assetWindows.revalidate(scope: .clipboardHistory, repository: repoB)
        try await Task.sleep(for: .milliseconds(120))
        XCTAssertFalse(
            (NSApp?.windows ?? []).contains { $0 is AssetImageWindow && $0.isVisible && $0.title == titleA },
            "Stale repository opening task must be cancelled on revalidate"
        )
        await repoA.close()
        await repoB.close()
    }

    func testAssetBundleNavigationOverviewMoveAndQLPreviewEventPassThrough() throws {
        // 1. Overview navigation moves overview slice without jumping into detail selection.
        let paths = (0..<5).map { "/tmp/bundle-\($0).txt" }
        let nav = AssetBundleNavigation(paths: paths)
        XCTAssertNil(nav.selection)
        XCTAssertEqual(nav.visibleIndices, 0..<3)
        XCTAssertFalse(nav.canMovePrevious)
        XCTAssertTrue(nav.canMoveNext)

        nav.move(by: 1)
        XCTAssertNil(nav.selection)
        XCTAssertEqual(nav.visibleIndices, 1..<4)
        XCTAssertTrue(nav.canMovePrevious)
        XCTAssertTrue(nav.canMoveNext)

        nav.move(by: 1)
        XCTAssertNil(nav.selection)
        XCTAssertEqual(nav.visibleIndices, 2..<5)
        XCTAssertFalse(nav.canMoveNext)

        nav.select(3)
        XCTAssertEqual(nav.selection, 3)
        nav.move(by: -1)
        XCTAssertEqual(nav.selection, 2)
        nav.showOverview()
        XCTAssertNil(nav.selection)

        nav.jumpToOverviewOffset(99)
        XCTAssertNil(nav.selection)
        XCTAssertEqual(nav.visibleIndices, 2..<5)
        nav.jumpToOverviewOffset(-5)
        XCTAssertEqual(nav.visibleIndices, 0..<3)

        // 2. AssetImageWindow does not hijack arrow keys or horizontal scroll from QLPreviewView.
        let window = AssetImageWindow(
            contentRect: CGRect(x: -9000, y: -9000, width: 320, height: 240),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        defer { window.orderOut(nil) }

        var navigatedSteps: [Int] = []
        window.onBundleNavigate = { navigatedSteps.append($0) }

        let qlView = try XCTUnwrap(QLPreviewView(frame: CGRect(x: 0, y: 0, width: 320, height: 240), style: .normal))
        qlView.shouldCloseWithWindow = false
        defer { qlView.close() }
        window.contentView = qlView
        window.makeFirstResponder(qlView)

        let rightArrow = try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber,
            context: nil,
            characters: "\u{F703}",
            charactersIgnoringModifiers: "\u{F703}",
            isARepeat: false,
            keyCode: 124
        ))
        window.sendEvent(rightArrow)
        XCTAssertTrue(navigatedSteps.isEmpty, "QLPreviewView focused responder must retain arrow keys")

        let screenHeight = NSScreen.screens.first?.frame.height ?? 900
        let qlGlobalPoint = CGPoint(x: 160, y: screenHeight - 120)

        let scrollBegan = try XCTUnwrap(CGEvent(
            scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: 0, wheel2: -24, wheel3: 0
        ))
        scrollBegan.location = qlGlobalPoint
        scrollBegan.setIntegerValueField(.scrollWheelEventScrollPhase, value: 1) // .began
        window.sendEvent(try XCTUnwrap(NSEvent(cgEvent: scrollBegan)))

        let scrollChanged = try XCTUnwrap(CGEvent(
            scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: 0, wheel2: -60, wheel3: 0
        ))
        scrollChanged.location = qlGlobalPoint
        scrollChanged.setIntegerValueField(.scrollWheelEventScrollPhase, value: 2) // .changed
        window.sendEvent(try XCTUnwrap(NSEvent(cgEvent: scrollChanged)))
        XCTAssertTrue(navigatedSteps.isEmpty, "Horizontal scroll over QLPreviewView must not trigger bundle swipe")

        // When focus is outside QLPreviewView on regular contentView, arrow key navigates.
        let plainContent = NSView(frame: CGRect(x: 0, y: 0, width: 320, height: 240))
        window.contentView = plainContent
        window.makeFirstResponder(window)
        window.sendEvent(rightArrow)
        XCTAssertEqual(navigatedSteps, [1])

        // 3. AssetViewportZoomModel tracks zoom percentage cleanly in isolation.
        let zoomModel = AssetViewportZoomModel()
        XCTAssertEqual(zoomModel.percent, 100)
        zoomModel.percent = 150
        XCTAssertEqual(zoomModel.percent, 150)
    }

    func testSourceSyntaxHighlighterNestedSwiftCommentsRawStringsGoBackticksAndDigitBoundary() {
        // 1. Swift nested block comments & raw strings (#"..."#, #"""..."""#).
        let swiftNested = "/* outer /* inner */ still comment */ let x = 1"
        let nestedTokens = SourceSyntaxHighlighter.tokens(in: swiftNested, language: .swift)
        XCTAssertEqual(nestedTokens.first?.kind, .comment)
        XCTAssertEqual((swiftNested as NSString).substring(with: nestedTokens[0].range), "/* outer /* inner */ still comment */")
        XCTAssertTrue(nestedTokens.contains { $0.kind == .keyword && (swiftNested as NSString).substring(with: $0.range) == "let" })

        let swiftRaw = "let s = #\"a\\\"b\\#\"c\"# + #\"\"\"\n\"quoted\"\n\"\"\"#"
        let rawTokens = SourceSyntaxHighlighter.tokens(in: swiftRaw, language: .swift)
        let rawStrings = rawTokens.filter { $0.kind == .string }.map { (swiftRaw as NSString).substring(with: $0.range) }
        XCTAssertEqual(rawStrings, ["#\"a\\\"b\\#\"c\"#", "#\"\"\"\n\"quoted\"\n\"\"\"#"])

        // 2. Go backtick raw literal does not treat `\` as an escape.
        let goCode = "var p = `C:\\` return"
        let goTokens = SourceSyntaxHighlighter.tokens(in: goCode, language: .go)
        XCTAssertTrue(goTokens.contains { $0.kind == .string && (goCode as NSString).substring(with: $0.range) == "`C:\\`" })
        XCTAssertTrue(goTokens.contains { $0.kind == .keyword && (goCode as NSString).substring(with: $0.range) == "return" })

        // 3. Digit immediately preceding identifier (`123return`) must not highlight `return` or `123`.
        let malformed = "123return"
        let malformedTokens = SourceSyntaxHighlighter.tokens(in: malformed, language: .swift)
        XCTAssertTrue(malformedTokens.isEmpty)
    }

    func testSourceSyntaxHighlighterMultilineRawStringConsecutiveQuotesBoundary() {
        let cases: [(source: String, expectedString: String, expectedKeyword: String)] = [
            ("#\"\"\"\n\"\"\"\"# let after = 1", "#\"\"\"\n\"\"\"\"#", "let"),
            ("#\"\"\"\n\"\"\"\"\"# return", "#\"\"\"\n\"\"\"\"\"#", "return"),
            ("##\"\"\"\n\"\"\"\"#\"\"\"## func f()", "##\"\"\"\n\"\"\"\"#\"\"\"##", "func"),
            ("#\"\"\"\n\\#\"\"\"\"\"# var x = 0", "#\"\"\"\n\\#\"\"\"\"\"#", "var")
        ]

        for testCase in cases {
            let nsSource = testCase.source as NSString
            let tokens = SourceSyntaxHighlighter.tokens(in: testCase.source, language: .swift)
            let stringTokens = tokens
                .filter { $0.kind == .string }
                .map { nsSource.substring(with: $0.range) }
            XCTAssertEqual(stringTokens, [testCase.expectedString], "Source: \(testCase.source)")

            let keywordTokens = tokens
                .filter { $0.kind == .keyword }
                .map { nsSource.substring(with: $0.range) }
            XCTAssertTrue(
                keywordTokens.contains(testCase.expectedKeyword),
                "Expected keyword '\(testCase.expectedKeyword)' after closing raw string in: \(testCase.source)"
            )
        }
    }

    func testJadeLanguagePropagatesThroughAppearanceRuntimeAndIslandHost() {
        let originalRuntimeLang = JadeAppearanceRuntime.shared.language
        defer { JadeAppearanceRuntime.shared.syncLanguage(originalRuntimeLang) }

        let controller = ApplicationController(automated: true)
        defer { controller.cleanUp() }
        controller.apply(.chooseLanguage(.en))
        XCTAssertEqual(JadeAppearanceRuntime.shared.language, .en)
        XCTAssertEqual(controller.islandHost.language, .en)

        controller.apply(.chooseLanguage(.zhHans))
        XCTAssertEqual(JadeAppearanceRuntime.shared.language, .zhHans)
        XCTAssertEqual(controller.islandHost.language, .zhHans)
    }

    func testShortcutsSettingsClearedPersistenceRestoreConflictValidationAndRender() throws {
        // 1. PersistedPreferences persists explicitly cleared shortcuts across JSON & portable bundle round-trips.
        var prefs = PersistedPreferences()
        let captureID = GlobalShortcutAction.captureRegion.namespacedID
        prefs.setShortcutBinding(nil, forActionID: captureID)
        XCTAssertTrue(prefs.clearedShortcutActionIDs.contains(captureID))
        XCTAssertNil(prefs.shortcutBindings[captureID])

        let encoded = try JSONEncoder().encode(prefs)
        let decoded = try JSONDecoder().decode(PersistedPreferences.self, from: encoded)
        XCTAssertTrue(decoded.clearedShortcutActionIDs.contains(captureID))

        let bundle = prefs.makePortableBundle()
        XCTAssertEqual(bundle.clearedShortcutActionIDs, [captureID])
        var imported = PersistedPreferences()
        imported.applyPortableBundle(bundle, preserveLaunchAtLogin: true)
        XCTAssertTrue(imported.clearedShortcutActionIDs.contains(captureID))

        imported.restoreDefaultShortcutBinding(forActionID: captureID)
        XCTAssertFalse(imported.clearedShortcutActionIDs.contains(captureID))

        // 2. ApplicationController preserves cleared shortcuts on applyCustomShortcutBindings,
        //    validates conflicts without clobbering existing bindings, and supports per-row restore.
        let controller = ApplicationController(automated: true)
        controller.launch()
        defer { controller.cleanUp() }

        XCTAssertFalse(controller.hasCustomizedShortcuts)
        let clearStatus = controller.rebindShortcut(nil, forActionID: captureID)
        XCTAssertEqual(clearStatus, .unassigned)
        XCTAssertTrue(controller.hasCustomizedShortcuts)
        XCTAssertTrue(controller.isShortcutCustomized(forActionID: captureID))
        XCTAssertTrue(controller.settingsStore.current.clearedShortcutActionIDs.contains(captureID))

        controller.islandHost.applyCustomShortcutBindings(
            controller.settingsStore.current.shortcutBindings,
            clearedActionIDs: controller.settingsStore.current.clearedShortcutActionIDs
        )
        XCTAssertEqual(controller.islandHost.shortcutStatuses[.captureRegion], .unassigned)

        // Conflict pre-validation identifies the exact conflicting built-in action without altering openHub.
        let hubCombo = GlobalShortcutAction.openHub.defaultCombination
        let conflict = controller.validateShortcut(hubCombo, forActionID: captureID)
        XCTAssertEqual(conflict, .duplicateWithinApp(conflictingAction: .openHub))
        XCTAssertEqual(controller.islandHost.shortcutStatuses[.openHub], .registered(hubCombo))

        // Per-row restore restores the default combination and clears customization flags.
        let restored = controller.restoreDefaultShortcut(for: GlobalShortcutAction.captureRegion.descriptor)
        XCTAssertEqual(restored, .registered(GlobalShortcutAction.captureRegion.defaultCombination))
        XCTAssertFalse(controller.isShortcutCustomized(forActionID: captureID))
        XCTAssertFalse(controller.hasCustomizedShortcuts)

        // 3. New localization keys exist in both zh-Hans and en.
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let (strings, _) = try TestResourceCatalogLoader.loadAllStrings(repoRoot: repoRoot)
        for key in [
            "settings.shortcuts.group.kernel",
            "settings.shortcuts.rebind",
            "settings.shortcuts.recording",
            "settings.shortcuts.restoreDefault",
            "settings.shortcuts.confirmResetDefaults",
            "settings.shortcuts.conflictWithAction"
        ] {
            let locs = strings[key]?["localizations"] as? [String: [String: [String: String]]]
            XCTAssertFalse((locs?["zh-Hans"]?["stringUnit"]?["value"] ?? "").isEmpty, "Missing zh-Hans for \(key)")
            XCTAssertFalse((locs?["en"]?["stringUnit"]?["value"] ?? "").isEmpty, "Missing en for \(key)")
        }

        // 4. ShortcutsSettingsView renders cleanly in both light and dark modes.
        for scheme in [ColorScheme.light, ColorScheme.dark] {
            let view = ShortcutsSettingsView(
                controller: controller,
                standaloneWindow: true,
                onOpenPlugins: {}
            )
            .environment(\.colorScheme, scheme)
            .environment(\.jadeAccentMaterial, .celadonJade)
            .environment(\.jadeLanguage, .zhHans)
            let image = renderInteractiveViewCGImage(view, size: CGSize(width: 680, height: 640))
            XCTAssertNotNil(image)
        }
    }
}
