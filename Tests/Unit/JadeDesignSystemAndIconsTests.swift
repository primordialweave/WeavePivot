import AppKit
import SwiftUI
import XCTest

@MainActor
final class JadeDesignSystemAndIconsTests: XCTestCase {
    // MARK: - 1. Complete 136-Icon Geometry, Centering, Keyframes & Atlas Verification

    func testJadeIconSystemCoversAllNinetyOneIconsWithCenteredGeometryKeyframesAndAtlas() throws {
        XCTAssertEqual(JadeIconName.allCases.count, 136)
        XCTAssertEqual(Set(JadeIconName.allCases.map(\.rawValue)).count, 136)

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
        let atlasRenderer = ImageRenderer(content: atlas.frame(width: 1220, height: 1090))
        atlasRenderer.scale = 2
        let atlasImage = try XCTUnwrap(atlasRenderer.cgImage)
        XCTAssertEqual(atlasImage.width, 2440)
        XCTAssertEqual(atlasImage.height, 2180)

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

    func testFileExtensionJadeIconResolutionCoversCommonFormats() {
        XCTAssertEqual(JadeIconName.forFileExtension("pdf"), .filePDF)
        XCTAssertEqual(JadeIconName.forFileExtension(".MD"), .fileMarkdown)
        XCTAssertEqual(JadeIconName.forFileExtension("docx"), .fileWord)
        XCTAssertEqual(JadeIconName.forFileExtension("xlsx"), .fileSpreadsheet)
        XCTAssertEqual(JadeIconName.forFileExtension("pptx"), .filePresentation)
        XCTAssertEqual(JadeIconName.forFileExtension("json"), .fileJSON)
        XCTAssertEqual(JadeIconName.forFileExtension("yaml"), .fileJSON)
        XCTAssertEqual(JadeIconName.forFileExtension("html"), .fileHTML)
        XCTAssertEqual(JadeIconName.forFileExtension("swift"), .fileCode)
        XCTAssertEqual(JadeIconName.forFileExtension("py"), .fileCode)
        XCTAssertEqual(JadeIconName.forFileExtension("png"), .fileImage)
        XCTAssertEqual(JadeIconName.forFileExtension("mp3"), .fileAudio)
        XCTAssertEqual(JadeIconName.forFileExtension("mp4"), .fileVideo)
        XCTAssertEqual(JadeIconName.forFileExtension("zip"), .fileArchive)
        XCTAssertEqual(JadeIconName.forFileExtension("dmg"), .fileArchive)
        XCTAssertEqual(JadeIconName.forFileExtension("otf"), .fileFont)
        XCTAssertEqual(JadeIconName.forFileExtension("sqlite"), .fileDatabase)
        XCTAssertEqual(JadeIconName.forFileExtension("unknownext"), .document)

        let pdfAsset = WeaveAsset(
            kind: .file,
            scopes: [.clipboardHistory],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/tmp/design-spec.pdf"),
            contentFingerprint: "fp-file-pdf"
        )
        XCTAssertEqual(JadeIconName.forAsset(pdfAsset), .filePDF)

        let swiftAsset = WeaveAsset(
            kind: .file,
            scopes: [.deskResident],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/tmp/ShellViews.swift"),
            contentFingerprint: "fp-file-swift"
        )
        XCTAssertEqual(JadeIconName.forAsset(swiftAsset), .fileCode)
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
        XCTAssertNotNil(JadeMotion.resolve(JadeMotion.hover, reduceMotion: false))
        XCTAssertNotNil(JadeMotion.resolve(JadeMotion.page, reduceMotion: false))
        XCTAssertNotNil(JadeMotion.resolve(JadeMotion.enter, reduceMotion: false))
        XCTAssertNil(JadeMotion.resolve(JadeMotion.interactive, reduceMotion: true))
        XCTAssertNil(JadeMotion.resolve(JadeMotion.selection, reduceMotion: true))
        XCTAssertNil(JadeMotion.resolve(JadeMotion.hover, reduceMotion: true))
        XCTAssertNil(JadeMotion.resolve(JadeMotion.page, reduceMotion: true))
        XCTAssertNil(JadeMotion.resolve(JadeMotion.enter, reduceMotion: true))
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
        let content = ZStack(alignment: .leading) {
            JadeWallpaper().ignoresSafeArea()
            ZStack(alignment: .leading) {
                Color.clear
                    .jadeSurface(.floatingGlass, radius: 23)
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
            .ignoresSafeArea(.container, edges: .top)
        }

        _ = NSApplication.shared
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: JadeLayout.windowDefaultWidth, height: JadeLayout.windowDefaultHeight),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.toolbar = NSToolbar(identifier: "WeavePivotTestSidebarTitlebar")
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

            let filigreeInsetRect = railInWindow.insetBy(dx: 4.5, dy: 4.5)
            let innerCornerRadius: CGFloat = 18.5
            let topLeftCenter = CGPoint(
                x: filigreeInsetRect.minX + innerCornerRadius,
                y: filigreeInsetRect.maxY - innerCornerRadius
            )
            for kind: NSWindow.ButtonType in [.closeButton, .miniaturizeButton, .zoomButton] {
                let button = try XCTUnwrap(window.standardWindowButton(kind))
                let frame = button.convert(button.bounds, to: nil)
                XCTAssertFalse(frame.isEmpty)
                XCTAssertTrue(railInWindow.contains(frame), "\(kind) \(frame) outside sidebar rail \(railInWindow)")
                XCTAssertTrue(filigreeInsetRect.contains(frame), "\(kind) \(frame) outside filigree inset border \(filigreeInsetRect)")
                if kind == .closeButton {
                    let buttonCenter = CGPoint(x: frame.midX, y: frame.midY)
                    let dx = max(0, topLeftCenter.x - buttonCenter.x)
                    let dy = max(0, buttonCenter.y - topLeftCenter.y)
                    let radialEdge = hypot(dx, dy) + frame.width / 2
                    XCTAssertLessThan(
                        radialEdge,
                        innerCornerRadius,
                        "close button \(frame) clipped by filigree corner radius \(innerCornerRadius)"
                    )
                }
            }

            if size.width == JadeLayout.windowDefaultWidth,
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

    func testRefactoredDesignSystemViewsRenderCleanlyWithLocalizedCopy() throws {
        let stringsURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("WeavePivot/Resources/Localizable.xcstrings")
        var zhTable: [String: String] = [:]
        if let data = try? Data(contentsOf: stringsURL),
           let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let entries = root["strings"] as? [String: [String: Any]] {
            for (key, entry) in entries {
                if let locs = entry["localizations"] as? [String: Any],
                   let zhLoc = locs["zh-Hans"] as? [String: Any],
                   let unit = zhLoc["stringUnit"] as? [String: Any],
                   let value = unit["value"] as? String {
                    zhTable[key] = value
                }
            }
        }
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
            let renderer = ImageRenderer(
                content: item.view
                    .frame(width: item.width, height: item.height, alignment: .topLeading)
                    .foregroundStyle(JadePalette.ink)
                    .environment(\.jadeAccentMaterial, .imperialEmerald)
                    .environment(\.colorScheme, .light)
            )
            renderer.scale = 1
            let cgImage = try XCTUnwrap(renderer.cgImage, "Failed to render \(item.slug)")
            XCTAssertEqual(cgImage.width, Int(item.width))
            XCTAssertEqual(cgImage.height, Int(item.height))
            if let outputDir, !outputDir.isEmpty {
                let dirURL = URL(fileURLWithPath: outputDir, isDirectory: true)
                try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
                try savePNG(cgImage, to: dirURL.appendingPathComponent("\(item.slug).png"))
            }
        }
    }

    func testJadeTooltipPlacementFlipsNearTopEdgeAndClampsInsideScreen() throws {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let size = CGSize(width: 140, height: 32)

        // Normal middle anchor places tooltip above the anchor with 6 pt gap.
        let midAnchor = CGRect(x: 700, y: 400, width: 32, height: 32)
        let aboveOrigin = JadeTooltipPlacement.computeOrigin(
            tooltipSize: size,
            anchorFrame: midAnchor,
            visibleScreenFrame: screen,
            placement: .automatic
        )
        XCTAssertEqual(aboveOrigin.y, midAnchor.maxY + 6, accuracy: 1)
        XCTAssertEqual(aboveOrigin.x, midAnchor.midX - size.width / 2, accuracy: 1)

        // Anchor near top screen edge automatically flips below the anchor.
        let topAnchor = CGRect(x: 700, y: 868, width: 32, height: 28)
        let flippedOrigin = JadeTooltipPlacement.computeOrigin(
            tooltipSize: size,
            anchorFrame: topAnchor,
            visibleScreenFrame: screen,
            placement: .automatic
        )
        XCTAssertEqual(flippedOrigin.y, topAnchor.minY - 6 - size.height, accuracy: 1)

        // Left and right edge clamping stay within 8 pt screen margin.
        let leftAnchor = CGRect(x: 4, y: 400, width: 24, height: 24)
        let leftOrigin = JadeTooltipPlacement.computeOrigin(
            tooltipSize: size,
            anchorFrame: leftAnchor,
            visibleScreenFrame: screen
        )
        XCTAssertEqual(leftOrigin.x, 8, accuracy: 1)

        let rightAnchor = CGRect(x: 1412, y: 400, width: 24, height: 24)
        let rightOrigin = JadeTooltipPlacement.computeOrigin(
            tooltipSize: size,
            anchorFrame: rightAnchor,
            visibleScreenFrame: screen
        )
        XCTAssertEqual(rightOrigin.x, screen.maxX - 8 - size.width, accuracy: 1)

        // Bubble renders cleanly in both standard and opaque fallback modes.
        let bubble = JadeTooltipBubble("置顶", detail: "玉簪定针", icon: .pin, shortcut: "⌘P").padding(16)
        let normal = ImageRenderer(content: bubble)
        normal.scale = 2
        XCTAssertNotNil(normal.cgImage)

        let fallback = ImageRenderer(content: bubble.environment(\.jadeForceOpaqueFallback, true))
        fallback.scale = 2
        XCTAssertNotNil(fallback.cgImage)

        // Compact tooltips shrink-wrap tightly to content while long details cap at 272 pt.
        let compactSize = NSHostingView(rootView: JadeTooltipBubble("复制", icon: .copy, shortcut: "⌘C")).fittingSize
        XCTAssertLessThan(compactSize.width, 150, "Compact JadeTooltipBubble should hug its content width")

        let longDetailSize = NSHostingView(
            rootView: JadeTooltipBubble(
                "设计系统",
                detail: "这是一段故意超长的悬停辅助说明文字用于验证气泡在最大宽度上限处优雅折行而不会无限制拉宽",
                icon: .designSystem
            )
        ).fittingSize
        XCTAssertLessThanOrEqual(longDetailSize.width, 274, "Detailed JadeTooltipBubble should cap at 272 pt max width")

        // Presenter dismiss is safe and idempotent when no tooltip is visible.
        let token = UUID()
        JadeTooltipPresenter.shared.dismiss(token: token)
        XCTAssertFalse(JadeTooltipPresenter.shared.isVisible)
    }

    func testJadeMenuPlacementNavigationAndSurfaceRendering() throws {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let menuSize = CGSize(width: 200, height: 140)

        // Dropdown opens below anchor when space permits.
        let midAnchor = CGRect(x: 300, y: 500, width: 120, height: 34)
        let belowOrigin = JadeMenuPlacement.computeDropdownOrigin(
            menuSize: menuSize,
            anchorFrame: midAnchor,
            visibleScreenFrame: screen
        )
        XCTAssertEqual(belowOrigin.x, midAnchor.minX, accuracy: 1)
        XCTAssertEqual(belowOrigin.y, midAnchor.minY - 6 - menuSize.height, accuracy: 1)

        // Dropdown near screen bottom flips cleanly above the anchor.
        let bottomAnchor = CGRect(x: 300, y: 40, width: 120, height: 34)
        let flippedOrigin = JadeMenuPlacement.computeDropdownOrigin(
            menuSize: menuSize,
            anchorFrame: bottomAnchor,
            visibleScreenFrame: screen
        )
        XCTAssertEqual(flippedOrigin.y, bottomAnchor.maxY + 6, accuracy: 1)

        // Context menu flips left and above when cursor is near bottom-right corner.
        let cornerCursor = CGPoint(x: 1410, y: 50)
        let contextOrigin = JadeMenuPlacement.computeContextOrigin(
            menuSize: menuSize,
            cursorPoint: cornerCursor,
            visibleScreenFrame: screen
        )
        XCTAssertLessThanOrEqual(contextOrigin.x + menuSize.width, screen.maxX - 8)
        XCTAssertGreaterThanOrEqual(contextOrigin.y, cornerCursor.y)

        // Submenu flips left when parent menu is close to right screen edge.
        let rightParent = CGRect(x: 1230, y: 400, width: 200, height: 140)
        let subOrigin = JadeMenuPlacement.computeSubmenuOrigin(
            submenuSize: CGSize(width: 180, height: 90),
            parentMenuFrame: rightParent,
            rowTopOffsetFromMenuTop: 32,
            visibleScreenFrame: screen
        )
        XCTAssertLessThan(subOrigin.x, rightParent.minX)

        // Keyboard focus navigation skips sections, dividers, and disabled items.
        let entries: [JadeMenuEntry] = [
            .section("Header", id: "s"),
            .item("One", id: "a", icon: .copy) {},
            .divider(id: "d"),
            .item("Disabled", id: "off", enabled: false) {},
            .item("Two", id: "b", icon: .trash, role: .destructive) {}
        ]
        XCTAssertEqual(JadeMenuPlacement.nextFocusableID(in: entries, current: nil, step: 1), "a")
        XCTAssertEqual(JadeMenuPlacement.nextFocusableID(in: entries, current: "a", step: 1), "b")
        XCTAssertEqual(JadeMenuPlacement.nextFocusableID(in: entries, current: "b", step: 1), "a")
        XCTAssertEqual(JadeMenuPlacement.nextFocusableID(in: entries, current: "a", step: -1), "b")

        // JadeMenuSurface renders cleanly in standard and opaque fallback modes.
        let highlight = JadeMenuHighlightModel()
        highlight.highlightedID = "a"
        let surface = JadeMenuSurface(entries: entries, highlight: highlight, onExecute: { _ in }).padding(16)
        let normal = ImageRenderer(content: surface)
        normal.scale = 2
        XCTAssertNotNil(normal.cgImage)

        let fallback = ImageRenderer(content: surface.environment(\.jadeForceOpaqueFallback, true))
        fallback.scale = 2
        XCTAssertNotNil(fallback.cgImage)

        // Dismiss is safe and idempotent when no menu is presented.
        JadeMenuPresenter.shared.dismiss()
        XCTAssertFalse(JadeMenuPresenter.shared.isVisible)
    }

    func testJadePopoverAlertSpinnerSkeletonAndToastPrimitives() throws {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let popSize = CGSize(width: 260, height: 180)

        // Bottom-anchored popover flips above when anchor is near bottom edge.
        let lowAnchor = CGRect(x: 500, y: 40, width: 100, height: 32)
        let flippedUp = JadePopoverPlacement.computeOrigin(
            popoverSize: popSize,
            anchorFrame: lowAnchor,
            visibleScreenFrame: screen,
            preferredEdge: .bottom
        )
        XCTAssertEqual(flippedUp.y, lowAnchor.maxY + 7, accuracy: 1)

        // Top-anchored popover flips below when anchor is near top edge.
        let highAnchor = CGRect(x: 500, y: 850, width: 100, height: 32)
        let flippedDown = JadePopoverPlacement.computeOrigin(
            popoverSize: popSize,
            anchorFrame: highAnchor,
            visibleScreenFrame: screen,
            preferredEdge: .top
        )
        XCTAssertEqual(flippedDown.y, highAnchor.minY - 7 - popSize.height, accuracy: 1)

        // Leading-anchored popover near left edge flips to trailing side and clamps inside margin.
        let leftAnchor = CGRect(x: 20, y: 400, width: 40, height: 32)
        let flippedRight = JadePopoverPlacement.computeOrigin(
            popoverSize: popSize,
            anchorFrame: leftAnchor,
            visibleScreenFrame: screen,
            preferredEdge: .leading
        )
        XCTAssertGreaterThanOrEqual(flippedRight.x, leftAnchor.maxX)

        // Toast placement centers horizontally near bottom of host window and clamps inside screen.
        let hostFrame = CGRect(x: 200, y: 120, width: 1000, height: 680)
        let toastSize = CGSize(width: 180, height: 36)
        let toastOrigin = JadeToastPlacement.computeOrigin(
            toastSize: toastSize,
            hostFrame: hostFrame,
            visibleScreenFrame: screen
        )
        XCTAssertEqual(toastOrigin.x, hostFrame.midX - toastSize.width / 2, accuracy: 1)
        XCTAssertEqual(toastOrigin.y, hostFrame.minY + JadeToastPlacement.defaultBottomInset, accuracy: 1)

        // Render all P0/P1/P2 primitives in both standard and opaque fallback modes.
        let primitives = VStack(spacing: 12) {
            JadePopoverSurface {
                Text("Popover").padding(12)
            }
            JadeAlertDialog(
                tone: .warning,
                title: "Conflict",
                message: "A sample with this name already exists.",
                confirmTitle: "Keep Both",
                cancelTitle: "Cancel",
                onCancel: {},
                onConfirm: {}
            )
            HStack(spacing: 8) {
                JadeSpinner(size: 18)
                JadeDivider(orientation: .vertical).frame(height: 18)
                JadeSkeleton(width: 120, height: 12)
                JadeToastBubble(item: JadeToastItem(tone: .success, title: "Copied"))
            }
        }
        .padding(16)

        for fallback in [false, true] {
            let renderer = ImageRenderer(
                content: primitives
                    .environment(\.jadeForceOpaqueFallback, fallback)
                    .environment(\.colorScheme, .light)
            )
            renderer.scale = 2
            XCTAssertNotNil(renderer.cgImage, "Failed to render P0-P2 primitives (fallback=\(fallback))")
        }

        JadePopoverPresenter.shared.dismiss()
        XCTAssertFalse(JadePopoverPresenter.shared.isVisible)
        JadeToastPresenter.shared.dismiss()
        XCTAssertFalse(JadeToastPresenter.shared.isVisible)
    }

    func testFiligreeDividersAndAllSurfaceTiersRenderCleanly() throws {
        let specimen = ZStack {
            JadeWallpaper()
            VStack(alignment: .leading, spacing: 14) {
                JadeSectionHeader("宋式青玉纹样边框与分割线 · Filigree Surfaces & Dividers", showsRule: true)

                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Shell 面板").font(JadeTypography.sectionHeader)
                        JadeDivider()
                        Text("青玉盘长水平分割线").font(JadeTypography.caption).foregroundStyle(JadePalette.muted)
                        JadeDivider(label: "玉纹分区")
                        Text("素雅细线分割").font(JadeTypography.caption).foregroundStyle(JadePalette.muted)
                        JadeDivider(style: .hairline)
                        HStack(spacing: 12) {
                            Text("织台").font(JadeTypography.controlCompact)
                            JadeDivider(orientation: .vertical).frame(height: 30)
                            Text("织流").font(JadeTypography.controlCompact)
                            JadeDivider(orientation: .vertical, style: .hairline).frame(height: 22)
                            Text("剪贴板").font(JadeTypography.controlCompact)
                            Spacer()
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .jadeSurface(.inset, radius: 11)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, minHeight: 210, alignment: .topLeading)
                    .jadeSurface(.shell, radius: 20)

                    VStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Card 标准卡片").font(JadeTypography.sectionHeader)
                            Text("四角嵌丝折角与首尾盘长织结").font(JadeTypography.caption).foregroundStyle(JadePalette.muted)
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, minHeight: 108, alignment: .topLeading)
                        .jadeSurface(.card, radius: 16)

                        VStack(alignment: .leading, spacing: 6) {
                            Text("Card 选中态卡片").font(JadeTypography.sectionHeader)
                            Text("选中时青玉边饰随之提亮").font(JadeTypography.caption).foregroundStyle(JadePalette.secondaryInk)
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, minHeight: 108, alignment: .topLeading)
                        .jadeSurface(.card, radius: 16, selected: true)
                    }
                    .frame(maxWidth: .infinity)
                }

                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Inset 凹面画布（大尺寸显示微纹）").font(JadeTypography.control)
                        Text("小型输入框与分段轨自动保持清爽无装饰").font(JadeTypography.caption).foregroundStyle(JadePalette.muted)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, minHeight: 112, alignment: .topLeading)
                    .jadeSurface(.inset, radius: 16)

