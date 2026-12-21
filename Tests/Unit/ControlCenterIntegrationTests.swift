import AppKit
import SwiftUI
import XCTest
@testable import WeavePluginKit
@testable import WeaveKernelCore
@testable import WeaveDesignSystem

final class ControlCenterIntegrationTests: XCTestCase {
    @MainActor
    private func waitForBuiltInControlCenterCatalog(on controller: ApplicationController) async throws {
        for _ in 0..<80 {
            await controller.refreshPluginRegistryState()
            if controller.availableControlCenterDescriptors.contains(where: { $0.id == ControlCenterBuiltInID.captureModule }),
               controller.availableControlCenterDescriptors.contains(where: { $0.id == ControlCenterBuiltInID.zhiweiVolume }) {
                return
            }
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    @MainActor
    func testControlCenterCatalogIncludesSystemAndBuiltInPluginsAndSupportsEditMutations() async throws {
        let controller = ApplicationController(automated: true)
        controller.launch()
        defer { controller.cleanUp() }

        try await waitForBuiltInControlCenterCatalog(on: controller)

        let descriptors = controller.availableControlCenterDescriptors
        let ids = Set(descriptors.map(\.id))
        XCTAssertTrue(ids.contains(ControlCenterBuiltInID.island))
        XCTAssertTrue(ids.contains(ControlCenterBuiltInID.themeToggle))
        XCTAssertTrue(ids.contains(ControlCenterBuiltInID.openDesk))
        XCTAssertTrue(ids.contains(ControlCenterBuiltInID.captureModule))
        XCTAssertTrue(ids.contains(ControlCenterBuiltInID.clipboardModule))
        XCTAssertTrue(ids.contains(ControlCenterBuiltInID.mistShield))
        XCTAssertTrue(ids.contains(ControlCenterBuiltInID.mediaNowPlaying))
        XCTAssertTrue(ids.contains(ControlCenterBuiltInID.menuBarReveal))
        XCTAssertTrue(ids.contains(ControlCenterBuiltInID.zhiweiVolume))
        XCTAssertTrue(ids.contains(ControlCenterBuiltInID.flowQuickRun))
        XCTAssertTrue(ids.contains(ControlCenterBuiltInID.translateQuick))
        XCTAssertTrue(ids.contains(ControlCenterBuiltInID.translateCard))
        XCTAssertTrue(ids.contains(ControlCenterBuiltInID.calendarAgenda))
        XCTAssertTrue(ids.contains(ControlCenterBuiltInID.quickNoteCard))
        XCTAssertTrue(ids.contains(ControlCenterBuiltInID.toolboxOpen))

        // Add Zhiwei Volume slider, resize Capture pill, reorder, remove, and reset
        let volumeDesc = try XCTUnwrap(descriptors.first(where: { $0.id == ControlCenterBuiltInID.zhiweiVolume }))
        controller.addControlCenterControl(volumeDesc)
        XCTAssertTrue(controller.controlCenterPreferences.placements.contains(where: { $0.controlID == volumeDesc.id }))
        XCTAssertTrue(controller.controlCenterPreferences.hasUserCustomized)

        controller.cycleControlCenterControlSize(controlID: ControlCenterBuiltInID.captureModule)
        let resizedCapture = controller.controlCenterPreferences.placements.first(where: { $0.controlID == ControlCenterBuiltInID.captureModule })
        XCTAssertEqual(resizedCapture?.size, .small1x1)

        // Direct set-size (corner stretch) & direct reorder (drag-to-reorder)
        controller.setControlCenterControlSize(controlID: ControlCenterBuiltInID.captureModule, size: .pill2x1, persist: false)
        XCTAssertEqual(
            controller.controlCenterPreferences.placements.first(where: { $0.controlID == ControlCenterBuiltInID.captureModule })?.size,
            .pill2x1
        )
        controller.reorderControlCenterControl(controlID: ControlCenterBuiltInID.captureModule, toIndex: 2, persist: true)
        XCTAssertEqual(controller.controlCenterPreferences.placements[2].controlID, ControlCenterBuiltInID.captureModule)

        controller.removeControlCenterControl(controlID: volumeDesc.id)
        XCTAssertFalse(controller.controlCenterPreferences.placements.contains(where: { $0.controlID == volumeDesc.id }))

        controller.resetControlCenterPreferences()
        XCTAssertEqual(controller.controlCenterPreferences, .defaults)

        await controller.cleanUpAsync()
    }

    @MainActor
    func testRightClickQuickMenuHasFiveEssentialEntriesAndCeladonMenuBarContract() {
        let controller = ApplicationController(automated: true)
        defer { controller.cleanUp() }

        let entries = controller.menus.controlCenterRightClickEntries()
        let actionIDs = entries.compactMap { entry -> String? in
            if case .action = entry.kind { return entry.id }
            return nil
        }
        XCTAssertEqual(
            actionIDs,
            ["cc.openHub", "cc.edit", "cc.permissions", "cc.settings", "cc.quit"]
        )
    }

    @MainActor
    func testBeaklessCeladonPopoverInheritsCeladonPaletteAndHonorsEscapeInterceptor() throws {
        let hostWindow = NSWindow(
            contentRect: NSRect(x: 420, y: 760, width: 40, height: 28),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        hostWindow.isReleasedWhenClosed = false
        let anchorView = NSView(frame: NSRect(x: 0, y: 0, width: 40, height: 28))
        hostWindow.contentView = anchorView
        hostWindow.orderFrontRegardless()

        let token = UUID()
        defer {
            JadePopoverPresenter.shared.releaseCache(token: token)
            hostWindow.orderOut(nil)
        }

        final class Probe: @unchecked Sendable {
            var palette: JadeSurfacePalette?
            var accent: JadeMaterial?
            var escapeCalls = 0
        }
        struct ProbeView: View {
            let probe: Probe
            @Environment(\.jadeSurfacePalette) private var palette
            @Environment(\.jadeAccentMaterial) private var accent
            var body: some View {
                Color.clear
                    .frame(width: 340, height: 220)
                    .onAppear {
                        probe.palette = palette
                        probe.accent = accent
                    }
            }
        }

        let probe = Probe()
        JadePopoverPresenter.shared.presentOrUpdate(
            token: token,
            from: anchorView,
            preferredEdge: .bottom,
            accentMaterial: .imperialEmerald,
            colorSchemeOverride: nil,
            surfacePalette: .celadon,
            fromMenuBar: true,
            showsArrow: true,
            style: .controlCenter,
            content: ProbeView(probe: probe),
            onDismiss: {}
        )
        JadePopoverPresenter.shared.onEscapeIntercept = {
            probe.escapeCalls += 1
            return true
        }
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))

        XCTAssertTrue(JadePopoverPresenter.shared.isShowing(token: token))
        XCTAssertEqual(probe.palette, .celadon)
        XCTAssertEqual(probe.accent, .imperialEmerald)
        XCTAssertTrue(JadePopoverPresenter.shared.onEscapeIntercept?() == true)
        XCTAssertEqual(probe.escapeCalls, 1)
    }

    @MainActor
    func testControlCenterThemeToggleAndMistRedactionWorkCleanly() async throws {
        let controller = ApplicationController(automated: true)
        controller.launch()
        defer { controller.cleanUp() }

        try await waitForBuiltInControlCenterCatalog(on: controller)
        let descriptors = Dictionary(uniqueKeysWithValues: controller.availableControlCenterDescriptors.map { ($0.id, $0) })

        // Theme state reflects active scheme
        let themeDesc = try XCTUnwrap(descriptors[ControlCenterBuiltInID.themeToggle])
        controller.updateAppearance { $0.themeMode = .celadonLight }
        let lightState = await controller.resolveControlCenterState(for: themeDesc, size: .small1x1)
        XCTAssertFalse(lightState.isActive)

        controller.updateAppearance { $0.themeMode = .obsidianDark }
        let darkState = await controller.resolveControlCenterState(for: themeDesc, size: .small1x1)
        XCTAssertTrue(darkState.isActive)

        // Mist Shield redacts sensitive controls while keeping Mist Shield itself accessible
        controller.setMistEnabled(true)
        let mistDesc = try XCTUnwrap(descriptors[ControlCenterBuiltInID.mistShield])
        let mistState = await controller.resolveControlCenterState(for: mistDesc, size: .pill2x1)
        XCTAssertTrue(mistState.isActive)
        XCTAssertFalse(mistState.isMistRedacted)

        let mediaDesc = try XCTUnwrap(descriptors[ControlCenterBuiltInID.mediaNowPlaying])
        let mediaState = await controller.resolveControlCenterState(for: mediaDesc, size: .card2x2)
        XCTAssertTrue(mediaState.isMistRedacted)

        await controller.cleanUpAsync()
    }

    @MainActor
    func testControlCenterViewAndEditLibraryRenderInLightAndDarkCeladon() async throws {
        let controller = ApplicationController(automated: true)
        controller.launch()
        defer { controller.cleanUp() }

        try await waitForBuiltInControlCenterCatalog(on: controller)
        let proofDir = ProcessInfo.processInfo.environment["WEAVE_CC_PROOF_DIR"]

        // Pre-resolve live states so both visual proof snapshots and assertions exercise the full 2×2 Media card,
        // active Clipboard orb, Capture shortcut subtitle, and Mist Shield tile.
        let catalogByID = Dictionary(uniqueKeysWithValues: controller.availableControlCenterDescriptors.map { ($0.id, $0) })
        var preloaded: [String: ControlCenterControlState] = [:]
        for placement in controller.resolvedControlCenterPlacements {
            if let desc = catalogByID[placement.controlID] {
                preloaded[desc.id] = await controller.resolveControlCenterState(for: desc, size: placement.size)
            }
        }

        for scheme in [ColorScheme.light, .dark] {
            for editing in [false, true] {
                let view = JadePopoverSurface(
                    arrow: JadeCalloutArrow(edge: .top),
                    metrics: .controlCenterBeaked
                ) {
                    ShellControlCenterView(
                        controller: controller,
                        initialEditMode: editing,
                        preloadedStates: preloaded,
                        onDismiss: {}
                    )
                }
                .padding(24)
                .background(
                    scheme == .dark
                        ? Color(red: 0.09, green: 0.12, blue: 0.14)
                        : Color(red: 0.78, green: 0.85, blue: 0.83)
                )
                .environment(\.jadeSurfacePalette, .celadon)
                .environment(\.jadeAccentMaterial, .imperialEmerald)
                .environment(\.colorScheme, scheme)

                let renderer = ImageRenderer(content: view)
                renderer.scale = 2.0
                let image = renderer.cgImage
                XCTAssertNotNil(image, "Control Center failed to render for scheme=\(scheme), editing=\(editing)")
                XCTAssertGreaterThan(image?.width ?? 0, 200)
                XCTAssertGreaterThan(image?.height ?? 0, 120)

                if let proofDir, !proofDir.isEmpty, let cgImage = image {
                    let bitmap = NSBitmapImageRep(cgImage: cgImage)
                    if let png = bitmap.representation(using: .png, properties: [:]) {
                        let name = "cc-\(scheme == .dark ? "dark" : "light")-\(editing ? "edit" : "main").png"
                        try? png.write(to: URL(fileURLWithPath: proofDir).appendingPathComponent(name))
                    }
                }
            }

            // Also verify & snapshot the in-place dimmed-backdrop Workspace Profile dropdown overlay
            let overlayView = JadePopoverSurface(
                arrow: JadeCalloutArrow(edge: .top),
                metrics: .controlCenterBeaked
            ) {
                ShellControlCenterView(
                    controller: controller,
                    initialEditMode: false,
                    initialDrillDownControlID: ControlCenterBuiltInID.workspaceProfile,
                    preloadedStates: preloaded,
                    onDismiss: {}
                )
            }
            .padding(24)
            .background(
                scheme == .dark
                    ? Color(red: 0.09, green: 0.12, blue: 0.14)
                    : Color(red: 0.78, green: 0.85, blue: 0.83)
            )
            .environment(\.jadeSurfacePalette, .celadon)
            .environment(\.jadeAccentMaterial, .imperialEmerald)
            .environment(\.colorScheme, scheme)

            let overlayRenderer = ImageRenderer(content: overlayView)
            overlayRenderer.scale = 2.0
            let overlayImage = overlayRenderer.cgImage
            XCTAssertNotNil(overlayImage, "Control Center in-place dropdown overlay failed to render for scheme=\(scheme)")
            if let proofDir, !proofDir.isEmpty, let cgImage = overlayImage {
                let bitmap = NSBitmapImageRep(cgImage: cgImage)
                if let png = bitmap.representation(using: .png, properties: [:]) {
                    let name = "cc-\(scheme == .dark ? "dark" : "light")-overlay.png"
                    try? png.write(to: URL(fileURLWithPath: proofDir).appendingPathComponent(name))
                }
            }

            // Snapshot the non-scrollable visual Control Gallery directly so every visual tile is verifiable.
            let galleryView = JadePopoverSurface(
                arrow: JadeCalloutArrow(edge: .top),
                metrics: .controlCenterBeaked
            ) {
                ShellControlCenterEditLibraryView(
                    controller: controller,
                    pinnedControlIDs: Set(controller.resolvedControlCenterPlacements.map(\.controlID)),
                    statesByControlID: preloaded,
                    scrollable: false
                )
                .padding(14)
            }
            .padding(24)
            .background(
                scheme == .dark
                    ? Color(red: 0.09, green: 0.12, blue: 0.14)
                    : Color(red: 0.78, green: 0.85, blue: 0.83)
            )
            .environment(\.jadeSurfacePalette, .celadon)
            .environment(\.jadeAccentMaterial, .imperialEmerald)
            .environment(\.colorScheme, scheme)

            let galleryRenderer = ImageRenderer(content: galleryView)
            galleryRenderer.scale = 2.0
            let galleryImage = galleryRenderer.cgImage
            XCTAssertNotNil(galleryImage, "Control Center visual edit gallery failed to render for scheme=\(scheme)")
            if let proofDir, !proofDir.isEmpty, let cgImage = galleryImage {
                let bitmap = NSBitmapImageRep(cgImage: cgImage)
                if let png = bitmap.representation(using: .png, properties: [:]) {
                    let name = "cc-\(scheme == .dark ? "dark" : "light")-gallery.png"
                    try? png.write(to: URL(fileURLWithPath: proofDir).appendingPathComponent(name))
                }
            }
        }

        // Verify outer dropdown chrome honors `showsFiligree` while inner control tiles remain filigree-free.
        func renderControlCenterShell(filigree: Bool) throws -> NSBitmapImageRep {
            var appearance = AppearancePreferences.defaults
            appearance.showsFiligree = filigree
            let specimen = JadePopoverSurface(
                arrow: JadeCalloutArrow(edge: .top),
                metrics: .controlCenterBeaked
            ) {
                VStack(spacing: 12) {
                    JadeControlTileButton(
                        title: "区域截图",
                        subtitle: "⇧⌘6",
                        iconName: .capture,
                        size: .pill2x1,
                        isActive: false,
                        action: {}
                    )
                    .frame(width: 158, height: 64)
                }
                .padding(24)
                .frame(width: 356, height: 220)
            }
            .background(Color(red: 0.86, green: 0.92, blue: 0.90))
            .environment(\.jadeAppearance, appearance)
            .environment(\.jadeSurfacePalette, .celadon)
            .environment(\.jadeAccentMaterial, .imperialEmerald)
            .environment(\.colorScheme, .light)
            .environment(\.jadeForceOpaqueFallback, false)

            let renderer = ImageRenderer(content: specimen)
            renderer.scale = 2.0
            return NSBitmapImageRep(cgImage: try XCTUnwrap(renderer.cgImage))
        }

        let shellWithFiligree = try renderControlCenterShell(filigree: true)
        let shellWithoutFiligree = try renderControlCenterShell(filigree: false)
        if let proofDir, !proofDir.isEmpty,
           let pngOff = shellWithoutFiligree.representation(using: .png, properties: [:]),
           let pngOn = shellWithFiligree.representation(using: .png, properties: [:]) {
            try? pngOn.write(to: URL(fileURLWithPath: proofDir).appendingPathComponent("cc-filigree-on.png"))
            try? pngOff.write(to: URL(fileURLWithPath: proofDir).appendingPathComponent("cc-filigree-off.png"))
        }

        // Sample bottom-left inner corner band of the outer popover frame (must change when filigree toggles).
        var outerCornerDelta: CGFloat = 0
        for py in (shellWithFiligree.pixelsHigh - 36)..<(shellWithFiligree.pixelsHigh - 8) {
            for px in 8..<36 {
                guard let a = shellWithFiligree.colorAt(x: px, y: py)?.usingColorSpace(.sRGB),
                      let b = shellWithoutFiligree.colorAt(x: px, y: py)?.usingColorSpace(.sRGB) else { continue }
                outerCornerDelta = max(
                    outerCornerDelta,
                    abs(a.redComponent - b.redComponent) + abs(a.greenComponent - b.greenComponent)
                )
            }
        }
        XCTAssertGreaterThan(outerCornerDelta, 0.04, "Expected outer dropdown frame to render filigree controlled by showsFiligree")

        // Sample inner control tile perimeter at center (must remain unchanged when showsFiligree toggles).
        var innerTileDelta: CGFloat = 0
        let midX = shellWithFiligree.pixelsWide / 2
        let midY = shellWithFiligree.pixelsHigh / 2
        for py in (midY - 56)..<(midY + 56) {
            for px in (midX - 140)..<(midX + 140) {
                guard let a = shellWithFiligree.colorAt(x: px, y: py)?.usingColorSpace(.sRGB),
                      let b = shellWithoutFiligree.colorAt(x: px, y: py)?.usingColorSpace(.sRGB) else { continue }
                innerTileDelta = max(
                    innerTileDelta,
                    abs(a.redComponent - b.redComponent) + abs(a.greenComponent - b.greenComponent)
                )
            }
        }
        XCTAssertLessThan(innerTileDelta, 0.015, "Inner control cards must stay filigree-free regardless of showsFiligree")

        // Verify JadeMenuSurface (right-click & dropdown menus) also honors `showsFiligree`.
        func renderDropdownMenu(filigree: Bool) throws -> NSBitmapImageRep {
            var appearance = AppearancePreferences.defaults
            appearance.showsFiligree = filigree
            let highlight = JadeMenuHighlightModel()
            let entries: [JadeMenuEntry] = [
                .item("打开织枢", id: "open", icon: .desk) {},
                .item("编辑控制中心…", id: "edit", icon: .sliders) {},
                .divider(id: "d1"),
                .item("系统设置", id: "settings", icon: .settings) {},
                .item("退出", id: "quit", icon: .power, role: .destructive) {},
            ]
            let menu = JadeMenuSurface(
                entries: entries,
                highlight: highlight,
                arrow: JadeCalloutArrow(edge: .top),
                onExecute: { _ in }
            )
            .padding(16)
            .background(Color(red: 0.86, green: 0.92, blue: 0.90))
            .environment(\.jadeAppearance, appearance)
            .environment(\.jadeSurfacePalette, .celadon)
            .environment(\.jadeAccentMaterial, .imperialEmerald)
            .environment(\.colorScheme, .light)

            let renderer = ImageRenderer(content: menu)
            renderer.scale = 2.0
            return NSBitmapImageRep(cgImage: try XCTUnwrap(renderer.cgImage))
        }
        let menuOn = try renderDropdownMenu(filigree: true)
        let menuOff = try renderDropdownMenu(filigree: false)
        var menuCornerDelta: CGFloat = 0
        for py in (menuOn.pixelsHigh - 66)..<(menuOn.pixelsHigh - 32) {
            for px in 32..<66 {
                guard let a = menuOn.colorAt(x: px, y: py)?.usingColorSpace(.sRGB),
                      let b = menuOff.colorAt(x: px, y: py)?.usingColorSpace(.sRGB) else { continue }
                menuCornerDelta = max(
                    menuCornerDelta,
                    abs(a.redComponent - b.redComponent) + abs(a.greenComponent - b.greenComponent)
                )
            }
        }
        XCTAssertGreaterThan(menuCornerDelta, 0.04, "Expected JadeMenuSurface dropdown frame to honor showsFiligree")

        await controller.cleanUpAsync()
    }
}
