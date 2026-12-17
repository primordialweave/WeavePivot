import AppKit
import XCTest
@testable import WeaveKernelCore
@testable import WeavePluginKit

@MainActor
final class ForegroundYieldAndMainMenuTests: XCTestCase {
    // MARK: - 1. ForegroundActivationYieldPolicy Window Classification

    func testForegroundInteractiveWindowClassificationExcludesAmbientPanelsAndIncludesInteractiveWindows() {
        let visibleHub = ForegroundWindowSnapshot(
            isVisible: true,
            isMiniaturized: false,
            isNonActivatingPanel: false,
            canBecomeKey: true,
            isExcludedFromWindowsMenu: false,
            isStatusBarWindow: false,
            isInteractiveOwnedWindow: true,
            isModalOrSheet: false
        )
        XCTAssertTrue(ForegroundActivationYieldPolicy.isForegroundInteractiveWindow(visibleHub))

        let miniaturizedHub = ForegroundWindowSnapshot(
            isVisible: true,
            isMiniaturized: true,
            isNonActivatingPanel: false,
            canBecomeKey: true,
            isExcludedFromWindowsMenu: false,
            isStatusBarWindow: false,
            isInteractiveOwnedWindow: true,
            isModalOrSheet: false
        )
        XCTAssertFalse(ForegroundActivationYieldPolicy.isForegroundInteractiveWindow(miniaturizedHub))

        let modalSheet = ForegroundWindowSnapshot(
            isVisible: true,
            isMiniaturized: false,
            isNonActivatingPanel: false,
            canBecomeKey: true,
            isExcludedFromWindowsMenu: true,
            isStatusBarWindow: false,
            isInteractiveOwnedWindow: false,
            isModalOrSheet: true
        )
        XCTAssertTrue(ForegroundActivationYieldPolicy.isForegroundInteractiveWindow(modalSheet))

        let islandPanel = ForegroundWindowSnapshot(
            isVisible: true,
            isMiniaturized: false,
            isNonActivatingPanel: true,
            canBecomeKey: true,
            isExcludedFromWindowsMenu: true,
            isStatusBarWindow: false,
            isInteractiveOwnedWindow: false,
            isModalOrSheet: false
        )
        XCTAssertFalse(ForegroundActivationYieldPolicy.isForegroundInteractiveWindow(islandPanel))

        let statusBarWindow = ForegroundWindowSnapshot(
            isVisible: true,
            isMiniaturized: false,
            isNonActivatingPanel: false,
            canBecomeKey: false,
            isExcludedFromWindowsMenu: true,
            isStatusBarWindow: true,
            isInteractiveOwnedWindow: false,
            isModalOrSheet: false
        )
        XCTAssertFalse(ForegroundActivationYieldPolicy.isForegroundInteractiveWindow(statusBarWindow))
    }

    // MARK: - 2. ForegroundActivationYieldPolicy Target Resolution

    func testYieldTargetResolutionPrefersLastExternalThenOnScreenWindowThenFinder() {
        let selfPID: pid_t = 100
        let claude = ExternalAppCandidate(pid: 200, isRegularActivationPolicy: true, isTerminated: false, isHidden: false)
        let safari = ExternalAppCandidate(pid: 300, isRegularActivationPolicy: true, isTerminated: false, isHidden: false)
        let helper = ExternalAppCandidate(pid: 400, isRegularActivationPolicy: false, isTerminated: false, isHidden: false)
        let finder = ExternalAppCandidate(pid: 500, isRegularActivationPolicy: true, isTerminated: false, isHidden: false)
        let apps: [pid_t: ExternalAppCandidate] = [
            200: claude,
            300: safari,
            400: helper,
            500: finder
        ]

        // 1. Live regular lastExternal wins immediately.
        XCTAssertEqual(
            ForegroundActivationYieldPolicy.resolveYieldTargetPID(
                selfPID: selfPID,
                lastExternal: claude,
                frontmostOnScreenWindowPIDs: [selfPID, 300, 500],
                runningAppsByPID: apps,
                finderPID: 500
            ),
            200
        )

        // 2. Terminated/hidden/non-regular lastExternal falls back to frontmost on-screen regular window.
        let hiddenClaude = ExternalAppCandidate(pid: 200, isRegularActivationPolicy: true, isTerminated: false, isHidden: true)
        XCTAssertEqual(
            ForegroundActivationYieldPolicy.resolveYieldTargetPID(
                selfPID: selfPID,
                lastExternal: hiddenClaude,
                frontmostOnScreenWindowPIDs: [selfPID, 400, 300, 500],
                runningAppsByPID: apps,
                finderPID: 500
            ),
            300
        )

        // 3. No visible regular external window falls back to Finder.
        XCTAssertEqual(
            ForegroundActivationYieldPolicy.resolveYieldTargetPID(
                selfPID: selfPID,
                lastExternal: helper,
                frontmostOnScreenWindowPIDs: [selfPID, 400],
                runningAppsByPID: apps,
                finderPID: 500
            ),
            500
        )

        // 4. Only self / terminated apps returns nil safely.
        XCTAssertNil(
            ForegroundActivationYieldPolicy.resolveYieldTargetPID(
                selfPID: selfPID,
                lastExternal: ExternalAppCandidate(pid: 200, isRegularActivationPolicy: true, isTerminated: true, isHidden: false),
                frontmostOnScreenWindowPIDs: [selfPID],
                runningAppsByPID: [:],
                finderPID: nil
            )
        )
    }

