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
    func testJadeBadgeAndTagPillFormattingAndAccessibility() throws {
        XCTAssertEqual(JadeBadge.formatted(0), "0")
        XCTAssertEqual(JadeBadge.formatted(-5), "0")
        XCTAssertEqual(JadeBadge.formatted(42), "42")
        XCTAssertEqual(JadeBadge.formatted(120, maxCount: 99), "99+")
        XCTAssertEqual(JadeBadge.formatted(1200, maxCount: 999), "999+")
        XCTAssertEqual(JadeBadge.formatted(1200, maxCount: nil), "1200")

        var removed = false
        let view = HStack(spacing: 8) {
            JadeBadge(count: 18, style: .subtle)
            JadeBadge(count: 128, style: .selected, maxCount: 99)
            JadeBadge(count: 3, style: .accent, material: .cinnabarRed)
            JadeTagPill(title: "设计素材", icon: .tag, emphasis: .soft) {
                removed = true
            }
        }
        .padding(14)

        let window = makeHostWindow(content: view, size: NSSize(width: 340, height: 64))
        defer { window.orderOut(nil) }
        let host = try XCTUnwrap(window.contentView)
        let all = elements(in: host)

        XCTAssertNotNil(all.first { $0.accessibilityLabel?() == "18" })
        XCTAssertNotNil(all.first { $0.accessibilityLabel?() == "99+" })

        let removeButton = try XCTUnwrap(all.first { $0.accessibilityRole?() == .button && ($0.accessibilityLabel?() ?? "") == "设计素材" })
        XCTAssertEqual(removeButton.accessibilityPerformPress?(), true)
        XCTAssertTrue(removed)
    }

    func testFullHeightSidebarRailWrapsNativeTrafficLightsAtMinAndDefaultSizes() throws {
        _ = NSApplication.shared
        for sidebarWidth in [JadeLayout.sidebarWidth, JadeLayout.compactSidebarWidth] {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: JadeLayout.windowDefaultWidth, height: JadeLayout.windowDefaultHeight),
                styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            window.isReleasedWhenClosed = false
            window.applyJadeTitlebar(toolbarIdentifier: "WeavePivotHubTitlebar")
            let content = ZStack(alignment: .leading) {
                JadeWallpaper().ignoresSafeArea()
                ZStack(alignment: .leading) {
                    Color.clear
                        .jadeSurface(.floatingGlass, radius: 23)
                        .frame(width: sidebarWidth)
                        .padding([.leading, .vertical], JadeLayout.windowInset)
                        .accessibilityElement()
                        .accessibilityIdentifier("sidebar-glass-rail")
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .ignoresSafeArea()

                HStack(spacing: 11) {
                    Color.clear
                        .frame(width: sidebarWidth)
                    Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .padding(JadeLayout.windowInset)
                .ignoresSafeArea(.container, edges: .top)
            }

            let hosting = NSHostingController(rootView: content.environment(\.accessibilityEnabled, true))
            hosting.sizingOptions = []
            window.contentViewController = hosting
            defer { window.orderOut(nil) }

            XCTAssertNotNil(window.toolbar)
            XCTAssertEqual(window.toolbar?.items.count, 0)
            XCTAssertEqual(window.toolbarStyle, .unified)
            XCTAssertEqual(window.titlebarSeparatorStyle, .none)

            for size in [
                NSSize(width: JadeLayout.windowMinWidth, height: JadeLayout.windowMinHeight),
                NSSize(width: JadeLayout.windowDefaultWidth, height: JadeLayout.windowDefaultHeight)
            ] {
                window.setFrame(NSRect(origin: window.frame.origin, size: size), display: false)
                window.orderBack(nil)
                window.contentView?.layoutSubtreeIfNeeded()
                window.displayIfNeeded()

                let host = try XCTUnwrap(window.contentView)
                let contentElements = elements(in: host)
                let railElement = try XCTUnwrap(contentElements.first { $0.accessibilityIdentifier?() == "sidebar-glass-rail" })
                let railScreen = try XCTUnwrap(railElement.accessibilityFrame?())
                let railInWindow = CGRect(
                    x: railScreen.minX - window.frame.minX,
                    y: railScreen.minY - window.frame.minY,
                    width: railScreen.width,
                    height: railScreen.height
                )
                XCTAssertEqual(railInWindow.minX, JadeLayout.windowInset, accuracy: 1.5)
                XCTAssertEqual(railInWindow.minY, JadeLayout.windowInset, accuracy: 1.5)
                XCTAssertEqual(railInWindow.width, sidebarWidth, accuracy: 1.5)
                XCTAssertEqual(railInWindow.height, host.bounds.height - 2 * JadeLayout.windowInset, accuracy: 1.5)

                let filigreeInset: CGFloat = 4.5
                let filigreeInnerRect = railInWindow.insetBy(dx: filigreeInset, dy: filigreeInset)
                for type: NSWindow.ButtonType in [.closeButton, .miniaturizeButton, .zoomButton] {
                    let button = try XCTUnwrap(window.standardWindowButton(type))
                    XCTAssertFalse(button.isHidden)
                    XCTAssertEqual(button.alphaValue, 1.0, accuracy: 0.001)
                    XCTAssertTrue(button.isAccessibilityElement())
                    let frameInWindow = button.convert(button.bounds, to: nil)
                    XCTAssertFalse(frameInWindow.isEmpty)
                    XCTAssertTrue(
                        railInWindow.contains(frameInWindow),
                        "Native traffic light \(type.rawValue) \(frameInWindow) outside sidebar rail \(railInWindow) (width=\(sidebarWidth))"
                    )
                    XCTAssertTrue(
                        filigreeInnerRect.contains(frameInWindow),
                        "Native traffic light \(type.rawValue) \(frameInWindow) overlaps sidebar filigree inset \(filigreeInnerRect) (width=\(sidebarWidth))"
                    )
                }

                if sidebarWidth == JadeLayout.sidebarWidth,
                   size.width == JadeLayout.windowDefaultWidth,
                   let outputDir = ProcessInfo.processInfo.environment["JADE_RENDER_PROOF_DIR"], !outputDir.isEmpty,
                   let themeFrame = window.contentView?.superview {
                    let cropRect = NSRect(x: 0, y: themeFrame.bounds.height - 260, width: 320, height: 260)
                    if let rep = themeFrame.bitmapImageRepForCachingDisplay(in: cropRect) {
                        themeFrame.cacheDisplay(in: cropRect, to: rep)
                        if let cgImage = rep.cgImage {
                            let dirURL = URL(fileURLWithPath: outputDir, isDirectory: true)
                            try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
                            try savePNG(cgImage, to: dirURL.appendingPathComponent("live-sidebar-rail.png"))
                        }
                    }
                }
            }
        }

        // Verify live custom Jade top bar + NSTextField search capsule render cleanly (no double magnifying glass).
        if let outputDir = ProcessInfo.processInfo.environment["JADE_RENDER_PROOF_DIR"], !outputDir.isEmpty {
            let barView = ZStack {
                JadeWallpaper()
                HStack(spacing: 10) {
                    Spacer(minLength: 0)
                    JadeIconGroup {
                        JadeIconButton(icon: .mistVeil, title: "雾隐遮罩", size: 32, standAlone: false) {}
                        JadeIconButton(icon: .workspaceProfiles, title: "工作区场景", size: 32, standAlone: false) {}
                        JadeIconButton(icon: .profile, title: "关于", size: 32, standAlone: false) {}
                    }
                    ShellWorkspaceSearchField(
                        prompt: "搜索剪贴板历史...",
                        clearLabel: "清除",
                        text: .constant(""),
                        focusRequest: 0
                    )
                    .frame(width: 268, height: 36)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
            .frame(width: 520, height: 64)
            .environment(\.jadeAccentMaterial, .imperialEmerald)
            .environment(\.colorScheme, .light)

            let barWindow = makeHostWindow(content: barView, size: NSSize(width: 520, height: 64))
            defer { barWindow.orderOut(nil) }
            barWindow.contentView?.layoutSubtreeIfNeeded()
            barWindow.displayIfNeeded()
            if let contentView = barWindow.contentView,
               let rep = contentView.bitmapImageRepForCachingDisplay(in: contentView.bounds) {
                contentView.cacheDisplay(in: contentView.bounds, to: rep)
                if let cgImage = rep.cgImage {
                    let dirURL = URL(fileURLWithPath: outputDir, isDirectory: true)
                    try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
                    try savePNG(cgImage, to: dirURL.appendingPathComponent("live-custom-topbar.png"))
                }
            }
        }
    }

    func testApplyJadeTitlebarAndPortalSyncPreserveNativeTrafficLights() throws {
        _ = NSApplication.shared
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 180),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentViewController = JadePortalHostingContainerController(rootView: Color.clear)
        window.applyJadeTitlebar(toolbarIdentifier: "WeavePivotTestTitlebar")
        defer { window.orderOut(nil) }

        XCTAssertTrue(window.styleMask.contains(.fullSizeContentView))
        XCTAssertTrue(window.titlebarAppearsTransparent)
        XCTAssertEqual(window.titleVisibility, .hidden)
        XCTAssertEqual(window.toolbar?.identifier, "WeavePivotTestTitlebar")
        XCTAssertEqual(window.toolbar?.items.count, 0)
        XCTAssertEqual(window.toolbarStyle, .unified)
        XCTAssertEqual(window.titlebarSeparatorStyle, .none)

        let buttonTypes: [NSWindow.ButtonType] = [.closeButton, .miniaturizeButton, .zoomButton]
        for type in buttonTypes {
            let button = try XCTUnwrap(window.standardWindowButton(type))
            XCTAssertFalse(button.isHidden)
            XCTAssertEqual(button.alphaValue, 1.0, accuracy: 0.001)
            XCTAssertTrue(button.isAccessibilityElement())
        }

        // Portal pre-parking hides traffic lights via alphaValue (preventing floating dots mid-flight)
        // without mutating `isHidden`, and immediate cancellation restores full opacity.
        let coordinator = JadeWindowPortalCoordinator()
        coordinator.preparkHiddenWindow(window)
        for type in buttonTypes {
            let button = try XCTUnwrap(window.standardWindowButton(type))
            XCTAssertFalse(button.isHidden)
            XCTAssertEqual(button.alphaValue, 0.0, accuracy: 0.001)
        }

        coordinator.cancelImmediate(for: window)
        for type in buttonTypes {
            let button = try XCTUnwrap(window.standardWindowButton(type))
            XCTAssertFalse(button.isHidden)
            XCTAssertEqual(button.alphaValue, 1.0, accuracy: 0.001)
        }
    }

    func testJadeSurfaceTiersRenderInStandardAndOpaqueFallbackModes() throws {
        let showcase = JadeComponentShowcaseView()
        let normalImage = try XCTUnwrap(
            renderInteractiveViewCGImage(showcase, size: CGSize(width: 960, height: 560), scale: 2)
        )
        XCTAssertEqual(normalImage.width, 1920)
        XCTAssertEqual(normalImage.height, 1120)

        let fallbackImage = try XCTUnwrap(
            renderInteractiveViewCGImage(
                showcase.environment(\.jadeForceOpaqueFallback, true),
                size: CGSize(width: 960, height: 560),
                scale: 2
            )
        )
        XCTAssertEqual(fallbackImage.width, 1920)
        XCTAssertEqual(fallbackImage.height, 1120)

        if let outputDir = ProcessInfo.processInfo.environment["JADE_RENDER_PROOF_DIR"], !outputDir.isEmpty {
            let dirURL = URL(fileURLWithPath: outputDir, isDirectory: true)
            try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
            try savePNG(normalImage, to: dirURL.appendingPathComponent("prod-component-showcase.png"))
            try savePNG(fallbackImage, to: dirURL.appendingPathComponent("prod-component-showcase-fallback.png"))
        }
    }

    /// Regression for `F-01` (`CMT-22`): Dark Mode + Reduce Transparency must never white-out Jade surfaces or OFF switches
    /// via zero-opacity `.shadow(.inner(...))` fills on macOS 27 SwiftUI.
    func testDarkReduceTransparencyNeverRendersPureWhiteSurfaces() throws {
        func centerLuminance<V: View>(of view: V, size: CGSize = CGSize(width: 120, height: 60)) throws -> (r: UInt8, g: UInt8, b: UInt8) {
            let renderer = ImageRenderer(
                content: view
                    .frame(width: size.width, height: size.height)
                    .environment(\.colorScheme, .dark)
                    .environment(\.jadeForceOpaqueFallback, true)
            )
            renderer.scale = 1
            let cg = try XCTUnwrap(renderer.cgImage)
            let rgba = try XCTUnwrap(
                CapturePrecisionInstrumentEngine.sampleRGBA(in: cg, normalizedPoint: CGPoint(x: 0.5, y: 0.5))
            )
            return (rgba.red, rgba.green, rgba.blue)
        }

        for tier in [JadeSurfaceTier.shell, .card, .inset] {
            let px = try centerLuminance(of: Color.clear.jadeSurface(tier, radius: 16))
            XCTAssertLessThan(
                max(px.r, px.g, px.b), 95,
                "Dark + Reduce Transparency \(tier) surface must remain dark obsidian, got RGB(\(px.r),\(px.g),\(px.b))"
            )
        }

        let offSwitch = Toggle("", isOn: .constant(false))
            .toggleStyle(.jadeSwitch)
            .labelsHidden()
        let switchCG = try XCTUnwrap(
            renderInteractiveViewCGImage(
                offSwitch
                    .padding(8)
                    .frame(width: 62, height: 42)
                    .background(Color.black)
                    .environment(\.colorScheme, .dark)
                    .environment(\.jadeForceOpaqueFallback, true),
                size: CGSize(width: 62, height: 42),
                scale: 1
            )
        )
        // Sample the right half of the OFF switch track (away from the left-side thumb)
        let trackPx = try XCTUnwrap(
            CapturePrecisionInstrumentEngine.sampleRGBA(in: switchCG, normalizedPoint: CGPoint(x: 0.68, y: 0.5))
        )
        XCTAssertLessThan(
            max(trackPx.red, trackPx.green, trackPx.blue), 110,
            "Dark + Reduce Transparency OFF JadeSwitch track must not blow out to white, got RGB(\(trackPx.red),\(trackPx.green),\(trackPx.blue))"
        )
    }

    // MARK: - 4. Production Hub Views Live Mounting & Render Proof Verification

    func testDeskQuickPreviewButtonOpensSystemQuickLookAndHonorsMist() async throws {
        _ = NSApplication.shared
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("weave-desk-quicklook-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let repository = try SQLiteAssetRepository(
            mode: .persistent(databaseURL: directory.appendingPathComponent("library.sqlite")),
            blobStore: ManagedBlobStore(mode: .persistent(rootURL: directory.appendingPathComponent("blobs")))
        )
        let preview = ClipboardQuickLookController(stagingDirectory: directory.appendingPathComponent("previews"))
        defer { preview.cleanUpStagedFiles() }
        let store = DeskStore(repository: repository, taskEngine: TaskEngine(), quickLookController: preview)
        let contents = Data("Desk Quick Look regression fixture".utf8)
        let asset = WeaveAsset(
            kind: .text,
            scopes: [.deskResident],
            payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "txt"),
            contentFingerprint: "desk-quicklook-fixture",
            byteCount: Int64(contents.count)
        )

        do {
            _ = try await repository.publishManagedAssets([
                .init(asset: asset, title: "Desk Preview", searchText: "Desk Preview", blobData: contents)
            ])
            await store.reload()
            store.selection.selectSingle(asset.id)
            let window = makeHostWindow(
                content: DeskHubView(store: store, localize: { $0 }),
                size: NSSize(width: 1220, height: 820)
            )
            defer { window.orderOut(nil) }
            let host = try XCTUnwrap(window.contentView)
            let button = try XCTUnwrap(elements(in: host).first {
                ($0.accessibilityLabel?() ?? $0.accessibilityTitle?()) == "desk.action.preview"
            })

            let panel = try XCTUnwrap(QLPreviewPanel.shared())
            panel.orderOut(nil)
            _ = button.accessibilityPerformPress?()
            for _ in 0..<100 {
                if panel.isVisible { break }
                try await Task.sleep(for: .milliseconds(20))
            }
            XCTAssertTrue(panel.isVisible, "The Desk footer action must open the system Quick Look panel")
            XCTAssertNil(window.attachedSheet, "A successful Quick Look preview must not present a custom sheet")
            XCTAssertTrue(panel.dataSource === preview)
            let item = try XCTUnwrap(preview.previewPanel(panel, previewItemAt: 0))
            let url = try XCTUnwrap(item.previewItemURL)
            XCTAssertEqual(try Data(contentsOf: url), contents, "Preview must read from the Desk repository")

            _ = button.accessibilityPerformPress?()
            for _ in 0..<100 {
                if !panel.isVisible { break }
                try await Task.sleep(for: .milliseconds(20))
            }
            XCTAssertFalse(panel.isVisible, "Repeating the preview action must close the same item")

            let reopened = await store.previewWithQuickLook(asset)
            XCTAssertTrue(reopened)
            XCTAssertTrue(panel.isVisible)
            store.setMistEnabled(true)
            for _ in 0..<100 {
                if !panel.isVisible { break }
                try await Task.sleep(for: .milliseconds(20))
            }
            XCTAssertFalse(panel.isVisible)
            XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
            let openedWhileMasked = await store.previewWithQuickLook(asset)
            XCTAssertFalse(openedWhileMasked)
            XCTAssertNil(window.attachedSheet)
            preview.cleanUpStagedFiles()
            await repository.close()
        } catch {
            preview.cleanUpStagedFiles()
            await repository.close()
            throw error
        }
    }

    func testDeskAndClipboardOpenWindowActionsRouteTheSelectedAsset() async throws {
        let repository = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let asset = WeaveAsset(
            kind: .text,
            scopes: [.deskResident, .clipboardHistory],
            payloadLocation: .inlineText("Independent asset window fixture"),
            contentFingerprint: "asset-window-route-fixture"
        )
        try await repository.upsert(asset)

        let desk = DeskStore(repository: repository, taskEngine: TaskEngine())
        let clipboard = ClipboardStore(repository: repository, broker: PasteboardBroker(board: board))
        await desk.reload()
        await clipboard.reload()
        desk.selection.selectSingle(asset.id)
        QLPreviewPanel.shared()?.orderOut(nil)

        var openedDeskID: UUID?
        var openedClipboardID: UUID?
        let deskWindow = makeHostWindow(
            content: DeskHubView(store: desk, localize: { $0 }, onOpenAssetWindow: { openedDeskID = $0.id }),
            size: NSSize(width: 1220, height: 820)
        )
        defer { deskWindow.orderOut(nil) }
        let clipboardWindow = makeHostWindow(
            content: ClipboardHubView(store: clipboard, onOpenAssetWindow: { openedClipboardID = $0.id }, localize: { $0 }),
            size: NSSize(width: 1220, height: 820)
        )
        defer { clipboardWindow.orderOut(nil) }

        for window in [deskWindow, clipboardWindow] {
            let host = try XCTUnwrap(window.contentView)
            let button = try XCTUnwrap(elements(in: host).first {
                ($0.accessibilityLabel?() ?? $0.accessibilityTitle?()) == "detail.action.openWindow"
            })
            _ = button.accessibilityPerformPress?()
            XCTAssertNil(window.attachedSheet)
        }
        XCTAssertEqual(openedDeskID, asset.id)
        XCTAssertEqual(openedClipboardID, asset.id)
        XCTAssertFalse(QLPreviewPanel.shared()?.isVisible == true)
    }

    func testClipboardListAndGridLoadSourceFileThumbnails() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let files = [
            (name: "sync.ts", source: """
            export const ready = true;
            export async function sync() {
                return "TypeScript fixture";
            }
            """),
            (name: "bootstrap.go", source: """
            package main

            import "fmt"
            func main() {
                fmt.Println("Go fixture")
            }
            """)
        ]
        let repository = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let assets = try files.map { fixture in
            let url = directory.appendingPathComponent(fixture.name)
            try fixture.source.write(to: url, atomically: true, encoding: .utf8)
            return WeaveAsset(
                kind: .file,
                scopes: [.clipboardHistory],
                payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: url.path),
                contentFingerprint: fixture.name,
                byteCount: Int64(fixture.source.utf8.count)
            )
        }
        for asset in assets {
            _ = try await repository.upsert(asset)
        }

        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let localize: @MainActor @Sendable (String) -> String = { ShellL10n.text($0, language: .zhHans) }
        for mode in [CollectionViewMode.list, .grid] {
            // Each presentation must request both rows from an empty thumbnail cache.
            let store = ClipboardStore(
                repository: repository,
                broker: PasteboardBroker(board: board),
                thumbnailService: ThumbnailService(mode: .memoryOnly),
                localize: localize
            )
            store.viewMode = mode
            await store.reload()
            XCTAssertEqual(Set(store.items.map(\.id)), Set(assets.map(\.id)))
            XCTAssertTrue(store.thumbnails.isEmpty)

            let window = makeHostWindow(
                content: ZStack {
                    JadeWallpaper()
                    ClipboardHubView(store: store, localize: localize).padding(12)
                }
                .environment(\.colorScheme, .light)
                .transaction { $0.disablesAnimations = true },
                size: NSSize(width: 1240, height: 690)
            )
            defer { window.orderOut(nil) }
            let host = try XCTUnwrap(window.contentView)
            for _ in 0..<120 {
                if assets.allSatisfy({ store.thumbnails[$0.id] != nil }) { break }
                try await Task.sleep(for: .milliseconds(20))
            }

            let renderedThumbnails = try assets.map { asset in
                let thumbnail = try XCTUnwrap(
                    store.thumbnails[asset.id],
                    "Missing \(asset.preferredDisplayTitle) thumbnail in \(mode)"
                )
                let bitmap = try XCTUnwrap(thumbnail.representations.first as? NSBitmapImageRep)
                XCTAssertGreaterThan(bitmap.pixelsWide, 64)
                XCTAssertEqual(Double(bitmap.pixelsHigh) / Double(bitmap.pixelsWide), 0.70, accuracy: 0.02)
                return try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            }
            XCTAssertNotEqual(renderedThumbnails[0], renderedThumbnails[1], "Distinct source files must produce distinct previews")

            if let path = ProcessInfo.processInfo.environment["JADE_RENDER_PROOF_DIR"], !path.isEmpty {
                let outputDirectory = URL(fileURLWithPath: path, isDirectory: true)
                try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
                try await Task.sleep(for: .milliseconds(100))
                host.layoutSubtreeIfNeeded()
                window.displayIfNeeded()
                let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                host.cacheDisplay(in: host.bounds, to: bitmap)
                let suffix = mode == .list ? "list" : "grid"
                try savePNG(try XCTUnwrap(bitmap.cgImage), to: outputDirectory.appendingPathComponent("clipboard-source-\(suffix).png"))
            }
        }
    }

    func testSingleExternalFileWindowShowsSourceOrEmbeddedPreview() async throws {
        _ = NSApplication.shared
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let sourceURL = directory.appendingPathComponent("sync.ts")
        let documentURL = directory.appendingPathComponent("Project notes.txt")
        let missingURL = directory.appendingPathComponent("Moved file.go")
        let source = """
        import { readFile } from "node:fs/promises";

        interface Snapshot {
        \tpath: string;
        \tbytes: number;
        }

        // 仅用于本地的预览样例
        export async function sync(path: string): Promise<Snapshot> {
        \tconst data = await readFile(path);
        \treturn { path, bytes: data.length };
        }

        const DEFAULT_PATH = "snapshot.json";

        """
        let document = "Synthetic document for Quick Look.\n"
        try source.write(to: sourceURL, atomically: true, encoding: .utf8)
        try document.write(to: documentURL, atomically: true, encoding: .utf8)

        let clipboardRepository = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let deskRepository = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let controller = ApplicationController(automated: true)
        controller.currentUserSettings.appearance.themeMode = .celadonLight
        controller.clipboardStore = ClipboardStore(repository: clipboardRepository, broker: PasteboardBroker(board: board))
        controller.deskStore = DeskStore(repository: deskRepository, taskEngine: controller.taskEngine)
        defer { controller.assetWindows.closeAll() }

        func fileAsset(_ url: URL, scope: RetentionScope) -> WeaveAsset {
            WeaveAsset(
                kind: .file,
                scopes: [scope],
                payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: url.path),
                contentFingerprint: url.lastPathComponent,
                customAlias: url.lastPathComponent
            )
        }

        func waitFor<T>(_ value: () -> T?, file: StaticString = #filePath, line: UInt = #line) async throws -> T {
            for _ in 0..<100 {
                if let result = value() { return result }
                try await Task.sleep(for: .milliseconds(20))
            }
            return try XCTUnwrap(value(), file: file, line: line)
        }

        func window(for url: URL) -> AssetImageWindow? {
            NSApp.windows.first {
                $0 is AssetImageWindow && $0.isVisible && $0.title == url.lastPathComponent
            } as? AssetImageWindow
        }

        func firstSubview<T: NSView>(_ type: T.Type, in view: NSView) -> T? {
            if let match = view as? T { return match }
            return view.subviews.lazy.compactMap { firstSubview(type, in: $0) }.first
        }

        func capture(_ window: NSWindow, filename: String) throws {
            guard let path = ProcessInfo.processInfo.environment["JADE_RENDER_PROOF_DIR"], !path.isEmpty else { return }
            let output = URL(fileURLWithPath: path, isDirectory: true)
            try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
            let frame = try XCTUnwrap(window.contentView?.superview)
            frame.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            let bitmap = try XCTUnwrap(frame.bitmapImageRepForCachingDisplay(in: frame.bounds))
            frame.cacheDisplay(in: frame.bounds, to: bitmap)
            try savePNG(try XCTUnwrap(bitmap.cgImage), to: output.appendingPathComponent(filename))
        }

        let sourceAsset = fileAsset(sourceURL, scope: .clipboardHistory)
        try await clipboardRepository.upsert(sourceAsset)
        controller.openClipboardAssetWindow(sourceAsset)
        let sourceWindow = try await waitFor { window(for: sourceURL) }
        let sourceHost = try XCTUnwrap(sourceWindow.contentView)
        let textView = try await waitFor { firstSubview(NSTextView.self, in: sourceHost) }
        XCTAssertEqual(textView.string, source)
        XCTAssertFalse(textView.isEditable)
        XCTAssertTrue(textView.isSelectable)
        let font = try XCTUnwrap(textView.font)
        let narrow = NSAttributedString(string: "iiii", attributes: [.font: font]).size().width
        let wide = NSAttributedString(string: "WWWW", attributes: [.font: font]).size().width
        XCTAssertEqual(narrow, wide, accuracy: 0.1)
        sourceHost.layoutSubtreeIfNeeded()
        let sourceScrollView = try XCTUnwrap(textView.enclosingScrollView)
        XCTAssertGreaterThan(sourceScrollView.bounds.height, sourceHost.bounds.height * 0.75)
        XCTAssertNil(firstSubview(QLPreviewView.self, in: sourceHost))
        let storage = try XCTUnwrap(textView.textStorage)
        func color(of token: String) throws -> NSColor {
            let range = (source as NSString).range(of: token)
            return try XCTUnwrap(storage.attribute(.foregroundColor, at: range.location, effectiveRange: nil) as? NSColor)
        }
        let keyword = try color(of: "interface")
        let comment = try color(of: "// 仅用于本地的预览样例")
        let literal = try color(of: "\"snapshot.json\"")
        XCTAssertNotEqual(keyword, comment)
        XCTAssertNotEqual(keyword, literal)
        XCTAssertNotEqual(comment, literal)

        if ProcessInfo.processInfo.environment["JADE_RENDER_PROOF_DIR"] != nil {
            sourceWindow.appearance = NSAppearance(named: .aqua)
            try capture(sourceWindow, filename: "source-bamboo-typescript-light.png")
            controller.currentUserSettings.appearance.themeMode = .obsidianDark
            sourceWindow.appearance = NSAppearance(named: .darkAqua)
            try await Task.sleep(for: .milliseconds(100))
            try capture(sourceWindow, filename: "source-bamboo-typescript-dark.png")
        }

        let documentAsset = fileAsset(documentURL, scope: .deskResident)
        try await deskRepository.upsert(documentAsset)
        controller.openDeskAssetWindow(documentAsset)
        let documentWindow = try await waitFor { window(for: documentURL) }
        let documentHost = try XCTUnwrap(documentWindow.contentView)
        let preview = try await waitFor { firstSubview(QLPreviewView.self, in: documentHost) }
        XCTAssertEqual(preview.previewItem?.previewItemURL.resolvingSymlinksInPath(), documentURL.resolvingSymlinksInPath())
        documentHost.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(preview.bounds.height, documentHost.bounds.height * 0.8)

        let missingAsset = fileAsset(missingURL, scope: .clipboardHistory)
        try await clipboardRepository.upsert(missingAsset)
        controller.openClipboardAssetWindow(missingAsset)
        let missingWindow = try await waitFor { window(for: missingURL) }
        let missingHost = try XCTUnwrap(missingWindow.contentView)
        if ProcessInfo.processInfo.environment["JADE_RENDER_PROOF_DIR"] != nil {
            try await Task.sleep(for: .milliseconds(200))
            try capture(missingWindow, filename: "single-file-unavailable.png")
        }
        XCTAssertNil(firstSubview(QLPreviewView.self, in: missingHost))
        XCTAssertNil(firstSubview(NSTextView.self, in: missingHost))
        XCTAssertEqual(try Data(contentsOf: sourceURL), Data(source.utf8))
        XCTAssertEqual(try Data(contentsOf: documentURL), Data(document.utf8))
        XCTAssertFalse(FileManager.default.fileExists(atPath: missingURL.path))
    }

    func testMultiFileAssetWindowPreviewsAndNavigatesInPlace() async throws {
        _ = NSApplication.shared
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let names = ["First document.txt", "Second image.png", "Third source.ts", "Fourth document.txt"]
        let urls = names.map { directory.appendingPathComponent($0) }
        for url in urls where url.pathExtension == "txt" {
            try "Synthetic bundle preview fixture".write(to: url, atomically: true, encoding: .utf8)
        }
        let bundleSource = "export const label: string = \"Fixture\";\n"
        try bundleSource.write(to: urls[2], atomically: true, encoding: .utf8)
        let imageContext = try XCTUnwrap(CGContext(
            data: nil, width: 180, height: 120, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        imageContext.setFillColor(red: 0.2, green: 0.5, blue: 0.4, alpha: 1)
        imageContext.fill(CGRect(x: 0, y: 0, width: 180, height: 120))
        try savePNG(try XCTUnwrap(imageContext.makeImage()), to: urls[1])

        let repository = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let controller = ApplicationController(automated: true)
        controller.clipboardStore = ClipboardStore(repository: repository, broker: PasteboardBroker(board: board))
        defer { controller.assetWindows.closeAll() }
        let title = "Bundle " + UUID().uuidString
        let asset = WeaveAsset(
            kind: .file,
            scopes: [.clipboardHistory],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: urls[0].path),
            contentFingerprint: title,
            customAlias: title,
            bundledFilePaths: urls.map(\.path)
        )
        try await repository.upsert(asset)
        controller.openClipboardAssetWindow(asset)

        var visibleWindow: AssetImageWindow?
        for _ in 0..<100 {
            visibleWindow = NSApp.windows.first { $0.title == title && $0.isVisible } as? AssetImageWindow
            if visibleWindow != nil { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        let window = try XCTUnwrap(visibleWindow)
        let host = try XCTUnwrap(window.contentView)
        func click(x: CGFloat, y: CGFloat) throws {
            let point = CGPoint(x: x, y: window.frame.height - y)
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                let event = try XCTUnwrap(NSEvent.mouseEvent(
                    with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1
                ))
                window.sendEvent(event)
            }
        }

        func capture(_ name: String) throws {
            guard let path = ProcessInfo.processInfo.environment["JADE_RENDER_PROOF_DIR"],
                  let view = host.superview else { return }
            view.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            let rect = view.bounds
            let image = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: rect))
            view.cacheDisplay(in: rect, to: image)
            try savePNG(try XCTUnwrap(image.cgImage), to: URL(fileURLWithPath: path).appendingPathComponent(name))
        }

        func preview(in view: NSView) -> QLPreviewView? {
            if let preview = view as? QLPreviewView { return preview }
            return view.subviews.lazy.compactMap(preview(in:)).first
        }

        func expectPreview(_ expected: URL?) async throws {
            for _ in 0..<100 {
                if preview(in: host)?.previewItem?.previewItemURL == expected { return }
                try await Task.sleep(for: .milliseconds(20))
            }
            XCTAssertEqual(preview(in: host)?.previewItem?.previewItemURL, expected)
        }

        func imageEditorViewport(in view: NSView) -> NSScrollView? {
            if let scrollView = view as? NSScrollView, scrollView is any AssetImageTextSelectionCopying {
                return scrollView
            }
            return view.subviews.lazy.compactMap(imageEditorViewport(in:)).first
        }

        func sourceText(in view: NSView) -> NSTextView? {
            if let textView = view as? NSTextView, textView.accessibilityIdentifier() == "asset.source.text" {
                return textView
            }
            return view.subviews.lazy.compactMap(sourceText(in:)).first
        }

        func expectSource() async throws {
            for _ in 0..<100 {
                if sourceText(in: host)?.string == bundleSource && preview(in: host) == nil { break }
                try await Task.sleep(for: .milliseconds(20))
            }
            XCTAssertEqual(sourceText(in: host)?.string, bundleSource)
            XCTAssertNil(preview(in: host))
        }

        func sendArrow(_ key: UInt16, character: String) throws {
            let event = try XCTUnwrap(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, characters: character,
                charactersIgnoringModifiers: character, isARepeat: false, keyCode: key
            ))
            window.sendEvent(event)
        }

        try await expectPreview(nil)
        try await Task.sleep(for: .milliseconds(200))
        try capture("bundle-overview.png")
        try click(x: window.frame.midX - window.frame.minX, y: window.frame.height / 2)
        try await expectPreview(urls[0])
        host.layoutSubtreeIfNeeded()
        let documentPreview = try XCTUnwrap(preview(in: host))
        let previewFrame = documentPreview.convert(documentPreview.bounds, to: nil)
        XCTAssertGreaterThan(previewFrame.height, window.frame.height * 0.8)
        XCTAssertLessThan(previewFrame.minY, 32)
        try capture("bundle-detail.png")

        try sendArrow(124, character: "\u{F703}")
        for _ in 0..<100 {
            if imageEditorViewport(in: host) != nil { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertNotNil(imageEditorViewport(in: host))
        try await expectPreview(nil)
        try capture("bundle-image-detail.png")

        try sendArrow(124, character: "\u{F703}")
        try await expectSource()
        try capture("bundle-source-detail.png")
        try sendArrow(124, character: "\u{F703}")
        try await expectPreview(urls[3])
        try sendArrow(124, character: "\u{F703}")
        try await expectPreview(urls[3])
        try sendArrow(123, character: "\u{F702}")
        try await expectSource()

        let detailControlsY = window.frame.height - previewFrame.midY
        try click(x: window.frame.width - 40, y: detailControlsY)
        try await expectPreview(urls[3])
        try click(x: 40, y: detailControlsY)
        try await expectSource()
        try click(x: window.frame.width - 40, y: detailControlsY + 44)
        try await expectPreview(nil)
        for _ in 0..<100 {
            if sourceText(in: host) == nil { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertNil(sourceText(in: host))
        XCTAssertFalse(QLPreviewPanel.sharedPreviewPanelExists() && QLPreviewPanel.shared()?.isVisible == true)
    }

    func testNativeAssetWindowsReadTheirOwnRepositoriesAndCloseForMist() async throws {
        _ = NSApplication.shared
        let deskRepository = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let clipboardRepository = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let controller = ApplicationController(automated: true)
        controller.clipboardStore = ClipboardStore(repository: clipboardRepository, broker: PasteboardBroker(board: board))
        controller.deskStore = DeskStore(repository: deskRepository, taskEngine: controller.taskEngine)
        defer { controller.assetWindows.closeAll() }

        let id = UUID()
        let deskTitle = "Desk image " + id.uuidString
        let clipboardTitle = "Clipboard image " + id.uuidString

        func makeAsset(scope: RetentionScope, title: String, width: Int) throws -> SQLiteAssetRepository.ManagedAssetDraft {
            let context = try XCTUnwrap(CGContext(
                data: nil,
                width: width,
                height: 464,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            context.setFillColor(red: 0.25, green: 0.50, blue: 0.75, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: width, height: 464))
            context.setFillColor(red: 0.73, green: 0.86, blue: 0.77, alpha: 1)
            context.fillEllipse(in: CGRect(x: 60, y: 180, width: 240, height: 240))
            context.setFillColor(red: 0.21, green: 0.40, blue: 0.37, alpha: 1)
            context.fillEllipse(in: CGRect(x: 190, y: -200, width: 720, height: 432))
            let image = try XCTUnwrap(context.makeImage())
            let png = try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
            let asset = WeaveAsset(
                id: id,
                kind: .image,
                scopes: [scope],
                payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "png"),
                contentFingerprint: title,
                byteCount: Int64(png.count),
                customAlias: title
            )
            return .init(asset: asset, title: title, searchText: title, blobData: png)
        }

        let deskDraft = try makeAsset(scope: .deskResident, title: deskTitle, width: 736)
        let clipboardDraft = try makeAsset(scope: .clipboardHistory, title: clipboardTitle, width: 660)
        _ = try await deskRepository.publishManagedAssets([deskDraft])
        _ = try await clipboardRepository.publishManagedAssets([clipboardDraft])
        let deskImage = await AssetWindowController.loadImage(for: deskDraft.asset, repository: deskRepository)
        let clipboardImage = await AssetWindowController.loadImage(for: clipboardDraft.asset, repository: clipboardRepository)
        XCTAssertEqual(deskImage?.pixels.width, 736)
        XCTAssertEqual(clipboardImage?.pixels.width, 660)

        controller.openDeskAssetWindow(deskDraft.asset)
        controller.openClipboardAssetWindow(clipboardDraft.asset)

        var deskWindow: NSWindow?
        var clipboardWindow: NSWindow?
        for _ in 0..<100 {
            deskWindow = NSApp.windows.first { $0.isVisible && $0.title == deskTitle }
            clipboardWindow = NSApp.windows.first { $0.isVisible && $0.title == clipboardTitle }
            if deskWindow != nil && clipboardWindow != nil { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        let visibleDesk = try XCTUnwrap(deskWindow)
        let visibleClipboard = try XCTUnwrap(clipboardWindow)
        XCTAssertFalse(visibleDesk === visibleClipboard)
        XCTAssertNotNil(visibleDesk.contentView)
        XCTAssertNotNil(visibleClipboard.contentView)
        XCTAssertNil(visibleDesk.sheetParent)
        XCTAssertNil(visibleClipboard.sheetParent)
        for window in [visibleDesk, visibleClipboard] {
            XCTAssertTrue(window.styleMask.contains(.fullSizeContentView))
            XCTAssertTrue(window.titlebarAppearsTransparent)
            XCTAssertEqual(window.titleVisibility, .hidden)
            XCTAssertNotNil(window.toolbar)
            XCTAssertEqual(window.toolbar?.items.count, 0)
            XCTAssertEqual(window.toolbarStyle, .unified)
            XCTAssertEqual(window.titlebarSeparatorStyle, .none)
            for type: NSWindow.ButtonType in [.closeButton, .miniaturizeButton, .zoomButton] {
                let button = try XCTUnwrap(window.standardWindowButton(type))
                XCTAssertFalse(button.isHidden)
                XCTAssertEqual(button.alphaValue, 1.0, accuracy: 0.001)
                XCTAssertTrue(button.isAccessibilityElement())
            }
        }

        if let path = ProcessInfo.processInfo.environment["JADE_RENDER_PROOF_DIR"], !path.isEmpty {
            let directory = URL(fileURLWithPath: path, isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            if let frame = visibleDesk.contentView?.superview,
               let bitmap = frame.bitmapImageRepForCachingDisplay(in: frame.bounds) {
                frame.layoutSubtreeIfNeeded()
                visibleDesk.displayIfNeeded()
                frame.cacheDisplay(in: frame.bounds, to: bitmap)
                try savePNG(try XCTUnwrap(bitmap.cgImage), to: directory.appendingPathComponent("asset-image-window.png"))
            }
        }
        controller.setMistEnabled(true)
        XCTAssertFalse(visibleDesk.isVisible)
        XCTAssertFalse(visibleClipboard.isVisible)
        XCTAssertNil(visibleDesk.contentView)
        XCTAssertNil(visibleClipboard.contentView)
    }

    func testProductionJadeHubViewsRenderAndExposeControlsInLiveWindow() async throws {
        let blobs = try ManagedBlobStore(mode: .memoryOnly)
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobs)
        let engine = TaskEngine()
        let board = NSPasteboard(name: NSPasteboard.Name("com.willxue.pw.weavepivot.jade-ui.\(UUID().uuidString)"))

        // Seed realistic non-sensitive fixture items across Desk & Clipboard
        let sampleText = WeaveAsset(
            kind: .text,
            scopes: [.deskResident, .clipboardHistory],
            payloadLocation: .inlineText("func weave() -> String { return \"WeavePivot\" }"),
            contentFingerprint: "jade-ui-text-1",
            sourceBundleID: "com.apple.dt.Xcode",
            isPinned: true,
            byteCount: 48
        )
        _ = try await repo.upsert(sampleText, title: "WeaveSnippet.swift", searchText: "func weave WeavePivot")

        let sampleLink = WeaveAsset(
            kind: .link,
            scopes: [.deskResident, .clipboardHistory],
            payloadLocation: .inlineText("https://pw.studio"),
            contentFingerprint: "jade-ui-link-1",
            sourceBundleID: "com.apple.Safari",
            byteCount: 17
        )
        _ = try await repo.upsert(sampleLink, title: "https://pw.studio", searchText: "https://pw.studio")

        let deskStore = DeskStore(repository: repo, taskEngine: engine)
        await deskStore.reload()

        let clipboardStore = ClipboardStore(repository: repo, broker: PasteboardBroker(board: board))
        await clipboardStore.reload()

        let flowRunner = FlowPresetRunner(repository: repo, taskEngine: engine)
        let orchestrator = WorkflowOrchestrator(
            repository: repo,
            store: WorkflowPersistenceStore(mode: .ephemeral),
            taskEngine: engine
        )
        let archiveStore = ArchiveConvertStore(repository: repo, taskEngine: engine)
        let localize: (String) -> String = { key in key }

        // Verify DeskHubView live frame & non-collapsed interactive buttons
        let deskView = ZStack {
            JadeWallpaper()
            DeskHubView(store: deskStore, localize: localize, onSendToFlow: { _ in }, onStartCapture: {})
                .padding(10)
        }
        let deskWindow = makeHostWindow(content: deskView, size: NSSize(width: 1220, height: 820))
        defer { deskWindow.orderOut(nil) }
        try await Task.sleep(for: .milliseconds(120))
        deskWindow.contentView?.layoutSubtreeIfNeeded()
        deskWindow.displayIfNeeded()

        let deskHost = try XCTUnwrap(deskWindow.contentView)
        let deskControls = elements(in: deskHost)
        for key in ["detail.action.openWindow", "capture.action.copy", "desk.action.export", "desk.action.preview"] {
            let match = try XCTUnwrap(
                deskControls.first { ($0.accessibilityLabel?() ?? $0.accessibilityTitle?()) == key },
                "Missing live DeskHubView control: \(key)"
            )
            let frame = try XCTUnwrap(match.accessibilityFrame?())
            XCTAssertGreaterThan(frame.width, 20, "\(key) collapsed horizontally")
            XCTAssertGreaterThan(frame.height, 20, "\(key) collapsed vertically")
        }

        // Verify all 5 upgraded production hub views render cleanly via ImageRenderer at 1220 × 820
        let pages: [(String, AnyView)] = [
            ("desk", AnyView(DeskHubView(store: deskStore, localize: localize, onSendToFlow: { _ in }, onStartCapture: {}))),
            ("clipboard", AnyView(ClipboardHubView(store: clipboardStore, localize: localize))),
            ("capture", AnyView(CaptureHubView(deskStore: deskStore, permissionState: .granted, localize: localize, onStartCapture: {}))),
            ("flow", AnyView(FlowHubView(runner: flowRunner, orchestrator: orchestrator, localize: localize))),
            ("toolbox", AnyView(ToolboxHubView(store: archiveStore, localize: localize)))
        ]

        for (slug, pageView) in pages {
            let cgImage = try XCTUnwrap(
                renderInteractiveViewCGImage(
                    ZStack {
                        JadeWallpaper()
                        pageView.padding(10)
                    }
                    .environment(\.jadeAccentMaterial, .imperialEmerald),
                    size: CGSize(width: 1220, height: 820),
                    scale: 1
                ),
                "Failed to render production \(slug) view"
            )
            XCTAssertEqual(cgImage.width, 1220)
            XCTAssertEqual(cgImage.height, 820)

            if let outputDir = ProcessInfo.processInfo.environment["JADE_RENDER_PROOF_DIR"], !outputDir.isEmpty {
                let dirURL = URL(fileURLWithPath: outputDir, isDirectory: true)
                try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
                try savePNG(cgImage, to: dirURL.appendingPathComponent("prod-hub-\(slug).png"))
            }
        }
    }

    // MARK: - Settings design system catalog

    func testSettingsDesignSystemNavigatesAndRendersCompleteCatalog() async throws {
        var renderedKeys = Set<String>()
        let window = makeHostWindow(
            content: DesignSystemSettingsPage(text: { key in
                renderedKeys.insert(key)
                return key.components(separatedBy: ".").last?.capitalized ?? key
            })
            .transaction {
                $0.animation = nil
                $0.disablesAnimations = true
            },
            size: NSSize(width: 620, height: 490)
        )
        defer { window.orderOut(nil) }
        let host = try XCTUnwrap(window.contentView)

        func sectionButton(_ name: String) throws -> AnyObject {
            try XCTUnwrap(elements(in: host).first { element in
                element.accessibilityRole?() == .button
                    && element.accessibilityIdentifier?() == "designSystem.section.\(name)"
            }, "Missing Jade section button: \(name)")
        }
        func selectSection(_ name: String) async throws {
            let segment = try sectionButton(name)
            // Keep `renderedKeys` cumulative across sections: `JadeWarmTabDeck` may prewarm `.icons`
            // (populating `DesignSystemIconsView`'s `AtlasSnapshotCache` via `text(...)`) before
            // `selectSection("icons")` is pressed, and each section checks disjoint key namespaces.
            XCTAssertEqual(segment.accessibilityPerformPress?(), true)
            let selectDeadline = ContinuousClock.now + .seconds(1)
            while ContinuousClock.now < selectDeadline {
                host.layoutSubtreeIfNeeded()
                if (try sectionButton(name).isAccessibilitySelected?()) == true {
                    break
                }
                try await Task.sleep(for: .milliseconds(20))
            }
            host.layoutSubtreeIfNeeded()
            XCTAssertEqual(try sectionButton(name).isAccessibilitySelected?(), true)
        }

        // Visit every viewport so SwiftUI instantiates the actual lazy cells and requests
        // their display text. This works in unhosted XCTest without desktop AX permission.
        func assertRendered(_ expected: Set<String>) async throws {
            let scrollViews = sequence(first: [host], next: { views in
                let children = views.flatMap(\.subviews)
                return children.isEmpty ? nil : children
            }).joined().compactMap { $0 as? NSScrollView }
            func isVisiblyMounted(_ view: NSView) -> Bool {
                var current: NSView? = view
                while let node = current {
                    if node.isHidden || node.alphaValue < 0.5 || (node.layer?.opacity ?? 1) < 0.5 {
                        return false
                    }
                    current = node.superview
                }
                return true
            }
            let scroller = try XCTUnwrap(scrollViews.first(where: isVisiblyMounted) ?? scrollViews.first)
            let document = try XCTUnwrap(scroller.documentView)
            let viewport = scroller.contentView.bounds.height
            XCTAssertGreaterThan(viewport, 0)
            var offset: CGFloat = 0
            while !expected.isSubset(of: renderedKeys) {
                let end = max(0, document.frame.height - viewport)
                scroller.contentView.scroll(to: NSPoint(x: 0, y: min(offset, end)))
                scroller.reflectScrolledClipView(scroller.contentView)
                try await Task.sleep(for: .milliseconds(20))
                host.layoutSubtreeIfNeeded()
                if offset >= document.frame.height - viewport { break }
                offset += max(1, viewport * 0.75)
            }
            XCTAssertEqual(expected.subtracting(renderedKeys).sorted(), [])
        }

        let fieldKinds = ["search", "text", "multiline", "switch", "checkbox", "dropdown", "segments",
                          "filter", "slider", "color", "toolbarSearch", "tag", "count", "status", "keycap", "detail"]
        XCTAssertEqual(try sectionButton("fields").isAccessibilitySelected?(), true)
        // The component library is inside the first settings segment. Drive its buttons
        // through the same AX entry points as the other design-system pages.
        let categories: [(String, [String])] = [
            ("hints", ["hint.tooltip", "hint.format", "hint.validation", "hint.help"]),
            ("feedback", ["feedback.receipt", "feedback.undo", "feedback.banner", "feedback.task",
                          "feedback.error", "feedback.empty", "feedback.permission"]),
            ("overlays", ["overlay.menu", "overlay.popover", "overlay.preview", "overlay.edit",
                          "overlay.confirm", "overlay.alert", "overlay.system"])
        ]
        for (category, items) in categories {
            let control = try XCTUnwrap(elements(in: host).first {
                $0.accessibilityIdentifier?() == "gallery.library.category." + category
            })
            XCTAssertEqual(control.accessibilityPerformPress?(), true)
            try await Task.sleep(for: .milliseconds(50))
            host.layoutSubtreeIfNeeded()
            try await assertRendered(Set(items.map { "gallery.present." + $0 }))
        }
        let preview = try XCTUnwrap(elements(in: host).first {
            $0.accessibilityIdentifier?() == "gallery.library.formPreview"
        })
        XCTAssertEqual(preview.accessibilityPerformPress?(), true)
        try await Task.sleep(for: .milliseconds(50))
        host.layoutSubtreeIfNeeded()
        try await assertRendered(Set(fieldKinds.map { "designSystem.field.\($0)" }))

        try await selectSection("tokens")
        let tokenGroups = ["colors", "jadePalette", "type", "jadeType", "spacing", "radii", "layout", "motion", "surfaces"]
        try await assertRendered(Set(tokenGroups.map { "design.tokens.\($0)" }))

        try await selectSection("materials")
        let opticalProperties = ["crown", "body", "deepEdge", "caustic", "rimLight", "castShadow", "foreground", "luster", "isLight"]
        try await assertRendered(Set(
            JadeMaterial.allCases.map { "jade.material.\($0.rawValue)" }
            + opticalProperties.map { "designSystem.optics.\($0)" }
        ))

        try await selectSection("icons")
        try await assertRendered(Set(
            JadeIconName.allCases.map { "designSystem.icon.\($0.rawValue)" }
            + DesignSystemBrandAsset.allCases.map { "designSystem.brand.\($0.rawValue)" }
            + ["file", "archive", "check", "seal"].map { "designSystem.badge.\($0)" }
        ))
    }

    func testRefactoredDesignSystemViewsRenderCleanlyWithLocalizedCopy() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let zhTable = (try? TestResourceCatalogLoader.loadLanguageTable("zh-Hans", repoRoot: repoRoot)) ?? [:]
        let zh: (String) -> String = { key in
            zhTable[key] ?? key.components(separatedBy: ".").last?.capitalized ?? key
        }
        let specimens: [(slug: String, width: CGFloat, height: CGFloat, view: AnyView)] = [
            ("ds-foundation", 940, 1280, AnyView(
                ZStack {
                    JadeWallpaper()
                    GalleryFoundationView(text: zh).padding(18).jadeSurface(.shell, radius: 21).padding(12)
                }
            )),
            ("ds-foundation-table", 520, 260, AnyView(
                ZStack {
                    JadeWallpaper()
                    GallerySpecimenCard(title: zh("gallery.base.group.table")) {
                        GalleryFoundationNavigation(group: .table, text: zh)
                    }
                    .padding(14)
                }
            )),
            ("ds-tooltip-specimen", 460, 190, AnyView(
                ZStack {
                    JadeWallpaper()
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 10) {
                            JadeTooltipBubble(zh("capture.action.copy"), icon: .copy, shortcut: "⌘C")
                            JadeTooltipBubble(zh("island.action.mist"), icon: .mistVeil, shortcut: "⇧⌘M")
                        }
                        JadeTooltipBubble(
                            zh("designSystem.icon.designSystem"),
                            detail: "designSystem · 规矩玉尺 · 悬停度量",
                            icon: .designSystem
                        )
                    }
                    .padding(16)
                }
            )),
            ("ds-menu-specimen", 560, 320, AnyView(
                ZStack {
                    JadeWallpaper()
                    HStack(alignment: .top, spacing: 18) {
                        let highlight1: JadeMenuHighlightModel = {
                            let m = JadeMenuHighlightModel()
                            m.highlightedID = "m.15m"
                            return m
                        }()
                        JadeMenuSurface(
                            entries: [
                                .item(zh("gallery.base.shortPause"), id: "m.15m", icon: .clock, shortcut: "⌥1") {},
                                .item(zh("gallery.base.longPause"), id: "m.1h", icon: .clock, shortcut: "⌥2") {},
                                .divider(id: "m.d1"),
                                .submenu(zh("clipboard.action.transform"), id: "m.sub", icon: .textClean, items: [
                                    .item(zh("gallery.present.plain"), icon: .text) {}
                                ])
                            ],
                            highlight: highlight1,
                            onExecute: { _ in }
                        )

                        let highlight2: JadeMenuHighlightModel = {
                            let m = JadeMenuHighlightModel()
                            m.highlightedID = "c.del"
                            return m
                        }()
                        JadeMenuSurface(
                            entries: [
                                .section("Weave.txt"),
                                .item(zh("gallery.present.plain"), id: "c.plain", icon: .text, selected: true) {},
                                .item("Markdown", id: "c.md", icon: .document) {},
                                .divider(id: "c.d1"),
                                .item(zh("clipboard.action.delete"), id: "c.del", icon: .trash, role: .destructive) {}
                            ],
                            highlight: highlight2,
                            onExecute: { _ in }
                        )
                    }
                    .padding(20)
                }
            )),
            ("ds-disclosure-specimen", 560, 290, AnyView(
                ZStack {
                    JadeWallpaper()
                    GallerySpecimenCard(title: zh("gallery.base.group.disclosure")) {
                        VStack(alignment: .leading, spacing: 12) {
                            JadeFoundationDisclosure(
                                title: zh("gallery.base.advanced"),
                                expanded: .constant(false),
                                expandedLabel: zh("gallery.base.expanded"),
                                collapsedLabel: zh("gallery.base.collapsed")
                            ) {
                                EmptyView()
                            }
                            JadeFoundationDisclosure(
                                title: zh("gallery.base.advanced"),
                                expanded: .constant(true),
                                expandedLabel: zh("gallery.base.expanded"),
                                collapsedLabel: zh("gallery.base.collapsed")
                            ) {
                                Toggle(zh("gallery.base.includeInspector"), isOn: .constant(true))
                                    .toggleStyle(.jadeCheckbox)
                            }
                        }
                    }
                    .padding(14)
                }
            )),
            ("ds-popover-alert-specimen", 780, 310, AnyView(
                ZStack {
                    JadeWallpaper()
                    HStack(alignment: .top, spacing: 18) {
                        JadePopoverSurface {
                            JadePopoverContent(title: zh("gallery.present.chooseTypes")) {
                                Toggle(zh("gallery.present.image"), isOn: .constant(true))
                                    .toggleStyle(.jadeCheckbox)
                                Toggle(zh("gallery.present.text"), isOn: .constant(false))
                                    .toggleStyle(.jadeCheckbox)
                                HStack {
                                    JadePill(zh("gallery.present.close"), height: 28) {}
                                    JadePill(zh("gallery.present.apply"), emphasis: .soft, height: 28) {}
                                }
                            }
                        }
                        JadeAlertDialog(
                            tone: .warning,
                            title: zh("gallery.present.nameExists"),
                            message: zh("gallery.present.collisionMessage"),
                            confirmTitle: zh("gallery.present.keepBoth"),
                            cancelTitle: zh("gallery.present.cancel"),
                            onCancel: {},
                            onConfirm: {}
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .shadow(color: JadePalette.deep.opacity(0.16), radius: 14, y: 6)
                    }
                    .padding(20)
                }
            )),
            ("ds-p1-p2-primitives-specimen", 620, 260, AnyView(
                ZStack {
                    JadeWallpaper()
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 14) {
                            JadeSpinner(size: 16)
                            JadeSpinner(size: 22, lineWidth: 2.3, tint: JadeMaterial.imperialEmerald.spec.body)
                            JadeSpinner(size: 22, lineWidth: 2.3, tint: JadeMaterial.amberHoney.spec.body)
                            JadeDivider(orientation: .vertical).frame(height: 24)
                            JadeLoadingPlaceholder(label: zh("gallery.present.loading"))
                                .frame(maxWidth: 250)
                        }
                        JadeDivider()
                        HStack(spacing: 10) {
                            JadeToastBubble(item: JadeToastItem(tone: .success, title: zh("gallery.present.copied")))
                            JadeToastBubble(item: JadeToastItem(tone: .warning, title: zh("gallery.present.paused")))
                            JadeToastBubble(item: JadeToastItem(tone: .error, title: zh("gallery.present.task.failed")))
                        }
                    }
                    .padding(20)
                    .jadeSurface(.card, radius: 18)
                    .padding(16)
                }
            )),
            ("ds-detail-rows-specimen", 360, 220, AnyView(
                ZStack {
                    JadeWallpaper()
                    VStack(alignment: .leading, spacing: 4) {
                        JadeSectionHeader(zh("detail.section.info"), showsRule: true)
                        JadeDetailRow(title: zh("detail.field.type"), value: zh("clipboard.filter.image"), jadeIcon: .tag)
                        JadeDetailRow(title: zh("detail.field.size"), value: "2760 × 1680 · PNG · 5.8 MB", jadeIcon: .actualSize)
                        JadeDetailRow(title: zh("detail.field.time"), value: "11 分钟前", jadeIcon: .clock)
                        JadeDetailRow(title: zh("detail.field.source"), value: "Antigravity", jadeIcon: .sourceApp, valueImage: NSImage(systemSymbolName: "app.fill", accessibilityDescription: nil))
                    }
                    .padding(16)
                    .jadeSurface(.shell, radius: 18)
                    .padding(12)
                }
            )),
            ("ds-page-shell", 980, 900, AnyView(
                ZStack {
                    JadeWallpaper()
                    DesignSystemSettingsPage(text: zh).padding(12)
                }
            )),
            ("ds-hints", 940, 560, AnyView(
                ZStack {
                    JadeWallpaper()
                    GalleryHintsView(text: zh).padding(18).jadeSurface(.shell, radius: 21).padding(12)
                }
            )),
            ("ds-feedback", 940, 1080, AnyView(
                ZStack {
                    JadeWallpaper()
                    GalleryFeedbackView(text: zh).padding(18).jadeSurface(.shell, radius: 21).padding(12)
                }
            )),
            ("ds-overlays", 940, 740, AnyView(
                ZStack {
                    JadeWallpaper()
                    GalleryOverlaysView(text: zh).padding(18).jadeSurface(.shell, radius: 21).padding(12)
                }
            )),
            ("ds-materials", 940, 620, AnyView(
                ZStack {
                    JadeWallpaper()
                    DesignSystemMaterialsView(text: zh).padding(18).jadeSurface(.shell, radius: 21).padding(12)
                }
            )),
            ("ds-form-lab", 940, 780, AnyView(
                ZStack {
                    JadeWallpaper()
                    DesignSystemFieldsView(text: zh, width: 880).padding(18).jadeSurface(.shell, radius: 21).padding(12)
                }
            )),
            ("ds-confirm-sheet", 460, 290, AnyView(
                ConfirmSheet(
                    model: .init(
                        title: zh("gallery.present.confirmTitle"),
                        scopeSummary: String(format: zh("gallery.present.confirmScope"), 3),
                        externalFilesNotice: zh("component.confirm.externalSafe"),
                        confirmTitle: zh("gallery.present.clearExamples"),
                        cancelTitle: zh("gallery.present.cancel")
                    ),
                    onCancel: {},
                    onConfirm: {}
                )
            ))
        ]

        let outputDir = ProcessInfo.processInfo.environment["JADE_RENDER_PROOF_DIR"]
        for item in specimens {
            let cgImage = try XCTUnwrap(
                renderInteractiveViewCGImage(
                    item.view
                        .frame(width: item.width, height: item.height, alignment: .topLeading)
                        .foregroundStyle(JadePalette.ink)
                        .environment(\.jadeAccentMaterial, .imperialEmerald)
                        .environment(\.colorScheme, .light),
                    size: CGSize(width: item.width, height: item.height),
                    scale: 1
                ),
                "Failed to render \(item.slug)"
            )
            XCTAssertEqual(cgImage.width, Int(item.width))
            XCTAssertEqual(cgImage.height, Int(item.height))
            if let outputDir, !outputDir.isEmpty {
                let dirURL = URL(fileURLWithPath: outputDir, isDirectory: true)
                try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
                try savePNG(cgImage, to: dirURL.appendingPathComponent("\(item.slug).png"))
            }
        }
    }
}
