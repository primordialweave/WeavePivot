import AppKit
import SwiftUI
import XCTest

@MainActor
final class JadeDesignSystemAndIconsTests: XCTestCase {
    // MARK: - 1. Complete 91-Icon Geometry, Centering, Keyframes & Atlas Verification

    func testJadeIconSystemCoversAllNinetyOneIconsWithCenteredGeometryKeyframesAndAtlas() throws {
        XCTAssertEqual(JadeIconName.allCases.count, 91)
        XCTAssertEqual(Set(JadeIconName.allCases.map(\.rawValue)).count, 91)

        let keyframes: [CGFloat] = [0.0, 0.35, 0.50, 0.70, 1.0]
        let halfSpan: CGFloat = 14.5 // Matches JadeIconRenderer.logicalSpan / 2 (29.0 / 2)

        for icon in JadeIconName.allCases {
            XCTAssertFalse(icon.displayName.isEmpty, "Icon \(icon.rawValue) missing displayName")
            XCTAssertFalse(icon.artifactMotif.isEmpty, "Icon \(icon.rawValue) missing artifactMotif")

            for progress in keyframes {
                let scene = JadeIconScene.forIcon(icon, progress: progress)
                XCTAssertTrue(scene.hasGeometry, "Icon \(icon.rawValue) empty at progress \(progress)")
            }

            let restScene = JadeIconScene.forIcon(icon, progress: 0.0)
            let bounds = restScene.contentBounds
            XCTAssertFalse(bounds.isNull, "Icon \(icon.rawValue) has null rest bounds")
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
            XCTAssertGreaterThanOrEqual(
                bounds.minX,
                JadeIconGeo.center.x - halfSpan - 1.5,
                "Icon \(icon.rawValue) clips left edge: minX=\(bounds.minX)"
            )
            XCTAssertLessThanOrEqual(
                bounds.maxX,
                JadeIconGeo.center.x + halfSpan + 1.5,
                "Icon \(icon.rawValue) clips right edge: maxX=\(bounds.maxX)"
            )
            XCTAssertGreaterThanOrEqual(
                bounds.minY,
                JadeIconGeo.center.y - halfSpan - 1.5,
                "Icon \(icon.rawValue) clips top edge: minY=\(bounds.minY)"
            )
            XCTAssertLessThanOrEqual(
                bounds.maxY,
                JadeIconGeo.center.y + halfSpan + 1.5,
                "Icon \(icon.rawValue) clips bottom edge: maxY=\(bounds.maxY)"
            )
        }

        let atlas = JadeIconAtlasShowcaseView()
        let atlasRenderer = ImageRenderer(content: atlas.frame(width: 1160, height: 860))
        atlasRenderer.scale = 2
        let atlasImage = try XCTUnwrap(atlasRenderer.cgImage)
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
            try savePNG(atlasImage, to: dirURL.appendingPathComponent("prod-icon-system-atlas.png"))
            try savePNG(storyImage, to: dirURL.appendingPathComponent("prod-icon-motion-frames.png"))
        }
    }

    func testLegacySystemAndFeatureIconsBridgeCleanlyToJadeIcons() {
        XCTAssertEqual(WeaveSystemIcon.allCases.count, 30)
        for icon in WeaveSystemIcon.allCases {
            let mapped = icon.jadeIcon
            XCTAssertTrue(JadeIconScene.forIcon(mapped, progress: 0.0).hasGeometry, "System icon \(icon) rest empty")
            XCTAssertTrue(JadeIconScene.forIcon(mapped, progress: 1.0).hasGeometry, "System icon \(icon) hover empty")
        }

        XCTAssertEqual(WeaveFeatureIcon.allCases.count, 8)
        for icon in WeaveFeatureIcon.allCases {
            let mapped = icon.jadeIcon
            XCTAssertTrue(JadeIconScene.forIcon(mapped, progress: 0.0).hasGeometry, "Feature icon \(icon) rest empty")
            XCTAssertTrue(JadeIconScene.forIcon(mapped, progress: 1.0).hasGeometry, "Feature icon \(icon) hover empty")
        }

        XCTAssertEqual(JadeIconName.fromLegacySymbol("infinity"), .brand)
        XCTAssertEqual(JadeIconName.fromLegacySymbol("square.3.layers.3d"), .desk)
        XCTAssertEqual(JadeIconName.fromLegacySymbol("viewfinder"), .capture)
        XCTAssertEqual(JadeIconName.fromLegacySymbol("doc.zipper"), .archive)
    }

    // MARK: - 2. Jade Materials, Layout Contract, Motion & Settings Persistence

    func testJadeMaterialSpectrumAndAccentPersistenceRoundTrip() throws {
        XCTAssertEqual(JadeMaterial.allCases.count, 9)
        XCTAssertEqual(JadeMaterial.accentChoices, [.imperialEmerald, .blueWater, .amberHoney, .roseHibiscus, .lavenderViolet])

        for material in JadeMaterial.allCases {
            XCTAssertFalse(material.displayName.isEmpty)
            XCTAssertGreaterThan(material.spec.luster, 0.3)
            XCTAssertTrue(material.softSelectionSpec.isLight)
        }

        let store = SettingsStore(mode: .ephemeral)
        let updated = try store.update { prefs in
            prefs.accentMaterialRawValue = JadeMaterial.blueWater.rawValue
        }
        XCTAssertEqual(updated.accentMaterialRawValue, "blueWater")
        XCTAssertEqual(JadeMaterial(rawValue: updated.accentMaterialRawValue), .blueWater)

        // Verify backward compatibility with legacy settings JSON lacking `accentMaterialRawValue`
        let legacyJSON = Data("{\"language\":\"zhHans\",\"settings\":{}}".utf8)
        let decodedLegacy = try JSONDecoder().decode(PersistedPreferences.self, from: legacyJSON)
        XCTAssertEqual(decodedLegacy.accentMaterialRawValue, "imperialEmerald")
    }

    func testJadeLayoutMatchesUnifiedFilesColumnContract() {
        XCTAssertEqual(JadeLayout.windowDefaultWidth, 1380)
        XCTAssertEqual(JadeLayout.windowDefaultHeight, 840)
        XCTAssertEqual(JadeLayout.windowMinWidth, 1020)
        XCTAssertEqual(JadeLayout.windowMinHeight, 620)
        XCTAssertEqual(JadeLayout.sidebarWidth, 158)
        XCTAssertEqual(JadeLayout.leadingColumnRatio, 0.156, accuracy: 0.0001)
        XCTAssertEqual(JadeLayout.trailingColumnRatio, 0.264, accuracy: 0.0001)
        XCTAssertEqual(JadeLayout.columnSpacing, 10)
    }

    func testJadeMotionCollapsesWhenReduceMotionEnabled() {
        XCTAssertNotNil(JadeMotion.resolve(JadeMotion.interactive, reduceMotion: false))
        XCTAssertNotNil(JadeMotion.resolve(JadeMotion.selection, reduceMotion: false))
        XCTAssertNil(JadeMotion.resolve(JadeMotion.interactive, reduceMotion: true))
        XCTAssertNil(JadeMotion.resolve(JadeMotion.selection, reduceMotion: true))
    }

    // MARK: - 3. Live Jade Custom Controls & Accessibility Verification

    func testJadeCustomControlsUpdateStateAndExposeLiveAccessibility() throws {
        var selection = 0
        let segWindow = makeHostWindow(
            content: JadeSegmentedControl(
                titles: ["我的流程", "预设中心"],
                selection: Binding(get: { selection }, set: { selection = $0 }),
                style: .gem
            ).padding(16),
            size: NSSize(width: 280, height: 80)
        )
        defer { segWindow.orderOut(nil) }
        let segButtons = elements(in: try XCTUnwrap(segWindow.contentView)).filter { $0.accessibilityRole?() == .button }
        XCTAssertEqual(segButtons.count, 2)
        XCTAssertEqual(segButtons[0].isAccessibilitySelected?(), true)
        XCTAssertEqual(segButtons[1].accessibilityPerformPress?(), true)
        XCTAssertEqual(selection, 1)

        var switchOn = false
        var checkboxOn = true
        let toggleWindow = makeHostWindow(
            content: VStack(spacing: 12) {
                Toggle("迷雾隐匿", isOn: Binding(get: { switchOn }, set: { switchOn = $0 }))
                    .toggleStyle(.jadeSwitch)
                Toggle("移除元数据", isOn: Binding(get: { checkboxOn }, set: { checkboxOn = $0 }))
                    .toggleStyle(.jadeCheckbox)
            }.padding(16),
            size: NSSize(width: 280, height: 120)
        )
        defer { toggleWindow.orderOut(nil) }
        let toggleItems = elements(in: try XCTUnwrap(toggleWindow.contentView)).filter {
            let role = $0.accessibilityRole?()
            return role == .button || role == .checkBox
        }
        XCTAssertEqual(toggleItems.count, 2)
        XCTAssertEqual(toggleItems[0].accessibilityPerformPress?(), true)
        XCTAssertTrue(switchOn)
        XCTAssertEqual(toggleItems[1].accessibilityPerformPress?(), true)
        XCTAssertFalse(checkboxOn)

        var sliderVal = 70.0
        let sliderWindow = makeHostWindow(
            content: JadeSlider(
                label: "压缩质量",
                value: Binding(get: { sliderVal }, set: { sliderVal = $0 }),
                range: 20...100,
                step: 5,
                display: "\(Int(sliderVal))%"
            ).padding(16),
            size: NSSize(width: 280, height: 60)
        )
        defer { sliderWindow.orderOut(nil) }
        let sliderTarget = try XCTUnwrap(
            elements(in: try XCTUnwrap(sliderWindow.contentView)).first { ($0.accessibilityLabel?() ?? "") == "压缩质量" }
        )
        XCTAssertEqual(sliderTarget.accessibilityPerformIncrement?(), true)
        XCTAssertEqual(sliderVal, 75.0)
        XCTAssertEqual(sliderTarget.accessibilityPerformDecrement?(), true)
        XCTAssertEqual(sliderVal, 70.0)

        var dropdownVal = "简体中文"
        let ddWindow = makeHostWindow(
            content: JadeDropdown(
                label: "界面语言",
                value: Binding(get: { dropdownVal }, set: { dropdownVal = $0 }),
                options: ["简体中文", "English"]
            ).padding(16),
            size: NSSize(width: 240, height: 60)
        )
        defer { ddWindow.orderOut(nil) }
        let ddTarget = try XCTUnwrap(
            elements(in: try XCTUnwrap(ddWindow.contentView)).first { ($0.accessibilityLabel?() ?? "") == "界面语言" }
        )
        let axVal = (ddTarget as? NSObject)?
            .perform(#selector(NSAccessibilityProtocol.accessibilityValue))?
            .takeUnretainedValue() as? String
        XCTAssertEqual(axVal, "简体中文")

        var captionTapped = false
        let captionWindow = makeHostWindow(
            content: JadeCaptionAction(icon: .copy, title: "复制", height: 52, selected: true) {
                captionTapped = true
            }.padding(12),
            size: NSSize(width: 120, height: 80)
        )
        defer { captionWindow.orderOut(nil) }
        let captionBtn = try XCTUnwrap(
            elements(in: try XCTUnwrap(captionWindow.contentView)).first { $0.accessibilityRole?() == .button }
        )
        XCTAssertEqual(captionBtn.isAccessibilitySelected?(), true)
        XCTAssertEqual(captionBtn.accessibilityPerformPress?(), true)
        XCTAssertTrue(captionTapped)
    }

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

    func testFullHeightSidebarRailWrapsTrafficLightsAtMinAndDefaultSizes() throws {
        let shape = RoundedRectangle(cornerRadius: 23, style: .continuous)
        let content = ZStack(alignment: .leading) {
            JadeWallpaper().ignoresSafeArea()
            ZStack(alignment: .leading) {
                Color.clear
                    .background(JadePalette.milky.opacity(0.66), in: shape)
                    .nativeJadeGlass(in: shape, tint: JadePalette.milky.opacity(0.68))
                    .frame(width: JadeLayout.sidebarWidth)
                    .padding([.leading, .vertical], JadeLayout.windowInset)
                    .accessibilityElement()
                    .accessibilityIdentifier("sidebar-glass-rail")
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .ignoresSafeArea()

            HStack(spacing: 11) {
                Color.clear.frame(width: JadeLayout.sidebarWidth)
                Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(JadeLayout.windowInset)
        }
        .toolbar {
            ToolbarSpacer(.flexible, placement: .primaryAction)
            ToolbarItem(placement: .primaryAction) { Button("OK") {} }
        }

        _ = NSApplication.shared
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: JadeLayout.windowDefaultWidth, height: JadeLayout.windowDefaultHeight),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.toolbarStyle = .unified
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        let hosting = NSHostingController(rootView: content.environment(\.accessibilityEnabled, true))
        hosting.sizingOptions = []
        window.contentViewController = hosting
        defer { window.orderOut(nil) }

        for size in [
            NSSize(width: JadeLayout.windowMinWidth, height: JadeLayout.windowMinHeight),
            NSSize(width: JadeLayout.windowDefaultWidth, height: JadeLayout.windowDefaultHeight)
        ] {
            window.setFrame(NSRect(origin: window.frame.origin, size: size), display: false)
            window.orderBack(nil)
            window.contentView?.layoutSubtreeIfNeeded()
            window.displayIfNeeded()

            let host = try XCTUnwrap(window.contentView)
            let railElement = try XCTUnwrap(
                elements(in: host).first { $0.accessibilityIdentifier?() == "sidebar-glass-rail" }
            )
            let railScreen = try XCTUnwrap(railElement.accessibilityFrame?())
            let railInWindow = CGRect(
                x: railScreen.minX - window.frame.minX,
                y: railScreen.minY - window.frame.minY,
                width: railScreen.width,
                height: railScreen.height
            )
            XCTAssertEqual(railInWindow.minX, JadeLayout.windowInset, accuracy: 1.5)
            XCTAssertEqual(railInWindow.minY, JadeLayout.windowInset, accuracy: 1.5)
            XCTAssertEqual(railInWindow.width, JadeLayout.sidebarWidth, accuracy: 1.5)
            XCTAssertEqual(railInWindow.height, size.height - 2 * JadeLayout.windowInset, accuracy: 1.5)

            for kind: NSWindow.ButtonType in [.closeButton, .miniaturizeButton, .zoomButton] {
                let button = try XCTUnwrap(window.standardWindowButton(kind))
                let frame = button.convert(button.bounds, to: nil)
                XCTAssertFalse(frame.isEmpty)
                XCTAssertTrue(railInWindow.contains(frame), "\(kind) \(frame) outside sidebar rail \(railInWindow)")
            }
        }
    }

    func testJadeSurfaceTiersRenderInStandardAndOpaqueFallbackModes() throws {
        let showcase = JadeComponentShowcaseView()
        let normalRenderer = ImageRenderer(content: showcase.frame(width: 960, height: 560))
        normalRenderer.scale = 2
        let normalImage = try XCTUnwrap(normalRenderer.cgImage)
        XCTAssertEqual(normalImage.width, 1920)
        XCTAssertEqual(normalImage.height, 1120)

        let fallbackRenderer = ImageRenderer(
            content: showcase
                .environment(\.jadeForceOpaqueFallback, true)
                .frame(width: 960, height: 560)
        )
        fallbackRenderer.scale = 2
        let fallbackImage = try XCTUnwrap(fallbackRenderer.cgImage)
        XCTAssertEqual(fallbackImage.width, 1920)
        XCTAssertEqual(fallbackImage.height, 1120)

        if let outputDir = ProcessInfo.processInfo.environment["JADE_RENDER_PROOF_DIR"], !outputDir.isEmpty {
            let dirURL = URL(fileURLWithPath: outputDir, isDirectory: true)
            try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
            try savePNG(normalImage, to: dirURL.appendingPathComponent("prod-component-showcase.png"))
            try savePNG(fallbackImage, to: dirURL.appendingPathComponent("prod-component-showcase-fallback.png"))
        }
    }

    // MARK: - 4. Production Hub Views Live Mounting & Render Proof Verification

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
            let renderer = ImageRenderer(
                content: ZStack {
                    JadeWallpaper()
                    pageView.padding(10)
                }
                .frame(width: 1220, height: 820)
                .environment(\.jadeAccentMaterial, .imperialEmerald)
            )
            renderer.scale = 1
            let cgImage = try XCTUnwrap(renderer.cgImage, "Failed to render production \(slug) view")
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
            renderedKeys.removeAll()
            XCTAssertEqual(segment.accessibilityPerformPress?(), true)
            try await Task.sleep(for: .milliseconds(40))
            host.layoutSubtreeIfNeeded()
            XCTAssertEqual(try sectionButton(name).isAccessibilitySelected?(), true)
        }

        // Visit every viewport so SwiftUI instantiates the actual lazy cells and requests
        // their display text. This works in unhosted XCTest without desktop AX permission.
        func assertRendered(_ expected: Set<String>) async throws {
            let scroller = try XCTUnwrap(
                sequence(first: [host], next: { views in
                    let children = views.flatMap(\.subviews)
                    return children.isEmpty ? nil : children
                }).joined().compactMap { $0 as? NSScrollView }.first
            )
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
            renderedKeys.removeAll()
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
            + WeaveFeatureIcon.allCases.map { "designSystem.feature.\($0.rawValue)" }
            + DesignSystemBrandAsset.allCases.map { "designSystem.brand.\($0.rawValue)" }
            + ["file", "archive", "check", "seal"].map { "designSystem.badge.\($0)" }
        ))
    }

    // MARK: - Helpers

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

// MARK: - Verification Showcase Views (Icon Atlas, Motion Storyboard & Surface Matrix)

private struct JadeIconAtlasShowcaseView: View {
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 12)

    var body: some View {
        ZStack {
            JadeWallpaper()
            VStack(alignment: .leading, spacing: 14) {
                JadeSectionHeader(
                    "液态玉器动态图标图鉴 · Liquid-Glass Jade Icons",
                    subtitle: "91 枚分层动态玉器 · 后片玉胎 × 白玉内容 × 液态玉玻璃",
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
                    subtitle: "460 ms cubic-bezier(0.22, 1, 0.36, 1) 悬停形变",
                    showsRule: true
                )

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    ForEach(showcaseIcons) { icon in
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(icon.displayName)
                                    .font(.system(size: 13, weight: .semibold))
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
                                        JadeIcon(name: icon, size: 42, style: .relief, useSemanticMaterial: true)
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