    // MARK: - 3. Ambient Overlay Panels Ignore App Hide (⌘H)

    func testAmbientOverlayPanelsDisableCanHideSoCommandHPreservesIslandAndWeft() {
        let island = IslandPanel(frame: NSRect(x: 0, y: 0, width: 200, height: 40))
        defer { island.orderOut(nil) }
        XCTAssertFalse(island.canHide, "IslandPanel must set canHide = false so ⌘H never hides the Notch Island")
        XCTAssertFalse(island.isReleasedWhenClosed)

        let weft = WeaveWeftPanel(contentView: NSView(frame: NSRect(x: 0, y: 0, width: 320, height: 120)))
        defer { weft.orderOut(nil) }
        XCTAssertFalse(weft.canHide, "WeaveWeftPanel must set canHide = false so ⌘H never hides Golden Weft")
        XCTAssertFalse(weft.isReleasedWhenClosed)
    }

    // MARK: - 4. Split Functional macOS Top-Left Application Menu Bar

    func testMainMenuBarSplitsIntoSevenFunctionalMenusWithBilingualLocalizationAndStatusCompatibility() throws {
        let controller = ApplicationController(automated: true)
        defer { controller.cleanUp() }

        let expectedSectionKeys = [
            "app.name",
            "menubar.file",
            "menubar.edit",
            "menubar.view",
            "menubar.tools",
            "menubar.window",
            "menubar.help"
        ]

        controller.apply(.chooseLanguage(.zhHans))
        controller.menus.relabel()

        let zhMain = try XCTUnwrap(controller.menus.mainMenuBar)
        XCTAssertEqual(zhMain.items.count, ShellMainMenuSection.allCases.count)
        XCTAssertEqual(
            zhMain.items.compactMap { $0.identifier?.rawValue },
            ShellMainMenuSection.allCases.map(\.rawValue)
        )
        XCTAssertEqual(zhMain.items.map(\.title), expectedSectionKeys.map { controller.text($0) })

        // Switch to English and verify full relabeling.
        controller.apply(.chooseLanguage(.en))
        controller.menus.relabel()

        let enMain = try XCTUnwrap(controller.menus.mainMenuBar)
        XCTAssertEqual(enMain.items.map(\.title), expectedSectionKeys.map { controller.text($0) })

        // Verify the compiled source string catalog provides exact zh-Hans and en titles for all 7 menus.
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let catalogData = try Data(contentsOf: repoRoot.appendingPathComponent("WeavePivot/Resources/Localizable.xcstrings"))
        let catalogJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: catalogData) as? [String: Any])
        let catalogStrings = try XCTUnwrap(catalogJSON["strings"] as? [String: [String: Any]])
        func catalogValue(key: String, lang: String) -> String? {
            let localizations = catalogStrings[key]?["localizations"] as? [String: Any]
            let entry = localizations?[lang] as? [String: Any]
            let unit = entry?["stringUnit"] as? [String: Any]
            return unit?["value"] as? String
        }
        XCTAssertEqual(
            expectedSectionKeys.compactMap { catalogValue(key: $0, lang: "zh-Hans") },
            ["织枢", "文件", "编辑", "视图", "工具", "窗口", "帮助"]
        )
        XCTAssertEqual(
            expectedSectionKeys.compactMap { catalogValue(key: $0, lang: "en") },
            ["WeavePivot", "File", "Edit", "View", "Tools", "Window", "Help"]
        )

        // App menu essentials & standard system registration.
        let appMenu = try XCTUnwrap(controller.menus.mainMenuSection(.app))
        XCTAssertEqual(appMenu.items.first { $0.identifier?.rawValue == "menubar.app.settings" }?.keyEquivalent, ",")
        XCTAssertEqual(appMenu.items.first { $0.identifier?.rawValue == "menubar.app.hide" }?.keyEquivalent, "h")
        XCTAssertEqual(appMenu.items.first { $0.identifier?.rawValue == "menubar.app.quit" }?.keyEquivalent, "q")
        XCTAssertNotNil(appMenu.items.first { $0.identifier?.rawValue == "menubar.app.services" }?.submenu)

        // Mist Shield checkmark tracks live state on menuNeedsUpdate.
        let mistItem = try XCTUnwrap(appMenu.items.first { $0.identifier?.rawValue == "menubar.app.toggleMist" })
        XCTAssertEqual(mistItem.state, .off)
        controller.clipboardStore.setMistEnabled(true)
        controller.menus.menuNeedsUpdate(appMenu)
        XCTAssertEqual(mistItem.state, .on)
        controller.clipboardStore.setMistEnabled(false)
        controller.menus.menuNeedsUpdate(appMenu)
        XCTAssertEqual(mistItem.state, .off)

        // File menu essentials.
        let fileMenu = try XCTUnwrap(controller.menus.mainMenuSection(.file))
        XCTAssertEqual(fileMenu.items.first { $0.identifier?.rawValue == "menubar.file.openHub" }?.keyEquivalent, "o")
        XCTAssertEqual(fileMenu.items.first { $0.identifier?.rawValue == "menubar.file.closeWindow" }?.keyEquivalent, "w")

        // Edit menu standard shortcuts without conflicting ⌘F.
        let editMenu = try XCTUnwrap(controller.menus.mainMenuSection(.edit))
        XCTAssertEqual(editMenu.items.first { $0.identifier?.rawValue == "menubar.edit.undo" }?.keyEquivalent, "z")
        XCTAssertEqual(editMenu.items.first { $0.identifier?.rawValue == "menubar.edit.copy" }?.keyEquivalent, "c")
        XCTAssertEqual(editMenu.items.first { $0.identifier?.rawValue == "menubar.edit.paste" }?.keyEquivalent, "v")
        XCTAssertEqual(editMenu.items.first { $0.identifier?.rawValue == "menubar.edit.selectAll" }?.keyEquivalent, "a")
        XCTAssertNil(editMenu.items.first { $0.keyEquivalent == "f" }, "Edit menu must not bind ⌘F and collide with Hub local search")

        // View menu workspace tabs & Island/Weft triggers.
        let viewMenu = try XCTUnwrap(controller.menus.mainMenuSection(.view))
        XCTAssertEqual(viewMenu.items.first { $0.identifier?.rawValue == "menubar.view.tab.desk" }?.keyEquivalent, "1")
        XCTAssertNotNil(viewMenu.items.first { $0.identifier?.rawValue == "menubar.view.toggleIsland" })
        XCTAssertNotNil(viewMenu.items.first { $0.identifier?.rawValue == "menubar.view.toggleWeft" })
        XCTAssertEqual(viewMenu.items.first { $0.identifier?.rawValue == "menubar.view.fullScreen" }?.keyEquivalent, "f")

        // Tools menu contains capture suite & clipboard controls.
        let toolsMenu = try XCTUnwrap(controller.menus.mainMenuSection(.tools))
        let regionItem = try XCTUnwrap(toolsMenu.items.first { $0.identifier?.rawValue == ShellMenuAction.captureRegion.rawValue })
        XCTAssertEqual(regionItem.keyEquivalent, "6")
        XCTAssertEqual(regionItem.keyEquivalentModifierMask, [.shift, .command])
        XCTAssertNotNil(toolsMenu.items.first { $0.identifier?.rawValue == ShellMenuAction.openClipboard.rawValue })

        // Window & Help menus populated and wired cleanly.
        let windowMenu = try XCTUnwrap(controller.menus.mainMenuSection(.window))
        XCTAssertEqual(windowMenu.items.first { $0.identifier?.rawValue == "menubar.window.minimize" }?.keyEquivalent, "m")
        XCTAssertNotNil(windowMenu.items.first { $0.identifier?.rawValue == "menubar.window.bringAllToFront" })

        let helpMenu = try XCTUnwrap(controller.menus.mainMenuSection(.help))
        XCTAssertNotNil(helpMenu.items.first { $0.identifier?.rawValue == "menubar.help.shortcuts" })
        XCTAssertNotNil(helpMenu.items.first { $0.identifier?.rawValue == "menubar.help.copyDiagnostics" })
        XCTAssertNotNil(helpMenu.items.first { $0.identifier?.rawValue == "menubar.help.revealDataDir" })

        // Status menu smoke-harness compatibility remains 100% preserved.
        XCTAssertNotNil(controller.menus.item(.toggleIsland))
        XCTAssertEqual(controller.menus.item(.captureRegion)?.keyEquivalent, "6")
        XCTAssertEqual(controller.menus.item(.captureRegion)?.keyEquivalentModifierMask, [.shift, .command])
        XCTAssertEqual(controller.menus.item(.settings)?.keyEquivalent, ",")
        XCTAssertEqual(controller.menus.item(.quit)?.keyEquivalent, "q")
    }
}
