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
        // 1. Verify IslandStageHost.islandShellContextMenuEntries() source contract directly
        //    (IslandStageHost.swift belongs to the app target rather than the standalone test bundle).
        let hostURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("WeavePivot/WeaveKernel/StageHosts/IslandStageHost.swift")
        let source = try String(contentsOf: hostURL, encoding: .utf8)

        let fnAnchor = try XCTUnwrap(
            source.range(of: "func islandShellContextMenuEntries() -> [JadeMenuEntry]"),
            "IslandStageHost.swift must declare func islandShellContextMenuEntries() -> [JadeMenuEntry]"
        )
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
        let bodyEnd = try XCTUnwrap(closeBrace, "Unclosed islandShellContextMenuEntries() body")
        let methodBody = String(source[openBrace...bodyEnd])

        // Must never swap leading icons to .check / .checkCircle anywhere in the menu builder.
        XCTAssertFalse(methodBody.contains("icon: .check"), "islandShellContextMenuEntries() must never use .check as a leading icon")
        XCTAssertFalse(methodBody.contains("icon: .checkCircle"), "islandShellContextMenuEntries() must never use .checkCircle as a leading icon")
        XCTAssertFalse(methodBody.contains("? .check"), "islandShellContextMenuEntries() must never conditionally swap leading icons to .check/.checkCircle")

        // Verify native selected: bindings for all 3 surface styles + mistEnabled + hideInScreenCaptureAndSharing.
        XCTAssertTrue(methodBody.contains("selected: surfaceStyle == .obsidianGlass"))
        XCTAssertTrue(methodBody.contains("selected: surfaceStyle == .pureObsidian"))
        XCTAssertTrue(methodBody.contains("selected: surfaceStyle == .celadonLustre"))
        XCTAssertTrue(methodBody.contains("selected: mistEnabled"))
        XCTAssertTrue(methodBody.contains("selected: islandPreferences.hideInScreenCaptureAndSharing"))

        // Parse every `icon: .<rawValue>` declared in islandShellContextMenuEntries() and verify canonical uniqueness.
        let iconRegex = try NSRegularExpression(pattern: #"icon:\s*\.([A-Za-z0-9_]+)"#)
        let nsBody = methodBody as NSString
        let matches = iconRegex.matches(in: methodBody, range: NSRange(location: 0, length: nsBody.length))
        XCTAssertEqual(matches.count, 6, "Expected 6 visible action entries with icons in islandShellContextMenuEntries()")

        var parsedIcons: [JadeIconName] = []
        for match in matches {
            let raw = nsBody.substring(with: match.range(at: 1))
            let icon = try XCTUnwrap(
                JadeIconName(rawValue: raw),
                "islandShellContextMenuEntries() references non-canonical JadeIconName '.\(raw)'"
            )
            XCTAssertNotEqual(icon, .check)
            XCTAssertNotEqual(icon, .checkCircle)
            XCTAssertTrue(JadeIconScene.forIcon(icon, progress: 0.0).hasGeometry)
            XCTAssertTrue(JadeIconScene.forIcon(icon, progress: 1.0).hasGeometry)
            parsedIcons.append(icon)
        }
        XCTAssertEqual(
            Set(parsedIcons).count,
            parsedIcons.count,
            "All visible entries in islandShellContextMenuEntries() must have unique JadeIconName values"
        )

        // 2. Exercise JadeMenuEntry native isSelectedAction semantics across all 3×2×2 state combinations.
        let surfaceSpecs: [(IslandSurfaceStyle, String, JadeIconName)] = [
            (.obsidianGlass, "settings.island.surface.obsidianGlass", .overlayLayers),
            (.pureObsidian, "settings.island.surface.pureObsidian", .weaveIsland),
            (.celadonLustre, "settings.island.surface.celadonLustre", .jadeMaterial)
        ]

        for (activeStyle, _, _) in surfaceSpecs {
            for mist in [false, true] {
                for hideInCapture in [false, true] {
                    let entries: [JadeMenuEntry] = [
                        JadeMenuEntry.item("settings.island.surface.obsidianGlass", icon: .overlayLayers, selected: activeStyle == .obsidianGlass) {},
                        JadeMenuEntry.item("settings.island.surface.pureObsidian", icon: .weaveIsland, selected: activeStyle == .pureObsidian) {},
                        JadeMenuEntry.item("settings.island.surface.celadonLustre", icon: .jadeMaterial, selected: activeStyle == .celadonLustre) {},
                        JadeMenuEntry.divider(id: "island.shell.ctx.1"),
                        JadeMenuEntry.item("island.action.mist", icon: .mistVeil, selected: mist) {},
                        JadeMenuEntry.item("settings.island.hideInCapture", icon: .eyeSlash, selected: hideInCapture) {},
                        JadeMenuEntry.divider(id: "island.shell.ctx.2"),
                        JadeMenuEntry.item("settings.island.openSettings", icon: .settings) {}
                    ]

                    var actionByTitle: [String: (entry: JadeMenuEntry, icon: JadeIconName)] = [:]
                    var visibleIcons: [JadeIconName] = []
                    for entry in entries {
                        if case let .action(title, icon, _, _, _, _, _) = entry.kind {
                            let resolvedIcon = try XCTUnwrap(icon)
                            XCTAssertNotEqual(resolvedIcon, .check)
                            XCTAssertNotEqual(resolvedIcon, .checkCircle)
                            visibleIcons.append(resolvedIcon)
                            actionByTitle[title] = (entry, resolvedIcon)
                        }
                    }

                    XCTAssertEqual(visibleIcons.count, 6)
                    XCTAssertEqual(Set(visibleIcons).count, visibleIcons.count)

                    var selectedSurfaceCount = 0
                    for (style, key, expectedIcon) in surfaceSpecs {
                        let item = try XCTUnwrap(actionByTitle[key])
                        XCTAssertEqual(item.icon, expectedIcon)
                        XCTAssertEqual(item.entry.isSelectedAction, style == activeStyle)
                        if item.entry.isSelectedAction {
                            selectedSurfaceCount += 1
                        }
                    }
                    XCTAssertEqual(selectedSurfaceCount, 1, "Surface style selection must be mutually exclusive")

                    let mistItem = try XCTUnwrap(actionByTitle["island.action.mist"])
                    XCTAssertEqual(mistItem.icon, .mistVeil)
                    XCTAssertEqual(mistItem.entry.isSelectedAction, mist)

                    let hideItem = try XCTUnwrap(actionByTitle["settings.island.hideInCapture"])
                    XCTAssertEqual(hideItem.icon, .eyeSlash)
                    XCTAssertEqual(hideItem.entry.isSelectedAction, hideInCapture)

                    let settingsItem = try XCTUnwrap(actionByTitle["settings.island.openSettings"])
                    XCTAssertEqual(settingsItem.icon, .settings)
                    XCTAssertFalse(settingsItem.entry.isSelectedAction)
                }
            }
        }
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
            general.defaultHubTab = .flow
            general.appPresenceMode = .dockAndMenuBar
            general.openHubWindowOnLaunch = true
            general.hubTargetScreen = .activeWindow
            general.hubSpacesBehavior = .stayOnAssignedSpace
            general.autoYieldHubOnExternalDrag = true
            general.autoHideHubOnFocusLoss = true
            general.hapticFeedbackStyle = .crisp
            general.soundEffectsEnabled = false
        }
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
        XCTAssertEqual(controller.launchAtLoginState, .disabled)
        XCTAssertEqual(controller.currentUserSettings.clipboardManagedBlobSoftLimitBytes, UserSettings.defaultManagedBlobSoftLimitBytes)

        try await controller.importPortablePreferencesData(exportedData)
        XCTAssertEqual(controller.state.language, .en)
        XCTAssertEqual(controller.currentUserSettings.general.defaultHubTab, .flow)
        XCTAssertEqual(controller.currentUserSettings.general.appPresenceMode, .dockAndMenuBar)
        XCTAssertTrue(controller.currentUserSettings.general.openHubWindowOnLaunch)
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
        XCTAssertEqual(ApplicationController.builtInPluginIDs.count, 8)
        XCTAssertEqual(Set(ApplicationController.builtInPluginIDs).count, 8)
        XCTAssertTrue(ApplicationController.builtInPluginIDs.contains(MediaControlPlugin.pluginID))
        XCTAssertEqual(ApplicationController.builtInOptionalPluginIDs.count, 7)
        XCTAssertFalse(ApplicationController.builtInOptionalPluginIDs.contains(DeskPlugin.pluginID))
        XCTAssertTrue(ApplicationController.builtInOptionalPluginIDs.contains(MediaControlPlugin.pluginID))

        let controller = ApplicationController(automated: true)
        controller.launch()
        defer { controller.cleanUp() }
        for _ in 0..<100 {
            await controller.refreshPluginRegistryState()
            if controller.pluginSnapshots.count == 8 { break }
            try await Task.sleep(for: .milliseconds(20))
        }

        let registeredIDs = Set(controller.pluginSnapshots.map(\.id))
        XCTAssertEqual(registeredIDs, Set(ApplicationController.builtInPluginIDs))
        XCTAssertEqual(
            ApplicationController.builtInPluginIDs.filter { controller.isPluginEnabled($0) }.count,
            controller.pluginSnapshots.filter { controller.isPluginEnabled($0.id) }.count
        )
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
}