                    VStack(alignment: .leading, spacing: 6) {
                        Text("FloatingGlass 悬浮玻璃").font(JadeTypography.control)
                        Text("首尾盘长织结 + 三隅嵌丝").font(JadeTypography.caption).foregroundStyle(JadePalette.secondaryInk)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, minHeight: 112, alignment: .topLeading)
                    .jadeSurface(.floatingGlass, radius: 20)
                }
            }
            .padding(18)
        }
        .frame(width: 780, height: 420)
        .foregroundStyle(JadePalette.ink)
        .environment(\.jadeAccentMaterial, .imperialEmerald)
        .environment(\.colorScheme, .light)

        for fallback in [false, true] {
            let renderer = ImageRenderer(
                content: specimen.environment(\.jadeForceOpaqueFallback, fallback)
            )
            renderer.scale = 2
            let image = try XCTUnwrap(renderer.cgImage, "Filigree specimen failed to render (fallback=\(fallback))")
            XCTAssertGreaterThan(image.width, 1000)
            XCTAssertGreaterThan(image.height, 600)

            if !fallback,
               let outputDir = ProcessInfo.processInfo.environment["JADE_RENDER_PROOF_DIR"], !outputDir.isEmpty {
                let dirURL = URL(fileURLWithPath: outputDir, isDirectory: true)
                try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
                try savePNG(image, to: dirURL.appendingPathComponent("ds-filigree-surfaces-and-dividers.png"))
            }
        }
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

private struct JadeIconMotionStoryboardView: View {
    private let showcaseIcons: [JadeIconName] = [
        .filePDF, .fileMarkdown, .fileWord, .fileSpreadsheet,
        .filePresentation, .fileJSON, .fileHTML, .fileCode,
        .fileImage, .fileAudio, .fileVideo, .fileArchive,
        .fileFont, .fileDatabase, .brand, .mistVeil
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
